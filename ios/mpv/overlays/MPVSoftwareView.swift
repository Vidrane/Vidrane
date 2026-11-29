// Vidrane additive overlay for the pinned MPVKit package.
// Uses the public software render API, not OpenGL or a second decoder.
import UIKit
import CoreGraphics
import CoreVideo
import CMPV

public enum MPVPixelOutput {
    case coreAnimation, metal, sampleBuffer
}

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
    private let pool = MPVPixelFramePool()
    private let output: MPVPixelOutput
    private var metal: MPVMetalOutput?
    private var sampleOutput: MPVSampleBufferOutput?
    private var consecutiveBufferFailures = 0
    private let delivery = DispatchSemaphore(value: 1)
    // Main-thread-only display lifetime.
    private var closed = false
    public var onRenderError: ((Int32) -> Void)?

    public init(core: MPVCore, output: MPVPixelOutput = .coreAnimation) {
        self.core = core
        self.output = output
        super.init(frame: .zero)
        backgroundColor = .black
        layer.contentsGravity = .resize
        isUserInteractionEnabled = false
    }

    public required init?(coder: NSCoder) { fatalError("init(core:) required") }

    public func attachRenderContext() throws {
        guard !closed, let handle = core?.handle else { throw MPVError(-1) }
        if output == .metal {
            guard let surface = MPVMetalOutput(surfaceFrame: bounds) else { throw MPVError(-1) }
            metal = surface
            addSubview(surface)
        } else if output == .sampleBuffer {
            let surface = MPVSampleBufferOutput(frame: bounds)
            sampleOutput = surface
            addSubview(surface)
        }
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
        metal?.frame = bounds
        sampleOutput?.frame = bounds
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
        guard let buffer = pool.next(width: width, height: height),
              CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else {
            // Backpressure is normal for an occasional frame, but report
            // persistent allocation failure instead of leaving a black view.
            consecutiveBufferFailures += 1
            if consecutiveBufferFailures >= 90 {
                stopped = true
                DispatchQueue.main.async { [weak self] in
                    guard let self, !self.closed else { return }
                    self.onRenderError?(-1)
                }
            }
            return
        }
        consecutiveBufferFailures = 0
        var locked = true
        defer { if locked { CVPixelBufferUnlockBaseAddress(buffer, []) } }
        guard let pixels = CVPixelBufferGetBaseAddress(buffer) else { return }
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        guard stride >= width * 4, stride % 4 == 0,
              Int(bitPattern: pixels) % 4 == 0 else { return }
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
        MPVPixelFrame.makeOpaque(base: pixels, width: width, height: height, stride: stride)
        CVPixelBufferUnlockBaseAddress(buffer, [])
        locked = false
        let frame = MPVPixelFrame(buffer: buffer, hostTime: ProcessInfo.processInfo.systemUptime)
        handedOff = true
        let gate = delivery
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.closed else { gate.signal(); return }
            if let metal = self.metal {
                metal.present(frame) { [weak self] ok in
                    gate.signal()
                    if !ok {
                        DispatchQueue.main.async {
                            guard let self, !self.closed else { return }
                            self.onRenderError?(-1)
                        }
                    }
                }
            } else if let output = self.sampleOutput {
                let ok = output.present(frame)
                gate.signal()
                if !ok { self.onRenderError?(-1) }
            } else {
                self.layer.contents = frame.makeImage()
                gate.signal()
            }
        }
    }

    public func teardown() {
        closed = true
        onRenderError = nil
        layer.contents = nil
        metal?.removeFromSuperview()
        metal = nil
        sampleOutput?.teardown()
        sampleOutput?.removeFromSuperview()
        sampleOutput = nil
        timer?.cancel()
        timer = nil
        renderQueue.sync {
            stopped = true
            if let context = renderContext {
                mpv_render_context_free(context)
                renderContext = nil
            }
            pool.clear()
        }
    }
}
