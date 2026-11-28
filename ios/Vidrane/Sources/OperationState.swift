import Foundation

/// Shared presentation states. Backend adapters still own the real decoder
/// lifecycle, cancellation and error events (expanded in M01).
enum OperationState: Equatable {
    case loading, ready, buffering, failed, retry, finished, cancelled

    var showsProgress: Bool { self == .loading || self == .buffering || self == .retry }

    var permitsCheckpoint: Bool { self == .ready || self == .buffering }

    static func playback(loaded: Bool, buffering: Bool, failed: Bool, ended: Bool) -> Self {
        if failed { return .failed }
        if ended { return .finished }
        if !loaded { return .loading }
        return buffering ? .buffering : .ready
    }
}

enum DownloadStatus: String, Codable {
    case waiting, running, finished, failed, cancelled

    var description: String {
        switch self {
        case .waiting: return "В очереди / восстановление"
        case .running: return "Скачивание"
        case .finished: return "Готово"
        case .failed: return "Ошибка"
        case .cancelled: return "Отменено"
        }
    }

    var operationState: OperationState {
        switch self {
        case .waiting: return .retry
        case .running: return .loading
        case .finished: return .finished
        case .failed: return .failed
        case .cancelled: return .cancelled
        }
    }

    func permits(_ next: Self) -> Bool {
        switch (self, next) {
        case (.waiting, .running), (.waiting, .cancelled),
             (.running, .finished), (.running, .failed), (.running, .cancelled),
             (.failed, .waiting), (.cancelled, .waiting):
            return true
        default: return false
        }
    }
}
