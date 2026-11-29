import Foundation

enum PlaybackRatePolicy {
    static let choices: [Double] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3, 3.5, 4]

    static func requested(_ value: Double) -> Double {
        value.isFinite && value > 0 ? min(4, max(0.5, value)) : 1
    }

    static func boosted(base: Double, target: Double) -> Double {
        max(requested(base), requested(target))
    }

    // AVPlayerItem supports 1...2 on ready media; rates outside this
    // interval require the corresponding capability.
    static func native(_ value: Double, ready: Bool, slow: Bool, fast: Bool) -> Double {
        let rate = requested(value)
        guard ready else { return 1 }
        if rate < 1 && !slow { return 1 }
        if rate > 2 && !fast { return 2 }
        return rate
    }
}

struct AudioInterruptionPolicy {
    private(set) var interrupted = false
    private var resumeIntent = false

    mutating func begin(wasPlaying: Bool) -> Bool {
        guard !interrupted else { return false }
        interrupted = true
        resumeIntent = wasPlaying
        return true
    }

    mutating func userPaused() { resumeIntent = false }

    mutating func end(systemAllowsResume: Bool) -> Bool {
        guard interrupted else { return false }
        let result = resumeIntent && systemAllowsResume
        interrupted = false
        resumeIntent = false
        return result
    }
}
