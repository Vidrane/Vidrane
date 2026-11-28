import Foundation

@main
struct SFTPIntegration {
    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count == 2 else { fatalError("expected fixture directory") }
        let fixture = URL(fileURLWithPath: args[1], isDirectory: true)
        let portString = try String(contentsOf: fixture.appendingPathComponent("port"), encoding: .utf8)
        let port = Int(portString.trimmingCharacters(in: .whitespacesAndNewlines))!
        let pinned = try String(contentsOf: fixture.appendingPathComponent("host.pub"), encoding: .utf8)
        let wrong = try String(contentsOf: fixture.appendingPathComponent("wrong.pub"), encoding: .utf8)
        func server(key: String) -> SFTPServer {
            SFTPServer(id: UUID(), title: "CI", host: "127.0.0.1", port: port,
                username: "fixture", rootPath: "/media",
                trustedHostKey: key.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let connection = try await SFTPConnection.connect(server: server(key: pinned), password: "fixture-only")
        let rows = try await connection.list(directory: "/media")
        guard let entry = rows.first(where: { $0.name == "fixture.bin" }) else {
            fatalError("fixture missing")
        }
        precondition(entry.size == 200_000 && !entry.isDirectory)
        precondition(!rows.contains(where: { $0.name == "outside-link" }))
        do {
            _ = try await connection.list(directory: "/outside")
            fatalError("outside root accepted")
        } catch SFTPError.escapedRoot {}
        do {
            _ = try await connection.list(directory: "/media/outside-link")
            fatalError("symlink escape accepted")
        } catch SFTPError.escapedRoot {}
        do {
            try await connection.remove(SFTPEntry(name: "media", path: "/media", isDirectory: true, size: nil))
            fatalError("root deletion accepted")
        } catch SFTPError.escapedRoot {}
        try await connection.createDirectory(named: "new", in: "/media")
        let afterCreate = try await connection.list(directory: "/media")
        precondition(afterCreate.contains(where: { $0.name == "new" && $0.isDirectory }))
        try await connection.remove(SFTPEntry(name: "new", path: "/media/new", isDirectory: true, size: nil))
        let local = fixture.appendingPathComponent("upload.bin")
        try Data([0, 1, 2, 3]).write(to: local)
        try await connection.upload(localURL: local, in: "/media")
        let downloaded = try await connection.download(
            SFTPEntry(name: "upload.bin", path: "/media/upload.bin", isDirectory: false, size: 4)
        )
        defer { try? FileManager.default.removeItem(at: downloaded) }
        let actual = try Data(contentsOf: downloaded)
        precondition(actual == Data([0, 1, 2, 3]))
        var overwriteRejected = false
        do { try await connection.upload(localURL: local, in: "/media") }
        catch { overwriteRejected = true }
        precondition(overwriteRejected, "exclusive create was not enforced")
        try await connection.remove(SFTPEntry(name: "upload.bin", path: "/media/upload.bin", isDirectory: false, size: 4))
        let handle = try await connection.openReadStream(entry)
        let range = try await handle.read(offset: 65500, count: 128 * 1024)
        precondition(range == Data((65500..<(65500 + 128 * 1024)).map { UInt8($0 % 251) }))
        do {
            _ = try await handle.read(offset: 199999, count: 2)
            fatalError("out-of-range read accepted")
        } catch SFTPError.invalidPath {}
        await handle.close()
        // A different valid public key must fail at the actual SSH handshake.
        var rejected = false
        do {
            let invalid = try await SFTPConnection.connect(server: server(key: wrong), password: "fixture-only")
            await invalid.close()
        } catch { rejected = true }
        precondition(rejected, "wrong host key accepted")
        // Confirm the same server is still reachable, excluding a mere outage.
        let again = try await SFTPConnection.connect(server: server(key: pinned), password: "fixture-only")
        let final = try await again.list(directory: "/media")
        precondition(final.contains(where: { $0.name == "fixture.bin" }))
        await again.close()
        print("SFTP real protocol: host key, root, range, upload/download and exclusive creation passed")
    }
}
