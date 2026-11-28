import Foundation

enum SMBError: LocalizedError {
    case invalidConnection
    case invalidPath
    case missingPassword
    case unsupported
    case truncated
    case outsideShare

    var errorDescription: String? {
        switch self {
        case .invalidConnection: return "Укажите корректный SMB-хост, общую папку и пользователя."
        case .invalidPath: return "Неверный путь внутри SMB-ресурса."
        case .missingPassword: return "Не удалось получить пароль SMB из Keychain."
        case .unsupported: return "Тип файла или протокол SMB-сервера не поддерживается."
        case .truncated: return "SMB-сервер вернул неполный фрагмент файла."
        case .outsideShare: return "Путь выходит за пределы выбранного SMB-каталога."
        }
    }
}

enum SMBPath {
    static func normalized(_ input: String) throws -> String {
        let value = input.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if value.isEmpty { return "" }
        let segments = value.split(separator: "/", omittingEmptySubsequences: false)
        guard !segments.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }),
              !value.contains("\\"),
              !value.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              }) else { throw SMBError.invalidPath }
        return segments.joined(separator: "/")
    }

    static func allowed(_ path: String, root: String) -> Bool {
        guard let normalized = try? self.normalized(path), normalized == path,
              let normalizedRoot = try? self.normalized(root), normalizedRoot == root else { return false }
        return root.isEmpty || path == root || path.hasPrefix(root + "/")
    }

    static func child(_ name: String, directory: String, root: String) throws -> String {
        guard !name.isEmpty, name != ".", name != "..",
              !name.contains("/"), !name.contains("\\"),
              !name.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              }) else { throw SMBError.invalidPath }
        let result = try normalized(directory.isEmpty ? name : directory + "/" + name)
        guard allowed(result, root: root) else { throw SMBError.outsideShare }
        return result
    }
}

