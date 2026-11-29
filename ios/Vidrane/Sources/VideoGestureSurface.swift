import SwiftUI
import UIKit

/// Shared custom-player gesture layer. Horizontal drags preview a position
/// and issue exactly one seek on release. Vertical drags adjust immediately.
struct VideoGestureSurface: ViewModifier {
    let elapsed: Double
    let duration: Double
    let active: Bool
    let volume: () -> Double
    let setVolume: (Double) -> Void
    let seek: (Double) -> Void
    let toggleControls: () -> Void
    @AppStorage("gestureSeek") private var allowsSeek = true
    @AppStorage("gestureBrightness") private var allowsBrightness = true
    @AppStorage("gestureVolume") private var allowsVolume = true
    @AppStorage("gestureDoubleTapSeconds") private var doubleTapSeconds = 10.0
    @GestureState private var dragging = false
    @State private var interaction: Interaction?
    @State private var message: String?

    private struct Interaction {
        let action: VideoGestureAction
        let initial: Double
    }

    func body(content: Content) -> some View {
        GeometryReader { geometry in
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture(count: 2).exclusively(before: TapGesture())
                        .onEnded { tap in
                            guard active else { return }
                            switch tap {
                            case .first(let value):
                                guard allowsSeek, duration.isFinite, duration > 0 else { return }
                                let seconds = doubleTapSeconds.isFinite ? min(60, max(1, doubleTapSeconds)) : 10
                                seek(min(duration, max(0, elapsed + (value.location.x < geometry.size.width / 2 ? -seconds : seconds))))
                            case .second: toggleControls()
                            }
                        }
                )
                .simultaneousGesture(
                    DragGesture(minimumDistance: 12)
                        .updating($dragging) { _, state, _ in state = true }
                        .onChanged { value in
                            guard active else { return }
                            let dx = Double(value.translation.width)
                            let dy = Double(value.translation.height)
                            let width = Double(geometry.size.width)
                            let height = Double(geometry.size.height)
                            if interaction == nil, let action = VideoGesturePolicy.action(
                                dx: dx, dy: dy, startX: Double(value.startLocation.x), width: width,
                                allowsSeek: allowsSeek && duration > 0,
                                allowsBrightness: allowsBrightness, allowsVolume: allowsVolume) {
                                let baseline: Double
                                switch action {
                                case .seek: baseline = elapsed
                                case .brightness: baseline = Double(UIScreen.main.brightness)
                                case .volume: baseline = volume()
                                }
                                interaction = Interaction(action: action, initial: baseline)
                            }
                            guard let interaction else { return }
                            switch interaction.action {
                            case .seek:
                                let target = VideoGesturePolicy.position(interaction.initial, dx: dx, width: width, duration: duration)
                                message = String(format: "Перемотка: %d:%02d", Int(target / 60), Int(target) % 60)
                            case .brightness:
                                let level = VideoGesturePolicy.level(interaction.initial, dy: dy, height: height)
                                UIScreen.main.brightness = CGFloat(level)
                                message = "Яркость: \(Int(level * 100))%"
                            case .volume:
                                let level = VideoGesturePolicy.level(interaction.initial, dy: dy, height: height)
                                setVolume(level)
                                message = "Громкость плеера: \(Int(level * 100))%"
                            }
                        }
                        .onEnded { value in
                            if active, let interaction, interaction.action == .seek {
                                seek(VideoGesturePolicy.position(interaction.initial, dx: Double(value.translation.width),
                                    width: Double(geometry.size.width), duration: duration))
                            }
                            interaction = nil
                            message = nil
                        }
                )
                .overlay(alignment: .center) {
                    if let message {
                        Text(message).font(.callout.monospacedDigit())
                            .padding(12).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
                            .foregroundStyle(.white).allowsHitTesting(false)
                    }
                }
                .onChange(of: dragging) { value in
                    if !value {
                        interaction = nil
                        message = nil
                    }
                }
                .onChange(of: active) { value in
                    if !value { interaction = nil; message = nil }
                }
        }
    }
}
