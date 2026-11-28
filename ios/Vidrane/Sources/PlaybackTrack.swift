import Foundation

enum PlaybackTrackKind: String, Hashable {
    case video, audio, subtitle

    var title: String {
        switch self {
        case .video: return "Видео"
        case .audio: return "Аудио"
        case .subtitle: return "Субтитры"
        }
    }
}

/// Decoder-local identifiers are namespaced by type. An ID from one
/// backend or generation must never be used to command another.
struct PlaybackTrack: Identifiable, Equatable {
    let kind: PlaybackTrackKind
    let backendID: String
    let name: String?
    let language: String?
    let codec: String?
    let selected: Bool

    var id: String { kind.rawValue + ":" + backendID }

    var title: String {
        func clean(_ value: String?) -> String? {
            guard let value else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        let title = clean(name) ?? clean(language) ?? kind.title + " " + backendID
        if let codec = clean(codec) { return title + " · " + codec }
        return title
    }
}
