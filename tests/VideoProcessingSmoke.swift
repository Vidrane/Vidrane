import Foundation

@main
struct VideoProcessingSmoke {
    static func main() {
        precondition(VideoAdjustment.bounded(101) == 100)
        precondition(VideoAdjustment.bounded(-101) == -100)
        precondition(VideoAdjustment.bounded(.nan) == 0)
        precondition(VideoAdjustment.bounded(1.6) == 2)
        precondition(VideoSignal.classify(transfer: "pq") == .pq)
        precondition(VideoSignal.classify(transfer: "SMPTE_ST_2084_PQ") == .pq)
        precondition(VideoSignal.classify(transfer: "HLG") == .hlg)
        precondition(VideoSignal.classify(transfer: "bt.1886") == .sdr)
        precondition(VideoSignal.classify(transfer: "bt.2020") == .unknown)
        precondition(VideoSignal.classify(transfer: nil) == .unknown)
        precondition(VideoDiagnostics().hardwareDecoder == nil)
        print("Video processing ranges and conservative signal classification passed")
    }
}
