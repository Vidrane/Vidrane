import Foundation
import CoreMedia

/// Media-time model for the sample-buffer surface. Values come from libmpv's
/// observed timeline, not from frame delivery timestamps. This is an
/// estimated position, not the exact decoded frame PTS.
public struct MPVSampleTimeline: Equatable {
    public let position: Double
    public let duration: Double?
    public let rate: Double
    public let seeking: Bool

    public init?(position: Double, duration: Double?, rate: Double, seeking: Bool) {
        guard position.isFinite, position >= 0, position < Double(Int64.max / 1_000_000) else { return nil }
        let length = duration.flatMap { $0.isFinite && $0 > 0 && $0 < Double(Int64.max / 1_000_000) ? $0 : nil }
        self.duration = length
        self.position = length.map { min(position, $0) } ?? position
        self.rate = seeking ? 0 : (rate.isFinite ? min(4, max(0, rate)) : 0)
        self.seeking = seeking
    }
}

/// Called only by the main-thread output. Immediate samples still use
/// libmpv's presentation timing. This timebase is for the media timeline
/// and a future AVKit playback delegate, not an independent A/V scheduler.
final class MPVSampleClock {
    let timebase: CMTimebase
    private(set) var timeline: MPVSampleTimeline?

    init?() {
        var result: CMTimebase?
        guard CMTimebaseCreateWithSourceClock(allocator: kCFAllocatorDefault,
            sourceClock: CMClockGetHostTimeClock(), timebaseOut: &result) == noErr,
            let result else { return nil }
        timebase = result
        CMTimebaseSetTime(result, time: .zero)
        CMTimebaseSetRate(result, rate: 0)
    }

    /// True when queued frames from the preceding timeline should be
    /// flushed (seek start/end or a substantial position discontinuity).
    @discardableResult
    func update(_ next: MPVSampleTimeline) -> Bool {
        let old = timeline
        let current = CMTimebaseGetTime(timebase).seconds
        let discontinuity = old == nil || old?.seeking != next.seeking ||
            !current.isFinite || abs(current - next.position) > 0.75
        // Re-anchor periodically against libmpv's audio/master clock.
        // No call to libmpv is made from the render queue.
        CMTimebaseSetRateAndAnchorTime(timebase, rate: next.rate,
            anchorTime: CMTime(seconds: next.position, preferredTimescale: 600),
            immediateSourceTime: CMClockGetTime(CMClockGetHostTimeClock()))
        timeline = next
        return discontinuity
    }

    var presentationSeconds: Double? {
        guard let timeline, !timeline.seeking else { return nil }
        let current = CMTimebaseGetTime(timebase).seconds
        guard current.isFinite else { return nil }
        return min(timeline.duration ?? Double(Int64.max / 1_000_000) - 1, max(0, current))
    }

    func stop() { CMTimebaseSetRate(timebase, rate: 0); timeline = nil }
}
