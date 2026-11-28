import Foundation

enum WebDAVStreamError: LocalizedError {
    case unsupportedRange
    case invalidResponse
    case invalidRange
    case stopped

    var errorDescription: String? {
        switch self {
        case .unsupportedRange:
            return "Сервер не поддерживает HTTP Range. Используйте «Скачать и воспроизвести»."
        case .invalidResponse:
            return "Некорректный ответ WebDAV-сервера при потоковом чтении."
        case .invalidRange:
            return "Сервер вернул неверный диапазон байтов."
        case .stopped:
            return "Поток был остановлен."
        }
    }
}

