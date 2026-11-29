import Foundation

@main
struct PlaybackSleepSmoke {
    static func main() {
        var timer = PlaybackSleepTimer()
        precondition(!timer.schedule(minutes: 1, now: 100))
        precondition(!timer.schedule(minutes: 5, now: .nan))
        precondition(timer.schedule(minutes: 5, now: 100))
        precondition(timer.remaining(now: 100) == 300)
        precondition(!timer.poll(now: 399.9))
        precondition(timer.poll(now: 400))
        precondition(timer.expired && timer.deadline == nil)
        precondition(!timer.poll(now: 401))
        precondition(timer.schedule(minutes: 10, now: 401))
        precondition(!timer.expired && timer.remaining(now: 401) == 600)
        timer.cancel()
        precondition(!timer.expired && timer.remaining(now: 500) == nil)
        print("Sleep timer deadline, expiry, reschedule and cancellation passed")
    }
}
