import Foundation

/// Never persist or display arbitrary descriptions from URLSession or
/// third-party transports: they can include signed URLs, credentials or paths.
enum SafeNetworkError {
    static func message(_ error: Error) -> String {
        if let trusted = error as? LocalFileError { return trusted.errorDescription ?? fallback }
        if let trusted = error as? WebDAVError { return trusted.errorDescription ?? fallback }
        if let trusted = error as? WebDAVStreamError { return trusted.errorDescription ?? fallback }
        if let trusted = error as? SFTPError { return trusted.errorDescription ?? fallback }
        if let trusted = error as? SMBError { return trusted.errorDescription ?? fallback }
        if let trusted = error as? HTTPResumeError { return trusted.errorDescription ?? fallback }
        if let trusted = error as? RemoteTransferError { return trusted.errorDescription ?? fallback }
        if error is CancellationError { return "Операция отменена." }
        if let cocoa = error as? CocoaError {
            switch cocoa.code {
            case .fileReadNoPermission, .fileWriteNoPermission: return "Недостаточно прав для операции с файлом."
            case .fileNoSuchFile, .fileReadNoSuchFile: return "Файл не найден."
            case .fileWriteOutOfSpace: return "Недостаточно свободного места."
            case .fileWriteFileExists: return "Файл уже существует."
            case .userCancelled: return "Операция отменена."
            default: return "Не удалось выполнить файловую операцию."
            }
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut: return "Превышено время ожидания ответа."
            case .notConnectedToInternet, .networkConnectionLost: return "Сетевое соединение недоступно или прервано."
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed: return "Не удалось подключиться к серверу."
            case .userAuthenticationRequired: return "Сервер требует авторизацию."
            case .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot,
                 .serverCertificateNotYetValid, .secureConnectionFailed, .clientCertificateRejected,
                 .clientCertificateRequired: return "Не удалось установить доверенное TLS-соединение."
            case .cancelled: return "Операция отменена."
            default: return fallback
            }
        }
        return fallback
    }

    private static let fallback = "Операция не завершена. Проверьте подключение, доступ и повторите попытку."
}
