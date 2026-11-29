import Foundation

enum MPVRendererPreference: String, CaseIterable, Identifiable {
    case automatic, openGL, software
    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: return "Автоматически"
        case .openGL: return "OpenGL ES"
        case .software: return "Software (CPU, экспериментальный)"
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
        }
    }
}

enum MPVRendererBackend: String, Equatable {
    case openGL, software
    var title: String { self == .openGL ? "OpenGL ES" : "Software (CPU)" }
    func hardwareOption(preference: String?) -> String {
        self == .software || preference == "software" ? "no" : "videotoolbox"
    }
}
