import Foundation

@main
struct VideoRendererSmoke {
    static func main() {
        precondition(MPVRendererPreference.resolve(nil) == .automatic)
        precondition(MPVRendererPreference.resolve("invalid") == .automatic)
        precondition(MPVRendererPreference.automatic.candidates == [.openGL, .software])
        precondition(MPVRendererPreference.openGL.candidates == [.openGL])
        precondition(MPVRendererPreference.software.candidates == [.software])
        precondition(MPVRendererPreference.metal.candidates == [.metal])
        precondition(MPVRendererPreference.sampleBuffer.candidates == [.sampleBuffer])
        precondition(MPVRendererBackend.sampleBuffer.hardwareOption(preference: "videotoolbox") == "no")
        precondition(MPVRendererBackend.metal.hardwareOption(preference: "videotoolbox") == "no")
        precondition(MPVRendererBackend.openGL.hardwareOption(preference: nil) == "videotoolbox")
        precondition(MPVRendererBackend.openGL.hardwareOption(preference: "software") == "no")
        precondition(MPVRendererBackend.software.hardwareOption(preference: "videotoolbox") == "no")
        let metrics = VideoPerformanceMetrics(sourceFPS: 23.976, estimatedFPS: .nan,
            droppedOutputFrames: 4, droppedDecoderFrames: -1, avSyncSeconds: -0.02)
        precondition(metrics.sourceFPS == 23.976 && metrics.estimatedFPS == nil)
        precondition(metrics.droppedOutputFrames == 4 && metrics.droppedDecoderFrames == nil)
        precondition(metrics.avSyncSeconds == -0.02)
        print("Renderer selection, bounded fallback, hardware compatibility and diagnostics passed")
    }
}
