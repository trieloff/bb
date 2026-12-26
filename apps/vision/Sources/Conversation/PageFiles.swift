import UniformTypeIdentifiers
import WebKit

/// Hands a page that's a file itself what stands around it: its pictures, styles and
/// scripts. It can show them, but a script of its can read none, except for what pages
/// are made of, from the page's own folder.
@MainActor
final class PageFiles: NSObject, WKURLSchemeHandler {
    static let scheme = "bb-file"

    /// Where the page's own addresses start from.
    let base: String
    private let folder: String
    private let read: (_ path: String) async throws -> Data
    private var tasks: [ObjectIdentifier: Task<Void, Never>] = [:]

    init(folder: String, read: @escaping (_ path: String) async throws -> Data) {
        let steps = folder.split(separator: "/")
        self.folder = "/" + steps.map { $0 + "/" }.joined()
        self.read = read
        var address = URLComponents()
        (address.scheme, address.host, address.path) = (Self.scheme, "here", self.folder)
        base = address.string ?? "\(Self.scheme)://here/"
    }

    func webView(_ view: WKWebView, start task: any WKURLSchemeTask) {
        let id = ObjectIdentifier(task)
        tasks[id] = Task {
            let answer = await answer(to: task.request.url)
            // WebKit takes nothing for one that it stopped.
            guard tasks.removeValue(forKey: id) != nil else { return }
            guard let (response, data) = answer else { return task.didFailWithError(URLError(.badURL)) }
            task.didReceive(response)
            task.didReceive(data)
            task.didFinish()
        }
    }

    func webView(_ view: WKWebView, stop task: any WKURLSchemeTask) {
        tasks.removeValue(forKey: ObjectIdentifier(task))?.cancel()
    }

    func answer(to url: URL?) async -> (HTTPURLResponse, Data)? {
        guard let url else { return nil }
        let path = url.path(percentEncoded: false)
        let data = try? await read(path)
        return HTTPURLResponse(
            url: url, statusCode: data == nil ? 404 : 200, httpVersion: nil, headerFields: headers(of: path)
        ).map { ($0, data ?? Data()) }
    }

    private func headers(of path: String) -> [String: String] {
        let suffix = (path as NSString).pathExtension.lowercased()
        let type =
            ["js", "mjs"].contains(suffix)
            ? "text/javascript" : UTType(filenameExtension: suffix)?.preferredMIMEType
        var headers = [
            "Content-Type": (type ?? "application/octet-stream")
                + (type?.hasPrefix("text/") == true ? "; charset=utf-8" : ""),
            "X-Content-Type-Options": "nosniff",
        ]
        // Modules and fonts are only taken with this.
        if path.hasPrefix(folder), ["js", "mjs", "css", "woff", "woff2", "ttf", "otf"].contains(suffix) {
            headers["Access-Control-Allow-Origin"] = "*"
        }
        return headers
    }
}
