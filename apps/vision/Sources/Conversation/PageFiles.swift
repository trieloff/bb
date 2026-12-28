import UniformTypeIdentifiers
import WebKit

/// Hands a page that's a file itself what stands around it: its pictures, styles and
/// scripts. It can show them, but a script of its can read none, except for what pages
/// are made of, from the page's own folder.
@MainActor
final class PageFiles: NSObject, WKURLSchemeHandler {
    static let scheme = "bb-file"

    /// A part of a film, and where it is in the whole: "bytes 0-99/2000".
    struct Part {
        let data: Data
        let place: String
    }

    /// Where the page's own addresses start from.
    let base: String
    /// The page's own address. Only from there do its scripts find others by `import()`.
    let address: URL?
    /// What's at that address: the page, made ready.
    var document = ""
    private let folder: String
    private let read: (_ path: String) async throws -> Data
    private let readPart: ((_ path: String, _ range: String) async throws -> Part?)?
    private var tasks: [ObjectIdentifier: Task<Void, Never>] = [:]

    /// - Parameter readPart: nil where only whole files can be had.
    init(
        folder: String, page: String = "", read: @escaping (_ path: String) async throws -> Data,
        readPart: ((_ path: String, _ range: String) async throws -> Part?)? = nil
    ) {
        let steps = folder.split(separator: "/")
        self.folder = "/" + steps.map { $0 + "/" }.joined()
        (self.read, self.readPart) = (read, readPart)
        var address = URLComponents()
        (address.scheme, address.host, address.path) = (Self.scheme, "here", self.folder)
        base = address.string ?? "\(Self.scheme)://here/"
        address.path += page
        self.address = page.isEmpty ? nil : address.url
    }

    func webView(_ view: WKWebView, start task: any WKURLSchemeTask) {
        let id = ObjectIdentifier(task)
        tasks[id] = Task {
            let answer = await answer(
                to: task.request.url, range: task.request.value(forHTTPHeaderField: "Range"))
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

    func answer(to url: URL?, range: String? = nil) async -> (HTTPURLResponse, Data)? {
        guard let url else { return nil }
        let path = url.path(percentEncoded: false)
        if let address, path == address.path(percentEncoded: false) {
            return HTTPURLResponse(
                url: url, statusCode: 200, httpVersion: nil,
                headerFields: ["Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store"]
            ).map { ($0, Data(document.utf8)) }
        }
        // A film is asked for in a hundred small parts. All of it each time would take for ever.
        if let range, Self.isFilm(path), let part = try? await readPart?(path, range) {
            var headers = headers(of: path)
            headers["Accept-Ranges"] = "bytes"
            headers["Content-Range"] = part.place
            headers["Content-Length"] = String(part.data.count)
            return HTTPURLResponse(url: url, statusCode: 206, httpVersion: nil, headerFields: headers)
                .map { ($0, part.data) }
        }
        let data = try? await read(path)
        return HTTPURLResponse(
            url: url, statusCode: data == nil ? 404 : 200, httpVersion: nil, headerFields: headers(of: path)
        ).map { ($0, data ?? Data()) }
    }

    private static func isFilm(_ path: String) -> Bool {
        UTType(filenameExtension: (path as NSString).pathExtension.lowercased())?.conforms(to: .audiovisualContent) == true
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
