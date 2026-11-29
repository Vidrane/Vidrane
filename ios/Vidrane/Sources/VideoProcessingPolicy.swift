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

enum VideoProfileSlot: String, CaseIterable, Identifiable {
    case a, b, c
    var id: String { rawValue }
    var title: String { "Профиль " + rawValue.uppercased() }
}

struct VideoColorProfile: Codable, Equatable {
    private let values: [String: Double]

    init(adjustments: [VideoAdjustment: Double]) {
        values = Dictionary(uniqueKeysWithValues: adjustments.compactMap { key, value in
            value.isFinite ? (key.rawValue, VideoAdjustment.bounded(value)) : nil
        })
    }

    var adjustments: [VideoAdjustment: Double] {
        Dictionary(uniqueKeysWithValues: values.compactMap { key, value in
            guard let adjustment = VideoAdjustment(rawValue: key), value.isFinite else { return nil }
            return (adjustment, VideoAdjustment.bounded(value))
        })
    }
}

enum VideoColorProfileStore {
    private static let prefix = "videoColorProfile.v1."

    static func load(_ slot: VideoProfileSlot, defaults: UserDefaults = .standard) -> VideoColorProfile? {
        guard let data = defaults.data(forKey: prefix + slot.rawValue),
              data.count <= 4096,
              let profile = try? JSONDecoder().decode(VideoColorProfile.self, from: data),
              !profile.adjustments.isEmpty else { return nil }
        return profile
    }

    @discardableResult
    static func save(_ profile: VideoColorProfile, to slot: VideoProfileSlot,
                     defaults: UserDefaults = .standard) -> Bool {
        guard !profile.adjustments.isEmpty,
              let data = try? JSONEncoder().encode(profile), data.count <= 4096 else { return false }
        defaults.set(data, forKey: prefix + slot.rawValue)
        return true
    }

    static func remove(_ slot: VideoProfileSlot, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: prefix + slot.rawValue)
    }
}

enum VideoToneMapping: String, CaseIterable, Identifiable {
    case auto, clip, mobius, reinhard, hable, bt2390 = "bt.2390"
    var id: String { rawValue }
    var title: String { self == .auto ? "Автоматически" : rawValue }
}

enum VideoTargetPrimaries: String, CaseIterable, Identifiable {
    case auto, bt709 = "bt.709", bt2020 = "bt.2020", bt601625 = "bt.601-625", bt601525 = "bt.601-525"
    var id: String { rawValue }
    var title: String { self == .auto ? "Автоматически" : rawValue }
}
