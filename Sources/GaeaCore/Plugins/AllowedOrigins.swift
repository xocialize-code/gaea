import Foundation

/// The browser origins an operator lets call this server's MES API (AB-A-0384, MES Base §3.2).
///
/// MES refuses a request whose `Origin` header names an origin outside the engine's allowlist, and the list is empty by
/// default, so no web page reaches Gaea until its operator adds one. A native client sends no `Origin` and isn't
/// affected. Each entry is one exact origin, `scheme://host[:port]` as a browser sends it: http or https, no path, no
/// wildcard, never `null` (AB-L-0218: a server on 127.0.0.1 is reachable by any page, and CORS stops the page reading
/// the reply, not the request running).
///
/// The list lives in gaea.sqlite (`gaea origins`, Settings' General tab). `--allow-origin` adds one for a launch only.
public enum AllowedOrigins {
    /// The gaea.sqlite setting: a JSON array of origins, sorted.
    public static let setting = "mes.allowed_origins"

    public struct Invalid: Error, CustomStringConvertible {
        public let description: String
    }

    /// `text` as the origin a browser would send, or why it can't be one. The scheme and host are lower-cased and a
    /// default port (80 for http, 443 for https) is dropped, since browsers leave it out.
    public static func normalize(_ text: String) throws -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        func invalid(_ why: String) -> Invalid { Invalid(description: "\(text.isEmpty ? "an empty origin" : text) isn't an origin: \(why)") }
        guard !text.isEmpty else { throw invalid("give scheme://host[:port], e.g. http://127.0.0.1:5185") }
        guard text.lowercased() != "null" else { throw invalid("null would let any sandboxed page or file in") }
        guard !text.contains("*") else { throw invalid("wildcards aren't allowed; give each origin exactly") }
        guard let parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased() else {
            throw invalid("give scheme://host[:port], e.g. http://127.0.0.1:5185")
        }
        guard scheme == "http" || scheme == "https" else { throw invalid("the scheme must be http or https") }
        guard var host = parts.host?.lowercased(), !host.isEmpty else { throw invalid("it has no host") }
        guard parts.user == nil, parts.password == nil else { throw invalid("an origin has no user or password") }
        guard parts.path.isEmpty || parts.path == "/" else { throw invalid("an origin has no path (\(parts.path))") }
        guard parts.query == nil, parts.fragment == nil else { throw invalid("an origin has no query or fragment") }
        if host.contains(":"), !host.hasPrefix("[") { host = "[\(host)]" }
        var origin = "\(scheme)://\(host)"
        if let port = parts.port {
            guard (1...65535).contains(port) else { throw invalid("the port must be 1 to 65535") }
            if !(scheme == "http" && port == 80) && !(scheme == "https" && port == 443) { origin += ":\(port)" }
        }
        return origin
    }

    /// The operator's origins, sorted; empty when none are kept.
    public static func stored(_ database: GaeaDatabase) -> [String] {
        guard let text = (try? database.setting(setting)) ?? nil,
              let list = try? JSONDecoder().decode([String].self, from: Data(text.utf8)) else { return [] }
        return list.sorted()
    }

    /// Adds or removes one origin (normalized first) and returns the list kept.
    @discardableResult
    public static func change(_ database: GaeaDatabase, add: String? = nil, remove: String? = nil) throws -> [String] {
        var list = Set(stored(database))
        if let add { list.insert(try normalize(add)) }
        if let remove {
            let origin = (try? normalize(remove)) ?? remove
            guard list.remove(origin) != nil else {
                throw Invalid(description: "\(origin) isn't on the list\(list.isEmpty ? " (it's empty)" : ": \(list.sorted().joined(separator: ", "))")")
            }
        }
        let sorted = list.sorted()
        try database.setSetting(setting, sorted.isEmpty ? nil : String(decoding: try JSONEncoder().encode(sorted), as: UTF8.self))
        return sorted
    }
}
