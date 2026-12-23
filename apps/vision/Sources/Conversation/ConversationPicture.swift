import CryptoKit
import ImageIO
import QuickLook
import SwiftUI

/// Files of a conversation, as copies the system can show.
extension Conversation {
    /// Nil for one that can't be had.
    func file(_ source: String, named name: String? = nil) async -> URL? {
        let hash = SHA256.hash(data: Data(source.utf8)).prefix(12)
            .map { String(format: "%02x", $0) }.joined()
        let folder = URL.temporaryDirectory.appending(path: "conversation/\(threadID)/\(hash)")
        let known = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil)
        if let file = known?.first { return file }
        guard let data = try? await content(source) else { return nil }
        return try? ThreadBoard.keep(data, as: name ?? Self.name(of: source, data), in: folder)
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
        if source.hasPrefix("data:"), let comma = source.firstIndex(of: ","),
            let data = Data(base64Encoded: String(source[source.index(after: comma)...]))
        {
            return data
        }
        if let address = URL(string: source), ["http", "https"].contains(address.scheme?.lowercased()) {
            // Someone else's server gets nothing of the session's.
            var request = URLRequest(url: address)
            request.httpShouldHandleCookies = false
            return try await URLSession.shared.data(for: request).0
        }
        return try await ThreadBoard.send(request(for: source), session)
    }

    /// What was attached is kept with the project, by a path of its own.
    private func request(for path: String) -> ThreadBoard.Request {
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

/// A picture in a conversation, which opens large.
struct ConversationPicture: View {
    @Environment(Conversation.self) private var conversation
    let source: String
    let label: String
    /// Among others, all of the same height.
    var isThumbnail = false
    @State private var image: UIImage?
    @State private var file: URL?
    @State private var hasFailed = false
    @State private var shown: URL?

    var body: some View {
        Button { shown = file } label: { content }
            .buttonStyle(.plain)
            .clipShape(.rect(cornerRadius: 12))
            .contentShape(.hoverEffect, .rect(cornerRadius: 12))
            .hoverEffect()
            .disabled(image == nil)
            .accessibilityLabel(title)
            .quickLookPreview($shown)
            .task(id: source) { await load() }
    }

    private var title: String { label.isEmpty ? "Picture" : label }

    @ViewBuilder
    private var content: some View {
        if let image {
            Image(uiImage: image).resizable().scaledToFit()
                .frame(maxWidth: isThumbnail ? 200 : 520, maxHeight: isThumbnail ? 96 : 360)
        } else {
            Label(title, systemImage: hasFailed ? "photo.badge.exclamationmark" : "photo")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(12)
                .frame(minHeight: isThumbnail ? 96 : 44)
                .background(.fill.quaternary)
        }
    }

    private func load() async {
        guard image == nil else { return }
        file = await conversation.file(source)
        if let file { image = await Self.read(file) }
        hasFailed = image == nil
    }

    /// As large as it shows at most, whatever the size of the file.
    @concurrent
    private static func read(_ file: URL) async -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1600,
        ]
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        return UIImage(cgImage: image)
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
                    Image(systemName: hasFailed ? "exclamationmark.triangle" : "doc")
                }
                Text(file.name).lineLimit(1).truncationMode(.middle)
                if let size = file.sizeBytes {
                    Text(Int64(size), format: .byteCount(style: .file)).foregroundStyle(.secondary)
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
                if !attachments.images.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(attachments.images, id: \.self) {
                                ConversationPicture(source: $0, label: "", isThumbnail: true)
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                    .scrollIndicators(.hidden)
                    .defaultScrollAnchor(alignment == .trailing ? .trailing : .leading, for: .alignment)
                }
                ForEach(attachments.files, id: \.self) { ConversationFile(file: $0) }
            }
        }
    }
}
