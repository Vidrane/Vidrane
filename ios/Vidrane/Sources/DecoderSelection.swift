import SwiftUI
import UIKit

// libmpv is mandatory in both main iOS signing configurations. This must
// be a build failure, not a silent fallback that ships AVFoundation-only.
#if !canImport(MPVKit)
#error("Main Vidrane iOS builds must link MPVKit/libmpv. Run ios/mpv/prepare.sh before generating the Xcode project.")
#endif

/// Decoder selection is independent of the appearance of playback controls.
enum DecoderPreference: String, CaseIterable, Identifiable {
    case automatic
    case avFoundation
    case libmpv

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: return "Автоматически"
        case .avFoundation: return "Apple AVFoundation"
        case .libmpv: return "libmpv / FFmpeg"
        }
    }
}

enum PlaybackDecoderAvailability {
    static var hasLibmpv: Bool {
        #if canImport(MPVKit)
        true
        #else
        false
        #endif
    }

    /// This is intentionally an extension-based starting choice, NOT a
    /// promise that a particular codec can be decoded. The native player's
    /// failure UI offers a real libmpv retry when linked.
    static func prefersLibmpv(for url: URL, preference: DecoderPreference) -> Bool {
        guard hasLibmpv else { return false }
        switch preference {
        case .avFoundation: return false
        case .libmpv: return true
        case .automatic:
            return url.isFileURL && url.pathExtension.withCString {
                vidrane_prefers_libmpv_extension($0)
            }
        }
    }
}

/// Retains a single media request while changing backend after an error.
/// This differs from changing the Vidrane/Apple presentation, which reuses
/// the same AVPlayer within PlaybackView.
struct PlaybackHostView: View {
    let request: PlaybackRequest
    @ObservedObject var queue: PlaybackQueueController
    @Environment(\.dismiss) private var dismiss
    @AppStorage("decoderPreference") private var storedPreference = DecoderPreference.automatic.rawValue
    @AppStorage("playerPresentation") private var playerPresentation = PlayerPresentation.vidrane.rawValue
    @State private var route: PlaybackRoute?
    @AppStorage("resumeMode") private var storedResumeMode = ""
    @AppStorage("resumePlayback") private var legacyResume = true
    @AppStorage("playbackRate") private var playbackRate = 1.0
    @State private var resumePrompt: ResumePrompt?
    @State private var showingResumePrompt = false

    private struct ResumePrompt {
        let backend: PlaybackBackend
        let position: Double
    }

    private func startRoute(_ backend: PlaybackBackend, at position: Double) {
        guard queue.isCurrent(request.id), route == nil else { return }
        resumePrompt = nil
        showingResumePrompt = false
        route = PlaybackRoute(backend: backend, compatible: compatible,
            handoff: PlaybackHandoff(position: position, paused: false, rate: playbackRate))
    }

    private var resumeMode: ResumeMode {
        .resolved(storedResumeMode, legacyEnabled: legacyResume)
    }

    private var compatible: Set<PlaybackBackend> {
        if request.remoteRelay != nil { return [.libmpv] }
        if request.webDAVStream != nil || request.sftpStream != nil { return [.native] }
        return PlaybackDecoderAvailability.hasLibmpv ? [.native, .libmpv] : [.native]
    }

    private var libmpvSelected: Bool {
        // The authenticated DAV and SFTP streams are AVFoundation
        // resource-loader assets, not libmpv URLs.
        if request.remoteRelay != nil { return true }
        if request.webDAVStream != nil || request.sftpStream != nil {
            return false
        }
        let pref = DecoderPreference(rawValue: storedPreference) ?? .automatic
        // Apple AVPlayerViewController can only wrap an AVPlayer. Automatic
        // routing respects that UI choice; explicit libmpv remains allowed
        // but uses Vidrane's custom mpv controls instead of Apple controls.
        if pref == .automatic && playerPresentation == PlayerPresentation.apple.rawValue {
            return false
        }
        return PlaybackDecoderAvailability.prefersLibmpv(for: request.url, preference: pref)
    }

    private func resolveRoute() async {
        guard route == nil, resumePrompt == nil else { return }
        let available = compatible
        var backend: PlaybackBackend = libmpvSelected ? .libmpv : .native
        // Probe local files only. Authenticated resource-loader streams and
        // relays must not be opened twice or handed to an incompatible engine.
        if available.count == 2, request.url.isFileURL,
           storedPreference == DecoderPreference.automatic.rawValue {
            let result = await NativeMediaProbe.inspectLocal(request.url)
            guard !Task.isCancelled else { return }
            switch result {
            case .playable: backend = .native
            case .unsupported: backend = .libmpv
            case .unknown: break
            }
        }
        guard !Task.isCancelled, queue.isCurrent(request.id), route == nil else { return }
        let checkpoint = WatchHistory.shared.checkpoint(for: request.url)?.seconds
        switch ResumePolicy.decide(mode: resumeMode, checkpoint: checkpoint) {
        case .start(let position):
            startRoute(backend, at: position)
        case .ask(let position):
            resumePrompt = ResumePrompt(backend: backend, position: position)
            showingResumePrompt = true
        }
    }

    private func isCurrent(_ generation: UUID) -> Bool {
        queue.isCurrent(request.id) && route?.generation == generation
    }

    private func change(_ generation: UUID, to target: PlaybackBackend,
                        snapshot: PlaybackHandoff, automatic: Bool) {
        if automatic && storedPreference != DecoderPreference.automatic.rawValue { return }
        guard queue.isCurrent(request.id), var updated = route,
              updated.change(from: generation, to: target,
                snapshot: snapshot, automatic: automatic) else { return }
        route = updated
    }

    private func restartRenderer(_ generation: UUID, preference: MPVRendererPreference,
                                 snapshot: PlaybackHandoff, state: MPVRendererState,
                                 automatic: Bool, teardown: () -> Void) {
        guard canRestartRenderer, queue.isCurrent(request.id), var updated = route,
              updated.restartRenderer(from: generation, preference: preference, snapshot: snapshot,
                state: state, automatic: automatic) else { return }
        // Validate first. Invalidate stale callbacks before destroying the
        // old context; SwiftUI installs the replacement on its next update.
        route = updated
        teardown()
    }

    private var canRestartRenderer: Bool {
        request.webDAVStream == nil && request.sftpStream == nil &&
            (request.url.isFileURL || request.remoteRelay != nil || request.url.scheme?.lowercased() == "https")
    }

    var body: some View {
        Group {
            if let current = route {
                Group {
                    if current.backend == .libmpv {
                        #if canImport(MPVKit)
                        VidraneMPVPlaybackView(
                            request: request, handoff: current.handoff, queue: queue,
                            isCurrent: { isCurrent(current.generation) },
                            rendererOverride: current.rendererOverride,
                            rendererState: current.rendererState,
                            onRendererChange: canRestartRenderer ? { preference, snapshot, state, automatic, teardown in
                                restartRenderer(current.generation, preference: preference, snapshot: snapshot,
                                    state: state, automatic: automatic, teardown: teardown)
                            } : nil,
                            onUseNative: compatible.contains(.native) ? { snapshot, automatic in
                                change(current.generation, to: .native, snapshot: snapshot, automatic: automatic)
                            } : nil
                        )
                        #endif
                    } else {
                        PlaybackView(
                            request: request, handoff: current.handoff, queue: queue,
                            isCurrent: { isCurrent(current.generation) },
                            onTryLibmpv: compatible.contains(.libmpv) ? { snapshot, automatic in
                                change(current.generation, to: .libmpv, snapshot: snapshot, automatic: automatic)
                            } : nil
                        )
                    }
                }
                .id(current.generation)
            } else {
                VStack {
                    ProgressView()
                    Button("Отмена") { dismiss() }
                }
            }
        }
        .task(id: request.id) { await resolveRoute() }
        .alert("Продолжить просмотр?", isPresented: $showingResumePrompt,
               presenting: resumePrompt) { prompt in
            Button("Продолжить") { startRoute(prompt.backend, at: prompt.position) }
            Button("Начать сначала") {
                WatchHistory.shared.remove(url: request.url)
                startRoute(prompt.backend, at: 0)
            }
            Button("Отмена", role: .cancel) { dismiss() }
        } message: { prompt in
            Text("Сохранённая позиция: \(Int(min(prompt.position, Double(Int.max / 2))) / 60) мин \(Int(min(prompt.position, Double(Int.max / 2))) % 60) с.")
        }
    }
}
