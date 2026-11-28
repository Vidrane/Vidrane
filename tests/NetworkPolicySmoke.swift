import Foundation

@main
struct NetworkPolicySmoke {
    static func main() throws {
        let url = URL(string: "https://fixture.invalid/media")!
        func response(_ status: Int, _ headers: [String: String]) -> HTTPURLResponse {
            HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        }
        let tag = "\"fixture-v1\""
        precondition(HTTPResumePolicy.strongTag(tag) == tag)
        for bad in ["W/\"fixture-v1\"", "unquoted", "\"x\r\n\"", "\"x y\"", "\"x\"y\""] {
            precondition(HTTPResumePolicy.strongTag(bad) == nil)
        }
        precondition(HTTPResumePolicy.startOffset(partSize: 40, etag: tag) == 40)
        precondition(HTTPResumePolicy.startOffset(partSize: 40, etag: nil) == 0)
        let good = try HTTPResumePolicy.plan(
            response: response(206, ["Content-Range": "bytes 40-99/100", "Content-Length": "60", "ETag": tag]),
            requestedOffset: 40, previousTag: tag
        )
        precondition(good.offset == 40 && good.total == 100 && good.etag == tag)
        let restarted = try HTTPResumePolicy.plan(response: response(200, ["Content-Length": "120"]),
            requestedOffset: 40, previousTag: tag)
        precondition(restarted.offset == 0 && restarted.total == 120 && restarted.etag == nil)
        for headers in [
            ["Content-Range": "bytes 40-99/100"],
            ["Content-Range": "bytes 40-99/100", "ETag": "\"changed\""],
            ["Content-Range": "bytes 40-99/100", "ETag": "W/" + tag],
            ["Content-Range": "bytes 40-50/100", "ETag": tag],
            ["Content-Range": "bytes 40-99/100", "Content-Length": "61", "ETag": tag],
            ["Content-Range": "bytes 40-99/100", "Content-Encoding": "gzip", "ETag": tag]
        ] {
            do {
                _ = try HTTPResumePolicy.plan(response: response(206, headers),
                    requestedOffset: 40, previousTag: tag)
                fatalError("invalid resume response accepted")
            } catch is HTTPResumeError {}
        }
        do {
            _ = try HTTPResumePolicy.plan(response: response(416, [:]), requestedOffset: 100, previousTag: tag)
            fatalError("416 accepted")
        } catch HTTPResumeError.changedEntity {}
        do {
            _ = try HTTPResumePolicy.checkedLength(written: 99, additional: 2, total: 100)
            fatalError("excess body accepted")
        } catch HTTPResumeError.unexpectedLength {}
        let exact = try HTTPResumePolicy.checkedLength(written: 99, additional: 1, total: 100)
        precondition(exact == 100)
        let ssh = try SFTPPathPolicy.normalize("/media//shows/")
        precondition(ssh == "/media/shows")
        precondition(!SFTPPathPolicy.inside("/media/../secret", root: "/media"))
        precondition(!SFTPPathPolicy.inside("/media-other/movie", root: "/media"))
        precondition(SFTPPathPolicy.inside("/media/movie", root: "/media"))
        let smb = try SMBPath.normalized("/media/")
        precondition(smb == "media")
        precondition(!SMBPath.allowed("media/../secret", root: "media"))
        precondition(!SMBPath.allowed("media-other/movie", root: "media"))
        precondition(SMBPath.allowed("media/movie", root: "media"))
        for bad in ["../secret", "a\\b", "a\u{0}b"] {
            do { _ = try SFTPPathPolicy.child(bad, in: "/media", root: "/media"); fatalError("bad SSH child") }
            catch is SFTPError {}
            do { _ = try SMBPath.child(bad, directory: "media", root: "media"); fatalError("bad SMB child") }
            catch is SMBError {}
        }
        let root = try WebDAVURLPolicy.root(from: "https://fixture.invalid/media")
        for bad in ["/media/%252e%252e/secret", "/media/a%2Fb", "/media/a%5Cb", "/media/%00"] {
            precondition(!WebDAVURLPolicy.isWithinRoot(URL(string: "https://fixture.invalid" + bad)!, root: root))
        }
        precondition(WebDAVURLPolicy.isWithinRoot(URL(string: "https://fixture.invalid/media/a%20b")!, root: root))
        let secret = "https://host.invalid/a?token=SUPER_SECRET"
        let unsafe = NSError(domain: "transport", code: 1,
            userInfo: [NSLocalizedDescriptionKey: secret])
        precondition(!SafeNetworkError.message(unsafe).contains("SUPER_SECRET"))
        let tls = URLError(.serverCertificateUntrusted, userInfo: [NSURLErrorFailingURLStringErrorKey: secret])
        precondition(!SafeNetworkError.message(tls).contains("SUPER_SECRET"))
        let localError = NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileReadNoPermission.rawValue,
            userInfo: [NSLocalizedDescriptionKey: secret, NSFilePathErrorKey: secret])
        precondition(!SafeNetworkError.message(localError).contains("SUPER_SECRET"))
        precondition(SafeNetworkError.message(LocalFileError.unsupportedSubtitle).contains("SRT"))
        print("HTTP resume, root boundaries and sanitized error checks passed")
    }
}
