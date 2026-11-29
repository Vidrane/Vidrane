import Foundation

enum SeekPreviewPolicy {
    static let cacheLimit = 24
    static let debounceNanoseconds: UInt64 = 160_000_000

    /// One-second buckets bound cache growth and avoid seeking at every pixel.
    static func key(position: Double, duration: Double) -> Int? {
        guard position.isFinite, duration.isFinite, duration > 0,
              position >= 0, position <= duration,
              duration < Double(Int.max / 2) else { return nil }
        return Int(min(position, max(0, duration - 0.1)).rounded(.down))
    }
}
