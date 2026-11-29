import Foundation

/// Session-only A–B repeat. Invalid/unknown-duration positions are rejected.
/// The end stays inside the resource so it does not compete with natural EOF.
struct PlaybackSegment: Equatable {
    private(set) var start: Double?
    private(set) var end: Double?

    var range: ClosedRange<Double>? {
        guard let start, let end else { return nil }
        return start...end
    }

    mutating func markA(_ position: Double, duration: Double) -> Bool {
        guard position.isFinite, duration.isFinite, duration >= 1,
              position >= 0, position <= duration - 1 else { return false }
        start = position
        end = nil
        return true
    }

    mutating func markB(_ position: Double, duration: Double) -> Bool {
        guard let start, position.isFinite, duration.isFinite,
              position >= start + 0.5, position <= duration - 0.25 else { return false }
        end = position
        return true
    }

    func shouldLoop(position: Double, playing: Bool, seeking: Bool) -> Bool {
        guard let end, playing, !seeking, position.isFinite else { return false }
        return position >= end
    }

    mutating func clear() { start = nil; end = nil }
}
