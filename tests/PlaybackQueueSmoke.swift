import Foundation

@main
struct PlaybackQueueSmoke {
    static func main() {
        precondition(PlaybackQueueOrder(count: 0, start: 0) == nil)
        precondition(PlaybackQueueOrder(count: 3, start: 3) == nil)
        var queue = PlaybackQueueOrder(count: 4, start: 1)!
        precondition(queue.current == 1)
        precondition(queue.advance(.previous) == 0)
        precondition(queue.advance(.previous) == nil)
        precondition(queue.advance(.next) == 1)
        queue.repeatMode = .one
        precondition(queue.advance(.ended) == 1)
        precondition(queue.advance(.next) == 2)
        precondition(queue.advance(.next) == 3)
        precondition(queue.advance(.next) == nil)
        queue.repeatMode = .all
        precondition(queue.advance(.ended) == 0)
        precondition(queue.advance(.previous) == 3)
        precondition(!queue.setShuffle(true, permutation: [0, 0, 1, 2]))
        precondition(queue.current == 3 && !queue.shuffled)
        precondition(queue.setShuffle(true, permutation: [2, 3, 0, 1]))
        precondition(queue.current == 3 && queue.shuffled && queue.order == [3, 2, 0, 1])
        precondition(queue.advance(.ended) == 2)
        precondition(queue.advance(.ended) == 0)
        precondition(queue.advance(.ended) == 1)
        precondition(queue.advance(.ended) == 3)
        precondition(queue.setShuffle(false, permutation: []))
        precondition(queue.current == 3 && queue.order == [0, 1, 2, 3])
        var single = PlaybackQueueOrder(count: 1, start: 0)!
        precondition(single.advance(.ended) == nil)
        single.repeatMode = .one
        precondition(single.advance(.ended) == 0 && single.advance(.next) == nil)
        single.repeatMode = .all
        precondition(single.advance(.ended) == 0 && single.advance(.previous) == nil)
        var bounded = PlaybackQueueOrder(count: 4, start: 2)!
        precondition(bounded.candidates(.next) == [3])
        precondition(bounded.candidates(.previous) == [1, 0])
        bounded.repeatMode = .all
        precondition(bounded.candidates(.next) == [3, 0, 1])
        precondition(bounded.candidates(.previous) == [1, 0, 3])
        bounded.repeatMode = .one
        precondition(bounded.candidates(.ended) == [2])
        precondition(bounded.candidates(.next) == [3])
        precondition(bounded.select(0) && bounded.current == 0)
        precondition(!bounded.select(9))
        precondition(single.candidates(.ended) == [0])
        print("Playback queue ordering, repeat, shuffle, bounded missing-file traversal passed")
    }
}
