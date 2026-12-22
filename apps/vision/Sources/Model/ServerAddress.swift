import Foundation

/// The rules for server addresses and the page paths inside them. They follow
/// the iPhone and iPad shell (apps/mobile/src/lib/shell/shell-url.ts and
/// lib/profiles/direct-url.ts), so both open the same pages.
enum ServerAddress {
    struct Problem: Error, Equatable, LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Checks an address the person typed, and drops what isn't part of it.
    static func validateDirect(_ input: String) -> Result<URL, Problem> {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(Problem(message: "Enter a server URL.")) }
        guard trimmed.contains("://") else {
            return .failure(Problem(message: "Start the URL with http:// or https://."))
        }
        guard let components = URLComponents(string: trimmed),
            let host = components.host, !host.isEmpty
        else {
            return .failure(Problem(message: "That URL is not valid."))
        }
        guard let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme) else {
            return .failure(Problem(message: "Use an address that starts with http:// or https://."))
        }
        if scheme == "http", !allowsCleartext(host) {
            return .failure(
                Problem(
                    message:
                        "Plain http:// only works for IP addresses and .local names. Use https:// for domain names."
                ))
        }
        var normalized = URLComponents()
        normalized.scheme = scheme
        normalized.host = host.lowercased()
        normalized.port = components.port
        normalized.path = trimmingTrailingSlashes(components.path)
        guard let url = normalized.url else {
            return .failure(Problem(message: "That URL is not valid."))
        }
        return .success(url)
    }

    private static func allowsCleartext(_ host: String) -> Bool {
        let host = host.lowercased()
        if host.contains(":") || host.hasPrefix("[") { return true }
        let octets = host.split(separator: ".", omittingEmptySubsequences: false)
        if octets.count == 4, octets.allSatisfy({ UInt8($0) != nil }) { return true }
        return !host.contains(".") || host.hasSuffix(".local") || host.hasSuffix(".localhost")
    }

    static func pageURL(server: URL, path: String) -> URL? {
        let base = trimmingTrailingSlashes(server.absoluteString)
        if path.isEmpty || path == "/" { return URL(string: base + "/") }
        return URL(string: base + (path.hasPrefix("/") ? path : "/" + path))
    }

    static func origin(_ url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), let host = url.host()?.lowercased() else {
            return nil
        }
        let standardPort = scheme == "https" ? 443 : 80
        guard let port = url.port, port != standardPort else { return "\(scheme)://\(host)" }
        return "\(scheme)://\(host):\(port)"
    }

    /// Whether `url` is a page of `server`, rather than somewhere else.
    static func isPage(_ url: URL, of server: URL) -> Bool {
        guard let target = origin(url), target == origin(server) else { return false }
        let prefix = trimmingTrailingSlashes(server.path())
        let path = url.path()
        return prefix.isEmpty || path == prefix || path.hasPrefix(prefix + "/")
    }

    static func pagePath(_ url: URL, of server: URL) -> String? {
        guard isPage(url, of: server) else { return nil }
        let prefix = trimmingTrailingSlashes(server.path())
        let path = String(url.path().dropFirst(prefix.count))
        let query = url.query().map { "?\($0)" } ?? ""
        return (path.isEmpty ? "/" : path) + query
    }

    /// A path the web app may be asked to go to: one leading slash, never a host.
    static func isAppPath(_ path: String) -> Bool {
        path.hasPrefix("/") && !path.hasPrefix("//") && path.count <= 4096
    }

    private static func trimmingTrailingSlashes(_ value: String) -> String {
        var value = value
        while value.hasSuffix("/") { value.removeLast() }
        return value
    }
}
