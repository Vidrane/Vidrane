import AVFoundation
import CoreVideo
import Foundation

enum FrameFixtureError: Error { case create, append, timeout, finish }

@main
struct LocalSeekFrameIntegration {
    static func main() async throws {
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        try? FileManager.default.removeItem(at: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: 320,
            AVVideoHeightKey: 180
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: 320,
                kCVPixelBufferHeightKey as String: 180
            ])
        guard writer.canAdd(input) else { throw FrameFixtureError.create }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? FrameFixtureError.create }
        writer.startSession(atSourceTime: .zero)
        for index in 0..<20 {
            let deadline = ProcessInfo.processInfo.systemUptime + 10
            while !input.isReadyForMoreMediaData {
                guard ProcessInfo.processInfo.systemUptime < deadline, writer.status == .writing else {
                    throw writer.error ?? FrameFixtureError.timeout
                }
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            var pixel: CVPixelBuffer?
            guard let pool = adaptor.pixelBufferPool,
                  CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixel) == kCVReturnSuccess,
                  let pixel else { throw FrameFixtureError.create }
            CVPixelBufferLockBaseAddress(pixel, [])
            if let address = CVPixelBufferGetBaseAddress(pixel) {
                memset(address, Int32(index * 10), CVPixelBufferGetDataSize(pixel))
            }
            CVPixelBufferUnlockBaseAddress(pixel, [])
            guard adaptor.append(pixel, withPresentationTime: CMTime(value: Int64(index), timescale: 10))
                else { throw writer.error ?? FrameFixtureError.append }
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? FrameFixtureError.finish }
        precondition(LocalSeekFrameGenerator.make(url: URL(string: "https://example.invalid/video.mp4")!) == nil)
        guard let generator = LocalSeekFrameGenerator.make(url: url) else { throw FrameFixtureError.create }
        let frame = try await generator.image(at: CMTime(seconds: 1, preferredTimescale: 600))
        let diagnostics = await NativeVideoDiagnostics.inspect(AVURLAsset(url: url))
        precondition(diagnostics.codec == "avc1" || diagnostics.codec == "avc3")
        precondition(diagnostics.hardwareDecoder == nil)
        print("Native format description codec: \(diagnostics.codec ?? "unknown")")
        print("Runner VideoToolbox family support: H264=\(HardwareVideoCapabilities.h264) HEVC=\(HardwareVideoCapabilities.hevc) MPEG4=\(HardwareVideoCapabilities.mpeg4)")
        precondition(frame.image.width > 0 && frame.image.width <= 256)
        precondition(frame.image.height > 0 && frame.image.height <= 144)
        precondition(abs(frame.actualTime.seconds - 1) <= 0.5)
        print("Real local H.264 frame generation, requested time and thumbnail dimensions passed")
    }
}
