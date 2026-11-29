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
        print("Gesture direction, dead zone, disabled actions, levels and bounded seek passed")
    }
}
