import AVFoundation
import Foundation

enum NativeMediaCompatibility: Equatable {
    case playable, unsupported, unknown
}

enum NativeMediaProbe {
    /// A positive asset probe is not a guarantee of successful decoding.
    /// The runtime fallback remains necessary for decoder/stream failures.
    static func inspectLocal(_ url: URL) async -> NativeMediaCompatibility {
        guard url.isFileURL else { return .unknown }
        let asset = AVURLAsset(url: url)
        return await withTaskCancellationHandler(operation: {
            do {
                try Task.checkCancellation()
                guard try await asset.load(.isPlayable) else { return .unsupported }
                let tracks = try await asset.load(.tracks)
                try Task.checkCancellation()
                return tracks.contains { $0.mediaType == .video || $0.mediaType == .audio }
                    ? .playable : .unsupported
            } catch {
                return Task.isCancelled ? .unknown : .unsupported
            }
        }, onCancel: { asset.cancelLoading() })
    }
}
