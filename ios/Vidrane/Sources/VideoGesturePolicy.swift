import Foundation

enum VideoGestureAction: Equatable {
    case seek, brightness, volume
}

enum VerticalGestureBinding: String, CaseIterable, Identifiable {
    case brightness, volume, disabled
    var id: String { rawValue }
    var title: String {
        switch self {
        case .brightness: return "Яркость экрана"
        case .volume: return "Громкость плеера"
        case .disabled: return "Нет действия"
        }
    }
}

enum DoubleTapBinding: String, CaseIterable, Identifiable {
    case backward, forward, playPause, controls, disabled
    var id: String { rawValue }
    var title: String {
        switch self {
        case .backward: return "Назад"
        case .forward: return "Вперёд"
        case .playPause: return "Воспроизведение / пауза"
        case .controls: return "Показать / скрыть управление"
        case .disabled: return "Нет действия"
        }
    }
}

enum VideoGesturePolicy {
    static func doubleTap(startX: Double, width: Double, left: DoubleTapBinding,
                          right: DoubleTapBinding, allowsSeek: Bool) -> DoubleTapBinding {
        guard startX.isFinite, width.isFinite, width > 0,
              startX >= 0, startX <= width else { return .disabled }
        let action = startX < width / 2 ? left : right
        if !allowsSeek && (action == .backward || action == .forward) { return .disabled }
        return action
    }

    static func action(dx: Double, dy: Double, startX: Double, width: Double,
                       allowsSeek: Bool, allowsBrightness: Bool, allowsVolume: Bool,
                       left: VerticalGestureBinding = .brightness,
                       right: VerticalGestureBinding = .volume) -> VideoGestureAction? {
        guard dx.isFinite, dy.isFinite, startX.isFinite, width.isFinite, width > 0,
              max(abs(dx), abs(dy)) >= 12 else { return nil }
        if abs(dx) >= abs(dy) * 1.25 {
            return allowsSeek ? .seek : nil
        }
        if abs(dy) >= abs(dx) * 1.25 {
            switch startX < width / 2 ? left : right {
            case .brightness: return allowsBrightness ? .brightness : nil
            case .volume: return allowsVolume ? .volume : nil
            case .disabled: return nil
            }
        }
        return nil
    }

    static func level(_ initial: Double, dy: Double, height: Double) -> Double {
        guard initial.isFinite, dy.isFinite, height.isFinite, height > 0 else { return 0 }
        return min(1, max(0, initial - dy / height))
    }

    static func position(_ initial: Double, dx: Double, width: Double, duration: Double,
                         spanSeconds: Double = 120) -> Double {
        guard initial.isFinite, dx.isFinite, width.isFinite, width > 0,
              duration.isFinite, duration > 0 else { return 0 }
        // One full screen swipe moves at most two minutes (or 25% for short clips).
        let maximum = spanSeconds.isFinite ? min(600, max(15, spanSeconds)) : 120
        let span = min(maximum, duration / 4)
        return min(duration, max(0, initial + dx / width * span))
    }
}

enum VideoViewportPolicy {
    static func zoom(_ value: Double) -> Double {
        value.isFinite ? min(4, max(1, value)) : 1
    }

    static func offset(_ value: Double, dimension: Double, zoom scale: Double) -> Double {
        guard value.isFinite, dimension.isFinite, dimension > 0 else { return 0 }
        let bound = dimension * (zoom(scale) - 1) / 2
        return min(bound, max(-bound, value))
    }
}

struct VideoViewportState: Equatable {
    var zoom = 1.0
    var x = 0.0
    var y = 0.0

    mutating func clamp(width: Double, height: Double) {
        zoom = VideoViewportPolicy.zoom(zoom)
        x = VideoViewportPolicy.offset(x, dimension: width, zoom: zoom)
        y = VideoViewportPolicy.offset(y, dimension: height, zoom: zoom)
    }
}
