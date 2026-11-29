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

enum PlaybackTrackChoice: Equatable {
    case unchanged
    case off
    case metadata(name: String?, language: String?)

    init(track: PlaybackTrack) {
        self = .metadata(name: track.name, language: track.language)
    }
}

struct PlaybackTrackPreferences: Equatable {
    var audio: PlaybackTrackChoice = .unchanged
    var subtitle: PlaybackTrackChoice = .unchanged
}

enum PlaybackTrackMatcher {
    private static func normalized(_ text: String?) -> String? {
        guard let text else { return nil }
        let result = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return result.isEmpty ? nil : result
    }

    private static func language(_ value: String?) -> String? {
        guard let raw = normalized(value), raw != "und", raw != "unknown" else { return nil }
        let code = raw.replacingOccurrences(of: "_", with: "-").split(separator: "-").first.map(String.init) ?? raw
        // Common ISO 639-2 aliases. Unknown languages retain their code.
        let aliases = ["eng":"en", "jpn":"ja", "rus":"ru", "deu":"de", "ger":"de",
                       "fra":"fr", "fre":"fr", "spa":"es", "zho":"zh", "chi":"zh",
                       "kor":"ko", "por":"pt", "ita":"it", "ara":"ar", "ukr":"uk"]
        return aliases[code] ?? code
    }

    static func match(_ choice: PlaybackTrackChoice, kind: PlaybackTrackKind,
                      in tracks: [PlaybackTrack]) -> PlaybackTrack? {
        guard case .metadata(let name, let lang) = choice else { return nil }
        let wantedName = normalized(name)
        let wantedLanguage = language(lang)
        let candidates = tracks.filter { $0.kind == kind }
        // A label alone must not override contradictory language metadata.
        if let wantedName {
            let named = candidates.filter {
                normalized($0.name) == wantedName &&
                    (wantedLanguage == nil || language($0.language) == nil || language($0.language) == wantedLanguage)
            }
            if named.count == 1 { return named[0] }
            if named.count > 1 { return nil }
        }
        if let wantedLanguage {
            let sameLanguage = candidates.filter { language($0.language) == wantedLanguage }
            if sameLanguage.count == 1 { return sameLanguage[0] }
        }
        return nil
    }
}
