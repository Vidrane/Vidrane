import Foundation

enum PlaybackControlsPolicy {
    static func shouldHide(timeout: Double, lastActivity: Double, now: Double,
                           visible: Bool, playing: Bool, scrubbing: Bool, locked: Bool) -> Bool {
        guard timeout.isFinite, timeout > 0, lastActivity.isFinite, now.isFinite,
              visible, playing, !scrubbing, !locked else { return false }
        return now - lastActivity >= timeout
    }
}
