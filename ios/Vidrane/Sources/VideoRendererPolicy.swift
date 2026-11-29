import Foundation

enum MPVRendererPreference: String, CaseIterable, Identifiable {
    case automatic, openGL, software, metal
    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: return "Автоматически"
        case .openGL: return "OpenGL ES"
        case .software: return "Software (CPU, экспериментальный)"
        case .metal: return "Metal (CPU-кадры, экспериментальный)"
        }
    }
    static func resolve(_ stored: String?) -> Self {
        stored.flatMap(Self.init(rawValue:)) ?? .automatic
    }
    var candidates: [MPVRendererBackend] {
        switch self {
        case .automatic: return [.openGL, .software]
        case .openGL: return [.openGL]
        case .software: return [.software]
        case .metal: return [.metal]
        }
    }
}

enum MPVRendererBackend: String, Equatable {
    case openGL, software, metal
    var title: String {
        switch self {
        case .openGL: return "OpenGL ES"
        case .software: return "Software (CPU)"
        case .metal: return "Metal (CPU → GPU)"
        }
    }
    func hardwareOption(preference: String?) -> String {
        self != .openGL || preference == "software" ? "no" : "videotoolbox"
    }
}
