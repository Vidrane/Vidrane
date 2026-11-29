import UIKit
import MetalKit
import CoreImage

/// GPU presentation of an already rendered CPU frame. This is not a
/// native Metal backend for mpv's internal shaders or hwdec interop.
final class MPVMetalOutput: MTKView {
    private let commands: MTLCommandQueue
    private let imageContext: CIContext
    private let color = CGColorSpace(name: CGColorSpace.sRGB)!

    init?(surfaceFrame frame: CGRect) {
        guard let device = MTLCreateSystemDefaultDevice(),
              let commands = device.makeCommandQueue() else { return nil }
        self.commands = commands
        imageContext = CIContext(mtlDevice: device, options: [.cacheIntermediates: false])
        super.init(frame: frame, device: device)
        framebufferOnly = false
        colorPixelFormat = .bgra8Unorm
        isPaused = true
        enableSetNeedsDisplay = false
        autoResizeDrawable = true
        isUserInteractionEnabled = false
        backgroundColor = .black
    }

    required init(coder: NSCoder) { fatalError("init(frame:) required") }

    /// completion owns the producer gate until GPU work has finished.
    /// No synchronous GPU wait on the main thread.
    func present(_ frame: MPVPixelFrame, completion: @escaping (MPVFrameResult) -> Void) {
        guard let drawable = currentDrawable else {
            completion(.skipped)
            return
        }
        guard let command = commands.makeCommandBuffer() else {
            completion(.failed)
            return
        }
        let width = CGFloat(drawable.texture.width)
        let height = CGFloat(drawable.texture.height)
        let image = CIImage(cvPixelBuffer: frame.buffer, options: [.colorSpace: color])
        let scaled = image.transformed(by: CGAffineTransform(
            scaleX: width / CGFloat(frame.width), y: height / CGFloat(frame.height)))
        imageContext.render(scaled, to: drawable.texture, commandBuffer: command,
            bounds: CGRect(x: 0, y: 0, width: width, height: height), colorSpace: color)
        command.present(drawable)
        command.addCompletedHandler { result in
            // Explicitly retain the pixel buffer while the GPU reads it.
            withExtendedLifetime(frame) { completion(result.status == .completed ? .submitted : .failed) }
        }
        command.commit()
    }
}
