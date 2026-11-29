import Foundation

private actor MockRemote: RemoteMediaBytes {
    nonisolated let length: Int64 = 300_000
    private var calls = 0
    private var closed = false
    private var failAt: Int64?
    func interrupt(at offset: Int64?) { failAt = offset }

    func read(offset: Int64, count: Int) async throws -> Data {
        guard !closed, count > 0, count <= 128 * 1024,
              offset >= 0, Int64(count) <= length - offset else {
            throw URLError(.cannotDecodeContentData)
        }
        calls += 1
        if let failAt, offset >= failAt { throw URLError(.networkConnectionLost) }
        return Data((offset..<(offset + Int64(count))).map { UInt8($0 % 251) })
    }

    func close() async { closed = true }
    func reads() -> Int { calls }
}

@main
struct MediaLoopbackSmoke {
    static func main() async throws {
        let source = MockRemote()
        let relay = try await MediaLoopbackRelay.start(source: source, filename: "fixture.mkv")
        defer { relay.stop() }
        precondition(relay.url.host == "127.0.0.1")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 20
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        func request(_ url: URL, _ range: String? = nil, method: String = "GET") async throws -> (Data, HTTPURLResponse) {
            var req = URLRequest(url: url)
            req.httpMethod = method
            if let range { req.setValue(range, forHTTPHeaderField: "Range") }
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            return (data, http)
        }
        let head = try await request(relay.url, method: "HEAD")
        precondition(head.1.statusCode == 200 && head.0.isEmpty)
        precondition(head.1.value(forHTTPHeaderField: "Content-Length") == "300000")
        let before = await source.reads()
        precondition(before == 0)
        let seek = try await request(relay.url, "bytes=130000-140000")
        precondition(seek.1.statusCode == 206)
        precondition(seek.1.value(forHTTPHeaderField: "Content-Range") == "bytes 130000-140000/300000")
        precondition(seek.0 == Data((130000...140000).map { UInt8($0 % 251) }))
        let suffix = try await request(relay.url, "bytes=-16")
        precondition(suffix.0 == Data((299984..<300000).map { UInt8($0 % 251) }))
        let invalid = try await request(relay.url, "bytes=300000-")
        precondition(invalid.1.statusCode == 416)
        precondition(invalid.1.value(forHTTPHeaderField: "Content-Range") == "bytes */300000")
        let signed = try await request(relay.url, "bytes=+1-2")
        precondition(signed.1.statusCode == 416)
        let multiple = try await request(relay.url, "bytes=0-1,5-6")
        precondition(multiple.1.statusCode == 416)
        let invalidURL = relay.url.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("invalid/file.mkv")
        let rejected = try await request(invalidURL)
        precondition(rejected.1.statusCode == 403)
        let full = try await request(relay.url)
        precondition(full.1.statusCode == 200)
        precondition(full.0 == Data((0..<300000).map { UInt8($0 % 251) }))
        // A failure after the first body chunk must terminate the response,
        // not append a second HTTP error header or report a complete body.
        await source.interrupt(at: 128 * 1024)
        do {
            let broken = try await request(relay.url)
            precondition(broken.0.count < 300000, "truncated body accepted as complete")
            precondition(broken.0 == Data((0..<broken.0.count).map { UInt8($0 % 251) }))
        } catch {
            // URLSession normally rejects an incomplete Content-Length.
            print("Interrupted response rejected by URLSession")
        }
        await source.interrupt(at: nil)
        let recovered = try await request(relay.url, "bytes=131072-131103")
        precondition(recovered.1.statusCode == 206)
        precondition(recovered.0 == Data((131072..<131104).map { UInt8($0 % 251) }))
        // A fresh client represents a reopened media session. Ending the
        // previous client must not end the request-owned relay.
        session.invalidateAndCancel()
        let replacement = URLSession(configuration: configuration)
        defer { replacement.invalidateAndCancel() }
        var reopened = URLRequest(url: relay.url)
        reopened.setValue("bytes=1024-1055", forHTTPHeaderField: "Range")
        let (data, response) = try await replacement.data(for: reopened)
        precondition((response as? HTTPURLResponse)?.statusCode == 206)
        precondition(data == Data((1024..<1056).map { UInt8($0 % 251) }))
        print("Loopback HTTP Range, interrupted body, recovery and reopened client checks passed")
    }
}
