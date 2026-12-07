import Foundation

@main
struct MPVPiPPolicySmoke {
    static func main() {
        precondition(MPVPiPPolicy.canStart(duration: 100, hasVideo: true, ready: true, seeking: false, seekable: true))
        precondition(!MPVPiPPolicy.canStart(duration: 0, hasVideo: true, ready: true, seeking: false, seekable: true))
        precondition(!MPVPiPPolicy.canStart(duration: .infinity, hasVideo: true, ready: true, seeking: false, seekable: true))
        precondition(!MPVPiPPolicy.canStart(duration: 100, hasVideo: false, ready: true, seeking: false, seekable: true))
        precondition(!MPVPiPPolicy.canStart(duration: 100, hasVideo: true, ready: true, seeking: true, seekable: true))
        precondition(!MPVPiPPolicy.canStart(duration: 100, hasVideo: true, ready: true, seeking: false, seekable: false))
        precondition(MPVPiPPolicy.skipTarget(position: 10, interval: -30, duration: 100) == 0)
        precondition(MPVPiPPolicy.skipTarget(position: 90, interval: 30, duration: 100) == 100)
        precondition(MPVPiPPolicy.skipTarget(position: 20, interval: .nan, duration: 100) == nil)
        precondition(MPVPiPPhase.starting.permitsBackgroundFrames && MPVPiPPhase.active.permitsBackgroundFrames)
        precondition(!MPVPiPPhase.stopping.permitsBackgroundFrames && MPVPiPPhase.stopping.busy)
        precondition(!MPVPiPPhase.idle.busy)
        print("PiP eligibility, bounded skipping and foreground lifecycle guards passed")
    }
}
