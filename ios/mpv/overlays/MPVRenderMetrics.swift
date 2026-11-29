import Foundation

// Submitted means accepted by the output, not scanned out by the screen.
// Skips are missed render opportunities, not necessarily distinct frames.
enum MPVFrameResult: Equatable { case submitted, skipped, failed }

public struct MPVRenderSnapshot: Equatable {
    public let prepared: UInt64
    public let submitted: UInt64
    public let skipped: UInt64
    public let failed: UInt64
    public let meanPreparationMS: Double?
    public let meanDeliveryMS: Double?
    public let submissionFPS: Double?
}

/// One instance per render context. Producer, main and GPU completion
/// threads can record independently; no UI callback on the render queue.
public final class MPVRenderMetrics {
    private let lock = NSLock()
    private var prepared: UInt64 = 0
    private var submitted: UInt64 = 0
    private var skipped: UInt64 = 0
    private var failed: UInt64 = 0
    private var preparationSum = 0.0
    private var deliverySum = 0.0
    private var preparationCount: UInt64 = 0
    private var deliveryCount: UInt64 = 0
    private var lastSample: (time: Double, submitted: UInt64)?

    public init() {}

    func recordPreparation(seconds: Double) {
        lock.lock(); defer { lock.unlock() }
        prepared += 1
        if seconds.isFinite, seconds >= 0 {
            preparationSum += seconds * 1000
            preparationCount += 1
        }
    }

    func record(_ result: MPVFrameResult, deliverySeconds: Double? = nil) {
        lock.lock(); defer { lock.unlock() }
        switch result {
        case .submitted:
            submitted += 1
            if let seconds = deliverySeconds, seconds.isFinite, seconds >= 0 {
                deliverySum += seconds * 1000
                deliveryCount += 1
            }
        case .skipped: skipped += 1
        case .failed: failed += 1
        }
    }

    public func snapshot(now: Double = ProcessInfo.processInfo.systemUptime) -> MPVRenderSnapshot {
        lock.lock(); defer { lock.unlock() }
        var fps: Double?
        if now.isFinite, now >= 0 {
            if let lastSample, now > lastSample.time {
                fps = Double(submitted - lastSample.submitted) / (now - lastSample.time)
            }
            if lastSample == nil || now > lastSample!.time {
                lastSample = (now, submitted)
            }
        }
        return MPVRenderSnapshot(prepared: prepared, submitted: submitted, skipped: skipped,
            failed: failed,
            meanPreparationMS: preparationCount == 0 ? nil : preparationSum / Double(preparationCount),
            meanDeliveryMS: deliveryCount == 0 ? nil : deliverySum / Double(deliveryCount),
            submissionFPS: fps)
    }
}
