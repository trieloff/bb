import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// A file someone passes on. It's only read once it's sent, one after the other: the
/// system ends a share sheet that takes much memory.
@MainActor
struct SharedFile: Identifiable {
    let id = UUID()
    let name: String
    let isPicture: Bool
    let read: @MainActor () async throws -> MessageFile
    var preview: @MainActor () async -> CGImage? = { nil }
}

/// What another app hands the share sheet.
@MainActor
struct SharedItems {
    enum Kind: Equatable {
        case file(UTType)
        /// Only the file's place, as from the Finder.
        case place
        case link
        case text
    }

    private(set) var matter = SharedMatter()
    private(set) var files: [SharedFile] = []

    var isEmpty: Bool { matter == SharedMatter() && files.isEmpty }

    private nonisolated static let words: Set<UTType> = [.text, .plainText, .utf8PlainText, .utf16PlainText]

    /// What to take of all the forms something comes in. A picture mostly has an address,
    /// too, and a text file words.
    nonisolated static func kind(of types: [UTType]) -> Kind? {
        let types = types.filter { !$0.isDynamic }
        let media = types.first { type in
            [UTType.image, .audiovisualContent].contains { type.conforms(to: $0) }
        }
        if let media {
            return .file(media.conforms(to: .image) ? SharedPicture.best(of: types) ?? media : media)
        }
        let content = types.first { $0.conforms(to: .data) && !$0.conforms(to: .url) }
        if types.contains(.fileURL) { return content.map { .file($0) } ?? .place }
        if types.contains(where: { $0.conforms(to: .url) }) { return .link }
        if types.contains(where: words.contains) { return .text }
        return content.map { .file($0) }
    }

    init(_ items: [NSExtensionItem]) async {
        var texts: [String] = []
        for provider in items.flatMap({ $0.attachments ?? [] }) {
            switch Self.kind(of: provider.registeredContentTypes) {
            case .file(let type): files.append(SharedFile(provider, type))
            case .place:
                if let url = await provider.url() { files.append(SharedFile(at: url)) }
            case .link:
                if let url = await provider.url() { matter.links.append(url) }
            case .text:
                if let text = await provider.text()?.trimmed { texts.append(text) }
            case nil: break
            }
        }
        // Such as a page's title, but often only the same again.
        let known = texts + matter.links.map(\.absoluteString) + files.map(\.name)
        for said in items.compactMap({ $0.attributedContentText?.string.trimmed })
        where !known.contains(where: { $0.contains(said) }) {
            texts.insert(said, at: 0)
        }
        matter.text = texts.joined(separator: "\n\n")
    }
}

extension SharedFile {
    /// The most a picture's sides may have in a share sheet, if it has to be converted.
    private static let side = 4096

    init(_ provider: NSItemProvider, _ type: UTType) {
        self.init(
            name: SharedPicture.name(provider.suggestedName, for: type),
            isPicture: type.conforms(to: .image),
            read: { try await provider.file(of: type, side: Self.side) },
            preview: { await provider.preview(of: type) })
    }

    init(at url: URL) {
        let type = UTType(filenameExtension: url.pathExtension) ?? .data
        self.init(name: url.lastPathComponent, isPicture: type.conforms(to: .image)) {
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            guard let provider = NSItemProvider(contentsOf: url) else {
                throw MessageFile.Unfit.unreadable
            }
            provider.suggestedName = url.lastPathComponent
            return try await provider.file(of: type, side: Self.side)
        }
    }
}

extension NSItemProvider {
    @MainActor
    fileprivate func url() async -> URL? {
        await withCheckedContinuation { continuation in
            _ = loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
        }
    }

    @MainActor
    fileprivate func text() async -> String? {
        await withCheckedContinuation { continuation in
            _ = loadObject(ofClass: String.self) { text, _ in continuation.resume(returning: text) }
        }
    }

    @MainActor
    fileprivate func preview(of type: UTType) async -> CGImage? {
        guard type.conforms(to: .image) else { return nil }
        return await withCheckedContinuation { continuation in
            _ = loadFileRepresentation(for: type) { url, _, _ in
                let data = url.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }
                let source = data.flatMap(SharedPicture.source)
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true,
                    kCGImageSourceThumbnailMaxPixelSize: 240,
                ]
                continuation.resume(
                    returning: source.flatMap {
                        CGImageSourceCreateThumbnailAtIndex($0, 0, options as CFDictionary)
                    })
            }
        }
    }
}
