import AVKit
import CoreMedia
import Foundation

/// Manual PiP for the sample-buffer surface only. Retained by the session;
/// the source layer and mpv context remain alive until the session closes.
@MainActor
final class MPVPictureInPicture: NSObject, AVPictureInPictureControllerDelegate,
    AVPictureInPictureSampleBufferPlaybackDelegate {
    private var controller: AVPictureInPictureController?
    private var timeout: Task<Void, Never>?
    private(set) var phase: MPVPiPPhase = .idle
    var onPhase: ((MPVPiPPhase) -> Void)?
    var onError: ((String) -> Void)?
    var setPlaying: ((Bool) -> Void)?
    var skip: ((Double, @escaping () -> Void) -> Void)?
    var restore: (() -> Bool)?
    var paused = true
    var duration = 0.0

    var possible: Bool {
        controller?.isPictureInPicturePossible == true && phase == .idle
    }

    func attach(_ layer: AVSampleBufferDisplayLayer) {
        guard controller == nil, AVPictureInPictureController.isPictureInPictureSupported(),
              layer.controlTimebase != nil else { return }
        let source = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: layer, playbackDelegate: self)
        let controller = AVPictureInPictureController(contentSource: source)
        controller.delegate = self
        controller.canStartPictureInPictureAutomaticallyFromInline = false
        self.controller = controller
    }

    func update(paused: Bool, duration: Double) {
        let changed = self.paused != paused || self.duration != duration
        self.paused = paused
        self.duration = duration.isFinite && duration > 0 && duration < Double(Int64.max / 600) ? duration : 0
        if changed { controller?.invalidatePlaybackState() }
    }

    private func transition(_ next: MPVPiPPhase) {
        guard phase != next else { return }
        phase = next
        onPhase?(next)
    }

    func start() {
        guard possible, duration > 0, let controller else { return }
        transition(.starting)
        controller.startPictureInPicture()
        timeout?.cancel()
        timeout = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard !Task.isCancelled, let self, self.phase == .starting else { return }
            self.stop()
            self.onError?("Не получено подтверждение запуска PiP.")
        }
    }

    func stop() {
        guard phase.busy else { return }
        transition(.stopping)
        controller?.stopPictureInPicture()
        if phase == .stopping { monitorStop() }
    }

    private func monitorStop() {
        timeout?.cancel()
        // Both explicit and system-initiated stop can miss didStop. Keep the
        // layer attached while AVKit still owns it; allow retry from the UI.
        timeout = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard !Task.isCancelled, let self, self.phase == .stopping else { return }
            if self.controller?.isPictureInPictureActive != true { self.transition(.idle) }
            else { self.onError?("PiP ещё удерживает видеослой. Повторите закрытие окна.") }
        }
    }

    func detach() {
        timeout?.cancel()
        timeout = nil
        onPhase = nil
        onError = nil
        setPlaying = nil
        skip = nil
        restore = nil
        controller?.delegate = nil
        controller?.stopPictureInPicture()
        controller = nil
        phase = .idle
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        guard controller === pictureInPictureController else { return }
        if phase != .starting { pictureInPictureController.stopPictureInPicture(); return }
        timeout?.cancel()
        transition(.active)
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error) {
        guard controller === pictureInPictureController else { return }
        timeout?.cancel()
        transition(.idle)
        onError?("iOS не смогла открыть окно PiP.")
    }

    func pictureInPictureControllerWillStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        guard controller === pictureInPictureController, phase.busy else { return }
        transition(.stopping)
        monitorStop()
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        guard controller === pictureInPictureController else { return }
        timeout?.cancel()
        transition(.idle)
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        completionHandler(controller === pictureInPictureController && (restore?() ?? false))
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, setPlaying playing: Bool) {
        guard controller === pictureInPictureController, phase.permitsBackgroundFrames else { return }
        setPlaying?(playing)
    }

    func pictureInPictureControllerTimeRangeForPlayback(_ pictureInPictureController: AVPictureInPictureController) -> CMTimeRange {
        guard controller === pictureInPictureController, duration > 0 else { return .invalid }
        return CMTimeRange(start: .zero, duration: CMTime(seconds: duration, preferredTimescale: 600))
    }

    func pictureInPictureControllerIsPlaybackPaused(_ pictureInPictureController: AVPictureInPictureController) -> Bool {
        controller !== pictureInPictureController || paused
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
        didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime, completion completionHandler: @escaping () -> Void) {
        guard controller === pictureInPictureController, phase.permitsBackgroundFrames,
              let skip else { completionHandler(); return }
        skip(skipInterval.seconds, completionHandler)
    }
}
