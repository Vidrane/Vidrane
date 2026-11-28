import Foundation

@main
struct OperationStateSmoke {
    static func main() throws {
        precondition(OperationState.playback(loaded: false, buffering: false, failed: false, ended: false) == .loading)
        precondition(OperationState.playback(loaded: true, buffering: false, failed: false, ended: false) == .ready)
        precondition(OperationState.playback(loaded: true, buffering: true, failed: false, ended: false) == .buffering)
        precondition(OperationState.playback(loaded: true, buffering: true, failed: true, ended: true) == .failed)
        precondition(OperationState.playback(loaded: true, buffering: true, failed: false, ended: true) == .finished)
        precondition(OperationState.loading.showsProgress && !OperationState.failed.showsProgress)
        for state in [OperationState.loading, .failed, .retry, .finished, .cancelled] {
            precondition(!state.permitsCheckpoint)
        }
        precondition(OperationState.ready.permitsCheckpoint && OperationState.buffering.permitsCheckpoint)
        precondition(DownloadStatus.waiting.permits(.running))
        precondition(DownloadStatus.running.permits(.finished))
        precondition(DownloadStatus.failed.permits(.waiting))
        precondition(DownloadStatus.cancelled.permits(.waiting))
        precondition(!DownloadStatus.finished.permits(.running))
        precondition(!DownloadStatus.waiting.permits(.finished))
        precondition(!DownloadStatus.running.permits(.waiting))
        precondition(DownloadStatus.waiting.operationState == .retry)
        let old = Data("\"running\"".utf8)
        let decoded = try JSONDecoder().decode(DownloadStatus.self, from: old)
        precondition(decoded == .running)
        print("Shared playback state and transfer transitions passed")
    }
}
