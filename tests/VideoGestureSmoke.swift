import Foundation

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
        print("Gesture direction, bounded seek, viewport zoom and pan checks passed")
    }
}
