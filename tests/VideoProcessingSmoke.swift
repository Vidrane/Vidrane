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
        let profile = VideoColorProfile(adjustments: [.brightness: 125, .gamma: -9.7, .hue: .nan])
        precondition(profile.adjustments == [.brightness: 100, .gamma: -10])
        let suite = "vidrane.video.profile.smoke." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        precondition(VideoColorProfileStore.load(.a, defaults: defaults) == nil)
        precondition(VideoColorProfileStore.save(profile, to: .a, defaults: defaults))
        precondition(VideoColorProfileStore.load(.a, defaults: defaults) == profile)
        precondition(VideoColorProfileStore.load(.b, defaults: defaults) == nil)
        precondition(!VideoColorProfileStore.save(VideoColorProfile(adjustments: [:]), to: .b, defaults: defaults))
        VideoColorProfileStore.remove(.a, defaults: defaults)
        precondition(VideoColorProfileStore.load(.a, defaults: defaults) == nil)
        precondition(VideoToneMapping.bt2390.rawValue == "bt.2390")
        precondition(VideoTargetPrimaries.bt709.rawValue == "bt.709")
        print("Video processing ranges, signal classification, isolated profile storage and output choices passed")
    }
}
