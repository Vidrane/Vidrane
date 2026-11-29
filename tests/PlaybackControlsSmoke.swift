import Foundation

@main
struct PlaybackControlsSmoke {
    static func main() {
        func hide(_ timeout: Double = 5, _ now: Double = 15, playing: Bool = true,
                  visible: Bool = true, scrubbing: Bool = false, locked: Bool = false) -> Bool {
            PlaybackControlsPolicy.shouldHide(timeout: timeout, lastActivity: 10, now: now,
                visible: visible, playing: playing, scrubbing: scrubbing, locked: locked)
        }
        precondition(hide())
        precondition(!hide(5, 14.99))
        precondition(!hide(0))
        precondition(!hide(.nan))
        precondition(!hide(playing: false))
        precondition(!hide(visible: false))
        precondition(!hide(scrubbing: true))
        precondition(!hide(locked: true))
        print("Player control timeout, pause, scrub and lock guards passed")
    }
}
