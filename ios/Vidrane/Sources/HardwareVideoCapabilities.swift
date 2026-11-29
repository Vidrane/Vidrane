import CoreMedia
import VideoToolbox

enum HardwareVideoCapabilities {
    // Family-level API only: profile, bit depth, resolution and the active
    // decoder of a particular player cannot be inferred from this answer.
    static var h264: Bool { VTIsHardwareDecodeSupported(kCMVideoCodecType_H264) }
    static var hevc: Bool { VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC) }
    static var mpeg4: Bool { VTIsHardwareDecodeSupported(kCMVideoCodecType_MPEG4Video) }
}
