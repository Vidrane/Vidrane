import Foundation

@main
struct PlaybackSeekSmoke {
    static func main() {
        var state = PlaybackSeek()
        let first = state.begin(10, duration: 100, now: 1)!
        let second = state.begin(80, duration: 100, now: 2)!
        precondition(!state.complete(first.id, succeeded: true))
        precondition(state.pending == second && !state.permitsCheckpoint)
        state.observe(position: 10, seeking: false, now: 3)
        precondition(state.pending == second)
        state.observe(position: 80, seeking: false, now: 3.1)
        precondition(state.pending == second) // stale nearby sample is not confirmation
        state.observe(position: 80, seeking: true, now: 4)
        precondition(state.pending != nil)
        state.observe(position: 80, seeking: false, now: 5)
        precondition(state.permitsCheckpoint)
        let third = state.begin(999, duration: 100, now: 6)!
        precondition(third.target == 100)
        state.observe(position: nil, seeking: nil, now: 22)
        precondition(state.failed && !state.permitsCheckpoint && state.failedTarget == 100)
        precondition(!state.acceptCurrent(position: 10, seeking: true))
        precondition(!state.acceptCurrent(position: .nan, seeking: false))
        precondition(!state.complete(third.id, succeeded: true))
        precondition(state.acceptCurrent(position: 10, seeking: false))
        precondition(state.permitsCheckpoint && state.failedTarget == nil)
        let fourth = state.begin(0, duration: .nan, now: 23)!
        precondition(state.complete(fourth.id, succeeded: true))
        precondition(state.permitsCheckpoint)
        precondition(state.begin(.infinity, duration: 100, now: 24) == nil)
        state.cancel()
        print("Playback seek generation, confirmation, timeout and checkpoint checks passed")
    }
}
