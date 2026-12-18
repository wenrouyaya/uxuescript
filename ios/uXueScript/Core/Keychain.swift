import Foundation
import Security

/// Raw iOS Keychain access for API keys (generic passwords, one per provider id).
/// Every call reports its `OSStatus`; `KeyStore` decides what to do with a failure.
enum Keychain {
    private static let service = "top.wenrouyaya.uxs.apikey"

    enum ReadResult {
        case found(String)
        case notFound
        case failed(OSStatus)
    }

    private static func baseQuery(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    static func read(_ account: String) -> ReadResult {
        var query = baseQuery(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return .notFound }
        guard status == errSecSuccess else { return .failed(status) }
        guard let data = result as? Data, let value = String(data: data, encoding: .utf8) else {
            return .failed(errSecDecode)
        }
        return value.isEmpty ? .notFound : .found(value)
    }

    /// Update the existing item, else add it.
    static func write(_ value: String, for account: String) -> OSStatus {
        let query = baseQuery(account)
        let data = Data(value.utf8)
        let update: [String: Any] = [kSecValueData as String: data]
        var status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            status = SecItemAdd(add as CFDictionary, nil)
            if status == errSecDuplicateItem {
                status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
            }
        }
        return status
    }

    /// `errSecItemNotFound` counts as success.
    static func delete(_ account: String) -> OSStatus {
        let status = SecItemDelete(baseQuery(account) as CFDictionary)
        return status == errSecItemNotFound ? errSecSuccess : status
    }

    static func deleteAll() -> OSStatus {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecItemNotFound ? errSecSuccess : status
    }

    static func describe(_ status: OSStatus) -> String {
        let text = SecCopyErrorMessageString(status, nil) as String? ?? "未知错误"
        if status == errSecMissingEntitlement {
            return "\(status) 缺少钥匙串权限（签名未包含 keychain-access-groups）"
        }
        return "\(status) \(text)"
    }
}

/// Fallback for sideloaded builds whose signature gives no usable keychain access group
/// (errSecMissingEntitlement -34018 and similar): a JSON map provider id → key in
/// Application Support/uXueScript/Secrets/apikeys.json, protected until first unlock and excluded
/// from backups. Not visible in the Files app (only Documents is shared).
enum FileKeyStore {
    private static let lock = NSLock()

    private static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("uXueScript", isDirectory: true)
            .appendingPathComponent("Secrets", isDirectory: true)
    }

    private static var fileURL: URL { directory.appendingPathComponent("apikeys.json") }

    private static func excludeFromBackup(_ url: URL) {
        var target = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? target.setResourceValues(values)
    }

    private static func loadUnlocked() throws -> [String: String] {
        let url = fileURL
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        let data = try Data(contentsOf: url)
        if data.isEmpty { return [:] }
        return try JSONDecoder().decode([String: String].self, from: data)
    }

    private static func storeUnlocked(_ keys: [String: String]) throws {
        let dir = directory
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        excludeFromBackup(dir)
        let url = fileURL
        if keys.isEmpty {
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
            return
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(keys)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        excludeFromBackup(url)
    }

    static func get(_ id: String) throws -> String? {
        lock.lock()
        defer { lock.unlock() }
        let value = try loadUnlocked()[id]
        return (value?.isEmpty ?? true) ? nil : value
    }

    static func set(_ value: String?, for id: String) throws {
        lock.lock()
        defer { lock.unlock() }
        var keys = try loadUnlocked()
        if let value, !value.isEmpty {
            keys[id] = value
        } else {
            guard keys.removeValue(forKey: id) != nil else { return }
        }
        try storeUnlocked(keys)
    }

    static func removeAll() throws {
        lock.lock()
        defer { lock.unlock() }
        let url = fileURL
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}

/// API keys live in the iOS Keychain instead of the desktop config.toml, keyed by provider id
/// (the `providers` dictionary key). Reads try the Keychain first, then the file fallback; a
/// save that the Keychain refuses (or cannot read back) goes to the file fallback.
enum KeyStore {
    enum Source: Equatable {
        case keychain
        case file
        case none

        var title: String {
            switch self {
            case .keychain: return "钥匙串"
            case .file: return "本地文件"
            case .none: return "未配置"
            }
        }
    }

    /// Statuses already logged, so a broken keychain does not flood the log on every UI refresh.
    private static var reported = Set<String>()
    private static let reportLock = NSLock()

    private static func reportOnce(_ tag: String, _ message: @autoclosure () -> String) {
        reportLock.lock()
        let fresh = reported.insert(tag).inserted
        reportLock.unlock()
        if fresh { logWarn(message()) }
    }

    static func lookup(_ id: String) -> (key: String?, source: Source) {
        switch Keychain.read(id) {
        case .found(let value):
            return (value, .keychain)
        case .notFound:
            break
        case .failed(let status):
            reportOnce("read:\(status)", "钥匙串读取失败（\(Keychain.describe(status))），改用本地文件中的 API Key")
        }
        do {
            if let value = try FileKeyStore.get(id) { return (value, .file) }
        } catch {
            reportOnce("file-read", "读取本地 API Key 文件失败: \(error.localizedDescription)")
        }
        return (nil, .none)
    }

    static func get(_ id: String) -> String? { lookup(id).key }

    /// Saves (non-empty value) or clears (nil / empty) the key of provider `id`.
    /// Throws when neither store could take the change.
    static func set(_ value: String?, for id: String) throws {
        guard let value, !value.isEmpty else {
            try clear(id)
            return
        }
        let status = Keychain.write(value, for: id)
        if status == errSecSuccess, case .found(let stored) = Keychain.read(id), stored == value {
            do {
                try FileKeyStore.set(nil, for: id)
            } catch {
                logWarn("清理本地 API Key 文件中 [\(id)] 的旧记录失败: \(error.localizedDescription)")
            }
            logInfo("AI Provider [\(id)] 的 API Key 已保存到钥匙串")
            return
        }
        let reason = status == errSecSuccess ? "写入后无法读回" : Keychain.describe(status)
        logWarn("钥匙串保存 AI Provider [\(id)] 的 API Key 失败（\(reason)），改存本地文件")
        do {
            try FileKeyStore.set(value, for: id)
        } catch {
            logError("API Key 保存失败：钥匙串（\(reason)）和本地文件（\(error.localizedDescription)）均不可用")
            throw QuizError("API Key 保存失败：钥匙串不可用（\(reason)），写入本地文件也失败（\(error.localizedDescription)）")
        }
        // A stale keychain item would shadow the file (reads try the keychain first).
        let deleted = Keychain.delete(id)
        if deleted != errSecSuccess {
            reportOnce("delete:\(deleted)", "删除钥匙串中的旧 API Key 失败（\(Keychain.describe(deleted))）")
        }
        guard get(id) == value else {
            throw QuizError("API Key 已写入本地文件，但钥匙串中的旧 Key 无法删除（\(Keychain.describe(deleted))），请重新安装应用后再试")
        }
        logInfo("AI Provider [\(id)] 的 API Key 已保存到本地文件（钥匙串不可用）")
    }

    private static func clear(_ id: String) throws {
        let status = Keychain.delete(id)
        var fileError: Error?
        do {
            try FileKeyStore.set(nil, for: id)
        } catch {
            fileError = error
        }
        if get(id) != nil {
            var reasons: [String] = []
            if status != errSecSuccess { reasons.append("钥匙串：\(Keychain.describe(status))") }
            if let fileError { reasons.append("本地文件：\(fileError.localizedDescription)") }
            throw QuizError("清除 API Key 失败（\(reasons.joined(separator: "；"))）")
        }
        logInfo("AI Provider [\(id)] 的 API Key 已清除")
    }

    static func removeAll() {
        let status = Keychain.deleteAll()
        if status != errSecSuccess {
            logWarn("清除钥匙串中的 API Key 失败（\(Keychain.describe(status))）")
        }
        do {
            try FileKeyStore.removeAll()
        } catch {
            logWarn("删除本地 API Key 文件失败: \(error.localizedDescription)")
        }
    }
}
