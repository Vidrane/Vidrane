import Foundation
import CoreVideo
import CoreGraphics
import CoreMedia

@main
struct PixelFrameSmoke {
    static func main() {
        let pool = MPVPixelFramePool()
        precondition(pool.next(width: 1920, height: 1080) == nil)
        precondition(pool.next(width: 0, height: 1) == nil)
        guard let buffer = pool.next(width: 64, height: 32) else { fatalError("pool allocation") }
        precondition(CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        let base = CVPixelBufferGetBaseAddress(buffer)!
        memset(base, 0, stride * 32)
        let pixels = base.assumingMemoryBound(to: UInt8.self)
        pixels[0] = 12; pixels[1] = 34; pixels[2] = 56
        MPVPixelFrame.makeOpaque(base: base, width: 64, height: 32, stride: stride)
        precondition(pixels[0] == 12 && pixels[1] == 34 && pixels[2] == 56 && pixels[3] == 255)
        precondition(pixels[stride * 31 + 63 * 4 + 3] == 255)
        CVPixelBufferUnlockBaseAddress(buffer, [])
        let frame = MPVPixelFrame(buffer: buffer, hostTime: 1)
        let image = frame.makeImage()
        precondition(image?.width == 64 && image?.height == 32)
        guard let sample = frame.makeImmediateSample() else { fatalError("sample conversion") }
        precondition(CMSampleBufferGetImageBuffer(sample) === buffer)
        precondition(CMSampleBufferGetPresentationTimeStamp(sample).seconds == 1)
        let mediaSample = frame.makeImmediateSample(presentationSeconds: 12.5)!
        precondition(CMSampleBufferGetPresentationTimeStamp(mediaSample).seconds == 12.5)
        precondition(frame.makeImmediateSample(presentationSeconds: .nan) == nil)
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)!
        let entry = CFArrayGetValueAtIndex(attachments, 0)!
        let dictionary = unsafeBitCast(entry, to: CFDictionary.self)
        precondition(CFDictionaryContainsKey(dictionary,
            Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque()))
        precondition(MPVPixelFrame(buffer: buffer, hostTime: .nan).makeImmediateSample() == nil)
        let second = pool.next(width: 64, height: 32)
        let third = pool.next(width: 64, height: 32)
        precondition(second != nil && third != nil)
        withExtendedLifetime((buffer, second, third)) {
            precondition(pool.next(width: 64, height: 32) == nil)
        }
        pool.clear()
        precondition(pool.next(width: 32, height: 64) != nil)
        print("CoreVideo frame pool, BGRA opacity, CoreGraphics output, immediate CMSampleBuffer and allocation limit passed")
    }
}
