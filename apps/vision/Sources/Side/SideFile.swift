import Foundation
import UniformTypeIdentifiers

/// A file that has to do with a thread: where it lies, and what of it to look at.
struct SideFile: Hashable, Sendable {
    enum Version: Hashable, Sendable {
        case current, committed
        case revision(String)
    }

    enum Place: Hashable, Sendable {
        /// The folder the thread works in, or its project's without one.
        case workspace(environmentID: String?, projectID: String?, Version)
        /// Anywhere on the thread's machine, by its whole path.
        case machine(environmentID: String?, hostID: String?, threadID: String?)
        /// What the thread's agent put aside.
        case storage(environmentID: String?, threadID: String?)
        /// Something the person added to a message.
        case attachment(projectID: String, name: String)
    }

    let place: Place
    let path: String
    var lines: ClosedRange<Int>?
    var isDeleted = false

    var name: String {
        if case .attachment(_, let name) = place { return name }
        return (path as NSString).lastPathComponent
    }

    /// The folder it's in, as far as that says something.
    var folder: String? {
        if case .attachment = place { return nil }
        let folder = (path as NSString).deletingLastPathComponent
        return folder.isEmpty ? nil : folder
    }

    /// Where to get it; nil for one nobody has.
    var request: ThreadBoard.Request? {
        let path = path.trimmingPrefix("/")
        switch place {
        case .workspace(let environmentID?, _, let version):
            let place = "environments/\(environmentID)"
            return switch version {
            case .current: .init(method: "GET", path: "\(place)/files/\(path)")
            case .committed: .init(method: "GET", path: "\(place)/revisions/HEAD/files/\(path)")
            case .revision(let name):
                // The server takes what's between two slashes for the name.
                name.contains("/")
                    ? nil : .init(method: "GET", path: "\(place)/revisions/\(name)/files/\(path)")
            }
        case .workspace(nil, let projectID?, _):
            return .init(method: "GET", path: "projects/\(projectID)/files/\(path)")
        case .workspace: return nil
        case .machine(_, let hostID?, _):
            return .init(method: "GET", path: "hosts/\(hostID)/files/\(path)")
        case .machine(_, nil, let threadID?):
            return .init(method: "GET", path: "threads/\(threadID)/host-files/\(path)")
        case .machine: return nil
        case .storage(_, let threadID?):
            return .init(method: "GET", path: "threads/\(threadID)/thread-storage/files/\(path)")
        case .storage: return nil
        case .attachment(let projectID, _):
            return .init(
                method: "GET", path: "projects/\(projectID)/attachments/content",
                query: [.init(name: "path", value: self.path)])
        }
    }

    // MARK: - What it is

    enum Kind: Equatable, Sendable {
        case markdown, page, picture, code
        /// An interface an agent described in A2UI.
        case surface
        /// A diagram for bb's plugin fmc.
        case diagram
        /// One the system can show, such as a PDF.
        case document

        var symbol: String {
            switch self {
            case .markdown: "text.document"
            case .page, .surface: "macwindow"
            case .picture: "photo"
            case .diagram: "flowchart"
            case .code: "chevron.left.forwardslash.chevron.right"
            case .document: "document"
            }
        }
    }

    var kind: Kind {
        if SurfaceText.fileEndings.contains(where: path.lowercased().hasSuffix) { return .surface }
        // The system would take it for one of Word's.
        if path.lowercased().hasSuffix(".fmc.dot") { return .diagram }
        let suffix = (path as NSString).pathExtension.lowercased()
        switch suffix {
        case "md", "markdown", "mdx": return .markdown
        case "html", "htm": return .page
        // Taken for a film.
        case "ts", "mts": return .code
        // Graphviz, and not Word.
        case "dot", "gv": return .code
        default: break
        }
        guard let type = UTType(filenameExtension: suffix) else { return .code }
        if type.conforms(to: .svg) { return .code }
        if type.conforms(to: .image) { return .picture }
        let isDocument = [UTType.pdf, .audiovisualContent, .rtf, .archive, .presentation, .spreadsheet]
            .contains { type.conforms(to: $0) }
        return isDocument || type.identifier.contains(/openxmlformats|microsoft|opendocument/) ? .document : .code
    }

    // MARK: - As a tab

    /// The kinds of tabs that show a file.
    init?(tab: JSONValue) {
        guard let path = tab["path"]?.string else { return nil }
        let environmentID = tab["environmentId"]?.string
        switch tab["kind"]?.string {
        case "workspace-file-preview":
            let version: Version =
                switch tab["source"]?["kind"]?.string {
                case "head": .committed
                case "merge-base": .revision(tab["source"]?["ref"]?.string ?? "")
                default: .current
                }
            place = .workspace(
                environmentID: environmentID, projectID: tab["projectId"]?.string, version)
        case "host-file-preview":
            place = .machine(
                environmentID: environmentID, hostID: tab["hostId"]?.string,
                threadID: tab["threadId"]?.string)
        case "thread-storage-file-preview":
            place = .storage(environmentID: environmentID, threadID: tab["threadId"]?.string)
        case "attachment-file-preview":
            guard let projectID = tab["projectId"]?.string else { return nil }
            place = .attachment(projectID: projectID, name: tab["name"]?.string ?? path)
        default: return nil
        }
        self.path = path
        isDeleted = tab["statusLabel"]?.string == "deleted"
        if let range = tab["lineRange"], let first = range["startLineNumber"]?.int,
            let last = range["endLineNumber"]?.int, first <= last
        {
            lines = first...last
        }
    }

    /// The file behind a plugin's view of it, which has the same in two parts.
    init?(owner: JSONValue) {
        guard case .object(var values) = owner, case .object(let inner)? = values["tab"] else {
            return nil
        }
        values.merge(inner) { $1 }
        self.init(tab: .object(values))
    }

    init(place: Place, path: String, lines: ClosedRange<Int>? = nil) {
        self.place = place
        self.path = path
        self.lines = lines
    }

    var tab: SideTab? {
        var values: [String: JSONValue] = [
            "path": .string(path),
            "lineRange": lines.map {
                [
                    "startLineNumber": .number(Double($0.lowerBound)),
                    "endLineNumber": .number(Double($0.upperBound)),
                ]
            } ?? .null,
        ]
        let kind: String
        var within: String?
        switch place {
        case .workspace(let environmentID, let projectID, let version):
            kind = "workspace-file-preview"
            within = environmentID ?? projectID.map { "project:\($0)" }
            values["environmentId"] = JSONValue(environmentID)
            values["projectId"] = JSONValue(projectID)
            values["statusLabel"] = isDeleted ? "deleted" : .null
            values["source"] =
                switch version {
                case .current: ["kind": "working-tree"]
                case .committed: ["kind": "head"]
                case .revision(let name): ["kind": "merge-base", "ref": .string(name)]
                }
        case .machine(let environmentID, let hostID, let threadID):
            kind = "host-file-preview"
            if let hostID {
                within = "host:\(hostID)"
            } else if let threadID, let environmentID {
                within = "thread:\(threadID):environment:\(environmentID)"
            }
            values["environmentId"] = JSONValue(environmentID)
            values["hostId"] = JSONValue(hostID)
            values["threadId"] = JSONValue(threadID)
        case .storage(let environmentID, let threadID):
            kind = "thread-storage-file-preview"
            within = threadID.map { "thread:\($0)" }
            values["environmentId"] = JSONValue(environmentID)
            values["threadId"] = JSONValue(threadID)
            values["isPinned"] = .bool(false)
        case .attachment(let projectID, let name):
            kind = "attachment-file-preview"
            within = "project:\(projectID)"
            values["projectId"] = .string(projectID)
            values["name"] = .string(name)
            values["lineRange"] = nil
        }
        values["kind"] = .string(kind)
        values["id"] = .string(SideTab.id(kind, path, in: within))
        return SideTab(.object(values))
    }
}

/// Where a link to a file in a message leads: "src/a.ts:12", "/tmp/a.md#L3-L9",
/// or the same for some editor.
struct FileLink: Equatable, Sendable {
    let path: String
    var lines: ClosedRange<Int>?

    init?(_ address: String) {
        var text = address.removingPercentEncoding ?? address
        if address.contains("://") {
            guard let url = URL(string: address), let scheme = url.scheme?.lowercased(),
                scheme == "file" || Self.editors.contains(scheme)
            else { return nil }
            text = url.path(percentEncoded: false) + (url.fragment().map { "#\($0)" } ?? "")
        } else if text.starts(with: /[A-Za-z][\w+.\-]*:(?!\d+([:\-]\d+)?$)/) {
            // "mailto:someone", but not "Makefile:12".
            return nil
        }
        if let match = text.wholeMatch(of: /(.*?)#L(\d+)(?:C\d+)?(?:-L?(\d+)(?:C\d+)?)?/) {
            (path, lines) = (String(match.1), Self.range(match.2, match.3))
        } else if let match = text.wholeMatch(of: /(.*?):(\d+)-(\d+)/) {
            (path, lines) = (String(match.1), Self.range(match.2, match.3))
        } else if let match = text.wholeMatch(of: /(.*?):(\d+)(?::\d+)?/) {
            (path, lines) = (String(match.1), Self.range(match.2, nil))
        } else {
            (path, lines) = (String(text.prefix { $0 != "#" }), nil)
        }
        guard !path.isEmpty, path != "/", !path.hasSuffix("/"), !path.contains("?") else {
            return nil
        }
    }

    /// One that nothing in is a line.
    init?(whole path: String) {
        guard !path.isEmpty else { return nil }
        self.path = path
    }

    private static let editors: Set = [
        "cursor", "devin", "vscode", "vscode-insiders", "windsurf",
    ]

    private static func range(_ first: Substring, _ last: Substring?) -> ClosedRange<Int>? {
        guard let first = Int(first), first > 0 else { return nil }
        let last = last.flatMap { Int($0) } ?? first
        return min(first, last)...max(first, last)
    }
}
