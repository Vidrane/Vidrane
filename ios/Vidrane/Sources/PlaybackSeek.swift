import Foundation

/// Pending seeks suppress old decoder samples and persistent checkpoints.
/// Native completion uses a token; mpv uses observed seeking/restart plus
/// position proximity because its event API has no per-command token.
struct PlaybackSeek {
    struct Pending: Equatable {
        let id: UUID
        let target: Double
        let began: TimeInterval
        var sawSeeking = false
        var sawRestart = false
    }

    private(set) var pending: Pending?
    private(set) var failed = false
    private(set) var failedTarget: Double?

    mutating func begin(_ seconds: Double, duration: Double, now: TimeInterval) -> Pending? {
        guard seconds.isFinite, now.isFinite else { return nil }
        let target = max(0, duration.isFinite && duration > 0 ? min(seconds, duration) : seconds)
        let item = Pending(id: UUID(), target: target, began: now)
        pending = item
        failed = false
        failedTarget = nil
        return item
    }

    mutating func complete(_ id: UUID, succeeded: Bool) -> Bool {
        guard let item = pending, item.id == id else { return false }
        pending = nil
        failed = !succeeded
        failedTarget = succeeded ? nil : item.target
        return true
    }

    mutating func markSeeking() {
        pending?.sawSeeking = true
    }

    mutating func markRestart() {
        if pending?.sawSeeking == true { pending?.sawRestart = true }
    }

    mutating func observe(position: Double?, seeking: Bool?, now: TimeInterval) {
        guard var item = pending else { return }
        if seeking == true {
            item.sawSeeking = true
            pending = item
        }
        if seeking == false, item.sawSeeking || item.sawRestart,
           let position, position.isFinite, abs(position - item.target) <= 1.5 {
            _ = complete(item.id, succeeded: true)
        } else if now - item.began >= 15 {
            _ = complete(item.id, succeeded: false)
        }
    }

    /// Only an explicit user decision may release the checkpoint guard
    /// after a failure; a stale completion must never do so.
    mutating func acceptCurrent(position: Double?, seeking: Bool?) -> Bool {
        guard failed, pending == nil, seeking == false,
              let position, position.isFinite, position >= 0 else { return false }
        failed = false
        failedTarget = nil
        return true
    }

    mutating func cancel() { pending = nil; failed = false; failedTarget = nil }
    var permitsCheckpoint: Bool { pending == nil && !failed }
}
