import UIKit
import AVFoundation

/// Foreground sample-buffer presentation, not a PiP controller.
/// No independent media clock is introduced by this adapter.
final class MPVSampleBufferOutput: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }

    private var displayLayer: AVSampleBufferDisplayLayer {
        layer as! AVSampleBufferDisplayLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        displayLayer.videoGravity = .resize
        isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError("init(frame:) required") }

    func present(_ frame: MPVPixelFrame) -> Bool {
        if displayLayer.status == .failed { return false }
        // Never queue unbounded sample buffers if the display is hidden or slow.
        guard displayLayer.isReadyForMoreMediaData else { return true }
        guard let sample = frame.makeImmediateSample() else { return false }
        displayLayer.enqueue(sample)
        return displayLayer.status != .failed
    }

    func teardown() {
        displayLayer.flushAndRemoveImage()
    }
}
