import Foundation

enum VideoGestureAction: Equatable {
    case seek, brightness, volume
}

enum VideoGesturePolicy {
    static func action(dx: Double, dy: Double, startX: Double, width: Double,
                       allowsSeek: Bool, allowsBrightness: Bool, allowsVolume: Bool) -> VideoGestureAction? {
        guard dx.isFinite, dy.isFinite, startX.isFinite, width.isFinite, width > 0,
              max(abs(dx), abs(dy)) >= 12 else { return nil }
        if abs(dx) >= abs(dy) * 1.25 {
            return allowsSeek ? .seek : nil
        }
        if abs(dy) >= abs(dx) * 1.25 {
            if startX < width / 2 { return allowsBrightness ? .brightness : nil }
            return allowsVolume ? .volume : nil
        }
        return nil
    }

    static func level(_ initial: Double, dy: Double, height: Double) -> Double {
        guard initial.isFinite, dy.isFinite, height.isFinite, height > 0 else { return 0 }
        return min(1, max(0, initial - dy / height))
    }

    static func position(_ initial: Double, dx: Double, width: Double, duration: Double) -> Double {
        guard initial.isFinite, dx.isFinite, width.isFinite, width > 0,
              duration.isFinite, duration > 0 else { return 0 }
        // One full screen swipe moves at most two minutes (or 25% for short clips).
        let span = min(120, duration / 4)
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
