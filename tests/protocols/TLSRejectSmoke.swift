import Foundation

@main
struct TLSRejectSmoke {
    static func main() async throws {
        let url = try WebDAVURLPolicy.root(from: CommandLine.arguments[1])
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let client = WebDAVClient(session: session)
        let server = WebDAVServer(id: UUID(), title: "TLS fixture",
            baseURL: url.absoluteString, username: "fixture")
        do {
            _ = try await client.list(directory: url, access: WebDAVAccess(server: server, password: "fixture-only"))
            fatalError("untrusted TLS certificate accepted")
        } catch let error as URLError {
            precondition([
                .serverCertificateUntrusted, .serverCertificateHasUnknownRoot,
                .secureConnectionFailed
            ].contains(error.code), "expected TLS trust error, got \(error.code.rawValue)")
        }
        print("WebDAV default TLS trust rejects a real self-signed loopback server")
    }
}
