import Foundation
import CoreVideo
import CoreGraphics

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
        let second = pool.next(width: 64, height: 32)
        let third = pool.next(width: 64, height: 32)
        precondition(second != nil && third != nil)
        withExtendedLifetime((buffer, second, third)) {
            precondition(pool.next(width: 64, height: 32) == nil)
        }
        pool.clear()
        precondition(pool.next(width: 32, height: 64) != nil)
        print("CoreVideo frame pool, BGRA opacity, CoreGraphics output and allocation limit passed")
    }
}
