import Foundation

/// The snapshot and both sessions may retain a lease. Only the final owner
/// removes the private copy; never delete the user's original subtitle.
final class ImportedSubtitleLease: Equatable {
    static let maxBytes = 8 * 1024 * 1024
    static let maxFiles = 4
    let url: URL
    private let directory: URL

    enum ImportError: LocalizedError {
        case unsupported, tooLarge, empty
        var errorDescription: String? {
            switch self {
            case .unsupported: return "Неподдерживаемый файл субтитров."
            case .tooLarge: return "Размер субтитров превышает 8 МиБ."
            case .empty: return "Файл субтитров пуст."
            }
        }
    }

    init(source: URL) throws {
        let ext = source.pathExtension.lowercased()
        guard source.isFileURL, ["srt", "ass", "ssa", "vtt"].contains(ext),
              try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw ImportError.unsupported
        }
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        var data = Data()
        while data.count <= Self.maxBytes {
            let chunk = try input.read(upToCount: min(65536, Self.maxBytes + 1 - data.count)) ?? Data()
            if chunk.isEmpty { break }
            data.append(chunk)
            if data.count > Self.maxBytes { throw ImportError.tooLarge }
        }
        guard !data.isEmpty else { throw ImportError.empty }
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("vidrane-sub-" + UUID().uuidString, isDirectory: true)
        url = directory.appendingPathComponent("subtitle." + ext)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        do { try data.write(to: url, options: .atomic) }
        catch { try? FileManager.default.removeItem(at: directory); throw error }
    }

    static func == (lhs: ImportedSubtitleLease, rhs: ImportedSubtitleLease) -> Bool { lhs === rhs }
    deinit { try? FileManager.default.removeItem(at: directory) }
}

struct MPVRendererState: Equatable {
    let volume: Double?
    let muted: Bool?
    let color: VideoColorProfile
    let deinterlace: Bool?
    let toneMapping: VideoToneMapping?
    let targetPrimaries: VideoTargetPrimaries?
    let subtitles: [ImportedSubtitleLease]
    let selectedSubtitle: ImportedSubtitleLease?
    let subtitlesOff: Bool

    init(volume: Double? = nil, muted: Bool? = nil,
         color: VideoColorProfile = .init(adjustments: [:]), deinterlace: Bool? = nil,
         toneMapping: VideoToneMapping? = nil, targetPrimaries: VideoTargetPrimaries? = nil,
         subtitles: [ImportedSubtitleLease] = [], selectedSubtitle: ImportedSubtitleLease? = nil,
         subtitlesOff: Bool = false) {
        self.volume = volume.flatMap { $0.isFinite ? min(100, max(0, $0)) : nil }
        self.muted = muted
        self.color = color
        self.deinterlace = deinterlace
        self.toneMapping = toneMapping
        self.targetPrimaries = targetPrimaries
        self.subtitles = Array(subtitles.prefix(ImportedSubtitleLease.maxFiles))
        self.selectedSubtitle = !subtitlesOff && self.subtitles.contains(where: { $0 == selectedSubtitle }) ? selectedSubtitle : nil
        self.subtitlesOff = subtitlesOff
    }
}
