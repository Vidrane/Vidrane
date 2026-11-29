import Foundation

@main
struct PlaybackSegmentSmoke {
    static func main() {
        var segment = PlaybackSegment()
        precondition(!segment.markB(5, duration: 10))
        precondition(!segment.markA(.nan, duration: 10))
        precondition(!segment.markA(1, duration: .infinity))
        precondition(!segment.markA(9.5, duration: 10))
        precondition(segment.markA(2, duration: 10))
        precondition(!segment.markB(2.1, duration: 10))
        precondition(!segment.markB(10, duration: 10))
        precondition(segment.markB(6, duration: 10))
        precondition(segment.range == 2...6)
        precondition(!segment.shouldLoop(position: 5.9, playing: true, seeking: false))
        precondition(!segment.shouldLoop(position: 6, playing: false, seeking: false))
        precondition(!segment.shouldLoop(position: 6, playing: true, seeking: true))
        precondition(segment.shouldLoop(position: 6, playing: true, seeking: false))
        precondition(segment.markA(3, duration: 10) && segment.range == nil)
        segment.clear()
        precondition(segment.start == nil && segment.end == nil)
        print("A-B repeat interval, EOF margin and seek/paused guards passed")
    }
}
