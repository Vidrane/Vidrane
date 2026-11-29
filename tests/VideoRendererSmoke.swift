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
        print("Renderer selection, bounded fallback and hardware compatibility passed")
    }
}
