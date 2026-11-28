import Foundation

@main
struct SMBIntegration {
    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count == 3, let port = Int(args[2]) else {
            fatalError("Expected fixture user and port")
        }
        let server = SMBServer(id: UUID(), title: "CI", host: "127.0.0.1",
            port: port, share: "fixture", domain: "WORKGROUP",
            username: args[1], root: "media", encrypted: true)
        func stage(_ name: String) {
            FileHandle.standardError.write(Data(("SMB fixture stage: " + name + "\n").utf8))
        }
        stage("connect")
        let connection = try await SMBConnection.connect(server: server, password: "vidrane-ci-only")
        stage("list")
        let rows = try await connection.list("media")
        guard let entry = rows.first(where: { $0.name == "fixture.bin" }) else {
            fatalError("Fixture missing")
        }
        stage("stat")
        let size = try await connection.fileSize(entry)
        precondition(size == 200_000)
        stage("range")
        let range = try await connection.read(entry, offset: 65_500, count: 128 * 1024)
        precondition(range == Data((65_500..<(65_500 + 128 * 1024)).map { UInt8($0 % 251) }))
        stage("download")
        let output = try await connection.download(entry) { _, _ in true }
        defer { try? FileManager.default.removeItem(at: output) }
        let contents = try Data(contentsOf: output)
        precondition(contents == Data((0..<200_000).map { UInt8($0 % 251) }))
        do {
            _ = try await connection.list("outside")
            fatalError("outside root accepted")
        } catch SMBError.outsideShare {}
        do {
            try await connection.remove(SMBEntry(name: "media", path: "/media/", isDirectory: true, size: nil))
            fatalError("root deletion accepted")
        } catch SMBError.outsideShare {}
        stage("mkdir")
        try await connection.createDirectory(named: "new", in: "media")
        let after = try await connection.list("media")
        precondition(after.contains(where: { $0.name == "new" && $0.isDirectory }))
        stage("rmdir")
        try await connection.remove(SMBEntry(name: "new", path: "media/new", isDirectory: true, size: nil))
        await connection.close()
        stage("wrong password")
        var rejected = false
        do {
            let wrong = try await SMBConnection.connect(server: server, password: "wrong-ci-password")
            await wrong.close()
        } catch { rejected = true }
        precondition(rejected, "wrong SMB password accepted")
        let again = try await SMBConnection.connect(server: server, password: "vidrane-ci-only")
        let final = try await again.list("media")
        precondition(final.contains(where: { $0.name == "fixture.bin" }))
        await again.close()
        print("Encrypted SMB3 adapter: authentication, listing, range, download, mutations and root checks passed")
    }
}
