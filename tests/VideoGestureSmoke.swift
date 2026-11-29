import Foundation
import CoreGraphics

@main
struct VideoGestureSmoke {
    static func main() {
        func classify(_ x: Double, _ y: Double, _ start: Double, seek: Bool = true) -> VideoGestureAction? {
            VideoGesturePolicy.action(dx: x, dy: y, startX: start, width: 400,
                allowsSeek: seek, allowsBrightness: true, allowsVolume: true)
        }
        precondition(classify(3, 2, 20) == nil)
        precondition(classify(30, 29, 20) == nil)
        precondition(classify(50, 10, 20) == .seek)
        precondition(classify(50, 10, 20, seek: false) == nil)
        precondition(classify(3, -40, 20) == .brightness)
        precondition(classify(3, -40, 300) == .volume)
        precondition(classify(.nan, 40, 300) == nil)
        precondition(VideoGesturePolicy.level(0.5, dy: -100, height: 200) == 1)
        precondition(VideoGesturePolicy.level(0.5, dy: 200, height: 200) == 0)
        precondition(VideoGesturePolicy.position(100, dx: 400, width: 400, duration: 1000) == 220)
        precondition(VideoGesturePolicy.position(3, dx: -400, width: 400, duration: 40) == 0)
        precondition(VideoGesturePolicy.position(39, dx: 400, width: 400, duration: 40) == 40)
        precondition(VideoViewportPolicy.zoom(0.5) == 1)
        precondition(VideoViewportPolicy.zoom(10) == 4)
        precondition(VideoViewportPolicy.zoom(.nan) == 1)
        precondition(VideoViewportPolicy.offset(500, dimension: 400, zoom: 2) == 200)
        precondition(VideoViewportPolicy.offset(-500, dimension: 400, zoom: 2) == -200)
        precondition(VideoViewportPolicy.offset(30, dimension: 400, zoom: 1) == 0)
        precondition(VideoViewportPolicy.offset(30, dimension: 0, zoom: 4) == 0)
        var orientation = VideoOrientation()
        let square = VideoGeometry.frame(width: 400, height: 200, scaling: .square, orientation: orientation)
        precondition(square == CGSize(width: 200, height: 200))
        let wide = VideoGeometry.frame(width: 400, height: 200, scaling: .sixteenNine, orientation: orientation)
        precondition(abs(wide.width / wide.height - 16.0 / 9) < 0.0001)
        orientation.rotate(-1)
        precondition(orientation.swapsAxes && orientation.degrees == 270)
        let rotated = VideoGeometry.frame(width: 400, height: 200, scaling: .fit, orientation: orientation)
        precondition(rotated == CGSize(width: 200, height: 400))
        orientation.rotate(1)
        precondition(orientation == VideoOrientation())
        let original = VideoGeometry.frame(width: 400, height: 200, scaling: .original,
            orientation: orientation, sourceWidth: 320, sourceHeight: 180, screenScale: 2)
        precondition(original == CGSize(width: 160, height: 90))
        precondition(VideoGeometry.frame(width: .nan, height: 200, scaling: .fit, orientation: orientation) == CGSize(width: 0, height: 0))
        precondition(VideoGesturePolicy.action(dx: 0, dy: 40, startX: 10, width: 400,
            allowsSeek: true, allowsBrightness: true, allowsVolume: true, left: .volume) == .volume)
        precondition(VideoGesturePolicy.action(dx: 0, dy: 40, startX: 300, width: 400,
            allowsSeek: true, allowsBrightness: true, allowsVolume: true, right: .disabled) == nil)
        precondition(VideoGesturePolicy.doubleTap(startX: 10, width: 400, left: .playPause,
            right: .forward, allowsSeek: false) == .playPause)
        precondition(VideoGesturePolicy.doubleTap(startX: 300, width: 400, left: .playPause,
            right: .forward, allowsSeek: false) == .disabled)
        precondition(VideoGesturePolicy.position(100, dx: 400, width: 400, duration: 1000, spanSeconds: 30) == 130)
        var viewport = VideoViewportState(zoom: 3, x: 600, y: -300)
        viewport.clamp(width: 400, height: 200)
        precondition(viewport == VideoViewportState(zoom: 3, x: 400, y: -200))
        viewport.clamp(width: 200, height: 400)
        precondition(viewport == VideoViewportState(zoom: 3, x: 200, y: -200))
        viewport.zoom = .nan
        viewport.clamp(width: 200, height: 400)
        precondition(viewport == VideoViewportState())
        print("Gesture bindings, sensitivity, persistent viewport, aspect ratios and orientation geometry passed")
    }
}
