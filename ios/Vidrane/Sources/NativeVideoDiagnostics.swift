import AVFoundation
import CoreMedia
import Foundation

enum NativeVideoDiagnostics {
    static func inspect(_ asset: AVAsset) async -> VideoDiagnostics {
        var result = VideoDiagnostics(decoderRequested: "AVFoundation")
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let formats = try? await track.load(.formatDescriptions),
              let format = formats.first else { return result }
        let subtype = CMFormatDescriptionGetMediaSubType(format)
        let bytes: [UInt8] = [UInt8(truncatingIfNeeded: subtype >> 24),
            UInt8(truncatingIfNeeded: subtype >> 16), UInt8(truncatingIfNeeded: subtype >> 8),
            UInt8(truncatingIfNeeded: subtype)]
        result.codec = String(bytes: bytes, encoding: .ascii)
        guard let rawExtensions = CMFormatDescriptionGetExtensions(format) else { return result }
        let extensions = rawExtensions as NSDictionary
        result.matrix = extensions[kCMFormatDescriptionExtension_YCbCrMatrix] as? String
        result.primaries = extensions[kCMFormatDescriptionExtension_ColorPrimaries] as? String
        result.transfer = extensions[kCMFormatDescriptionExtension_TransferFunction] as? String
        // AVPlayer does not expose an authoritative active hardware decoder.
        return result
    }
}
