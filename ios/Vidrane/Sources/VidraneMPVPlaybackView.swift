#if canImport(MPVKit)
import AVFoundation
import Combine
import MPVKit
import SwiftUI
import UniformTypeIdentifiers

/// MPVKit's event loop invokes its delegate on the main thread.
/// Keep the delegate in a separate object to avoid accidentally
/// exposing a @MainActor-isolated method to the C event thread.
private final class MPVEventSink: MPVCoreDelegate {
    var receive: ((MPVEvent) -> Void)?

    func mpv(_ core: MPVCore, event: MPVEvent) {
        receive?(event)
    }
}

/// A real libmpv session, unlike the native AVPlayer presentation mode.
/// MPVKit's core owns the decoder and AVFoundation never decodes these frames.
@MainActor
final class VidraneMPVSession: ObservableObject {
    let core = MPVCore()
    let request: PlaybackRequest
    let handoff: PlaybackHandoff?
    let isCurrent: () -> Bool
    private var seekState = PlaybackSeek()
    private var initialTarget = 0.0
    private var initialResume = false
    private var desiredPaused = false
    private var sleepPaused = false
    private var interruption = AudioInterruptionPolicy()
    private var trackPreferences = PlaybackTrackPreferences()
    private var segment = PlaybackSegment()
    @Published var segmentError: String?
    @Published private(set) var effectiveRate = 1.0
    private var boostRestoreRate: Double?
    @Published var speedError: String?
    @Published var seekError: String?

    @Published private(set) var adjustments: [VideoAdjustment: Double] = [:]
    @Published private(set) var deinterlace: Bool?
    @Published private(set) var toneMapping: String?
    @Published private(set) var targetPrimaries: String?
    @Published private(set) var diagnostics = VideoDiagnostics()
    @Published var processingError: String?
    private var lastDiagnosticsAt = 0.0
    @Published private(set) var renderer: MPVRendererBackend?
    let rendererPreference: MPVRendererPreference
    @Published private(set) var performance = VideoPerformanceMetrics()
    @Published private(set) var renderMetrics: MPVRenderSnapshot?
    private var rendererMetricsSource: MPVRenderMetrics?
    private var suspendRenderer: ((Bool) -> Void)?
    private var updateRendererTimeline: ((MPVSampleTimeline) -> Void)?
    private let pip = MPVPictureInPicture()
    @Published private(set) var pipPhase: MPVPiPPhase = .idle
    @Published private(set) var pipPossible = false
    @Published var pipError: String?
    private var pipFramePermission: ((Bool) -> Void)?
    private var pipSeekCompletion: (() -> Void)?
    private var pipSeekTimeout: Task<Void, Never>?
    private var sceneIsActive = true

    func attachPiP(_ video: MPVSoftwareView) {
        guard let layer = video.vidraneSampleBufferLayer else { return }
        pipFramePermission = { [weak video] value in video?.setVidranePiPFramesAllowed(value) }
        pip.onPhase = { [weak self] phase in
            guard let self, self.started, self.isCurrent() else { return }
            self.pipPhase = phase
            if !phase.permitsBackgroundFrames { self.completePiPSeek() }
            self.pipFramePermission?(phase.permitsBackgroundFrames)
            self.suspendRenderer?(!self.sceneIsActive && !phase.permitsBackgroundFrames)
            if !phase.permitsBackgroundFrames && !self.sceneIsActive && !self.coreShutdown {
                self.interruption.userPaused()
                self.desiredPaused = true
                self.core.pause()
                self.isPaused = true
                self.savePosition()
            }
        }
        pip.onError = { [weak self] message in self?.pipError = message }
        pip.setPlaying = { [weak self] playing in self?.setPiPPlaying(playing) }
        pip.skip = { [weak self] interval, completion in
            guard let self else { completion(); return }
            self.skipPiP(interval, completion: completion)
        }
        pip.restore = { [weak self] in self?.isCurrent() == true }
        pip.attach(layer)
    }

    private func updatePiP() {
        guard renderer == .sampleBuffer else { return }
        pip.update(paused: isPaused || reachedEnd, duration: duration)
        let possible = pip.possible && MPVPiPPolicy.canStart(duration: duration,
            hasVideo: tracks.contains(where: { $0.type == .video }),
            ready: fileReady && errorMessage == nil && !reachedEnd,
            seeking: initialResume || seekState.pending != nil,
            seekable: core.getPropertyBool("seekable") == true)
        if pipPossible != possible { pipPossible = possible }
    }

    func togglePiP() {
        guard started, !coreShutdown, isCurrent() else { return }
        if pipPhase.busy { pip.stop() }
        else if pipPossible { pip.start() }
    }

    func stopPiP() { pip.stop() }

    private func setPiPPlaying(_ playing: Bool) {
        guard started, !coreShutdown, isCurrent(), fileReady, !reachedEnd else { return }
        if playing {
            guard !sleepPaused, !interruption.interrupted else { return }
            desiredPaused = false
            if !initialResume { core.play() }
        } else {
            interruption.userPaused()
            desiredPaused = true
            core.pause()
            endBoost()
            savePosition()
        }
        tick()
    }

    private func completePiPSeek() {
        pipSeekTimeout?.cancel()
        pipSeekTimeout = nil
        let completion = pipSeekCompletion
        pipSeekCompletion = nil
        completion?()
    }

    private func skipPiP(_ interval: Double, completion: @escaping () -> Void) {
        guard started, !coreShutdown, isCurrent(), fileReady, seekState.pending == nil,
              core.getPropertyBool("seekable") == true,
              let target = MPVPiPPolicy.skipTarget(position: core.timePosition ?? elapsed,
                interval: interval, duration: duration) else { completion(); return }
        seek(to: target)
        guard seekState.pending != nil else { completion(); return }
        pipSeekCompletion = completion
        pipSeekTimeout = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 16_000_000_000)
            guard !Task.isCancelled else { return }
            self?.completePiPSeek()
        }
    }

    func registerMetrics(_ metrics: MPVRenderMetrics, suspend: ((Bool) -> Void)? = nil,
                         timeline: ((MPVSampleTimeline) -> Void)? = nil) {
        rendererMetricsSource = metrics
        suspendRenderer = suspend
        updateRendererTimeline = timeline
    }

    private func publishRendererTimeline(position: Double?, seeking: Bool) {
        guard let publish = updateRendererTimeline,
              let position, let timeline = MPVSampleTimeline(position: position, duration: duration,
                rate: (isPaused || isBuffering || interruption.interrupted || sleepPaused) ? 0 : effectiveRate,
                seeking: seeking) else { return }
        publish(timeline)
    }
    var canRestartRenderer: Bool {
        !pipPhase.busy && (rendererFailed || (!initialResume && seekState.pending == nil && (fileReady || errorMessage != nil)))
    }
    private let initialRendererState: MPVRendererState?
    private var importedSubtitles: [(lease: ImportedSubtitleLease, id: Int64)] = []
    private var detachRenderer: (() -> Void)?
    @Published private(set) var sourceSize = CGSize.zero
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var isPaused = true
    @Published private(set) var isBuffering = false
    @Published private(set) var tracks: [MPVTrack] = []
    @Published var errorMessage: String?
    @Published private(set) var rendererFailed = false

    func reportRendererFailure(_ backend: MPVRendererBackend) {
        guard started, isCurrent(), !rendererFailed else { return }
        rendererFailed = true
        errorMessage = "Ошибка рендерера: \(backend.title)."
    }

    private var started = false
    private var coreShutdown = false
    private var playbackLoaded = false
    @Published private var fileReady = false
    @Published private var reachedEnd = false
    @Published var subtitleError: String?

    var operationState: OperationState {
        OperationState.playback(loaded: fileReady, buffering: isBuffering,
            failed: errorMessage != nil, ended: reachedEnd)
    }
    private var lastSaved = Date.distantPast
    private let sink = MPVEventSink()

    init(request: PlaybackRequest, handoff: PlaybackHandoff?, rendererOverride: MPVRendererPreference?,
         rendererState: MPVRendererState?, isCurrent: @escaping () -> Bool) {
        initialRendererState = rendererState
        self.rendererPreference = rendererOverride ?? MPVRendererPreference.resolve(UserDefaults.standard.string(forKey: "mpvRenderer"))
        self.request = request
        self.handoff = handoff
        self.isCurrent = isCurrent
    }

    func prepare() throws {
        guard isCurrent(), !started else { return }
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try core.create()

        var configuration = MPVConfiguration()
        configuration.hwdec = (rendererPreference.candidates.first ?? .openGL)
            .hardwareOption(preference: UserDefaults.standard.string(forKey: "mpvHardwareDecode"))
        // Vidrane owns resume state so switching decoders uses the same
        // watch-history data. Don't enable mpv's parallel watch-later store.
        configuration.resumePlaybackEnabled = false
        configuration.apply(to: core)
        sink.receive = { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handle(event)
            }
        }
        core.delegate = sink

        do {
            try core.initialize()
        } catch {
            sink.receive = nil
            core.delegate = nil
            core.destroy()
            throw error
        }
        started = true
        lastSaved = Date()
    }

    func selectRenderer(_ backend: MPVRendererBackend) -> Bool {
        guard started, isCurrent(), !playbackLoaded else { return false }
        let hwdec = backend.hardwareOption(preference: UserDefaults.standard.string(forKey: "mpvHardwareDecode"))
        guard core.setPropertyString("hwdec", hwdec) >= 0 else { return false }
        renderer = backend
        return true
    }

    /// Called only after a renderer successfully attaches its context,
    /// never before mpv_initialize().
    func load() {
        guard started, isCurrent(), !playbackLoaded else { return }
        playbackLoaded = true
        applyScaling(VideoScaling(rawValue: UserDefaults.standard.string(forKey: "videoScaling") ?? "") ?? .fit)
        core.subtitleDelay = UserDefaults.standard.double(forKey: "subtitleDelay")
        let fontPoints = UserDefaults.standard.double(forKey: "subtitleFontSize")
        core.subtitleScale = fontPoints > 0 ? max(0.5, min(2.0, fontPoints / 24.0)) : 1.0
        effectiveRate = PlaybackRatePolicy.requested(handoff?.rate ?? UserDefaults.standard.double(forKey: "playbackRate"))
        applySpeed(effectiveRate, persist: false)
        let source = request.url.isFileURL ? request.url.path : request.url.absoluteString
        let saved = (UserDefaults.standard.object(forKey: "resumePlayback") as? Bool ?? true)
            ? WatchHistory.shared.checkpoint(for: request.url) : nil
        trackPreferences = handoff?.tracks ?? .init()
        initialTarget = handoff?.position ?? saved?.seconds ?? 0
        initialResume = initialTarget > 0
        desiredPaused = (handoff?.paused ?? false) || sleepPaused
        // Keep the new session paused until its transferred settings and
        // selected tracks are restored, even if the old position was zero.
        if initialResume || desiredPaused || initialRendererState != nil { core.pause() }
        if core.command(["loadfile", source, "replace"]) < 0 {
            errorMessage = "libmpv отклонил открытие медиаресурса."
        }
    }

    private func handle(_ event: MPVEvent) {
        guard started, isCurrent() else { return }
        switch event {
        case .fileLoaded:
            fileReady = true
            reachedEnd = false
            errorMessage = nil
            tracks = core.trackList()
            updateSourceSize()
            refreshVideoProcessing()
            applyScaling(VideoScaling(rawValue: UserDefaults.standard.string(forKey: "videoScaling") ?? "") ?? .fit)
            restoreTrackPreferences()
            restoreRendererState()
            applySegment()
            if initialResume {
                seek(to: initialTarget)
            } else if desiredPaused {
                core.pause()
            } else if initialRendererState != nil {
                core.play()
            }
            isBuffering = false
        case .endFile(let reason):
            completePiPSeek()
            // libmpv's MPV_END_FILE_REASON_ERROR is 4.
            if reason == 4 {
                errorMessage = "libmpv не смог открыть или декодировать этот файл."
            } else if reason == 0 && !reachedEnd {
                reachedEnd = true
                WatchHistory.shared.remove(url: request.url)
            }
        case .shutdown:
            completePiPSeek()
            isPaused = true
            coreShutdown = true
            if !reachedEnd { errorMessage = "Сеанс libmpv неожиданно завершён." }
        case .seek:
            seekState.markSeeking()
        case .playbackRestart:
            seekState.markRestart()
            isBuffering = false
        default:
            break
        }
    }

    func tick() {
        guard started, !coreShutdown, isCurrent() else { return }
        let position = core.timePosition
        let length = core.duration ?? 0
        let wasPending = seekState.pending != nil
        seekState.observe(position: position, seeking: core.getPropertyBool("seeking"),
                          now: ProcessInfo.processInfo.systemUptime)
        if wasPending && seekState.pending == nil {
            completePiPSeek()
            if seekState.failed { seekError = "Превышено время ожидания перемотки." }
            else if let position, position < 5 { WatchHistory.shared.remove(url: request.url) }
            if initialResume {
                initialResume = false
                if !seekState.failed && !desiredPaused && !interruption.interrupted && !sleepPaused { core.play() }
            }
            lastSaved = Date()
        }
        if seekState.pending == nil, let position, position.isFinite && position >= 0 { elapsed = position }
        duration = length.isFinite && length > 0 ? length : 0
        if sourceSize == .zero { updateSourceSize() }
        if fileReady && ProcessInfo.processInfo.systemUptime - lastDiagnosticsAt >= 2 {
            refreshDiagnostics()
        }
        isPaused = initialResume ? desiredPaused : core.isPaused
        // mpv exposes demuxer-cache-state separately. This flag follows
        // actual playback pause state, not network connection activity.
        isBuffering = core.getPropertyBool("paused-for-cache") ?? false
        publishRendererTimeline(position: position,
            seeking: seekState.pending != nil || core.getPropertyBool("seeking") == true)
        updatePiP()
        if Date().timeIntervalSince(lastSaved) >= 5 {
            savePosition()
        }
    }

    func setSleepPaused(_ value: Bool) {
        guard isCurrent() else { return }
        sleepPaused = value
        if value {
            interruption.userPaused()
            desiredPaused = true
            if started {
                core.pause()
                endBoost()
                isPaused = true
                savePosition()
            }
        }
    }

    func togglePause() {
        guard started, isCurrent() else { return }
        sleepPaused = false
        if interruption.interrupted {
            interruption.userPaused()
            desiredPaused = true
            core.pause()
            return
        }
        if initialResume {
            desiredPaused.toggle()
            isPaused = desiredPaused
            return
        }
        core.cyclePause()
        isPaused = core.isPaused
    }

    func seek(to seconds: Double) {
        guard started, !coreShutdown, isCurrent(), fileReady,
              let pending = seekState.begin(seconds, duration: core.duration ?? duration,
                now: ProcessInfo.processInfo.systemUptime) else { return }
        completePiPSeek()
        reachedEnd = false
        seekError = nil
        publishRendererTimeline(position: core.timePosition ?? elapsed, seeking: true)
        let result = core.command(["seek", String(pending.target), "absolute+exact"])
        if result < 0 {
            _ = seekState.complete(pending.id, succeeded: false)
            initialResume = false
            seekError = "libmpv отклонил перемотку."
            publishRendererTimeline(position: core.timePosition ?? elapsed, seeking: false)
            return
        }
        elapsed = pending.target
    }

    func retrySeek() {
        if let target = seekState.failedTarget { seek(to: target) }
    }

    func acceptCurrentPosition() {
        guard started, isCurrent(), fileReady,
              let position = core.timePosition,
              seekState.acceptCurrent(position: position, seeking: core.getPropertyBool("seeking")) else { return }
        elapsed = position
        if position < 5 { WatchHistory.shared.remove(url: request.url) }
        else { savePosition() }
    }

    func gestureVolume() -> Double {
        guard started, isCurrent() else { return 0 }
        return min(1, max(0, core.volume / 100))
    }

    func setGestureVolume(_ value: Double) {
        guard started, isCurrent(), value.isFinite else { return }
        core.volume = min(1, max(0, value)) * 100
    }

    func skip(_ seconds: Double) {
        seek(to: elapsed + seconds)
    }

    private func applySpeed(_ value: Double, persist: Bool) {
        guard started, isCurrent() else { return }
        let rate = PlaybackRatePolicy.requested(value)
        let result = core.setPropertyDouble("speed", rate)
        guard result >= 0 else {
            speedError = "libmpv не смог применить выбранную скорость."
            return
        }
        effectiveRate = PlaybackRatePolicy.requested(core.playbackSpeed)
        if persist { UserDefaults.standard.set(rate, forKey: "playbackRate") }
    }

    func setSpeed(_ value: Double) {
        boostRestoreRate = nil
        applySpeed(value, persist: true)
    }

    func beginBoost(_ target: Double) -> Bool {
        guard started, isCurrent(), fileReady, !core.isPaused, !initialResume,
              !interruption.interrupted, !sleepPaused, seekState.permitsCheckpoint,
              boostRestoreRate == nil else { return false }
        let base = effectiveRate
        let rate = PlaybackRatePolicy.boosted(base: base, target: target)
        guard rate > base else { return false }
        applySpeed(rate, persist: false)
        guard effectiveRate > base else { return false }
        boostRestoreRate = base
        return true
    }

    func endBoost() {
        guard let rate = boostRestoreRate else { return }
        boostRestoreRate = nil
        applySpeed(rate, persist: false)
    }

    func handleAudio(_ event: PlaybackAudioEvent) {
        guard started, isCurrent() else { return }
        switch event {
        case .began:
            let wasPlaying = initialResume ? !desiredPaused : !core.isPaused
            if interruption.begin(wasPlaying: wasPlaying) {
                savePosition()
                core.pause()
                isPaused = true
            }
        case .ended(let shouldResume):
            let wasInterrupted = interruption.interrupted
            let resume = interruption.end(systemAllowsResume: shouldResume)
            guard wasInterrupted else { return }
            desiredPaused = !resume
            if resume && !initialResume && !sleepPaused { core.play() }
        case .outputRemoved:
            interruption.userPaused()
            desiredPaused = true
            core.pause()
            savePosition()
        }
    }

    func sceneChanged(_ phase: ScenePhase, allowBackgroundAudio: Bool) {
        guard started, !coreShutdown, isCurrent() else { return }
        sceneIsActive = phase == .active
        suspendRenderer?(!sceneIsActive && !pipPhase.permitsBackgroundFrames)
        if phase != .active { tick(); savePosition() }
        // Do not promise background OpenGL rendering. Audio-only files
        // may continue under the existing iOS audio background mode.
        if phase == .background && !pipPhase.permitsBackgroundFrames && (!allowBackgroundAudio || !fileReady ||
            tracks.contains(where: { $0.type == .video })) {
            interruption.userPaused()
            desiredPaused = true
            core.pause()
            isPaused = true
        }
    }

    func setSegment(_ value: PlaybackSegment) {
        guard isCurrent() else { return }
        segment = value
        if started && fileReady { applySegment() }
    }

    private func applySegment() {
        guard started, isCurrent(), fileReady else { return }
        // Disable B first so replacing a region cannot trigger an old loop.
        _ = core.setPropertyString("ab-loop-b", "no")
        _ = core.setPropertyString("ab-loop-a", "no")
        guard let range = segment.range else { return }
        let a = core.setPropertyDouble("ab-loop-a", range.lowerBound)
        let b = core.setPropertyDouble("ab-loop-b", range.upperBound)
        if a < 0 || b < 0 {
            _ = core.setPropertyString("ab-loop-b", "no")
            _ = core.setPropertyString("ab-loop-a", "no")
            segmentError = "libmpv не смог включить повтор A–B."
        }
    }

    func refreshVideoProcessing() {
        guard started, isCurrent(), fileReady else { return }
        var available: [VideoAdjustment: Double] = [:]
        for adjustment in VideoAdjustment.allCases {
            if let value = core.getPropertyDouble(adjustment.rawValue), value.isFinite {
                available[adjustment] = value
            }
        }
        adjustments = available
        deinterlace = core.getPropertyBool("deinterlace")
        toneMapping = core.getPropertyString("tone-mapping")
        targetPrimaries = core.getPropertyString("target-prim")
        refreshDiagnostics()
    }

    func setAdjustment(_ adjustment: VideoAdjustment, value: Double) {
        guard started, isCurrent(), fileReady, adjustments[adjustment] != nil,
              value.isFinite else { return }
        let desired = VideoAdjustment.bounded(value)
        let status = core.setPropertyDouble(adjustment.rawValue, desired)
        if status >= 0, let actual = core.getPropertyDouble(adjustment.rawValue), actual.isFinite,
           abs(actual - desired) < 0.5 {
            adjustments[adjustment] = actual
            processingError = nil
        } else {
            adjustments.removeValue(forKey: adjustment)
            processingError = "Движок отклонил параметр «\(adjustment.title)»."
        }
    }

    func resetAdjustments() {
        applyColorProfile(VideoColorProfile(adjustments:
            Dictionary(uniqueKeysWithValues: VideoAdjustment.allCases.map { ($0, 0.0) })))
    }

    func applyColorProfile(_ profile: VideoColorProfile) {
        guard started, isCurrent(), fileReady else { return }
        var rejected: [String] = []
        let values = profile.adjustments
        for adjustment in VideoAdjustment.allCases {
            guard let value = values[adjustment] else { continue }
            if adjustments[adjustment] == nil {
                rejected.append(adjustment.title)
                continue
            }
            setAdjustment(adjustment, value: value)
            if adjustments[adjustment] == nil { rejected.append(adjustment.title) }
        }
        processingError = rejected.isEmpty ? nil : "Не применены: " + rejected.joined(separator: ", ")
    }

    func setToneMapping(_ mode: VideoToneMapping) {
        guard started, isCurrent(), fileReady, toneMapping != nil else { return }
        let status = core.setPropertyString("tone-mapping", mode.rawValue)
        toneMapping = core.getPropertyString("tone-mapping")
        processingError = status >= 0 && toneMapping == mode.rawValue
            ? nil : "Движок отклонил алгоритм tone mapping."
    }

    func setTargetPrimaries(_ mode: VideoTargetPrimaries) {
        guard started, isCurrent(), fileReady, targetPrimaries != nil else { return }
        let status = core.setPropertyString("target-prim", mode.rawValue)
        targetPrimaries = core.getPropertyString("target-prim")
        processingError = status >= 0 && targetPrimaries == mode.rawValue
            ? nil : "Движок отклонил целевое цветовое пространство."
    }

    func setDeinterlace(_ value: Bool) {
        guard started, isCurrent(), fileReady, deinterlace != nil else { return }
        let status = core.setPropertyString("deinterlace", value ? "yes" : "no")
        if status >= 0, core.getPropertyBool("deinterlace") == value {
            deinterlace = value
            processingError = nil
        } else {
            deinterlace = nil
            processingError = "Движок отклонил деинтерлейсинг."
        }
    }

    private func refreshDiagnostics() {
        guard started, isCurrent(), fileReady else { return }
        lastDiagnosticsAt = ProcessInfo.processInfo.systemUptime
        let current = VideoDiagnostics(
            codec: core.getPropertyString("video-codec"),
            pixelFormat: core.getPropertyString("video-params/pixelformat"),
            matrix: core.getPropertyString("video-params/colormatrix"),
            primaries: core.getPropertyString("video-params/primaries"),
            transfer: core.getPropertyString("video-params/gamma"),
            hardwareDecoder: core.getPropertyString("hwdec-current"),
            decoderRequested: core.getPropertyString("hwdec")
        )
        if current != diagnostics { diagnostics = current }
        let metrics = VideoPerformanceMetrics(
            sourceFPS: core.getPropertyDouble("container-fps"),
            estimatedFPS: core.getPropertyDouble("estimated-vf-fps"),
            droppedOutputFrames: core.getPropertyDouble("frame-drop-count"),
            droppedDecoderFrames: core.getPropertyDouble("decoder-frame-drop-count"),
            avSyncSeconds: core.getPropertyDouble("avsync")
        )
        if metrics != performance { performance = metrics }
        if let snapshot = rendererMetricsSource?.snapshot(), snapshot != renderMetrics {
            renderMetrics = snapshot
        }
    }

    private func updateSourceSize() {
        let width = core.getPropertyDouble("video-params/dw") ?? 0
        let height = core.getPropertyDouble("video-params/dh") ?? 0
        if width.isFinite, height.isFinite, width > 0, height > 0 {
            let size = CGSize(width: width, height: height)
            if sourceSize != size { sourceSize = size }
        }
    }

    private func applyScaling(_ mode: VideoScaling) {
        guard started, isCurrent() else { return }
        // The surface has the matching fixed-ratio frame; libmpv actually
        // changes the pixel aspect so it does not letterbox inside that frame.
        core.setPropertyString("video-aspect-override", mode.ratio.map { String($0) } ?? "-1")
        core.panscan = mode == .fill ? 1 : 0
    }

    func setScaling(_ mode: VideoScaling) {
        guard started, isCurrent() else { return }
        applyScaling(mode)
        UserDefaults.standard.set(mode.rawValue, forKey: "videoScaling")
    }

    func adjustSubtitleDelay(by difference: Double) {
        guard started else { return }
        let previous = UserDefaults.standard.double(forKey: "subtitleDelay")
        let seconds = max(-10.0, min(10.0, previous + difference))
        core.subtitleDelay = seconds
        UserDefaults.standard.set(seconds, forKey: "subtitleDelay")
    }

    func resetSubtitleDelay() {
        guard started else { return }
        core.subtitleDelay = 0
        UserDefaults.standard.set(0.0, forKey: "subtitleDelay")
    }

    var mediaTracks: [PlaybackTrack] {
        tracks.map { track in
            let kind: PlaybackTrackKind
            switch track.type {
            case .audio: kind = .audio
            case .video: kind = .video
            case .sub: kind = .subtitle
            }
            return PlaybackTrack(kind: kind, backendID: String(track.id),
                name: track.title, language: track.lang, codec: track.codec,
                selected: track.isSelected)
        }
    }

    func selectMediaTrack(_ row: PlaybackTrack) {
        guard started, isCurrent(), let id = Int64(row.backendID),
              let track = tracks.first(where: {
                  $0.id == id && ((row.kind == .audio && $0.type == .audio)
                      || (row.kind == .subtitle && $0.type == .sub))
              }) else { return }
        if row.kind == .audio {
            trackPreferences.audio = PlaybackTrackChoice(track: row)
            selectAudio(track)
        } else {
            // External subtitle files have their own lifetime. Never
            // treat their labels as an embedded-track identity.
            trackPreferences.subtitle = isEmbeddedSubtitle(id: id)
                ? PlaybackTrackChoice(track: row) : .unchanged
            selectSubtitle(track)
        }
    }

    private func isEmbeddedSubtitle(id: Int64) -> Bool {
        // Query indexed properties directly. The string representation of
        // the entire mpv node is not guaranteed to be JSON.
        guard let count = core.getPropertyDouble("track-list/count"),
              count.isFinite, count >= 0, count <= 4096 else { return false }
        for index in 0..<Int(count) {
            let key = "track-list/\(index)"
            if core.getPropertyString(key + "/type") == "sub",
               core.getPropertyDouble(key + "/id") == Double(id) {
                return core.getPropertyBool(key + "/external") == false
            }
        }
        return false
    }

    private func restoreTrackPreferences() {
        if let match = PlaybackTrackMatcher.match(trackPreferences.audio, kind: .audio, in: mediaTracks),
           let id = Int64(match.backendID) {
            core.selectAudioTrack(id)
        }
        if trackPreferences.subtitle == .off {
            core.selectSubtitleTrack(nil)
        } else {
            let embedded = mediaTracks.filter {
                $0.kind == .subtitle && Int64($0.backendID).map { isEmbeddedSubtitle(id: $0) } == true
            }
            if let match = PlaybackTrackMatcher.match(trackPreferences.subtitle, kind: .subtitle, in: embedded),
               let id = Int64(match.backendID) {
                core.selectSubtitleTrack(id)
            }
        }
        tracks = core.trackList()
    }

    func selectAudio(_ track: MPVTrack?) {
        guard started, isCurrent() else { return }
        core.selectAudioTrack(track?.id)
        tracks = core.trackList()
    }

    func selectSubtitle(_ track: MPVTrack?) {
        guard started, isCurrent() else { return }
        if track == nil { trackPreferences.subtitle = .off }
        core.selectSubtitleTrack(track?.id)
        tracks = core.trackList()
    }

    private func loadImportedSubtitle(_ lease: ImportedSubtitleLease, select: Bool) -> Bool {
        let before = Set(core.trackList().filter { $0.type == .sub }.map(\.id))
        guard core.command(["sub-add", lease.url.path, select ? "select" : "auto"]) >= 0 else { return false }
        tracks = core.trackList()
        let added = tracks.filter { $0.type == .sub && !before.contains($0.id) }
        guard added.count == 1, let track = added.first else {
            for track in added { _ = core.command(["sub-remove", String(track.id)]) }
            tracks = core.trackList()
            return false
        }
        importedSubtitles.append((lease, track.id))
        return true
    }

    func addSubtitle(url: URL) throws {
        guard started, isCurrent(), fileReady else { return }
        guard importedSubtitles.count < ImportedSubtitleLease.maxFiles else {
            subtitleError = "В этом сеансе можно импортировать до четырёх файлов субтитров."
            return
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let lease = try ImportedSubtitleLease(source: url)
        guard loadImportedSubtitle(lease, select: true) else {
            subtitleError = "libmpv не смог подключить файл субтитров."
            return
        }
        trackPreferences.subtitle = .unchanged
    }

    func captureRendererState() -> MPVRendererState {
        guard started, !coreShutdown, fileReady else { return initialRendererState ?? .init() }
        let current = core.trackList()
        let selected = current.first(where: { $0.type == .sub && $0.isSelected })
        let imported = importedSubtitles.first(where: { $0.id == selected?.id })?.lease
        return MPVRendererState(volume: core.getPropertyDouble("volume"),
            muted: core.getPropertyBool("mute"), color: VideoColorProfile(adjustments: adjustments),
            deinterlace: deinterlace, toneMapping: toneMapping.flatMap(VideoToneMapping.init(rawValue:)),
            targetPrimaries: targetPrimaries.flatMap(VideoTargetPrimaries.init(rawValue:)),
            subtitles: importedSubtitles.map(\.lease), selectedSubtitle: imported,
            subtitlesOff: selected == nil)
    }

    private func restoreRendererState() {
        guard let state = initialRendererState else { return }
        var rejected: [String] = []
        if let value = state.volume, core.setPropertyDouble("volume", value) < 0 { rejected.append("громкость") }
        if let muted = state.muted, core.setPropertyString("mute", muted ? "yes" : "no") < 0 { rejected.append("звук") }
        applyColorProfile(state.color)
        if let error = processingError { rejected.append(error) }
        if let value = state.deinterlace {
            setDeinterlace(value)
            if deinterlace != value { rejected.append("деинтерлейсинг") }
        }
        if let value = state.toneMapping {
            setToneMapping(value)
            if toneMapping != value.rawValue { rejected.append("tone mapping") }
        }
        if let value = state.targetPrimaries {
            setTargetPrimaries(value)
            if targetPrimaries != value.rawValue { rejected.append("цветовое пространство") }
        }
        for lease in state.subtitles {
            if !loadImportedSubtitle(lease, select: false) { rejected.append("внешние субтитры") }
        }
        if state.subtitlesOff {
            core.selectSubtitleTrack(nil)
        } else if let selected = state.selectedSubtitle {
            if let entry = importedSubtitles.first(where: { $0.lease == selected }) {
                core.selectSubtitleTrack(entry.id)
            } else { rejected.append("выбранные внешние субтитры") }
        } else {
            restoreTrackPreferences()
        }
        tracks = core.trackList()
        processingError = rejected.isEmpty ? nil : "Не восстановлены: " + rejected.joined(separator: ", ")
    }

    func registerRendererTeardown(_ teardown: @escaping () -> Void) {
        detachRenderer = teardown
    }

    func detachAndFinish() {
        completePiPSeek()
        pip.detach()
        pipFramePermission?(false)
        pipFramePermission = nil
        pipPhase = .idle
        pipPossible = false
        let detach = detachRenderer
        detachRenderer = nil
        detach?()
        finish()
    }

    func savePosition() {
        guard started, isCurrent(), seekState.permitsCheckpoint,
              operationState.permitsCheckpoint, duration >= 30 else { return }
        WatchHistory.shared.record(url: request.url, seconds: elapsed, duration: duration)
        lastSaved = Date()
    }

    func snapshot() -> PlaybackHandoff {
        let saved = (UserDefaults.standard.object(forKey: "resumePlayback") as? Bool ?? true)
            ? WatchHistory.shared.checkpoint(for: request.url) : nil
        let current = started && !coreShutdown ? core.timePosition : nil
        let actual = current.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } ?? elapsed
        // Unknown-duration streams may not be seekable (for example live
        // HLS). Reopen at the stream's live/default position instead.
        let position = request.url.isFileURL || request.remoteRelay != nil || duration > 0
            ? (seekState.pending?.target ?? (initialResume ? initialTarget :
                fileReady ? actual : handoff?.position ?? saved?.seconds ?? 0)) : 0
        return PlaybackHandoff(position: position,
            paused: interruption.interrupted || (initialResume ? desiredPaused : fileReady ? isPaused : handoff?.paused ?? false),
            rate: started ? PlaybackRatePolicy.requested(UserDefaults.standard.double(forKey: "playbackRate")) : handoff?.rate ?? 1,
            tracks: trackPreferences)
    }

    func finish() {
        guard started else { return }
        tick()
        savePosition()
        started = false
        sink.receive = nil
        core.delegate = nil
        if !coreShutdown { core.stop() }
        core.destroy()
        // The request owner closes the remote relay, not a renderer session.
        seekState.cancel()
        playbackLoaded = false
        fileReady = false
        reachedEnd = false
        sink.receive = nil
        importedSubtitles.removeAll()
        rendererMetricsSource = nil
        suspendRenderer = nil
        updateRendererTimeline = nil
        detachRenderer = nil
    }
}

/// SwiftUI renderer for the real EAGL/OpenGL ES libmpv video output.
/// The GPU render context must be detached before the libmpv core is freed.
private struct MPVRenderSurface: UIViewRepresentable {
    let session: VidraneMPVSession

    func makeCoordinator() -> VidraneMPVSession { session }

    func makeUIView(context: Context) -> UIView {
        do {
            try session.prepare()
            for backend in session.rendererPreference.candidates {
                guard session.selectRenderer(backend) else { continue }
                switch backend {
                case .openGL:
                    guard let video = MPVGLView(core: session.core) else { continue }
                    video.backgroundColor = .black
                    do {
                        try video.attachRenderContext()
                        session.registerMetrics(video.vidraneMetrics)
                        video.onVidraneRenderError = { [weak session] _ in
                            session?.reportRendererFailure(.openGL)
                        }
                        session.registerRendererTeardown { [weak video] in video?.teardown() }
                        session.load()
                        return video
                    } catch {
                        video.teardown()
                    }
                case .software, .metal, .sampleBuffer:
                    let output: MPVPixelOutput = backend == .metal ? .metal :
                        backend == .sampleBuffer ? .sampleBuffer : .coreAnimation
                    let video = MPVSoftwareView(core: session.core, output: output)
                    do {
                        try video.attachRenderContext()
                        session.registerMetrics(video.vidraneMetrics, suspend: { [weak video] value in
                            video?.setVidraneSuspended(value)
                        }, timeline: { [weak video] value in
                            video?.setVidraneTimeline(value)
                        })
                        if backend == .sampleBuffer { session.attachPiP(video) }
                        video.onRenderError = { [weak session] _ in
                            session?.reportRendererFailure(backend)
                        }
                        session.registerRendererTeardown { [weak video] in video?.teardown() }
                        session.load()
                        return video
                    } catch {
                        video.teardown()
                    }
                }
            }
            session.errorMessage = "Не удалось создать выбранный рендерер libmpv."
            return UIView()
        } catch {
            session.errorMessage = "Не удалось запустить libmpv: \(SafeNetworkError.message(error))"
            return UIView()
        }
    }

    func updateUIView(_ view: UIView, context: Context) {}

    static func dismantleUIView(_ view: UIView, coordinator: VidraneMPVSession) {
        // The session owns a once-only teardown callback. A manual restart
        // already detached the old context before replacing the SwiftUI view.
        coordinator.detachAndFinish()
    }
}

struct VidraneMPVPlaybackView: View {
    let request: PlaybackRequest
    let onUseNative: ((PlaybackHandoff, Bool) -> Void)?
    let onRendererChange: ((MPVRendererPreference, PlaybackHandoff, MPVRendererState, Bool, () -> Void) -> Void)?
    @ObservedObject var queue: PlaybackQueueController
    @EnvironmentObject private var library: MediaLibrary

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("backgroundAudio") private var backgroundAudio = true
    @StateObject private var session: VidraneMPVSession
    @State private var showControls = true
    @State private var controlsLocked = false
    @State private var lastControlActivity = ProcessInfo.processInfo.systemUptime
    @AppStorage("controlsAutoHideSeconds") private var autoHideSeconds = 0.0
    @State private var pickingSubtitle = false
    @State private var showVideoProcessing = false
    @State private var scrubbing = false
    @StateObject private var seekPreview = SeekPreview()
    @AppStorage("seekFramePreview") private var seekFramePreview = true
    @State private var previewTime = 0.0
    @AppStorage("videoScaling") private var scaling = VideoScaling.fit.rawValue
    @AppStorage("subtitleDelay") private var subtitleDelay = 0.0

    private let ticker = Timer.publish(every: 0.4, on: .main, in: .common).autoconnect()

    init(request: PlaybackRequest, handoff: PlaybackHandoff?,
         queue: PlaybackQueueController, isCurrent: @escaping () -> Bool,
         rendererOverride: MPVRendererPreference? = nil,
         rendererState: MPVRendererState? = nil,
         onRendererChange: ((MPVRendererPreference, PlaybackHandoff, MPVRendererState, Bool, () -> Void) -> Void)? = nil,
         onUseNative: ((PlaybackHandoff, Bool) -> Void)?) {
        self.request = request
        self.queue = queue
        self.onUseNative = onUseNative
        self.onRendererChange = onRendererChange
        _session = StateObject(wrappedValue: VidraneMPVSession(
            request: request, handoff: handoff, rendererOverride: rendererOverride,
            rendererState: rendererState, isCurrent: isCurrent
        ))
    }

    private func restartRenderer(_ mode: MPVRendererPreference, automatic: Bool = false) {
        guard session.isCurrent(), session.canRestartRenderer,
              let onRendererChange else { return }
        session.endBoost()
        let snapshot = session.snapshot()
        let state = session.captureRendererState()
        session.savePosition()
        showVideoProcessing = false
        onRendererChange(mode, snapshot, state, automatic) {
            session.detachAndFinish()
        }
    }

    @ViewBuilder private var rendererMenu: some View {
        if onRendererChange != nil {
            Menu {
                ForEach(MPVRendererPreference.allCases) { mode in
                    Button {
                        restartRenderer(mode)
                    } label: {
                        if mode == session.rendererPreference { Label(mode.title, systemImage: "checkmark") }
                        else { Text(mode.title) }
                    }
                }
            } label: {
                Image(systemName: "display")
            }
            .disabled(!session.canRestartRenderer)
            .accessibilityLabel("Переключить рендерер текущего файла")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !controlsLocked {
                HStack(spacing: 12) {
                Text(request.title).lineLimit(1).font(.subheadline.weight(.medium))
                Spacer()
                PlaybackQueueControls(queue: queue, requestID: request.id, beforeMove: session.savePosition)
                    .disabled(session.pipPhase.busy)
                PlaybackSessionMenu(queue: queue)
                rendererMenu
                if session.renderer == .sampleBuffer {
                    Button { session.togglePiP() } label: {
                        Image(systemName: session.pipPhase.busy ? "pip.exit" : "pip.enter")
                    }
                    .disabled(!session.pipPossible && !session.pipPhase.busy)
                    .accessibilityLabel("Экспериментальный режим картинка в картинке")
                }
                if let onUseNative {
                    Button("Apple / AVFoundation") { onUseNative(session.snapshot(), false) }
                        .font(.caption)
                        .disabled(session.pipPhase.busy)
                }
                Button {
                    controlsLocked = true
                    showControls = false
                } label: { Image(systemName: "lock.open") }
                .accessibilityLabel("Заблокировать управление")
                .disabled(session.pipPhase.busy)
                Button("Готово") { dismiss() }
                    .foregroundStyle(VidraneStyle.accent)
                    .disabled(session.pipPhase.busy)
                }
                .padding(12)
            }

            ZStack {
                MPVRenderSurface(session: session)
                    .background(.black)
                    .modifier(VideoGestureSurface(
                        elapsed: session.elapsed, duration: session.duration,
                        active: session.isCurrent() && session.errorMessage == nil,
                        locked: controlsLocked,
                        scaling: VideoScaling(rawValue: scaling) ?? .fit,
                        orientation: queue.videoOrientation,
                        sourceSize: session.sourceSize,
                        viewport: Binding(get: { queue.viewport }, set: { value in
                            if session.isCurrent() { queue.viewport = value }
                        }),
                        volume: session.gestureVolume,
                        setVolume: session.setGestureVolume,
                        seek: { session.seek(to: $0) },
                        toggleControls: {
                            withAnimation(.easeInOut(duration: 0.18)) { showControls.toggle() }
                        },
                        togglePlayback: {
                            queue.acknowledgeSleep()
                            session.togglePause()
                        },
                        beginBoost: session.beginBoost,
                        endBoost: session.endBoost
                    ))

                if session.operationState.showsProgress {
                    ProgressView()
                        .tint(.white)
                }
                if showControls && !controlsLocked {
                    VStack {
                        Spacer()
                        controls
                            .simultaneousGesture(TapGesture().onEnded {
                                lastControlActivity = ProcessInfo.processInfo.systemUptime
                            })
                    }
                }
                if let error = session.errorMessage {
                    VStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle")
                        Text("Ошибка libmpv").font(.headline)
                        Text(error).font(.caption).multilineTextAlignment(.center)
                        rendererMenu
                        if let onUseNative {
                            Button("Попробовать AVFoundation") { onUseNative(session.snapshot(), false) }
                                .buttonStyle(.borderedProminent)
                                .disabled(session.pipPhase.busy)
                        }
                    }
                    .padding(20)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                    .padding()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topLeading) {
                if controlsLocked {
                    VideoUnlockButton {
                        controlsLocked = false
                        showControls = true
                        lastControlActivity = ProcessInfo.processInfo.systemUptime
                    }
                }
            }
        }
        .background(.black)
        .onAppear {
            queue.pollSleep()
            session.setSleepPaused(queue.sleepTimer.expired)
            session.setSegment(queue.segment)
        }
        .onChange(of: queue.sleepTimer.expired) { value in session.setSleepPaused(value) }
        .onChange(of: queue.segment) { segment in session.setSegment(segment) }
        .onChange(of: session.segmentError) { error in
            if let error, session.isCurrent() {
                queue.segment.clear()
                queue.errorMessage = error
                session.segmentError = nil
            }
        }
        .onReceive(ticker) { _ in
            queue.pollSleep()
            if queue.sleepTimer.expired && !session.isPaused { session.setSleepPaused(true) }
            session.tick()
            if PlaybackControlsPolicy.shouldHide(timeout: autoHideSeconds,
                lastActivity: lastControlActivity, now: ProcessInfo.processInfo.systemUptime,
                visible: showControls, playing: !session.isPaused && session.operationState == .ready,
                scrubbing: scrubbing, locked: controlsLocked) {
                withAnimation(.easeInOut(duration: 0.18)) { showControls = false }
            }
        }
        .onChange(of: showControls) { visible in
            if visible { lastControlActivity = ProcessInfo.processInfo.systemUptime }
        }
        .onChange(of: session.isPaused) { paused in
            if paused { session.endBoost() }
            lastControlActivity = ProcessInfo.processInfo.systemUptime
            if paused && !controlsLocked { showControls = true }
        }
        .onChange(of: scenePhase) { phase in
            queue.pollSleep()
            session.setSleepPaused(queue.sleepTimer.expired)
            session.sceneChanged(phase, allowBackgroundAudio: backgroundAudio)
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { event in
            if let audio = PlaybackAudioEvent(interruption: event) { session.handleAudio(audio) }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { event in
            if let audio = PlaybackAudioEvent(routeChange: event) { session.handleAudio(audio) }
        }
        .alert("Картинка в картинке", isPresented: Binding(
            get: { session.pipError != nil }, set: { if !$0 { session.pipError = nil } }
        )) {
            Button("OK", role: .cancel) { session.pipError = nil }
        } message: { Text(session.pipError ?? "") }
        .alert("Скорость", isPresented: Binding(
            get: { session.speedError != nil }, set: { if !$0 { session.speedError = nil } }
        )) {
            Button("OK", role: .cancel) { session.speedError = nil }
        } message: { Text(session.speedError ?? "") }
        .alert("Перемотка", isPresented: Binding(
            get: { session.seekError != nil }, set: { if !$0 { session.seekError = nil } }
        )) {
            Button("Повторить") { session.retrySeek() }
            Button("Остаться на текущей позиции") { session.acceptCurrentPosition() }
            Button("Закрыть", role: .cancel) { session.seekError = nil }
        } message: { Text(session.seekError ?? "") }
        .onChange(of: session.operationState) { state in
            if state == .finished && session.isCurrent() {
                if session.pipPhase.busy { session.stopPiP() }
                else { queue.move(.ended, from: request.id, library: library) }
            }
        }
        .onChange(of: session.errorMessage) { error in
            guard error != nil, session.isCurrent() else { return }
            if session.pipPhase.busy { session.stopPiP(); return }
            if session.rendererFailed {
                if let fallback = session.rendererPreference.runtimeFallback(from: session.renderer) {
                    restartRenderer(fallback, automatic: true)
                }
                // Explicit renderer choices and failed retries remain
                // visible. Do not silently switch decoder for output errors.
            } else { onUseNative?(session.snapshot(), true) }
        }
        .onDisappear {
            seekPreview.clear()
            // The renderer is removed by SwiftUI as part of the same view
            // teardown, so don't destroy mpv while MPVGLView still exists.
            session.tick()
        }
        .sheet(isPresented: $showVideoProcessing) {
            MPVVideoProcessingView(session: session)
        }
        .fileImporter(isPresented: $pickingSubtitle, allowedContentTypes: [.item]) { result in
            switch result {
            case .success(let url):
                do { try session.addSubtitle(url: url) }
                catch { session.subtitleError = SafeNetworkError.message(error) }
            case .failure(let error):
                session.subtitleError = SafeNetworkError.message(error)
            }
        }
        .alert("Внешние субтитры", isPresented: Binding(
            get: { session.subtitleError != nil },
            set: { if !$0 { session.subtitleError = nil } }
        )) {
            Button("OK", role: .cancel) { session.subtitleError = nil }
        } message: {
            Text(session.subtitleError ?? "")
        }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            if scrubbing, let image = seekPreview.image {
                SeekPreviewImage(image: image)
            }
            HStack {
                Text(time(session.elapsed))
                Spacer()
                Text(time(session.duration))
            }
            .font(.caption.monospacedDigit())

            Slider(
                value: Binding(
                    get: { scrubbing ? previewTime : session.elapsed },
                    set: {
                        previewTime = $0; scrubbing = true
                        if seekFramePreview {
                            seekPreview.request(url: request.url, position: $0, duration: session.duration)
                        }
                    }
                ),
                in: 0...max(1, session.duration),
                onEditingChanged: { editing in
                    lastControlActivity = ProcessInfo.processInfo.systemUptime
                    if !editing {
                        seekPreview.clear()
                        session.seek(to: previewTime)
                        scrubbing = false
                    }
                }
            )
            .tint(VidraneStyle.accent)
            .disabled(session.duration <= 0)

            HStack(spacing: 24) {
                Button { session.skip(-10) } label: {
                    Image(systemName: "gobackward.10")
                }
                Button {
                    queue.acknowledgeSleep()
                    session.togglePause()
                } label: {
                    Image(systemName: session.isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 29))
                }
                Button { session.skip(10) } label: {
                    Image(systemName: "goforward.10")
                }

                Menu {
                    ForEach(PlaybackRatePolicy.choices, id: \.self) { rate in
                        Button { session.setSpeed(rate) } label: {
                            if rate == session.effectiveRate {
                                Label(String(format: "%g×", rate), systemImage: "checkmark")
                            } else { Text(String(format: "%g×", rate)) }
                        }
                    }
                } label: {
                    Text(String(format: "%g×", session.effectiveRate)).font(.footnote.monospacedDigit())
                }

                Menu {
                    ForEach(VideoScaling.allCases) { option in
                        Button {
                            scaling = option.rawValue
                            session.setScaling(option)
                        } label: {
                            if scaling == option.rawValue {
                                Label(option.title, systemImage: "checkmark")
                            } else {
                                Text(option.title)
                            }
                        }
                    }
                    Button("Изображение и декодер…") { showVideoProcessing = true }
                        .disabled(!session.operationState.permitsCheckpoint)
                    VideoOrientationMenu(orientation: $queue.videoOrientation)
                    PlaybackSegmentMenu(segment: $queue.segment, position: session.elapsed,
                        duration: session.duration, canMark: session.operationState.permitsCheckpoint)
                } label: {
                    Image(systemName: "aspectratio")
                }
                .accessibilityLabel("Пропорции и ориентация видео")

                Menu {
                    Section("Аудиодорожки") {
                        ForEach(session.mediaTracks.filter { $0.kind == .audio }) { track in
                            Button { session.selectMediaTrack(track) } label: {
                                if track.selected { Label(track.title, systemImage: "checkmark") }
                                else { Text(track.title) }
                            }
                        }
                    }
                    Section("Субтитры") {
                        Button("Выключить субтитры") { session.selectSubtitle(nil) }
                        ForEach(session.mediaTracks.filter { $0.kind == .subtitle }) { track in
                            Button { session.selectMediaTrack(track) } label: {
                                if track.selected { Label(track.title, systemImage: "checkmark") }
                                else { Text(track.title) }
                            }
                        }
                        Button("Добавить файл субтитров…") { pickingSubtitle = true }
                        Button("Субтитры раньше на 0,5 с") {
                            session.adjustSubtitleDelay(by: -0.5)
                        }
                        .disabled(subtitleDelay <= -10)
                        Button("Субтитры позже на 0,5 с") {
                            session.adjustSubtitleDelay(by: 0.5)
                        }
                        .disabled(subtitleDelay >= 10)
                        Button {
                            session.resetSubtitleDelay()
                        } label: {
                            Label(
                                "Сбросить задержку (\(String(format: "%+.1f", subtitleDelay)) с)",
                                systemImage: "arrow.counterclockwise"
                            )
                        }
                    }
                } label: {
                    Image(systemName: "captions.bubble")
                }
            }
            .font(.title2)
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(.white)
        .padding()
        .background {
            LinearGradient(
                colors: [.clear, .black.opacity(0.85)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    private func time(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(min(seconds, Double(Int.max / 2)))
        return total >= 3600
            ? String(format: "%d:%02d:%02d", total / 3600, (total / 60) % 60, total % 60)
            : String(format: "%d:%02d", total / 60, total % 60)
    }
}
#endif
