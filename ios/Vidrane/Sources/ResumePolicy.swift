import Foundation

enum ResumeMode: String, CaseIterable, Identifiable {
    case automatic, ask, never

    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: return "Автоматически"
        case .ask: return "Спрашивать"
        case .never: return "Начинать сначала"
        }
    }

    static func resolved(_ stored: String, legacyEnabled: Bool) -> Self {
        Self(rawValue: stored) ?? (legacyEnabled ? .automatic : .never)
    }
}

enum ResumeDecision: Equatable {
    case start(Double)
    case ask(Double)
}

enum ResumePolicy {
    // WatchHistory applies duration and finished rules; handoffs are independent.
    static func decide(mode: ResumeMode, checkpoint: Double?) -> ResumeDecision {
        guard mode != .never, let checkpoint,
              checkpoint.isFinite, checkpoint > 0 else { return .start(0) }
        return mode == .ask ? .ask(checkpoint) : .start(checkpoint)
    }
}
