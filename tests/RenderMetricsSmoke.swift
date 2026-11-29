import Foundation

@main
struct RenderMetricsSmoke {
    static func main() {
        let metrics = MPVRenderMetrics()
        let initial = metrics.snapshot(now: 10)
        precondition(initial.submitted == 0 && initial.submissionFPS == nil)
        precondition(initial.meanPreparationMS == nil && initial.meanDeliveryMS == nil)
        metrics.recordPreparation(seconds: 0.01)
        metrics.recordPreparation(seconds: 0.03)
        metrics.record(.submitted, deliverySeconds: 0.004)
        metrics.record(.skipped)
        metrics.record(.failed)
        let next = metrics.snapshot(now: 12)
        precondition(next.prepared == 2 && next.submitted == 1 && next.skipped == 1 && next.failed == 1)
        precondition(next.submissionFPS == 0.5)
        precondition(abs(next.meanPreparationMS! - 20) < 0.001)
        precondition(abs(next.meanDeliveryMS! - 4) < 0.001)
        DispatchQueue.concurrentPerform(iterations: 1000) { _ in
            metrics.recordPreparation(seconds: .nan)
            metrics.record(.submitted, deliverySeconds: -1)
        }
        let last = metrics.snapshot(now: 13)
        precondition(last.prepared == 1002 && last.submitted == 1001 && last.submissionFPS == 1000)
        precondition(last.meanPreparationMS == next.meanPreparationMS && last.meanDeliveryMS == next.meanDeliveryMS)
        precondition(metrics.snapshot(now: 13).submissionFPS == nil)
        print("Render metrics, independent outcomes, monotonic sampling and concurrent counters passed")
    }
}
