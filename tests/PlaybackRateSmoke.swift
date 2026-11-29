import Foundation

@main
struct PlaybackRateSmoke {
    static func main() {
        precondition(PlaybackRatePolicy.requested(4) == 4)
        precondition(PlaybackRatePolicy.boosted(base: 1.25, target: 2) == 2)
        precondition(PlaybackRatePolicy.boosted(base: 3, target: 2) == 3)
        precondition(PlaybackRatePolicy.boosted(base: 1, target: 100) == 4)
        precondition(PlaybackRatePolicy.requested(50) == 4)
        precondition(PlaybackRatePolicy.requested(.nan) == 1)
        precondition(PlaybackRatePolicy.requested(0.1) == 0.5)
        precondition(PlaybackRatePolicy.native(4, ready: false, slow: true, fast: true) == 1)
        precondition(PlaybackRatePolicy.native(4, ready: true, slow: true, fast: false) == 2)
        precondition(PlaybackRatePolicy.native(4, ready: true, slow: true, fast: true) == 4)
        precondition(PlaybackRatePolicy.native(0.5, ready: true, slow: false, fast: true) == 1)
        precondition(PlaybackRatePolicy.native(1.5, ready: true, slow: false, fast: false) == 1.5)
        var policy = AudioInterruptionPolicy()
        precondition(policy.begin(wasPlaying: true))
        precondition(!policy.begin(wasPlaying: false))
        precondition(policy.end(systemAllowsResume: true))
        precondition(!policy.end(systemAllowsResume: true))
        precondition(policy.begin(wasPlaying: false))
        precondition(!policy.end(systemAllowsResume: true))
        precondition(policy.begin(wasPlaying: true))
        policy.userPaused()
        precondition(!policy.end(systemAllowsResume: true))
        precondition(policy.begin(wasPlaying: true))
        precondition(!policy.end(systemAllowsResume: false))
        print("Playback rates and interruption intent passed")
    }
}
