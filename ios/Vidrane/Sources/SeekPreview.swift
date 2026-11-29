import SwiftUI
import AVFoundation
import UIKit

/// A separate, bounded image generator. Never touches the running player's
/// timeline, never opens remote URLs, and cancels stale preview requests.
@MainActor
final class SeekPreview: ObservableObject {
    @Published private(set) var image: UIImage?
    private var generator: AVAssetImageGenerator?
    private var worker: Task<Void, Never>?
    private var requestID = UUID()
    private var currentURL: URL?
    private var currentKey: Int?
    private var cache: [Int: UIImage] = [:]
    private var order: [Int] = []

    func request(url: URL, position: Double, duration: Double) {
        guard url.isFileURL,
              let key = SeekPreviewPolicy.key(position: position, duration: duration) else {
            clear()
            return
        }
        if currentURL != url {
            clear()
            cache.removeAll()
            order.removeAll()
            currentURL = url
        }
        guard key != currentKey else { return }
        cancelPending()
        currentKey = key
        image = cache[key]
        if image != nil { return }
        let token = requestID
        worker = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(nanoseconds: SeekPreviewPolicy.debounceNanoseconds)
                try Task.checkCancellation()
                guard let self, self.requestID == token else { return }
                let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
                generator.appliesPreferredTrackTransform = true
                generator.maximumSize = CGSize(width: 256, height: 144)
                generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
                generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
                self.generator = generator
                let result = try await generator.image(at: CMTime(seconds: Double(key), preferredTimescale: 600))
                guard !Task.isCancelled, self.requestID == token else { return }
                let image = UIImage(cgImage: result.image)
                self.image = image
                self.cache[key] = image
                self.order.append(key)
                while self.order.count > SeekPreviewPolicy.cacheLimit {
                    self.cache.removeValue(forKey: self.order.removeFirst())
                }
                self.generator = nil
            } catch {
                guard let self, self.requestID == token else { return }
                self.generator = nil
                self.image = nil
            }
        }
    }

    private func cancelPending() {
        requestID = UUID()
        worker?.cancel()
        worker = nil
        generator?.cancelAllCGImageGeneration()
        generator = nil
    }

    func clear() {
        cancelPending()
        currentKey = nil
        image = nil
    }
}

struct SeekPreviewImage: View {
    let image: UIImage
    var body: some View {
        Image(uiImage: image)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(maxWidth: 160, maxHeight: 90)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .accessibilityLabel("Предпросмотр кадра")
            .allowsHitTesting(false)
    }
}
