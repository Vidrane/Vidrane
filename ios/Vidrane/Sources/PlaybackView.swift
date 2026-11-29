import SwiftUI
import AVKit
import Combine
import UniformTypeIdentifiers

struct PlaybackView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("playbackRate") private var playbackRate = 1.0
    @AppStorage("backgroundAudio") private var backgroundAudio = true
    @Environment(\.scenePhase) private var scenePhase
    @State private var interruption = AudioInterruptionPolicy()
    @State private var rateReady = false
    @State private var showVideoDiagnostics = false
    @State private var videoDiagnostics = VideoDiagnostics(decoderRequested: "AVFoundation")
    @State private var diagnosticsTask: Task<Void, Never>?
    @State private var effectiveRate = 1.0
    @State private var temporaryRate: Double?
    @AppStorage("playerPresentation") private var playerPresentation = PlayerPresentation.vidrane.rawValue
    @AppStorage("resumePlayback") private var resumePlayback = true
    @AppStorage("videoScaling") private var videoScaling = VideoScaling.fit.rawValue
    @AppStorage("subtitleFontSize") private var subtitleFontSize = 24.0
    @AppStorage("subtitleDelay") private var subtitleDelay = 0.0
    @AppStorage("subtitleBackground") private var subtitleBackground = true
    @StateObject private var externalSubtitles = ExternalSubtitles()
    @State private var importingExternalSubtitles = false
    @ObservedObject private var watchHistory = WatchHistory.shared

    let request: PlaybackRequest
    let handoff: PlaybackHandoff?
    @ObservedObject var queue: PlaybackQueueController
    @EnvironmentObject private var library: MediaLibrary
    let isCurrent: () -> Bool
    let onTryLibmpv: ((PlaybackHandoff, Bool) -> Void)?

    // The same AVPlayer instance is retained when the interface changes,
    // preserving the stream, timestamp and current play/pause state.
    @State private var player = AVPlayer()
    @State private var pictureInPicture = VidranePictureInPicture()
    @State private var selectedPresentation: PlayerPresentation = .vidrane
    @State private var elapsed = 0.0
    @State private var duration = 0.0
    @State private var scrubbing = false
    @StateObject private var seekPreview = SeekPreview()
    @AppStorage("seekFramePreview") private var seekFramePreview = true
    @State private var previewTime = 0.0
    @State private var playing = false
    @State private var desiredPlaying = true
    @State private var seekState = PlaybackSeek()
    @State private var segmentObserver: Any?
    @State private var seekError: String?
    @State private var failureReported = false
    @State private var initialResume = false
    @State private var trackRevision = 0
    @State private var trackPreferences = PlaybackTrackPreferences()
    @State private var showingControls = true
    @State private var controlsLocked = false
    @State private var lastControlActivity = ProcessInfo.processInfo.systemUptime
    @AppStorage("controlsAutoHideSeconds") private var autoHideSeconds = 0.0
    @State private var playbackError: String?
    @State private var operationState: OperationState = .loading
    @State private var reachedEnd = false
    @State private var pendingResume = 0.0
    @State private var pendingDuration = 0.0
    @State private var waitingToResume = false
    @State private var seekingToResume = false
    @State private var lastCheckpointAt: Date = .distantPast
    @State private var trackTask: Task<Void, Never>?
    @State private var audioGroup: AVMediaSelectionGroup?
    @State private var subtitleGroup: AVMediaSelectionGroup?

    private let progressTicker = Timer.publish(every: 0.4, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            if !controlsLocked { header }

            Group {
                switch selectedPresentation {
                case .apple:
                    SystemPlayer(player: player)
                case .vidrane:
                    customPlayer
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if operationState.showsProgress {
                    ProgressView().tint(.white)
                }
                if let playbackError {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 30))
                        Text("Не удалось воспроизвести файл")
                            .font(.headline)
                        Text(playbackError)
                            .font(.caption)
                            .multilineTextAlignment(.center)
                        Text("Текущий файл не воспроизводится через AVFoundation.")
                            .font(.caption2)
                            .multilineTextAlignment(.center)
                        if let onTryLibmpv {
                            Button("Попробовать libmpv") {
                                onTryLibmpv(snapshot(), false)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(20)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                    .padding(22)
                }
            }
            .overlay(alignment: .bottom) {
                if let subtitle = externalSubtitles.cue(at: elapsed - subtitleDelay) {
                    Text(subtitle)
                        .font(.system(size: subtitleFontSize, weight: .medium))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .shadow(color: .black, radius: 3)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background {
                            if subtitleBackground {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color.black.opacity(0.72))
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 12)
                        .padding(.bottom, selectedPresentation == .vidrane && showingControls ? 145 : 80)
                        .allowsHitTesting(false)
                        .accessibilityLabel(subtitle)
                }
            }
        }
        .background(.black)
        .onAppear(perform: start)
        .onReceive(progressTicker) { _ in
            queue.pollSleep()
            if queue.sleepTimer.expired && (desiredPlaying || player.rate != 0) { pauseForSleep() }
            updateProgress()
            if PlaybackControlsPolicy.shouldHide(timeout: autoHideSeconds,
                lastActivity: lastControlActivity, now: ProcessInfo.processInfo.systemUptime,
                visible: showingControls, playing: playing, scrubbing: scrubbing,
                locked: controlsLocked) && selectedPresentation == .vidrane && playbackError == nil {
                withAnimation(.easeInOut(duration: 0.18)) { showingControls = false }
            }
        }
        .onChange(of: showingControls) { visible in
            if visible { lastControlActivity = ProcessInfo.processInfo.systemUptime }
        }
        .onChange(of: playing) { value in
            if !value { endBoost() }
            lastControlActivity = ProcessInfo.processInfo.systemUptime
            if !value && !controlsLocked { showingControls = true }
        }
        .onChange(of: queue.segment) { _ in installSegmentObserver() }
        .onChange(of: queue.sleepTimer.expired) { expired in
            if expired { pauseForSleep() }
        }
        .onChange(of: scenePhase) { phase in
            queue.pollSleep()
            if queue.sleepTimer.expired { pauseForSleep() }
            if phase != .active { saveCheckpoint() }
            if phase == .background && !backgroundAudio {
                interruption.userPaused()
                desiredPlaying = false
                player.pause()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { event in
            if let audio = PlaybackAudioEvent(interruption: event) { handleAudio(audio) }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { event in
            if let audio = PlaybackAudioEvent(routeChange: event) { handleAudio(audio) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemFailedToPlayToEndTime)) { message in
            guard isCurrent(), let item = message.object as? AVPlayerItem,
                  item === player.currentItem, !failureReported else { return }
            failureReported = true
            playbackError = "Воспроизведение прервано из-за ошибки источника или декодера."
            operationState = .failed
            player.pause()
            onTryLibmpv?(snapshot(), true)
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { message in
            guard isCurrent(), !reachedEnd, let ended = message.object as? AVPlayerItem,
                  ended === player.currentItem else { return }
            queue.pollSleep()
            if !queue.sleepTimer.expired, let start = queue.segment.range?.lowerBound, !seekState.failed {
                guard seekState.pending == nil else { return }
                desiredPlaying = true
                initialResume = true
                issueSeek(start, item: ended)
                return
            }
            reachedEnd = true
            operationState = .finished
            watchHistory.remove(url: request.url)
            queue.move(.ended, from: request.id, library: library)
        }
        .onDisappear(perform: stop)
        .alert("Перемотка", isPresented: Binding(
            get: { seekError != nil }, set: { if !$0 { seekError = nil } }
        )) {
            Button("Повторить") {
                if let target = seekState.failedTarget { seek(to: target) }
            }
            Button("Остаться на текущей позиции") { acceptCurrentPosition() }
            Button("Закрыть", role: .cancel) { seekError = nil }
        } message: { Text(seekError ?? "") }
        .sheet(isPresented: $showVideoDiagnostics) {
            NavigationStack {
                Form {
                    VideoDiagnosticsView(diagnostics: videoDiagnostics)
                    Text("Цветокоррекция и деинтерлейсинг пока доступны только через libmpv.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .navigationTitle("Информация о видео")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Готово") { showVideoDiagnostics = false }
                    }
                }
            }
        }
        .fileImporter(
            isPresented: $importingExternalSubtitles,
            allowedContentTypes: [.item]
        ) { result in
            switch result {
            case .success(let url):
                _ = externalSubtitles.load(url: url)
            case .failure(let error):
                externalSubtitles.errorMessage = SafeNetworkError.message(error)
            }
        }
        .alert(
            "Внешние субтитры",
            isPresented: Binding(
                get: { externalSubtitles.errorMessage != nil },
                set: { if !$0 { externalSubtitles.errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                externalSubtitles.errorMessage = nil
            }
        } message: {
            Text(externalSubtitles.errorMessage ?? "")
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text(request.title)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            Menu {
                ForEach(PlayerPresentation.allCases) { option in
                    Button {
                        // Session-only switch; default is changed in Settings.
                        selectedPresentation = option
                        showingControls = true
                    } label: {
                        if selectedPresentation == option {
                            Label(option.title, systemImage: "checkmark")
                        } else {
                            Text(option.title)
                        }
                    }
                }
            } label: {
                Label("Плеер", systemImage: "rectangle.on.rectangle")
                    .font(.subheadline)
            }
            .accessibilityLabel("Выбрать интерфейс плеера")

            Button {
                watchHistory.remove(url: request.url)
                seek(to: 0)
            } label: {
                Image(systemName: "arrow.counterclockwise")
            }
            .accessibilityLabel("Начать сначала")

            PlaybackQueueControls(queue: queue, requestID: request.id, beforeMove: saveCheckpoint)
            PlaybackSessionMenu(queue: queue)
            if selectedPresentation == .vidrane {
                Button {
                    controlsLocked = true
                    showingControls = false
                } label: { Image(systemName: "lock.open") }
                .accessibilityLabel("Заблокировать управление")
            }

            if let onTryLibmpv {
                Button("libmpv") { onTryLibmpv(snapshot(), false) }
                    .font(.caption)
            }

            Button("Готово") { dismiss() }
                .foregroundStyle(VidraneStyle.accent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.black)
    }

    private var customPlayer: some View {
        ZStack {
            VidraneVideoSurface(
                player: player,
                gravity: (VideoScaling(rawValue: videoScaling) ?? .fit).gravity,
                pictureInPicture: pictureInPicture
            )
            .modifier(VideoGestureSurface(
                elapsed: elapsed, duration: duration,
                active: isCurrent() && playbackError == nil,
                locked: controlsLocked,
                scaling: VideoScaling(rawValue: videoScaling) ?? .fit,
                orientation: queue.videoOrientation,
                sourceSize: player.currentItem?.presentationSize ?? .zero,
                viewport: Binding(get: { queue.viewport }, set: { value in
                    if isCurrent() { queue.viewport = value }
                }),
                volume: { Double(player.volume) },
                setVolume: { player.volume = Float($0) },
                seek: { seek(to: $0) },
                toggleControls: {
                    withAnimation(.easeInOut(duration: 0.18)) { showingControls.toggle() }
                },
                togglePlayback: togglePlaying,
                beginBoost: beginBoost,
                endBoost: endBoost
            ))

            if showingControls && !controlsLocked {
                VStack {
                    Spacer()
                    customControls
                        .simultaneousGesture(TapGesture().onEnded {
                            lastControlActivity = ProcessInfo.processInfo.systemUptime
                        })
                }
                .transition(.opacity)
            }
        }
        .background(.black)
        .overlay(alignment: .topLeading) {
            if controlsLocked {
                VideoUnlockButton {
                    controlsLocked = false
                    showingControls = true
                    lastControlActivity = ProcessInfo.processInfo.systemUptime
                }
            }
        }
        .accessibilityIdentifier("vidrane-custom-player")
    }

    private var customControls: some View {
        VStack(spacing: 14) {
            if scrubbing, let image = seekPreview.image {
                SeekPreviewImage(image: image)
            }
            HStack {
                Text(formattedTime(scrubbing ? previewTime : elapsed))
                    .monospacedDigit()
                Spacer()
                Text(duration > 0 ? formattedTime(duration) : "—:—")
                    .monospacedDigit()
            }
            .font(.caption)

            Slider(
                value: Binding(
                    get: { scrubbing ? previewTime : elapsed },
                    set: {
                        previewTime = $0
                        scrubbing = true
                        if seekFramePreview {
                            seekPreview.request(url: request.url, position: $0, duration: duration)
                        }
                    }
                ),
                in: 0...max(duration, 1),
                onEditingChanged: { editing in
                    lastControlActivity = ProcessInfo.processInfo.systemUptime
                    if !editing {
                        seekPreview.clear()
                        seek(to: previewTime)
                        scrubbing = false
                    }
                }
            )
            .tint(VidraneStyle.accent)
            .disabled(duration <= 0)
            .accessibilityLabel("Позиция воспроизведения")

            HStack(spacing: 14) {
                Button { skip(seconds: -10) } label: {
                    Image(systemName: "gobackward.10")
                }
                .accessibilityLabel("Назад на 10 секунд")

                Button { togglePlaying() } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 30))
                }
                .accessibilityLabel(playing ? "Пауза" : "Воспроизвести")

                Button { skip(seconds: 10) } label: {
                    Image(systemName: "goforward.10")
                }
                .accessibilityLabel("Вперёд на 10 секунд")

                Menu {
                    ForEach(PlaybackRatePolicy.choices, id: \.self) { speed in
                        Button {
                            temporaryRate = nil
                            playbackRate = speed
                            updateRate()
                            if desiredPlaying && !initialResume && !interruption.interrupted { playAtEffectiveRate() }
                        } label: {
                            if speed == playbackRate {
                                Label(String(format: "%g×", speed), systemImage: "checkmark")
                            } else {
                                Text(String(format: "%g×", speed))
                            }
                        }
                        .disabled(rateReady && nativeRate(speed) != speed)
                    }
                    if temporaryRate == nil && effectiveRate != PlaybackRatePolicy.requested(playbackRate) {
                        Text("Запрошено \(String(format: "%g×", playbackRate)); доступно \(String(format: "%g×", effectiveRate))")
                    }
                } label: {
                    Text(String(format: "%g×", effectiveRate))
                        .font(.footnote.monospacedDigit())
                }
                .accessibilityLabel("Скорость воспроизведения")

                if pictureInPicture.supported {
                    Button {
                        pictureInPicture.start()
                    } label: {
                        Image(systemName: "pip.enter")
                    }
                    .disabled(!pictureInPicture.possible)
                    .accessibilityLabel("Картинка в картинке")
                }

                mediaTracksMenu

                Menu {
                    ForEach(VideoScaling.allCases) { scaling in
                        Button {
                            videoScaling = scaling.rawValue
                        } label: {
                            if videoScaling == scaling.rawValue {
                                Label(scaling.title, systemImage: "checkmark")
                            } else {
                                Text(scaling.title)
                            }
                        }
                    }
                    Button("Информация о видео…") { showVideoDiagnostics = true }
                    VideoOrientationMenu(orientation: $queue.videoOrientation)
                    PlaybackSegmentMenu(segment: $queue.segment, position: elapsed, duration: duration,
                        canMark: operationState.permitsCheckpoint && seekState.permitsCheckpoint)
                } label: {
                    Image(systemName: "aspectratio")
                }
                .accessibilityLabel("Пропорции и ориентация видео")
            }
            .font(.title2)
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(.white)
        .padding(18)
        .background {
            LinearGradient(
                colors: [.clear, .black.opacity(0.85)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    private func track(_ option: AVMediaSelectionOption, index: Int,
                       kind: PlaybackTrackKind, group: AVMediaSelectionGroup) -> PlaybackTrack {
        PlaybackTrack(kind: kind, backendID: String(index), name: option.displayName,
                      language: option.extendedLanguageTag, codec: nil,
                      selected: player.currentItem?.currentMediaSelection.selectedMediaOption(in: group) === option)
    }

    @ViewBuilder
    private var mediaTracksMenu: some View {
        let _ = trackRevision
        Menu {
            Section("Аудиодорожка") {
                if let group = audioGroup {
                    ForEach(group.options.indices, id: \.self) { index in
                        let option = group.options[index]
                        let row = track(option, index: index, kind: .audio, group: group)
                        Button {
                            selectTrack(option, in: group)
                        } label: {
                            if row.selected {
                                Label(row.title, systemImage: "checkmark")
                            } else {
                                Text(row.title)
                            }
                        }
                    }
                } else {
                    Text("Нет альтернативных дорожек")
                }
            }
            Section("Встроенные субтитры") {
                if let group = subtitleGroup {
                    Button {
                        selectTrack(nil, in: group)
                    } label: {
                        if player.currentItem?.currentMediaSelection.selectedMediaOption(in: group) == nil {
                            Label("Выключены", systemImage: "checkmark")
                        } else {
                            Text("Выключены")
                        }
                    }
                    ForEach(group.options.indices, id: \.self) { index in
                        let option = group.options[index]
                        let row = track(option, index: index, kind: .subtitle, group: group)
                        Button {
                            selectTrack(option, in: group)
                        } label: {
                            if row.selected {
                                Label(row.title, systemImage: "checkmark")
                            } else {
                                Text(row.title)
                            }
                        }
                    }
                } else {
                    Text("Нет встроенных субтитров")
                }
            }
            Section("Внешние субтитры SRT / WebVTT") {
                Button {
                    importingExternalSubtitles = true
                } label: {
                    Label("Выбрать файл…", systemImage: "doc.text")
                }
                if let filename = externalSubtitles.filename {
                    Button {
                        subtitleDelay = max(-10.0, subtitleDelay - 0.5)
                    } label: {
                        Label("Раньше на 0,5 с", systemImage: "backward")
                    }
                    .disabled(subtitleDelay <= -10.0)
                    Button {
                        subtitleDelay = min(10.0, subtitleDelay + 0.5)
                    } label: {
                        Label("Позже на 0,5 с", systemImage: "forward")
                    }
                    .disabled(subtitleDelay >= 10.0)
                    Button {
                        subtitleDelay = 0
                    } label: {
                        Label("Сбросить задержку (\(String(format: "%+.1f", subtitleDelay)) с)", systemImage: "arrow.counterclockwise")
                    }
                    Button {
                        externalSubtitles.enabled.toggle()
                    } label: {
                        Label(
                            externalSubtitles.enabled ? "Показывать: \(filename)" : "Включить: \(filename)",
                            systemImage: externalSubtitles.enabled ? "checkmark.circle.fill" : "circle"
                        )
                    }
                    Button(role: .destructive) {
                        externalSubtitles.clear()
                    } label: {
                        Label("Отключить внешние", systemImage: "xmark.circle")
                    }
                } else {
                    Text("Не выбраны")
                }
            }
        } label: {
            Image(systemName: "captions.bubble")
        }
        .accessibilityLabel("Дорожки и субтитры")
    }

    private func selectTrack(
        _ option: AVMediaSelectionOption?,
        in group: AVMediaSelectionGroup
    ) {
        guard isCurrent() else { return }
        let kind: PlaybackTrackKind = group === subtitleGroup ? .subtitle : .audio
        if let option, let index = group.options.firstIndex(where: { $0 === option }) {
            let choice = PlaybackTrackChoice(track: track(option, index: index, kind: kind, group: group))
            if kind == .audio { trackPreferences.audio = choice }
            else { trackPreferences.subtitle = choice }
        } else if kind == .subtitle {
            trackPreferences.subtitle = .off
        }
        // Manual selection overrides the user's system language preferences
        // for this playback session only.
        player.appliesMediaSelectionCriteriaAutomatically = false
        player.currentItem?.select(option, in: group)
        trackRevision += 1
        if group === subtitleGroup && option != nil {
            externalSubtitles.enabled = false
        }
    }

    private func loadTracks(for item: AVPlayerItem) {
        audioGroup = nil
        subtitleGroup = nil
        trackTask?.cancel()
        trackTask = Task { @MainActor in
            // Async loading is required for network/HLS assets; the player
            // may have changed while the selection groups are loading.
            let audio = try? await item.asset.loadMediaSelectionGroup(for: .audible)
            let subtitles = try? await item.asset.loadMediaSelectionGroup(for: .legible)
            guard !Task.isCancelled, isCurrent(), player.currentItem === item else { return }
            audioGroup = audio
            subtitleGroup = subtitles
            restoreTrackPreferences(item: item)
        }
    }

    private func restoreTrackPreferences(item: AVPlayerItem) {
        guard isCurrent(), player.currentItem === item else { return }
        for (kind, group, choice) in [
            (PlaybackTrackKind.audio, audioGroup, trackPreferences.audio),
            (PlaybackTrackKind.subtitle, subtitleGroup, trackPreferences.subtitle)
        ] {
            guard let group else { continue }
            if kind == .subtitle && choice == .off {
                player.appliesMediaSelectionCriteriaAutomatically = false
                item.select(nil, in: group)
                continue
            }
            let rows = group.options.enumerated().map {
                track($0.element, index: $0.offset, kind: kind, group: group)
            }
            if let match = PlaybackTrackMatcher.match(choice, kind: kind, in: rows),
               let index = Int(match.backendID), group.options.indices.contains(index) {
                player.appliesMediaSelectionCriteriaAutomatically = false
                item.select(group.options[index], in: group)
                if kind == .subtitle { externalSubtitles.enabled = false }
            }
        }
        trackRevision += 1
    }

    private func start() {
        guard isCurrent(), player.currentItem == nil else { return }
        selectedPresentation = PlayerPresentation(rawValue: playerPresentation) ?? .vidrane
        externalSubtitles.loadSidecar(for: request.url)
        let saved = resumePlayback ? watchHistory.checkpoint(for: request.url) : nil
        trackPreferences = handoff?.tracks ?? .init()
        pendingResume = handoff?.position ?? saved?.seconds ?? 0
        pendingDuration = saved?.duration ?? 0
        queue.pollSleep()
        desiredPlaying = !(handoff?.paused ?? false) && !queue.sleepTimer.expired
        if let handoff { playbackRate = handoff.rate }
        playbackRate = PlaybackRatePolicy.requested(playbackRate)
        rateReady = false
        effectiveRate = 1
        player.audiovisualBackgroundPlaybackPolicy = backgroundAudio ? .continuesIfPossible : .pauses
        failureReported = false
        waitingToResume = pendingResume > 0
        initialResume = waitingToResume
        seekingToResume = false
        lastCheckpointAt = Date()
        playbackError = nil
        reachedEnd = false
        operationState = .loading
        let item: AVPlayerItem
        if let stream = request.webDAVStream {
            item = AVPlayerItem(asset: stream.asset)
        } else if let stream = request.sftpStream {
            item = AVPlayerItem(asset: stream.asset)
        } else {
            item = AVPlayerItem(url: request.url)
        }
        player.replaceCurrentItem(with: item)
        installSegmentObserver()
        loadTracks(for: item)
        if desiredPlaying && !initialResume { playAtEffectiveRate() }
        updateProgress()
    }

    private func stop() {
        seekPreview.clear()
        if isCurrent() { saveCheckpoint() }
        trackTask?.cancel()
        trackTask = nil
        diagnosticsTask?.cancel()
        diagnosticsTask = nil
        removeSegmentObserver()
        seekState.cancel()
        player.currentItem?.cancelPendingSeeks()
        player.pause()
        player.replaceCurrentItem(with: nil)
        request.webDAVStream?.close()
        request.sftpStream?.close()
    }

    private func saveCheckpoint() {
        guard isCurrent(), seekState.permitsCheckpoint, !waitingToResume, !seekingToResume, !reachedEnd,
              operationState.permitsCheckpoint,
              let item = player.currentItem, item.status == .readyToPlay else { return }
        watchHistory.record(
            url: request.url,
            seconds: player.currentTime().seconds,
            duration: item.duration.seconds
        )
        lastCheckpointAt = Date()
    }

    private func updateProgress() {
        guard isCurrent(), let item = player.currentItem else { return }
        if let pending = seekState.pending,
           ProcessInfo.processInfo.systemUptime - pending.began >= 15 {
            _ = seekState.complete(pending.id, succeeded: false)
            item.cancelPendingSeeks()
            seekingToResume = false
            initialResume = false
            desiredPlaying = player.timeControlStatus != .paused
            queue.segment.clear()
            seekError = "Превышено время ожидания перемотки."
        }
        operationState = OperationState.playback(
            loaded: item.status == .readyToPlay,
            buffering: player.timeControlStatus == .waitingToPlayAtSpecifiedRate,
            failed: failureReported || item.status == .failed || player.status == .failed,
            ended: reachedEnd
        )
        if operationState == .failed {
            playbackError = item.error.map { SafeNetworkError.message($0) }
                ?? player.error.map { SafeNetworkError.message($0) }
                ?? "Формат, кодек или источник недоступен системному плееру."
            if !failureReported {
                failureReported = true
                onTryLibmpv?(snapshot(), true)
            }
            return
        }

        if item.status == .readyToPlay && !rateReady {
            rateReady = true
            diagnosticsTask?.cancel()
            diagnosticsTask = Task { @MainActor in
                let info = await NativeVideoDiagnostics.inspect(item.asset)
                guard !Task.isCancelled, isCurrent(), player.currentItem === item else { return }
                videoDiagnostics = info
            }
            updateRate()
            if desiredPlaying && !initialResume && !interruption.interrupted { playAtEffectiveRate() }
        }

        // Wait until the AVPlayerItem is ready before seeking. Never let the
        // initial 0:00 playback overwrite the previous saved checkpoint.
        if waitingToResume && !seekingToResume && item.status == .readyToPlay {
            let mediaDuration = item.duration.seconds
            let actualDuration = mediaDuration.isFinite ? mediaDuration : pendingDuration
            let target = handoff?.target(duration: actualDuration)
                ?? vidrane_resume_position(pendingResume, actualDuration)
            waitingToResume = false
            if target > 0 {
                issueSeek(target, item: item)
            } else {
                initialResume = false
                if desiredPlaying { playAtEffectiveRate() }
            }
        }

        let current = player.currentTime().seconds
        if current.isFinite && current >= 0 && !scrubbing && seekState.pending == nil {
            elapsed = current
        }
        let length = item.duration.seconds
        duration = length.isFinite && length > 0 ? length : 0
        playing = player.timeControlStatus == .playing
        if queue.segment.shouldLoop(position: current, playing: playing,
            seeking: waitingToResume || seekingToResume || seekState.pending != nil || seekState.failed) {
            repeatSegment()
        }
        if !waitingToResume && !seekingToResume && !interruption.interrupted {
            desiredPlaying = player.timeControlStatus != .paused
        }

        if !waitingToResume && !seekingToResume &&
            Date().timeIntervalSince(lastCheckpointAt) >= 5 {
            saveCheckpoint()
        }
    }

    private func removeSegmentObserver() {
        if let observer = segmentObserver {
            player.removeTimeObserver(observer)
            segmentObserver = nil
        }
    }

    private func installSegmentObserver() {
        removeSegmentObserver()
        guard isCurrent(), player.currentItem != nil, let end = queue.segment.end else { return }
        segmentObserver = player.addBoundaryTimeObserver(
            forTimes: [NSValue(time: CMTime(seconds: end, preferredTimescale: 600))], queue: .main
        ) {
            Task { @MainActor in
                guard isCurrent(), let range = queue.segment.range, range.upperBound == end,
                      player.currentTime().seconds >= end - 0.15 else { return }
                repeatSegment()
            }
        }
    }

    private func repeatSegment() {
        guard isCurrent(), let item = player.currentItem, item.status == .readyToPlay,
              let start = queue.segment.range?.lowerBound,
              seekState.permitsCheckpoint, !waitingToResume, !seekingToResume,
              desiredPlaying, !interruption.interrupted else { return }
        issueSeek(start, item: item)
    }

    private func snapshot() -> PlaybackHandoff {
        let position = seekState.pending?.target ?? (waitingToResume ? pendingResume : elapsed)
        return PlaybackHandoff(position: position, paused: interruption.interrupted || !desiredPlaying,
                               rate: playbackRate, tracks: trackPreferences)
    }

    private func nativeRate(_ value: Double) -> Double {
        let item = player.currentItem
        return PlaybackRatePolicy.native(value, ready: item?.status == .readyToPlay,
            slow: item?.canPlaySlowForward == true, fast: item?.canPlayFastForward == true)
    }

    private func updateRate() { effectiveRate = nativeRate(temporaryRate ?? playbackRate) }

    private func beginBoost(_ target: Double) -> Bool {
        guard isCurrent(), playing, desiredPlaying, !initialResume, !interruption.interrupted,
              !queue.sleepTimer.expired, seekState.permitsCheckpoint, temporaryRate == nil else { return false }
        let rate = PlaybackRatePolicy.boosted(base: playbackRate, target: target)
        guard nativeRate(rate) > effectiveRate else { return false }
        temporaryRate = rate
        playAtEffectiveRate()
        return true
    }

    private func endBoost() {
        guard temporaryRate != nil else { return }
        temporaryRate = nil
        updateRate()
        if isCurrent(), playing, desiredPlaying, !interruption.interrupted, !queue.sleepTimer.expired {
            playAtEffectiveRate()
        }
    }

    private func playAtEffectiveRate() {
        guard !interruption.interrupted, desiredPlaying, !queue.sleepTimer.expired else { return }
        updateRate()
        player.playImmediately(atRate: Float(effectiveRate))
    }

    private func handleAudio(_ event: PlaybackAudioEvent) {
        guard isCurrent(), player.currentItem != nil else { return }
        switch event {
        case .began:
            if interruption.begin(wasPlaying: desiredPlaying) {
                saveCheckpoint()
                player.pause()
                playing = false
            }
        case .ended(let shouldResume):
            let wasInterrupted = interruption.interrupted
            let resume = interruption.end(systemAllowsResume: shouldResume)
            guard wasInterrupted else { return }
            desiredPlaying = resume
            if resume && !initialResume { playAtEffectiveRate() }
        case .outputRemoved:
            interruption.userPaused()
            desiredPlaying = false
            player.pause()
            saveCheckpoint()
        }
    }

    private func pauseForSleep() {
        guard isCurrent() else { return }
        interruption.userPaused()
        desiredPlaying = false
        player.pause()
        endBoost()
        saveCheckpoint()
    }

    private func togglePlaying() {
        guard isCurrent() else { return }
        queue.acknowledgeSleep()
        if interruption.interrupted {
            interruption.userPaused()
            desiredPlaying = false
            player.pause()
            return
        }
        desiredPlaying.toggle()
        if initialResume { return }
        if desiredPlaying {
            playAtEffectiveRate()
        } else {
            player.pause()
        }
        updateProgress()
    }

    private func skip(seconds: Double) {
        seek(to: elapsed + seconds)
    }

    private func seek(to seconds: Double) {
        guard isCurrent(), let item = player.currentItem, item.status == .readyToPlay else { return }
        waitingToResume = false
        reachedEnd = false
        issueSeek(seconds, item: item)
    }

    private func acceptCurrentPosition() {
        guard isCurrent(), let item = player.currentItem, item.status == .readyToPlay else { return }
        let actual = player.currentTime().seconds
        guard seekState.acceptCurrent(position: actual, seeking: false) else { return }
        elapsed = actual
        if actual < 5 { watchHistory.remove(url: request.url) }
        else { saveCheckpoint() }
    }

    private func issueSeek(_ seconds: Double, item: AVPlayerItem) {
        guard let pending = seekState.begin(seconds, duration: item.duration.seconds,
            now: ProcessInfo.processInfo.systemUptime) else { return }
        seekError = nil
        seekingToResume = true
        elapsed = pending.target
        item.cancelPendingSeeks()
        player.seek(to: CMTime(seconds: pending.target, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero) { completed in
            Task { @MainActor in
                guard isCurrent(), player.currentItem === item,
                      seekState.complete(pending.id, succeeded: completed) else { return }
                seekingToResume = false
                lastCheckpointAt = Date()
                let actual = player.currentTime().seconds
                if actual.isFinite && actual >= 0 { elapsed = actual }
                if completed && pending.target < 5 {
                    watchHistory.remove(url: request.url)
                }
                if initialResume {
                    initialResume = false
                    if completed && desiredPlaying {
                        playAtEffectiveRate()
                    }
                }
                if !completed {
                    queue.segment.clear()
                    seekError = "Не удалось завершить перемотку."
                }
            }
        }
    }

    private func formattedTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let value = Int(min(seconds, Double(Int.max / 2)))
        let hours = value / 3600
        let minutes = (value % 3600) / 60
        let remainder = value % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainder)
        }
        return String(format: "%d:%02d", minutes, remainder)
    }
}

struct SystemPlayer: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = true
        controller.allowsPictureInPicturePlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player { controller.player = player }
    }
}
