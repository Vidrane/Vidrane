import Foundation

enum MPVRendererPreference: String, CaseIterable, Identifiable {
    case automatic, openGL, software, metal, sampleBuffer
    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: return "Автоматически"
        case .openGL: return "OpenGL ES"
        case .software: return "Software (CPU, экспериментальный)"
        case .metal: return "Metal (CPU-кадры, экспериментальный)"
        case .sampleBuffer: return "AVSampleBuffer (экспериментальный)"
        }
    }
    static func resolve(_ stored: String?) -> Self {
        stored.flatMap(Self.init(rawValue:)) ?? .automatic
    }
    func runtimeFallback(from backend: MPVRendererBackend?) -> Self? {
        // Only the automatic preference permits a runtime fallback.
        // A failed software pipeline is not retried through another CPU view.
        self == .automatic && backend == .openGL ? .software : nil
    }

    var candidates: [MPVRendererBackend] {
        switch self {
        case .automatic: return [.openGL, .software]
        case .openGL: return [.openGL]
        case .software: return [.software]
        case .metal: return [.metal]
        case .sampleBuffer: return [.sampleBuffer]
        }
    }
}

enum MPVRendererBackend: String, Equatable {
    case openGL, software, metal, sampleBuffer
    var title: String {
        switch self {
        case .openGL: return "OpenGL ES"
        case .software: return "Software (CPU)"
        case .metal: return "Metal (CPU → GPU)"
        case .sampleBuffer: return "AVSampleBufferDisplayLayer"
        }
    }
    func hardwareOption(preference: String?) -> String {
        self != .openGL || preference == "software" ? "no" : "videotoolbox"
    }
}

struct VideoPerformanceMetrics: Equatable {
    let sourceFPS: Double?
    let estimatedFPS: Double?
    let droppedOutputFrames: Double?
    let droppedDecoderFrames: Double?
    let avSyncSeconds: Double?

    init(sourceFPS: Double? = nil, estimatedFPS: Double? = nil,
         droppedOutputFrames: Double? = nil, droppedDecoderFrames: Double? = nil,
         avSyncSeconds: Double? = nil) {
        func nonnegative(_ value: Double?) -> Double? {
            value.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        }
        self.sourceFPS = nonnegative(sourceFPS)
        self.estimatedFPS = nonnegative(estimatedFPS)
        self.droppedOutputFrames = nonnegative(droppedOutputFrames)
        self.droppedDecoderFrames = nonnegative(droppedDecoderFrames)
        self.avSyncSeconds = avSyncSeconds.flatMap { $0.isFinite ? $0 : nil }
    }
}
