import UIKit
import AVFoundation

/// Sample-buffer presentation. The session owns the separate PiP controller.
/// No independent media clock is introduced by this adapter.
final class MPVSampleBufferOutput: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }

    private let clock = MPVSampleClock()

    var displayLayer: AVSampleBufferDisplayLayer {
        layer as! AVSampleBufferDisplayLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        displayLayer.videoGravity = .resize
        displayLayer.controlTimebase = clock?.timebase
        isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError("init(frame:) required") }

    /// Return whether a fresh frame is required even for paused video.
    func updateTimeline(_ timeline: MPVSampleTimeline) -> Bool {
        let discontinuity = clock?.update(timeline) == true
        if discontinuity { displayLayer.flushAndRemoveImage() }
        return discontinuity && !timeline.seeking
    }

    func present(_ frame: MPVPixelFrame) -> MPVFrameResult {
        if displayLayer.status == .failed { return .failed }
        // Never queue unbounded sample buffers if the display is hidden or slow.
        guard displayLayer.isReadyForMoreMediaData else { return .skipped }
        // Do not mix host-time and media-time samples on a clocked layer.
        let timestamp: Double?
        if let clock {
            guard let seconds = clock.presentationSeconds else { return .skipped }
            timestamp = seconds
        } else { timestamp = nil }
        guard let sample = frame.makeImmediateSample(presentationSeconds: timestamp)
            else { return .failed }
        displayLayer.enqueue(sample)
        return displayLayer.status == .failed ? .failed : .submitted
    }

    func teardown() {
        clock?.stop()
        displayLayer.flushAndRemoveImage()
        displayLayer.controlTimebase = nil
    }
}
