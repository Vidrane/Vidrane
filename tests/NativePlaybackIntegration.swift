import AVFoundation
import Foundation

enum IntegrationError: Error {
    case timeout(String), invalidSeek, invalidProgress
}

@main
struct NativePlaybackIntegration {
    @MainActor
    static func wait(_ label: String, _ predicate: () -> Bool) async throws {
        let start = ProcessInfo.processInfo.systemUptime
        while !predicate() {
            guard ProcessInfo.processInfo.systemUptime - start < 15 else {
                throw IntegrationError.timeout(label)
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    @MainActor
    static func main() async throws {
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        defer { player.pause(); player.replaceCurrentItem(with: nil) }
        try await wait("ready") { item.status == .readyToPlay || item.status == .failed }
        guard item.status == .readyToPlay else { throw IntegrationError.timeout("asset rejected") }
        var seek = PlaybackSeek()
        let pending = seek.begin(2, duration: item.duration.seconds, now: ProcessInfo.processInfo.systemUptime)!
        let ok = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            player.seek(to: CMTime(seconds: pending.target, preferredTimescale: 600),
                toleranceBefore: .zero, toleranceAfter: .zero) { continuation.resume(returning: $0) }
        }
        guard ok, seek.complete(pending.id, succeeded: ok), seek.permitsCheckpoint,
              abs(player.currentTime().seconds - 2) < 0.25 else { throw IntegrationError.invalidSeek }
        let notifications = NotificationCenter.default
        var ended = false
        let observer = notifications.addObserver(forName: .AVPlayerItemDidPlayToEndTime,
            object: item, queue: .main) { _ in ended = true }
        defer { notifications.removeObserver(observer) }
        player.playImmediately(atRate: 1)
        try await wait("clock advances") { player.currentTime().seconds > 2.5 }
        player.pause()
        let paused = player.currentTime().seconds
        try await Task.sleep(nanoseconds: 350_000_000)
        guard abs(player.currentTime().seconds - paused) < 0.15 else { throw IntegrationError.invalidProgress }
        // Exercise the same segment bounds used by the app and a real
        // AVPlayer boundary observer, then prove clearing allows EOF.
        var segment = PlaybackSegment()
        precondition(segment.markA(0.5, duration: item.duration.seconds))
        precondition(segment.markB(1.5, duration: item.duration.seconds))
        let range = segment.range!
        var hits = 0
        let boundary = player.addBoundaryTimeObserver(
            forTimes: [NSValue(time: CMTime(seconds: range.upperBound, preferredTimescale: 600))],
            queue: .main) { hits += 1 }
        do {
            defer { player.removeTimeObserver(boundary) }
            for pass in 1...2 {
                player.pause()
                let moved = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                    player.seek(to: CMTime(seconds: range.lowerBound, preferredTimescale: 600),
                        toleranceBefore: .zero, toleranceAfter: .zero) { continuation.resume(returning: $0) }
                }
                guard moved, abs(player.currentTime().seconds - range.lowerBound) < 0.25
                    else { throw IntegrationError.invalidSeek }
                player.playImmediately(atRate: 1)
                try await wait("A-B boundary \(pass)") { hits >= pass }
                guard !ended else { throw IntegrationError.invalidProgress }
            }
        }
        segment.clear()
        precondition(!segment.shouldLoop(position: range.upperBound, playing: true, seeking: false))
        player.playImmediately(atRate: 1)
        try await wait("natural EOF") { ended }
        print("Native AVPlayer two A-B boundary crossings and natural EOF after clear passed")
        print("Native AVPlayer playback, exact seek, pause, resume and EOF passed")
    }
}
