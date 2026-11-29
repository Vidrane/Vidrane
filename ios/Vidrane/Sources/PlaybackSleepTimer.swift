import Foundation

struct PlaybackSleepTimer: Equatable {
    private(set) var deadline: TimeInterval?
    private(set) var expired = false
    static let minutes = [5, 10, 15, 30, 45, 60, 90, 120]

    mutating func schedule(minutes: Int, now: TimeInterval) -> Bool {
        guard Self.minutes.contains(minutes), now.isFinite, now >= 0,
              (now + Double(minutes * 60)).isFinite else { return false }
        deadline = now + Double(minutes * 60)
        expired = false
        return true
    }

    mutating func poll(now: TimeInterval) -> Bool {
        guard let deadline, now.isFinite, now >= deadline else { return false }
        self.deadline = nil
        expired = true
        return true
    }

    func remaining(now: TimeInterval) -> Int? {
        guard let deadline, now.isFinite else { return nil }
        return Int(min(7200, max(0, ceil(deadline - now))))
    }

    mutating func cancel() { deadline = nil; expired = false }
}
