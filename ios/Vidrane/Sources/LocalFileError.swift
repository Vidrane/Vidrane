import Foundation

enum LocalFileError: LocalizedError {
    case invalidName
    case invalidLocation
    case targetExists
    case sameFolder
    case unsupportedSubtitle

    var errorDescription: String? {
        switch self {
        case .invalidName: return "Недопустимое имя. Уберите разделители пути и скрытые имена."
        case .invalidLocation: return "Операция разрешена только внутри медиатеки Vidrane."
        case .targetExists: return "Файл или папка с таким названием уже существует."
        case .sameFolder: return "Нельзя поместить папку внутрь самой себя."
        case .unsupportedSubtitle: return "Поддерживаются SRT, ASS, SSA и VTT."
        }
    }
}

