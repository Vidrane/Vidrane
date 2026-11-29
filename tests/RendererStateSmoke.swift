import Foundation

@main
struct RendererStateSmoke {
    static func main() throws {
        let source = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".srt")
        defer { try? FileManager.default.removeItem(at: source) }
        try Data("1\n00:00:00,000 --> 00:00:01,000\nHello\n".utf8).write(to: source)
        var lease: ImportedSubtitleLease? = try ImportedSubtitleLease(source: source)
        let path = lease!.url
        var state: MPVRendererState? = MPVRendererState(volume: 120, muted: true,
            color: VideoColorProfile(adjustments: [.gamma: 12]), deinterlace: true,
            toneMapping: .mobius, targetPrimaries: .bt709,
            subtitles: [lease!], selectedSubtitle: lease)
        precondition(state?.volume == 100 && state?.selectedSubtitle == lease)
        precondition(state?.color.adjustments[.gamma] == 12)
        lease = nil
        precondition(FileManager.default.fileExists(atPath: path.path))
        state = nil
        precondition(!FileManager.default.fileExists(atPath: path.path))
        precondition(FileManager.default.fileExists(atPath: source.path))
        let second = try ImportedSubtitleLease(source: source)
        precondition(MPVRendererState(subtitles: [second], selectedSubtitle: second, subtitlesOff: true).selectedSubtitle == nil)
        precondition(MPVRendererState(volume: .nan).volume == nil)
        try Data(count: ImportedSubtitleLease.maxBytes + 1).write(to: source)
        do {
            _ = try ImportedSubtitleLease(source: source)
            fatalError("accepted oversized subtitle")
        } catch ImportedSubtitleLease.ImportError.tooLarge {}
        print("Renderer handoff, color and volume, subtitle lease lifetime and byte limit passed")
    }
}
