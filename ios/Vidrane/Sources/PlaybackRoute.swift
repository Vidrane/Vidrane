import Foundation

enum PlaybackBackend: Hashable {
    case native, libmpv
    var other: Self { self == .native ? .libmpv : .native }
}

/// In-memory state, independent of the persistent watch-history threshold.
struct PlaybackHandoff: Equatable {
    let position: Double
    let paused: Bool
    let rate: Double
    let tracks: PlaybackTrackPreferences

    init(position: Double, paused: Bool, rate: Double, tracks: PlaybackTrackPreferences = .init()) {
        self.position = position.isFinite ? max(0, position) : 0
        self.paused = paused
        self.rate = PlaybackRatePolicy.requested(rate)
        self.tracks = tracks
    }

    func target(duration: Double) -> Double {
        duration.isFinite && duration > 0 ? min(position, duration) : position
    }
}

/// The host owns one route per request. Each replacement invalidates the
/// preceding generation; only compatible backends can be selected.
struct PlaybackRoute: Equatable {
    private(set) var generation = UUID()
    private(set) var backend: PlaybackBackend
    private(set) var handoff: PlaybackHandoff?
    private(set) var automaticFallbackUsed = false
    private(set) var rendererOverride: MPVRendererPreference?
    private(set) var rendererState: MPVRendererState?
    private(set) var rendererRecoveryUsed = false
    let compatible: Set<PlaybackBackend>

    init(backend: PlaybackBackend, compatible: Set<PlaybackBackend>,
         handoff: PlaybackHandoff? = nil) {
        precondition(compatible.contains(backend))
        self.backend = backend
        self.compatible = compatible
        self.handoff = handoff
    }

    mutating func restartRenderer(from generation: UUID, preference: MPVRendererPreference,
                                  snapshot: PlaybackHandoff, state: MPVRendererState? = nil,
                                  automatic: Bool = false) -> Bool {
        guard self.generation == generation, backend == .libmpv,
              !automatic || !rendererRecoveryUsed else { return false }
        if automatic { rendererRecoveryUsed = true }
        rendererOverride = preference
        rendererState = state
        handoff = snapshot
        self.generation = UUID()
        return true
    }

    mutating func change(from generation: UUID, to target: PlaybackBackend,
                         snapshot: PlaybackHandoff, automatic: Bool) -> Bool {
        guard self.generation == generation, target != backend,
              compatible.contains(target),
              !automatic || !automaticFallbackUsed else { return false }
        if automatic { automaticFallbackUsed = true }
        backend = target
        rendererState = nil
        handoff = snapshot
        self.generation = UUID()
        return true
    }
}
