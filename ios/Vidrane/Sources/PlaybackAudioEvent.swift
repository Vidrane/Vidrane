import AVFoundation
import Foundation

enum PlaybackAudioEvent {
    case began
    case ended(shouldResume: Bool)
    case outputRemoved

    init?(interruption notification: Notification) {
        guard let number = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber,
              let type = AVAudioSession.InterruptionType(rawValue: number.uintValue) else { return nil }
        switch type {
        case .began: self = .began
        case .ended:
            let raw = (notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? NSNumber)?.uintValue ?? 0
            self = .ended(shouldResume: AVAudioSession.InterruptionOptions(rawValue: raw).contains(.shouldResume))
        @unknown default: return nil
        }
    }

    init?(routeChange notification: Notification) {
        guard let number = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? NSNumber,
              AVAudioSession.RouteChangeReason(rawValue: number.uintValue) == .oldDeviceUnavailable else { return nil }
        self = .outputRemoved
    }
}
