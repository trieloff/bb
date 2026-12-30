import CryptoKit
import QuickLook
import SwiftUI

/// Files of a conversation, as copies the system can show.
extension Conversation {
    /// Nil for one that can't be had.
    func file(_ source: String, named name: String? = nil) async -> URL? {
        try? await fetchFile(source, named: name)
    }

    func fetchFile(_ source: String, named name: String? = nil) async throws -> URL {
        let folder = folder(for: source)
        if let file = Self.file(in: folder) { return file }
        var data = try await content(source)
        // One that came out empty isn't kept: it may come another time.
        if DrawnPicture.isDrawing(data), let drawn = try await DrawnPicture.png(of: data) { data = drawn }
        return try ThreadBoard.keep(data, as: name ?? Self.name(of: source, data), in: folder)
    }

    /// A film or a model, which goes straight to its file. Without being asked for, a large
    /// one doesn't come.
    func fetchLarge(_ source: String, isAsked: Bool) async throws -> URL {
        let folder = folder(for: source)
        if let file = Self.file(in: folder) { return file }
        guard !source.hasPrefix("data:") else {
            let name = "\(Showing(source).rawValue).\(Showing.ending(of: source))"
            return try ThreadBoard.keep(try await content(source), as: name, in: folder)
        }
        let request: URLRequest =
            if let request = ThreadBoard.webRequest(for: source) {
                request
            } else {
                await ThreadBoard.urlRequest(
                    for: ThreadBoard.request(for: source, threadID, projectID), session)
            }
        let (file, _) = try await LargeFile.fetch(request, isAsked: isAsked)
        return try ThreadBoard.keep(file, as: Self.name(of: source), in: folder)
    }

    private func folder(for source: String) -> URL {
        let hash = SHA256.hash(data: Data(source.utf8)).prefix(12)
            .map { String(format: "%02x", $0) }.joined()
        return .temporaryDirectory.appending(path: "conversation/\(threadID)/\(hash)")
    }

    private static func file(in folder: URL) -> URL? {
        try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first
    }

    private static func name(of source: String) -> String {
        let last = source.hasPrefix("data:") ? "" : (source as NSString).lastPathComponent
        return String(source.contains("://") ? last.prefix { $0 != "?" && $0 != "#" } : last[...])
    }

    /// The system goes by a file's ending to tell what it is.
    private static func name(of source: String, _ data: Data) -> String {
        let last = source.hasPrefix("data:") ? "" : (source as NSString).lastPathComponent
        let name = last.prefix { $0 != "?" && $0 != "#" }
        guard let suffix = ThreadBoard.pictureSuffix(data) else { return String(name) }
        let base = (String(name) as NSString).deletingPathExtension
        return "\(base.isEmpty ? "Picture" : base).\(suffix)"
    }

    private func content(_ source: String) async throws -> Data {
        if let address = URL(string: source), ["http", "https"].contains(address.scheme?.lowercased()) {
            // Someone else's server gets nothing of the session's.
            var request = URLRequest(url: address)
            request.httpShouldHandleCookies = false
            let (data, response) = try await URLSession.shared.data(for: request)
            if let status = (response as? HTTPURLResponse)?.statusCode, status >= 400 {
                throw ThreadBoard.RequestFailure(status: status, detail: nil)
            }
            return data
        }
        return try await ThreadBoard.content(
            of: source, threadID: threadID, projectID: projectID, session)
    }

    /// Begins the address of something the server has by that path.
    nonisolated static let onServer = "bb-api:"
}

extension ThreadBoard {
    /// A file a message has, or the server for one of its threads.
    static func content(
        of source: String, threadID: String, projectID: String?, _ session: ServerSession
    ) async throws -> Data {
        if source.hasPrefix("data:"), let comma = source.firstIndex(of: ","),
            let data = Data(base64Encoded: String(source[source.index(after: comma)...]))
        {
            return data
        }
        return try await send(request(for: source, threadID, projectID), session)
    }

    /// What was attached is kept with the project, by a path of its own.
    static func request(
        for path: String, _ threadID: String, _ projectID: String?
    ) -> Request {
        if path.hasPrefix(Conversation.onServer) {
            return .init(method: "GET", path: String(path.dropFirst(Conversation.onServer.count)))
        }
        if !path.hasPrefix("/"), let projectID {
            return .init(
                method: "GET", path: "projects/\(projectID)/attachments/content",
                query: [.init(name: "path", value: path)])
        }
        return .init(
            method: "GET",
            path: "threads/\(threadID)/host-files/\(path.trimmingPrefix("/"))")
    }
}

/// A file that came with a message.
struct ConversationFile: View {
    @Environment(Conversation.self) private var conversation
    let file: TimelineAttachments.File
    @State private var isLoading = false
    @State private var hasFailed = false
    @State private var shown: URL?

    var body: some View {
        Button {
            Task {
                isLoading = true
                shown = await conversation.file(file.path, named: file.name)
                hasFailed = shown == nil
                isLoading = false
            }
        } label: {
            HStack(spacing: 8) {
                if isLoading {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: hasFailed ? "exclamationmark.triangle" : "document")
                }
                Text(file.name).lineLimit(1).truncationMode(.middle)
                if let size = file.sizeBytes {
                    Text(Int64(size), format: .byteCount(style: .file)).foregroundStyle(Shade.softWords)
                }
            }
            .font(.footnote)
            .padding(.horizontal, 12)
            .frame(minHeight: 40)
            .background(.fill.quaternary, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityValue(hasFailed ? "Couldn't be opened" : "")
        .quickLookPreview($shown)
    }
}

struct AttachmentsView: View {
    let attachments: TimelineAttachments
    var alignment = HorizontalAlignment.leading

    var body: some View {
        if !attachments.isEmpty {
            VStack(alignment: alignment, spacing: 8) {
                PictureStrip(
                    pictures: attachments.images.enumerated().map { .init(source: $1, id: "\($0)") }
                        + attachments.files.filter(\.isShown).map {
                            .init(source: $0.path, label: $0.name, bytes: $0.sizeBytes, id: $0.path)
                        },
                    alignment: alignment)
                RecordingRows(recordings: attachments.files.compactMap(Recording.init), alignment: alignment)
                ForEach(attachments.files.filter(\.isPlain), id: \.self) { ConversationFile(file: $0) }
            }
        }
    }
}
