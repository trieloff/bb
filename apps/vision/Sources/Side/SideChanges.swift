import Foundation
import Observation

/// A file that isn't as it was before the thread's work.
struct ChangedFile: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable {
        case added, modified, deleted, renamed, copied, type_changed

        var symbol: String {
            switch self {
            case .added, .copied: "plus"
            case .deleted: "minus"
            case .modified, .type_changed: "pencil"
            case .renamed: "arrow.right"
            }
        }

        var title: String {
            switch self {
            case .added: "Added"
            case .copied: "Copied"
            case .deleted: "Deleted"
            case .modified, .type_changed: "Changed"
            case .renamed: "Renamed"
            }
        }
    }

    struct ID: Hashable, Sendable {
        let environmentID, path: String
    }

    let id: ID
    let kind: Kind
    let previousPath: String?
    let additions, deletions: Int
    let isBinary: Bool
    /// Whether the server won't say what changed in it.
    let isTooLarge: Bool
    let revision: String
    /// How the plugin calls its patch.
    let key: String

    var name: String { (id.path as NSString).lastPathComponent }
    var folder: String? {
        let folder = (id.path as NSString).deletingLastPathComponent
        return folder.isEmpty ? nil : folder
    }
}

/// What changed in the folders a thread works in, as the Git plugin tells it.
@MainActor
@Observable
final class SideChanges {
    enum Phase: Equatable {
        case loading, ready
        case failed(String)
    }

    enum Patch: Equatable {
        case lines([CodeLine], isCut: Bool)
        case failed(String)
    }

    private(set) var phase = Phase.loading
    private(set) var files: [ChangedFile] = []
    /// What it's compared with, if not only with the last commit.
    private(set) var base: String?
    private(set) var patches: [String: Patch] = [:]
    @ObservationIgnored private var environmentIDs: [String] = []
    @ObservationIgnored private let send: (ThreadBoard.Request) async throws -> Data

    init(send: @escaping (ThreadBoard.Request) async throws -> Data) { self.send = send }

    subscript(_ id: ChangedFile.ID) -> ChangedFile? { files.first { $0.id == id } }

    func load(_ environmentIDs: [String]) async {
        self.environmentIDs = environmentIDs
        do {
            let bases = try await bases()
            var files: [ChangedFile] = []
            var patches: [String: Patch] = [:]
            for id in environmentIDs {
                // One that's gone doesn't hide the others.
                guard let base = bases[id] else { continue }
                let data = try await rpc("files", Input(environmentId: id, target: .init(base)))
                let answer = try Self.read(data, environmentID: id, base: base)
                files += answer.files
                patches.merge(answer.patches) { $1 }
            }
            base = environmentIDs.first.flatMap { bases[$0] ?? nil }
            // Those read before, as long as they're still about the same.
            let known = Set(files.map(\.key))
            for (key, patch) in self.patches where known.contains(key) && patches[key] == nil {
                patches[key] = patch
            }
            self.files = files
            self.patches = patches
            phase = .ready
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            if files.isEmpty { phase = .failed(error.localizedDescription) }
        }
    }

    func loadPatch(of file: ChangedFile) async {
        guard patches[file.key] == nil, !file.isBinary, !file.isTooLarge else { return }
        do {
            let data = try await rpc("patches", ["keys": [file.key]])
            let answers = try PluginAnswer.result([String: PatchAnswer].self, data)
            patches[file.key] =
                answers[file.key]?.patch.map { $0.lines } ?? .failed("bb can’t show this change.")
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            patches[file.key] = .failed(error.localizedDescription)
        }
    }

    // MARK: - The plugin

    struct Target: Encodable, Equatable {
        let type: String
        let mergeBaseBranch: String?

        init(_ base: String?) {
            type = base == nil ? "uncommitted" : "all"
            mergeBaseBranch = base
        }
    }

    private struct Input: Encodable {
        let environmentId: String
        let target: Target
        let ignoreWhitespace = false
    }

    fileprivate struct RawPatch: Decodable {
        let path, patch: String
        let truncated: Bool

        var lines: Patch { .lines(CodeLine.lines(ofPatch: patch), isCut: truncated) }
    }

    private struct PatchAnswer: Decodable { let patch: RawPatch? }

    private func rpc(_ method: String, _ input: some Encodable) async throws -> Data {
        try await send(
            .init(
                method: "POST", path: "plugins/bb--git/rpc/\(method)",
                body: try JSONEncoder().encode(input)))
    }

    /// The branch each folder's work will go to; nil for one without.
    private func bases() async throws -> [String: String?] {
        struct Row: Decodable {
            struct Workspace: Decodable {
                struct Base: Decodable { let mergeBaseBranch: String? }
                let mergeBase: Base?
            }
            let workspace: Workspace?
        }
        guard !environmentIDs.isEmpty else { return [:] }
        let rows = try PluginAnswer.result(
            [String: Row].self, await rpc("status", ["keys": environmentIDs]))
        return rows.compactMapValues { row in row.workspace.map { $0.mergeBase?.mergeBaseBranch } }
    }

    nonisolated static func read(
        _ data: Data, environmentID: String, base: String?
    ) throws -> (files: [ChangedFile], patches: [String: Patch]) {
        struct Answer: Decodable {
            struct File: Decodable {
                let path: String
                let previousPath: String?
                let changeKind: String
                let additions, deletions: Int
                let binary: Bool
                let loadMode, revision: String
            }
            let files: [File]?
            let initialPatches: [RawPatch]?
        }
        let answer = try PluginAnswer.result(Answer.self, data)
        let files = (answer.files ?? []).map { file in
            ChangedFile(
                id: .init(environmentID: environmentID, path: file.path),
                kind: .init(rawValue: file.changeKind) ?? .modified,
                previousPath: file.previousPath, additions: file.additions,
                deletions: file.deletions, isBinary: file.binary,
                isTooLarge: file.loadMode == "too_large", revision: file.revision,
                key: key(environmentID, base, file.path, file.revision))
        }
        let keys = Dictionary(files.map { ($0.id.path, $0.key) }, uniquingKeysWith: { $1 })
        let patches = (answer.initialPatches ?? []).compactMap { patch in
            keys[patch.path].map { ($0, patch.lines) }
        }
        return (files, Dictionary(patches, uniquingKeysWith: { $1 }))
    }

    /// The same text the plugin makes of it, `gitPatchKey` in plugins/git.
    nonisolated static func key(
        _ environmentID: String, _ base: String?, _ path: String, _ revision: String
    ) -> String {
        let quoted = { (text: String) in
            let encoder = JSONEncoder()
            encoder.outputFormatting = .withoutEscapingSlashes
            return (try? encoder.encode(text)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
        }
        let target =
            base.map { #"{"type":"all","mergeBaseBranch":\#(quoted($0))}"# }
            ?? #"{"type":"uncommitted"}"#
        return "[\(quoted(environmentID)),\(target),false,\(quoted(path)),\(quoted(revision))]"
    }
}
