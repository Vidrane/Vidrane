import Foundation

enum VideoAdjustment: String, CaseIterable, Identifiable {
    case brightness, contrast, saturation, gamma, hue
    var id: String { rawValue }
    var title: String {
        switch self {
        case .brightness: return "Яркость видео"
        case .contrast: return "Контрастность"
        case .saturation: return "Насыщенность"
        case .gamma: return "Гамма"
        case .hue: return "Цветовой тон"
        }
    }
    static func bounded(_ value: Double) -> Double {
        value.isFinite ? min(100, max(-100, value.rounded())) : 0
    }
}

enum VideoSignal: String {
    case pq = "PQ (HDR)"
    case hlg = "HLG (HDR)"
    case sdr = "SDR"
    case unknown = "Не определено"

    static func classify(transfer: String?) -> Self {
        guard let value = transfer?.lowercased() else { return .unknown }
        switch value {
        case "pq", "smpte2084", "smpte_st_2084_pq": return .pq
        case "hlg", "arib-std-b67", "itu_r_2100_hlg": return .hlg
        case "bt.1886", "bt.709", "srgb", "gamma2.2", "gamma2.8", "itu_r_709_2",
             "smpte_240m_1995": return .sdr
        default: return .unknown
        }
    }
}

struct VideoDiagnostics: Equatable {
    var codec: String?
    var pixelFormat: String?
    var matrix: String?
    var primaries: String?
    var transfer: String?
    var hardwareDecoder: String?
    var decoderRequested: String?
    var signal: VideoSignal { .classify(transfer: transfer) }
}
