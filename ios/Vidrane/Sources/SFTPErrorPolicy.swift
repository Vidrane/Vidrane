import Foundation

enum SFTPError: LocalizedError {
    case invalidServer
    case invalidPath
    case invalidHostKey
    case missingPassword
    case escapedRoot
    case unsupportedEntry
    case incompleteTransfer

    var errorDescription: String? {
        switch self {
        case .invalidServer: return "Укажите корректный хост, порт и имя пользователя."
        case .invalidPath: return "Используйте абсолютный SFTP-путь без .. или ."
        case .invalidHostKey:
            return "Нужен проверенный публичный ключ SSH-сервера в формате OpenSSH."
        case .missingPassword: return "Пароль SFTP отсутствует в Keychain."
        case .escapedRoot: return "SFTP-путь выходит за пределы выбранной папки."
        case .unsupportedEntry: return "Символические ссылки и неизвестные типы файлов пока не поддерживаются."
        case .incompleteTransfer: return "SFTP-сервер неожиданно завершил передачу файла."
        }
    }
}

enum SFTPPathPolicy {
    static func normalize(_ path: String) throws -> String {
        guard path.hasPrefix("/"),
              !path.contains("\\"),
              !path.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              }) else { throw SFTPError.invalidPath }
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        guard !parts.contains(where: { $0 == "." || $0 == ".." }) else {
            throw SFTPError.invalidPath
        }
        return parts.isEmpty ? "/" : "/" + parts.joined(separator: "/")
    }

    static func inside(_ candidate: String, root: String) -> Bool {
        guard let normalized = try? normalize(candidate), normalized == candidate,
              let normalizedRoot = try? normalize(root), normalizedRoot == root else { return false }
        return root == "/" ? candidate.hasPrefix("/") :
            candidate == root || candidate.hasPrefix(root + "/")
    }

    static func child(_ name: String, in directory: String, root: String) throws -> String {
        guard !name.isEmpty, name != ".", name != "..",
              !name.contains("/"), !name.contains("\\"),
              !name.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              }) else { throw SFTPError.invalidPath }
        let candidate = try normalize(directory == "/" ? "/" + name : directory + "/" + name)
        guard inside(candidate, root: root) else { throw SFTPError.escapedRoot }
        return candidate
    }
}

