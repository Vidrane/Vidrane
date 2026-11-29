import Foundation
import CoreVideo
import CoreGraphics
import CoreMedia

/// Owned BGRA frame. The clock value is host time, NOT a media PTS.
/// Only the producer may mutate the buffer, before publishing it.
struct MPVPixelFrame {
    let buffer: CVPixelBuffer
    let hostTime: TimeInterval

    var width: Int { CVPixelBufferGetWidth(buffer) }
    var height: Int { CVPixelBufferGetHeight(buffer) }

    func makeImage() -> CGImage? {
        guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        let copy = Data(bytes: base, count: stride * height)
        guard let provider = CGDataProvider(data: copy as CFData),
              let color = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: stride, space: color,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue |
                CGBitmapInfo.byteOrder32Little.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// Immediate presentation leaves A/V scheduling to libmpv. A sample
    /// surface may supply an estimated media timestamp instead of host time.
    func makeImmediateSample(presentationSeconds: Double? = nil) -> CMSampleBuffer? {
        let timestamp = presentationSeconds ?? hostTime
        guard timestamp.isFinite, timestamp >= 0, timestamp < Double(Int64.max / 1_000_000) else { return nil }
        var format: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault,
            imageBuffer: buffer, formatDescriptionOut: &format) == noErr, let format else { return nil }
        var timing = CMSampleTimingInfo(duration: .invalid,
            presentationTimeStamp: CMTime(seconds: timestamp, preferredTimescale: 1_000_000),
            decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault,
            imageBuffer: buffer, formatDescription: format, sampleTiming: &timing,
            sampleBufferOut: &sample) == noErr, let sample else { return nil }
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
              CFArrayGetCount(attachments) > 0,
              let entry = CFArrayGetValueAtIndex(attachments, 0) else { return nil }
        let dictionary = unsafeBitCast(entry, to: CFMutableDictionary.self)
        CFDictionarySetValue(dictionary,
            Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
            Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        return sample
    }

    /// libmpv bgr0 leaves byte 3 undefined. Normalize it before a BGRA
    /// consumer (Core Image, Metal, sample buffers) can read the frame.
    static func makeOpaque(base: UnsafeMutableRawPointer, width: Int, height: Int, stride: Int) {
        for y in 0..<height {
            let row = base.advanced(by: y * stride).assumingMemoryBound(to: UInt8.self)
            for x in 0..<width { row[x * 4 + 3] = 255 }
        }
    }
}

final class MPVPixelFramePool {
    private var pool: CVPixelBufferPool?
    private var width = 0
    private var height = 0

    func next(width: Int, height: Int) -> CVPixelBuffer? {
        guard width > 0, height > 0, max(width, height) <= 1280, min(width, height) <= 720 else { return nil }
        if pool == nil || self.width != width || self.height != height {
            var newPool: CVPixelBufferPool?
            let attributes: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferBytesPerRowAlignmentKey as String: 64,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
                kCVPixelBufferMetalCompatibilityKey as String: true
            ]
            guard CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes as CFDictionary, &newPool)
                == kCVReturnSuccess else { return nil }
            pool = newPool
            self.width = width
            self.height = height
        }
        guard let pool else { return nil }
        var buffer: CVPixelBuffer?
        let limits = [kCVPixelBufferPoolAllocationThresholdKey as String: 3] as CFDictionary
        guard CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(kCFAllocatorDefault, pool, limits, &buffer)
            == kCVReturnSuccess else { return nil }
        return buffer
    }

    func clear() { pool = nil; width = 0; height = 0 }
}
