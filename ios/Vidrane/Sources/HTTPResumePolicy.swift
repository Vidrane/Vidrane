import Foundation

/// Response validation for an entire HTTP object or a resumed suffix.
enum HTTPResumeError: LocalizedError {
    case invalidResponse, changedEntity, invalidRange, unexpectedLength
    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "Некорректный HTTP-ответ при загрузке."
        case .changedEntity: return "Удалённый файл изменился. Повторите загрузку с начала."
        case .invalidRange: return "Сервер вернул неверный диапазон загрузки."
        case .unexpectedLength: return "Размер полученных данных не соответствует ответу сервера."
        }
    }
}

struct HTTPDownloadPlan {
    let offset: Int64
    let total: Int64?
    let etag: String?
}

enum HTTPResumePolicy {
    /// RFC entity-tag syntax, conservative ASCII subset. Weak validators
    /// cannot establish byte-for-byte identity across interrupted requests.
    static func strongTag(_ value: String?) -> String? {
        guard let value else { return nil }
        let bytes = Array(value.utf8)
        guard bytes.count >= 2, bytes.count <= 1024,
              bytes.first == 34, bytes.last == 34,
              bytes.dropFirst().dropLast().allSatisfy({ $0 == 33 || (35...126).contains($0) })
        else { return nil }
        return value
    }

    static func startOffset(partSize: Int64, etag: String?) -> Int64 {
        strongTag(etag) == nil ? 0 : max(0, partSize)
    }

    static func identityEncoding(_ response: HTTPURLResponse) -> Bool {
        (response.value(forHTTPHeaderField: "Content-Encoding") ?? "identity")
            .trimmingCharacters(in: .whitespaces).lowercased() == "identity"
    }

    static func plan(response: HTTPURLResponse, requestedOffset: Int64,
                     previousTag: String?) throws -> HTTPDownloadPlan {
        guard requestedOffset >= 0, identityEncoding(response) else {
            throw HTTPResumeError.invalidResponse
        }
        let tag = strongTag(response.value(forHTTPHeaderField: "ETag"))
        var contentLength: Int64?
        if let raw = response.value(forHTTPHeaderField: "Content-Length") {
            guard !raw.isEmpty, raw.utf8.allSatisfy({ (48...57).contains($0) }),
                  let length = Int64(raw) else { throw HTTPResumeError.unexpectedLength }
            contentLength = length
        }
        switch response.statusCode {
        case 200:
            guard response.value(forHTTPHeaderField: "Content-Range") == nil else {
                throw HTTPResumeError.invalidRange
            }
            return HTTPDownloadPlan(offset: 0, total: contentLength, etag: tag)
        case 206:
            if requestedOffset > 0 {
                guard let previous = strongTag(previousTag), tag == previous else {
                    throw HTTPResumeError.changedEntity
                }
            }
            guard let header = response.value(forHTTPHeaderField: "Content-Range") else {
                throw HTTPResumeError.invalidRange
            }
            let raw = header.withCString { vidrane_download_range_total($0, UInt64(requestedOffset)) }
            guard raw > 0, raw <= UInt64(Int64.max) else { throw HTTPResumeError.invalidRange }
            let total = Int64(raw)
            guard contentLength == nil || contentLength == total - requestedOffset else {
                throw HTTPResumeError.unexpectedLength
            }
            return HTTPDownloadPlan(offset: requestedOffset, total: total, etag: tag)
        case 416:
            throw HTTPResumeError.changedEntity
        default:
            throw HTTPResumeError.invalidResponse
        }
    }

    static func checkedLength(written: Int64, additional: Int, total: Int64?) throws -> Int64 {
        guard written >= 0, additional >= 0 else { throw HTTPResumeError.unexpectedLength }
        let (next, overflow) = written.addingReportingOverflow(Int64(additional))
        guard !overflow, total == nil || next <= total! else {
            throw HTTPResumeError.unexpectedLength
        }
        return next
    }
}
