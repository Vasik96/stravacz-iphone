import Foundation

/// Lenient JSON reading with the semantics of Android's `org.json` `opt*` methods: the server mixes
/// numbers and strings freely. Unlike Android, a JSON `null` reads as an empty string.
typealias JSONObject = [String: Any]

func jsonString(_ value: Any?) -> String {
    switch value {
    case let s as String: return s
    case let n as NSNumber:
        if CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue ? "true" : "false" }
        return n.stringValue
    default: return ""
    }
}

extension Dictionary where Key == String, Value == Any {
    func str(_ key: String) -> String { jsonString(self[key]) }
    func int(_ key: String, _ fallback: Int = 0) -> Int {
        Int(str(key)) ?? Double(str(key)).map { Int($0) } ?? fallback
    }
    func obj(_ key: String) -> JSONObject? { self[key] as? JSONObject }
    func arr(_ key: String) -> [Any] { self[key] as? [Any] ?? [] }
    func objects(_ key: String) -> [JSONObject] { arr(key).compactMap { $0 as? JSONObject } }
    /// The "$" attribute objects of an XML element array; [""] (an empty element) gives nothing.
    func attrs(_ key: String) -> [JSONObject] { objects(key).compactMap { $0.obj("$") } }
}

extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var nonBlank: String? { isBlank ? nil : self }
    var money: Double? { Double(trimmed.replacingOccurrences(of: ",", with: ".")) }

    /// Whether the whole string or a part of it matches `pattern` (case-insensitive).
    func matches(_ pattern: String) -> Bool {
        range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    func captures(_ pattern: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: self, range: NSRange(startIndex..., in: self)) else { return nil }
        return (1..<match.numberOfRanges).map { i in
            Range(match.range(at: i), in: self).map { String(self[$0]) } ?? ""
        }
    }
}
