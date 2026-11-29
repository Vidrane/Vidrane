import Foundation

enum PlaybackRepeat: String, CaseIterable {
    case none, one, all

    var title: String {
        switch self {
        case .none: return "Без повтора"
        case .one: return "Повтор одного"
        case .all: return "Повтор всех"
        }
    }
}

enum PlaybackQueueStep: Equatable {
    case previous, next, ended
}

/// One immutable list of item indices, a traversal permutation and cursor.
/// A natural EOF and an explicit Next intentionally have different behavior.
struct PlaybackQueueOrder: Equatable {
    let count: Int
    private(set) var order: [Int]
    private(set) var cursor: Int
    private(set) var shuffled = false
    var repeatMode: PlaybackRepeat = .none

    init?(count: Int, start: Int) {
        guard count > 0, (0..<count).contains(start) else { return nil }
        self.count = count
        order = Array(0..<count)
        cursor = start
    }

    var current: Int { order[cursor] }

    mutating func setShuffle(_ enabled: Bool, permutation: [Int]) -> Bool {
        guard enabled != shuffled else { return true }
        let item = current
        if enabled {
            guard permutation.count == count,
                  Set(permutation) == Set(0..<count) else { return false }
            // Keep the current item and put every other item exactly once
            // after it. Disabling shuffle restores original list order.
            order = [item] + permutation.filter { $0 != item }
            cursor = 0
        } else {
            order = Array(0..<count)
            cursor = item
        }
        shuffled = enabled
        return true
    }

    func destination(_ step: PlaybackQueueStep) -> Int? {
        switch step {
        case .ended where repeatMode == .one: return cursor
        case .previous:
            if cursor > 0 { return cursor - 1 }
            return repeatMode == .all && count > 1 ? count - 1 : nil
        case .next, .ended:
            if cursor + 1 < count { return cursor + 1 }
            return repeatMode == .all && (count > 1 || step == .ended) ? 0 : nil
        }
    }

    /// Bounded traversal; never visit the same slot twice when Repeat All
    /// wraps, and never silently replace Repeat One with a different item.
    func candidates(_ step: PlaybackQueueStep) -> [Int] {
        var copy = self
        var visited = Set<Int>()
        var result: [Int] = []
        while let index = copy.advance(step), visited.insert(index).inserted {
            if index == current && !(step == .ended && result.isEmpty &&
                (repeatMode == .one || count == 1)) { break }
            result.append(index)
            if step == .ended && repeatMode == .one { break }
        }
        return result
    }

    mutating func select(_ index: Int) -> Bool {
        guard let position = order.firstIndex(of: index) else { return false }
        cursor = position
        return true
    }

    mutating func advance(_ step: PlaybackQueueStep) -> Int? {
        guard let target = destination(step) else { return nil }
        cursor = target
        return current
    }
}
