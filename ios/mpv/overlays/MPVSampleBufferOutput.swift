import UIKit
import AVFoundation

/// Foreground sample-buffer presentation, not a PiP controller.
/// No independent media clock is introduced by this adapter.
final class MPVSampleBufferOutput: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }

    private let clock = MPVSampleClock()

    private var displayLayer: AVSampleBufferDisplayLayer {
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

    func updateTimeline(_ timeline: MPVSampleTimeline) {
        if clock?.update(timeline) == true {
            displayLayer.flushAndRemoveImage()
        }
    }

    func present(_ frame: MPVPixelFrame) -> MPVFrameResult {
        if displayLayer.status == .failed { return .failed }
        // Never queue unbounded sample buffers if the display is hidden or slow.
        guard displayLayer.isReadyForMoreMediaData else { return .skipped }
        if clock?.timeline?.seeking == true { return .skipped }
        guard let sample = frame.makeImmediateSample(presentationSeconds: clock?.presentationSeconds)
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
