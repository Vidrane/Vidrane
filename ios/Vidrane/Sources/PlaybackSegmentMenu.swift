import SwiftUI

struct PlaybackSegmentMenu: View {
    @Binding var segment: PlaybackSegment
    let position: Double
    let duration: Double
    let canMark: Bool

    var body: some View {
        Section("Повтор отрезка A–B") {
            if let a = segment.start { Text("A: " + timestamp(a)) }
            if let b = segment.end { Text("B: " + timestamp(b)) }
            Button("Установить A") { _ = segment.markA(position, duration: duration) }
                .disabled(!canMark || !position.isFinite || !duration.isFinite ||
                    position < 0 || position > duration - 1)
            Button("Установить B и повторять") { _ = segment.markB(position, duration: duration) }
                .disabled(!canMark || segment.start == nil || !position.isFinite ||
                    position < (segment.start ?? 0) + 0.5 || position > duration - 0.25)
            Button("Сбросить A–B") { segment.clear() }
                .disabled(segment.start == nil)
        }
    }

    private func timestamp(_ seconds: Double) -> String {
        let value = Int64(min(seconds, Double(Int64.max / 2)))
        return String(format: "%lld:%02lld", value / 60, value % 60)
    }
}
