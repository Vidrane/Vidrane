import Foundation
import CoreMedia

@main
struct SampleClockSmoke {
    static func main() {
        precondition(MPVSampleTimeline(position: .nan, duration: 30, rate: 1, seeking: false) == nil)
        let bounded = MPVSampleTimeline(position: 99, duration: 30, rate: 9, seeking: false)!
        precondition(bounded.position == 30 && bounded.rate == 4)
        let paused = MPVSampleTimeline(position: 10, duration: 30, rate: 0, seeking: false)!
        guard let clock = MPVSampleClock() else { fatalError("CoreMedia timebase unavailable") }
        precondition(clock.update(paused))
        precondition(abs(clock.presentationSeconds! - 10) < 0.01)
        precondition(CMTimebaseGetRate(clock.timebase) == 0)
        precondition(!clock.update(paused))
        let seeking = MPVSampleTimeline(position: 10, duration: 30, rate: 2, seeking: true)!
        precondition(seeking.rate == 0 && clock.update(seeking))
        precondition(clock.presentationSeconds == nil)
        let resumed = MPVSampleTimeline(position: 20, duration: 30, rate: 1.5, seeking: false)!
        precondition(clock.update(resumed))
        precondition(CMTimebaseGetRate(clock.timebase) == 1.5)
        precondition(abs(clock.presentationSeconds! - 20) < 0.1)
        clock.stop()
        precondition(clock.presentationSeconds == nil && CMTimebaseGetRate(clock.timebase) == 0)
        print("CoreMedia media-time anchor, pause, seek flush and rate restoration passed")
    }
}
