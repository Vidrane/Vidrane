import SwiftUI
import UIKit

/// Shared custom-player gesture layer. Horizontal drags preview a position
/// and issue exactly one seek on release. Vertical drags adjust immediately.
struct VideoGestureSurface: ViewModifier {
    let elapsed: Double
    let duration: Double
    let active: Bool
    let locked: Bool
    let scaling: VideoScaling
    let orientation: VideoOrientation
    let sourceSize: CGSize
    @Binding var viewport: VideoViewportState
    @Environment(\.displayScale) private var displayScale
    let volume: () -> Double
    let setVolume: (Double) -> Void
    let seek: (Double) -> Void
    let toggleControls: () -> Void
    let togglePlayback: () -> Void
    @AppStorage("gestureVerticalLeft") private var verticalLeft = VerticalGestureBinding.brightness.rawValue
    @AppStorage("gestureVerticalRight") private var verticalRight = VerticalGestureBinding.volume.rawValue
    @AppStorage("gestureDoubleLeft") private var doubleLeft = DoubleTapBinding.backward.rawValue
    @AppStorage("gestureDoubleRight") private var doubleRight = DoubleTapBinding.forward.rawValue
    @AppStorage("gestureSeekSpan") private var seekSpan = 120.0
    let beginBoost: (Double) -> Bool
    let endBoost: () -> Void
    @AppStorage("gestureHoldBoost") private var allowsBoost = true
    @AppStorage("gestureBoostRate") private var boostRate = 2.0
    @GestureState private var boostHeld = false
    @State private var boostActive = false
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("gestureSeek") private var allowsSeek = true
    @AppStorage("gestureZoom") private var allowsZoom = true
    @GestureState private var pinching = false
    private var zoom: Double {
        get { viewport.zoom }
        nonmutating set { viewport.zoom = VideoViewportPolicy.zoom(newValue) }
    }
    private var pan: CGSize {
        get { CGSize(width: viewport.x, height: viewport.y) }
        nonmutating set {
            var next = viewport
            next.x = Double(newValue.width)
            next.y = Double(newValue.height)
            viewport = next
        }
    }
    @State private var pinchStart: Double?
    @State private var panStart: CGSize?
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
            let frame = VideoGeometry.frame(width: Double(geometry.size.width),
                height: Double(geometry.size.height), scaling: scaling, orientation: orientation,
                sourceWidth: Double(sourceSize.width), sourceHeight: Double(sourceSize.height),
                screenScale: Double(displayScale))
            content
                .frame(width: frame.width, height: frame.height)
                .scaleEffect(x: orientation.mirroredHorizontally ? -1 : 1,
                             y: orientation.mirroredVertically ? -1 : 1)
                .rotationEffect(.degrees(orientation.degrees))
                .frame(width: geometry.size.width, height: geometry.size.height)
                .scaleEffect(zoom)
                .offset(pan)
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture(count: 2).exclusively(before: TapGesture())
                        .onEnded { tap in
                            guard active, !locked, !pinching, !boostHeld, !boostActive else { return }
                            switch tap {
                            case .first(let value):
                                let action = VideoGesturePolicy.doubleTap(startX: Double(value.location.x),
                                    width: Double(geometry.size.width),
                                    left: DoubleTapBinding(rawValue: doubleLeft) ?? .backward,
                                    right: DoubleTapBinding(rawValue: doubleRight) ?? .forward,
                                    allowsSeek: allowsSeek)
                                switch action {
                                case .backward, .forward:
                                    guard duration.isFinite, duration > 0 else { return }
                                    let seconds = doubleTapSeconds.isFinite ? min(60, max(1, doubleTapSeconds)) : 10
                                    seek(min(duration, max(0, elapsed + (action == .backward ? -seconds : seconds))))
                                case .playPause: togglePlayback()
                                case .controls: toggleControls()
                                case .disabled: break
                                }
                            case .second: toggleControls()
                            }
                        }
                )
                .simultaneousGesture(
                    DragGesture(minimumDistance: 12)
                        .updating($dragging) { _, state, _ in state = true }
                        .onChanged { value in
                            guard active, !locked, !pinching, !boostHeld, !boostActive else { return }
                            if zoom > 1.001 {
                                interaction = nil
                                if panStart == nil { panStart = pan }
                                let start = panStart ?? .zero
                                pan = CGSize(
                                    width: VideoViewportPolicy.offset(Double(start.width + value.translation.width),
                                        dimension: Double(geometry.size.width), zoom: zoom),
                                    height: VideoViewportPolicy.offset(Double(start.height + value.translation.height),
                                        dimension: Double(geometry.size.height), zoom: zoom))
                                message = nil
                                return
                            }
                            let dx = Double(value.translation.width)
                            let dy = Double(value.translation.height)
                            let width = Double(geometry.size.width)
                            let height = Double(geometry.size.height)
                            if interaction == nil, let action = VideoGesturePolicy.action(
                                dx: dx, dy: dy, startX: Double(value.startLocation.x), width: width,
                                allowsSeek: allowsSeek && duration > 0,
                                allowsBrightness: allowsBrightness, allowsVolume: allowsVolume,
                                left: VerticalGestureBinding(rawValue: verticalLeft) ?? .brightness,
                                right: VerticalGestureBinding(rawValue: verticalRight) ?? .volume) {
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
                                let target = VideoGesturePolicy.position(interaction.initial, dx: dx, width: width, duration: duration, spanSeconds: seekSpan)
                                let seconds = Int(min(target, Double(Int.max / 2)))
                                message = String(format: "Перемотка: %lld:%02lld", Int64(seconds / 60), Int64(seconds % 60))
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
                            if active, !locked, !pinching, !boostHeld, !boostActive, zoom <= 1.001,
                               let interaction, interaction.action == .seek {
                                seek(VideoGesturePolicy.position(interaction.initial, dx: Double(value.translation.width),
                                    width: Double(geometry.size.width), duration: duration, spanSeconds: seekSpan))
                            }
                            interaction = nil
                            panStart = nil
                            message = nil
                        }
                )
                .simultaneousGesture(
                    MagnificationGesture()
                        .updating($pinching) { _, state, _ in state = true }
                        .onChanged { value in
                            guard active, !locked, !boostHeld, !boostActive, allowsZoom else { return }
                            interaction = nil
                            panStart = nil
                            if pinchStart == nil { pinchStart = zoom }
                            zoom = VideoViewportPolicy.zoom((pinchStart ?? 1) * Double(value))
                            clampPan(to: geometry.size)
                            message = nil
                        }
                        .onEnded { _ in
                            pinchStart = nil
                            if zoom < 1.01 { resetViewport() }
                            else { clampPan(to: geometry.size) }
                        }
                )
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.45, maximumDistance: 12)
                        .sequenced(before: DragGesture(minimumDistance: 0))
                        .updating($boostHeld) { value, state, _ in
                            if case .second(true, _) = value { state = true }
                        }
                )
                .onChange(of: boostHeld) { held in
                    if held && active && !locked && allowsBoost && !pinching && interaction == nil {
                        boostActive = beginBoost(PlaybackRatePolicy.requested(boostRate))
                    } else if !held { releaseBoost() }
                }
                .onChange(of: scenePhase) { phase in
                    if phase != .active { releaseBoost() }
                }
                .onChange(of: allowsBoost) { enabled in if !enabled { releaseBoost() } }
                .onDisappear { releaseBoost() }
                .overlay(alignment: .topTrailing) {
                    if !locked && zoom > 1.001 {
                        Button { resetViewport() } label: {
                            Label(String(format: "%.1f×", zoom), systemImage: "arrow.counterclockwise")
                                .font(.caption.monospacedDigit())
                                .padding(9)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.white)
                        .accessibilityLabel("Сбросить увеличение видео")
                        .padding(10)
                    }
                }
                .overlay(alignment: .center) {
                    if let message = boostActive ? "Ускоренное воспроизведение" : message {
                        Text(message).font(.callout.monospacedDigit())
                            .padding(12).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
                            .foregroundStyle(.white).allowsHitTesting(false)
                    }
                }
                .onChange(of: dragging) { value in
                    if !value {
                        interaction = nil
                        panStart = nil
                        message = nil
                    }
                }
                .onChange(of: pinching) { value in
                    if !value { pinchStart = nil }
                }
                .onAppear { clampPan(to: geometry.size) }
                .onChange(of: geometry.size) { size in clampPan(to: size) }
                .onChange(of: orientation) { _ in resetViewport() }
                .onChange(of: scaling) { _ in resetViewport() }
                .onChange(of: allowsZoom) { value in if !value { resetViewport() } }
                .onChange(of: locked) { value in
                    if value { releaseBoost(); interaction = nil; panStart = nil; pinchStart = nil; message = nil }
                }
                .onChange(of: active) { value in
                    if !value {
                        releaseBoost(); interaction = nil; message = nil
                        pinchStart = nil; panStart = nil
                    }
                }
        }
    }

    private func releaseBoost() {
        if boostActive { endBoost(); boostActive = false }
    }

    private func clampPan(to size: CGSize) {
        var next = viewport
        next.clamp(width: Double(size.width), height: Double(size.height))
        if next != viewport { viewport = next }
    }

    private func resetViewport() {
        viewport = VideoViewportState()
        pinchStart = nil
        panStart = nil
    }
}
