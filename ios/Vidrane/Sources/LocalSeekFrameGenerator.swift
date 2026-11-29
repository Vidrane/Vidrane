import AVFoundation
import CoreGraphics
import Foundation

enum LocalSeekFrameGenerator {
    static func make(url: URL) -> AVAssetImageGenerator? {
        guard url.isFileURL else { return nil }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 256, height: 144)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
        return generator
    }
}
