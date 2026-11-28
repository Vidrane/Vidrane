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
        guard route == nil else { return }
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
        route = PlaybackRoute(backend: backend, compatible: available)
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

    var body: some View {
        Group {
            if let current = route {
                Group {
                    if current.backend == .libmpv {
                        #if canImport(MPVKit)
                        VidraneMPVPlaybackView(
                            request: request, handoff: current.handoff, queue: queue,
                            isCurrent: { isCurrent(current.generation) },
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
    }
}
