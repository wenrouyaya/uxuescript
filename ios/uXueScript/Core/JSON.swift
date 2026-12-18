import Foundation

/// Dynamic JSON value whose compact serialization matches `serde_json::Value`
/// without the `preserve_order` feature: object keys are emitted in sorted
/// order, no whitespace, non-ASCII characters are written as-is and only `"`,
/// `\` and control characters are escaped. The prompt text sent to the model is
/// built from this, so it is byte-compatible with the desktop app.
enum JSON: Equatable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([JSON])
    case object([String: JSON])

    // MARK: Parsing

    static func parse(_ text: String) throws -> JSON {
        try parse(Data(text.utf8))
    }

    static func parse(_ data: Data) throws -> JSON {
        let object = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        return from(foundation: object)
    }

    static func from(foundation value: Any) -> JSON {
        switch value {
        case is NSNull:
            return .null
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return .bool(number.boolValue)
            }
            let type = String(cString: number.objCType)
            if type == "d" || type == "f" {
                let double = number.doubleValue
                return .double(double)
            }
            return .int(number.int64Value)
        case let string as String:
            return .string(string)
        case let array as [Any]:
            return .array(array.map { from(foundation: $0) })
        case let dict as [String: Any]:
            var result: [String: JSON] = [:]
            for (key, item) in dict { result[key] = from(foundation: item) }
            return .object(result)
        default:
            return .string(String(describing: value))
        }
    }

    // MARK: Access

    subscript(key: String) -> JSON? {
        if case .object(let dict) = self { return dict[key] }
        return nil
    }

    subscript(index: Int) -> JSON? {
        if case .array(let items) = self, index >= 0, index < items.count { return items[index] }
        return nil
    }

    /// RFC 6901 pointer, like `serde_json::Value::pointer`.
    func pointer(_ path: String) -> JSON? {
        if path.isEmpty { return self }
        guard path.hasPrefix("/") else { return nil }
        var current: JSON? = self
        for raw in path.dropFirst().split(separator: "/", omittingEmptySubsequences: false) {
            let token = String(raw).replacingOccurrences(of: "~1", with: "/").replacingOccurrences(of: "~0", with: "~")
            guard let value = current else { return nil }
            switch value {
            case .object(let dict):
                current = dict[token]
            case .array(let items):
                guard let index = Int(token), index >= 0, index < items.count else { return nil }
                current = items[index]
            default:
                return nil
            }
        }
        return current
    }

    var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    var doubleValue: Double? {
        switch self {
        case .int(let value): return Double(value)
        case .double(let value): return value
        default: return nil
        }
    }

    var intValue: Int? {
        switch self {
        case .int(let value): return Int(value)
        case .double(let value):
            if value.rounded() == value, abs(value) < 9.0e15 { return Int(value) }
            return nil
        default: return nil
        }
    }

    var arrayValue: [JSON]? {
        if case .array(let items) = self { return items }
        return nil
    }

    var objectValue: [String: JSON]? {
        if case .object(let dict) = self { return dict }
        return nil
    }

    var isNull: Bool {
        if case .null = self { return true }
        return false
    }

    // MARK: Serialization

    /// Compact text identical to `serde_json::to_string(&value)`.
    var serialized: String {
        var out = ""
        write(into: &out)
        return out
    }

    private func write(into out: inout String) {
        switch self {
        case .null:
            out += "null"
        case .bool(let value):
            out += value ? "true" : "false"
        case .int(let value):
            out += String(value)
        case .double(let value):
            out += JSON.format(double: value)
        case .string(let value):
            JSON.writeString(value, into: &out)
        case .array(let items):
            out += "["
            for (index, item) in items.enumerated() {
                if index > 0 { out += "," }
                item.write(into: &out)
            }
            out += "]"
        case .object(let dict):
            out += "{"
            let keys = dict.keys.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
            for (index, key) in keys.enumerated() {
                if index > 0 { out += "," }
                JSON.writeString(key, into: &out)
                out += ":"
                dict[key]!.write(into: &out)
            }
            out += "}"
        }
    }

    static func format(double value: Double) -> String {
        if !value.isFinite { return "null" }
        // Swift prints the shortest round-trip representation, like ryu in serde_json.
        var text = "\(value)"
        if text.contains("e") {
            // serde_json writes 1e21 as "1e21"; Swift writes "1e+21".
            text = text.replacingOccurrences(of: "e+", with: "e")
            return text
        }
        if !text.contains(".") { text += ".0" }
        return text
    }

    static func writeString(_ value: String, into out: inout String) {
        out += "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            default:
                if scalar.value < 0x20 {
                    let hex = String(scalar.value, radix: 16)
                    out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        out += "\""
    }

    /// Foundation object for JSONSerialization (used only where byte exactness does not matter).
    var foundation: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let value): return value
        case .int(let value): return value
        case .double(let value): return value
        case .string(let value): return value
        case .array(let items): return items.map { $0.foundation }
        case .object(let dict): return dict.mapValues { $0.foundation }
        }
    }
}

extension JSON {
    static func from(_ value: String?) -> JSON {
        guard let value else { return .null }
        return .string(value)
    }

    static func from(_ value: Int?) -> JSON {
        guard let value else { return .null }
        return .int(Int64(value))
    }

    static func from(_ value: Double?) -> JSON {
        guard let value else { return .null }
        return .double(value)
    }
}
