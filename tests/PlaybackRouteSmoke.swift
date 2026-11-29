import Foundation

@main
struct PlaybackRouteSmoke {
    static func main() {
        let handoff = PlaybackHandoff(position: 2.5, paused: true, rate: 1.5)
        var route = PlaybackRoute(backend: .native, compatible: [.native, .libmpv])
        let first = route.generation
        precondition(route.change(from: first, to: .libmpv, snapshot: handoff, automatic: true))
        precondition(route.handoff == handoff && route.backend == .libmpv)
        precondition(!route.change(from: first, to: .native, snapshot: handoff, automatic: false))
        let next = route.generation
        precondition(!route.change(from: next, to: .native, snapshot: handoff, automatic: true))
        precondition(route.change(from: next, to: .native, snapshot: handoff, automatic: false))
        precondition(route.automaticFallbackUsed)
        let nativeGeneration = route.generation
        precondition(!route.restartRenderer(from: nativeGeneration, preference: .metal, snapshot: handoff))
        precondition(route.change(from: nativeGeneration, to: .libmpv, snapshot: handoff, automatic: false))
        let rendererGeneration = route.generation
        let state = MPVRendererState(volume: 76, muted: true)
        precondition(route.restartRenderer(from: rendererGeneration, preference: .metal, snapshot: handoff, state: state))
        precondition(route.rendererState == state)
        precondition(route.backend == .libmpv && route.rendererOverride == .metal && route.handoff == handoff)
        precondition(route.automaticFallbackUsed)
        precondition(!route.restartRenderer(from: rendererGeneration, preference: .software, snapshot: handoff))
        var restricted = PlaybackRoute(backend: .libmpv, compatible: [.libmpv])
        let beforeRecovery = restricted.generation
        precondition(MPVRendererPreference.automatic.runtimeFallback(from: .openGL) == .software)
        precondition(MPVRendererPreference.automatic.runtimeFallback(from: .software) == nil)
        precondition(MPVRendererPreference.openGL.runtimeFallback(from: .openGL) == nil)
        precondition(restricted.restartRenderer(from: beforeRecovery, preference: .software,
            snapshot: handoff, state: state, automatic: true))
        precondition(restricted.rendererRecoveryUsed && restricted.rendererState == state)
        precondition(!restricted.restartRenderer(from: restricted.generation, preference: .metal,
            snapshot: handoff, automatic: true))
        precondition(restricted.restartRenderer(from: restricted.generation, preference: .metal,
            snapshot: handoff))
        precondition(!restricted.change(from: restricted.generation, to: .native, snapshot: handoff, automatic: false))
        precondition(handoff.target(duration: 1) == 1)
        precondition(handoff.target(duration: .nan) == 2.5)
        precondition(PlaybackHandoff(position: .nan, paused: false, rate: .infinity).position == 0)
        precondition(PlaybackHandoff(position: -4, paused: false, rate: .nan).rate == 1)
        print("Playback route generation, fallback, compatibility and handoff checks passed")
    }
}
