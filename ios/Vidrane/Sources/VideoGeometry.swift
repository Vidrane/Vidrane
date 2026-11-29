import Foundation
import CoreGraphics

enum VideoScaling: String, CaseIterable, Identifiable {
    case fit, fill, original, square, fourThree, sixteenNine, cinema185, cinema235
    var id: String { rawValue }

    var title: String {
        switch self {
        case .fit: return "Вместить"
        case .fill: return "Заполнить"
        case .original: return "Исходный размер (без увеличения)"
        case .square: return "1:1"
        case .fourThree: return "4:3"
        case .sixteenNine: return "16:9"
        case .cinema185: return "1,85:1"
        case .cinema235: return "2,35:1"
        }
    }

    var ratio: Double? {
        switch self {
        case .square: return 1
        case .fourThree: return 4.0 / 3
        case .sixteenNine: return 16.0 / 9
        case .cinema185: return 1.85
        case .cinema235: return 2.35
        default: return nil
        }
    }
}

struct VideoOrientation: Equatable {
    private(set) var quarterTurns = 0
    var mirroredHorizontally = false
    var mirroredVertically = false

    mutating func rotate(_ turns: Int) {
        quarterTurns = ((quarterTurns + turns % 4) % 4 + 4) % 4
    }
    var swapsAxes: Bool { quarterTurns % 2 != 0 }
    var degrees: Double { Double(quarterTurns * 90) }
}

enum VideoGeometry {
    /// Dimensions are in display points. Original mode avoids enlarging the
    /// source above its display-pixel size at the current screen scale.
    static func frame(width: Double, height: Double, scaling: VideoScaling,
                      orientation: VideoOrientation, sourceWidth: Double = 0,
                      sourceHeight: Double = 0, screenScale: Double = 1) -> CGSize {
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return CGSize(width: 0, height: 0) }
        let w = orientation.swapsAxes ? height : width
        let h = orientation.swapsAxes ? width : height
        if let ratio = scaling.ratio {
            return CGSize(width: min(w, h * ratio), height: min(h, w / ratio))
        }
        if scaling == .original, sourceWidth.isFinite, sourceHeight.isFinite,
           screenScale.isFinite, sourceWidth > 0, sourceHeight > 0, screenScale > 0 {
            let factor = min(1 / screenScale, min(w / sourceWidth, h / sourceHeight))
            return CGSize(width: sourceWidth * factor, height: sourceHeight * factor)
        }
        return CGSize(width: w, height: h)
    }
}
