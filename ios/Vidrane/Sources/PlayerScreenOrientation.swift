import SwiftUI
import UIKit

enum PlayerScreenOrientation: String, CaseIterable, Identifiable {
    case automatic, portrait, landscape
    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: return "Автоматически"
        case .portrait: return "Вертикально"
        case .landscape: return "Горизонтально"
        }
    }
    var mask: UIInterfaceOrientationMask {
        switch self {
        case .automatic: return [.portrait, .landscapeLeft, .landscapeRight]
        case .portrait: return .portrait
        case .landscape: return .landscape
        }
    }
}

@MainActor
final class VidraneOrientationDelegate: NSObject, UIApplicationDelegate {
    static var allowed = PlayerScreenOrientation.automatic.mask

    func application(_ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.allowed
    }

    static func apply(_ mode: PlayerScreenOrientation, onError: @escaping () -> Void = {}) {
        allowed = mode.mask
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else { return }
        let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController
        root?.setNeedsUpdateOfSupportedInterfaceOrientations()
        var top = root
        while let presented = top?.presentedViewController { top = presented }
        top?.setNeedsUpdateOfSupportedInterfaceOrientations()
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mode.mask)) { _ in
            Task { @MainActor in onError() }
        }
    }
}
