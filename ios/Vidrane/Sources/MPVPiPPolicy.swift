import Foundation

enum MPVPiPPhase: Equatable {
    case idle, starting, active, stopping
    var busy: Bool { self != .idle }
    var permitsBackgroundFrames: Bool { self == .starting || self == .active }
}

enum MPVPiPPolicy {
    static func canStart(duration: Double, hasVideo: Bool, ready: Bool, seeking: Bool,
                         seekable: Bool) -> Bool {
        duration.isFinite && duration > 0 && duration < Double(Int64.max / 600)
            && hasVideo && ready && !seeking && seekable
    }

    static func skipTarget(position: Double, interval: Double, duration: Double) -> Double? {
        guard position.isFinite, position >= 0, interval.isFinite, duration.isFinite,
              duration > 0, position <= duration, (position + interval).isFinite else { return nil }
        return max(0, min(duration, position + interval))
    }
}
