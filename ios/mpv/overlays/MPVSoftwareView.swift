// Vidrane additive overlay for the pinned MPVKit package.
// Uses the public software render API, not OpenGL or a second decoder.
import UIKit
import CoreGraphics
import CMPV

public final class MPVSoftwareView: UIView {
    private let renderQueue = DispatchQueue(label: "vidrane.mpv.software", qos: .userInitiated)
    private weak var core: MPVCore?
    private var renderContext: OpaquePointer?
    private var timer: DispatchSourceTimer?
    // Queue-owned target and render state.
    private var width = 0
    private var height = 0
    private var dirty = true
    private var stopped = false
    private var pixels: UnsafeMutableRawPointer?
    private var capacity = 0
    private let delivery = DispatchSemaphore(value: 1)
    // Main-thread-only display lifetime.
    private var closed = false
    public var onRenderError: ((Int32) -> Void)?

    public init(core: MPVCore) {
        self.core = core
        super.init(frame: .zero)
        backgroundColor = .black
        layer.contentsGravity = .resize
        isUserInteractionEnabled = false
    }

    public required init?(coder: NSCoder) { fatalError("init(core:) required") }

    public func attachRenderContext() throws {
        guard let handle = core?.handle else { throw MPVError(-1) }
        let code: Int32 = renderQueue.sync {
            if self.renderContext != nil { return 0 }
            return MPV_RENDER_API_TYPE_SW.withCString { api in
                var params = [
                    mpv_render_param(type: MPV_RENDER_PARAM_API_TYPE, data: UnsafeMutableRawPointer(mutating: api)),
                    mpv_render_param(type: MPV_RENDER_PARAM_INVALID, data: nil)
                ]
                return mpv_render_context_create(&self.renderContext, handle, &params)
            }
        }
        guard code >= 0 else { throw MPVError(code) }
        let timer = DispatchSource.makeTimerSource(queue: renderQueue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(33), leeway: .milliseconds(4))
        timer.setEventHandler { [weak self] in self?.draw() }
        self.timer = timer
        timer.resume()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let w = Double(bounds.width * contentScaleFactor)
        let h = Double(bounds.height * contentScaleFactor)
        guard w.isFinite, h.isFinite, w > 0, h > 0 else { return }
        // Bound both axes: at most 1280 pixels on the longer axis and
        // 720 on the shorter axis, preserving the viewport aspect ratio.
        let scale = min(1, min(1280 / max(w, h), 720 / min(w, h)))
        let targetW = max(1, Int(w * scale))
        let targetH = max(1, Int(h * scale))
        renderQueue.async { [weak self] in
            guard let self, !self.stopped else { return }
            if self.width != targetW || self.height != targetH {
                self.width = targetW
                self.height = targetH
                self.dirty = true
            }
        }
    }

    private func draw() {
        guard !stopped, let context = renderContext, width > 0, height > 0 else { return }
        let flags = mpv_render_context_update(context)
        if flags & UInt64(MPV_RENDER_UPDATE_FRAME.rawValue) != 0 { dirty = true }
        guard dirty else { return }
        // At most one immutable frame queued to the main thread.
        guard delivery.wait(timeout: .now()) == .success else { return }
        var handedOff = false
        defer { if !handedOff { delivery.signal() } }
        let stride = (width * 4 + 63) & ~63
        let bytes = stride * height
        if capacity != bytes {
            pixels?.deallocate()
            pixels = UnsafeMutableRawPointer.allocate(byteCount: bytes, alignment: 64)
            capacity = bytes
        }
        guard let pixels else { return }
        var size: [Int32] = [Int32(width), Int32(height)]
        var rowBytes = stride
        var block: Int32 = 0
        let status = "bgr0".withCString { format in
            size.withUnsafeMutableBufferPointer { dimensions in
                withUnsafeMutablePointer(to: &rowBytes) { row in
                    withUnsafeMutablePointer(to: &block) { blockPointer in
                        var params = [
                            mpv_render_param(type: MPV_RENDER_PARAM_SW_SIZE, data: UnsafeMutableRawPointer(dimensions.baseAddress!)),
                            mpv_render_param(type: MPV_RENDER_PARAM_SW_FORMAT, data: UnsafeMutableRawPointer(mutating: format)),
                            mpv_render_param(type: MPV_RENDER_PARAM_SW_STRIDE, data: UnsafeMutableRawPointer(row)),
                            mpv_render_param(type: MPV_RENDER_PARAM_SW_POINTER, data: pixels),
                            mpv_render_param(type: MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, data: UnsafeMutableRawPointer(blockPointer)),
                            mpv_render_param(type: MPV_RENDER_PARAM_INVALID, data: nil)
                        ]
                        return mpv_render_context_render(context, &params)
                    }
                }
            }
        }
        if status < 0 {
            stopped = true
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.closed else { return }
                self.onRenderError?(status)
            }
            return
        }
        dirty = false
        // The next mpv frame may overwrite pixels immediately, so copy once
        // before handing the image to Core Animation.
        let copy = Data(bytes: pixels, count: bytes)
        guard let provider = CGDataProvider(data: copy as CFData),
              let color = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8,
                bitsPerPixel: 32, bytesPerRow: stride, space: color,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue |
                    CGBitmapInfo.byteOrder32Little.rawValue), provider: provider,
                decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return }
        handedOff = true
        let gate = delivery
        DispatchQueue.main.async { [weak self] in
            defer { gate.signal() }
            guard let self, !self.closed else { return }
            self.layer.contents = image
        }
    }

    public func teardown() {
        closed = true
        onRenderError = nil
        layer.contents = nil
        timer?.cancel()
        timer = nil
        renderQueue.sync {
            stopped = true
            if let context = renderContext {
                mpv_render_context_free(context)
                renderContext = nil
            }
            pixels?.deallocate()
            pixels = nil
            capacity = 0
        }
    }
}
