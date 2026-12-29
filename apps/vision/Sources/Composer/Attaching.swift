import SwiftUI
import UniformTypeIdentifiers

/// A file for the server to keep.
struct MessageFile: Sendable {
    let name: String
    let type: String
    let data: Data

    enum Unfit: LocalizedError {
        case unreadable
        case tooLarge
        case tooLong

        var errorDescription: String? {
            switch self {
            case .unreadable: "This couldn't be read."
            case .tooLarge: "Larger than 35 MB, the most bb takes."
            case .tooLong: "Too long for 35 MB. Trim it in Photos first."
            }
        }
    }
}

extension MessageFile {
    /// A file as it is, or a recording made small enough for bb.
    @concurrent
    static func reading(
        _ url: URL, of type: UTType, named name: String?, limit: Int = SharedMovie.limit
    ) async throws -> MessageFile {
        guard let count = try? url.byteCount else { throw Unfit.unreadable }
        if count <= limit { return try MessageFile(url, type, name) }
        guard type.conforms(to: .movie) else { throw Unfit.tooLarge }
        guard let small = try await SharedMovie.fitting(url, limit: limit) else { throw Unfit.tooLong }
        defer { try? FileManager.default.removeItem(at: small) }
        // It's another kind of movie now, and so is the end of its name.
        let file = name.map { URL(filePath: $0) }
        let isMovie = file.flatMap { UTType(filenameExtension: $0.pathExtension) }?.conforms(to: .movie) == true
        return try MessageFile(
            small, .mpeg4Movie, isMovie ? file?.deletingPathExtension().lastPathComponent : name)
    }

    private init(_ url: URL, _ type: UTType, _ name: String?) throws {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { throw Unfit.unreadable }
        self.init(
            name: SharedPicture.name(name, for: type),
            type: type.preferredMIMEType ?? "application/octet-stream", data: data)
    }
}

/// Something chosen that isn't with the server yet, as a long recording takes a
/// while to get small enough.
@MainActor
@Observable
final class FileUpload: Identifiable {
    nonisolated let id = UUID()
    let name: String
    /// Which screenshot of the tray it is, if it's one.
    let shot: String?
    /// How much of it the server has; nil until it's ready to go there.
    fileprivate(set) var share: Double?
    fileprivate(set) var picture: UIImage?
    @ObservationIgnored fileprivate var reading: Task<MessageFile, any Error>?

    fileprivate init(name: String, shot: String? = nil) { (self.name, self.shot) = (name, shot) }
}

extension Composer {
    /// Attaches what was chosen, pasted or dropped, as far as it's a file.
    @discardableResult
    func attach(_ providers: [NSItemProvider], shot: String? = nil) -> Task<Void, Never>? {
        let chosen = providers.compactMap { provider in
            provider.registeredContentTypes.first {
                !$0.isDynamic && ($0.conforms(to: .image) || $0.conforms(to: .data))
            }.map { type in
                let name = SharedPicture.name(provider.suggestedName, for: type)
                return (type, FileUpload(name: name, shot: shot), provider)
            }
        }
        return attach(chosen.map { type, upload, provider in (upload, .item(provider, type)) })
    }

    @discardableResult
    func attach(_ file: MessageFile) -> Task<Void, Never>? {
        attach([(FileUpload(name: file.name), .file(file))])
    }

    /// One of the tray's that lies in a folder.
    @discardableResult
    func attach(
        _ name: String, shot: String, reading read: @escaping @Sendable () async throws -> MessageFile
    ) -> Task<Void, Never>? {
        attach([(FileUpload(name: name, shot: shot), .later(read))])
    }

    private enum Source {
        case file(MessageFile)
        case later(@Sendable () async throws -> MessageFile)
        case item(NSItemProvider, UTType)
    }

    /// One after the other, to keep their order.
    private func attach(
        _ chosen: [(upload: FileUpload, source: Source)]
    ) -> Task<Void, Never>? {
        guard !chosen.isEmpty else { return nil }
        guard let projectID else {
            problem = "Choose a project first."
            return nil
        }
        uploads += chosen.map(\.upload)
        problem = nil
        // Screenshots are chosen one by one, and stay in that order.
        let earlier = chosen.contains { $0.upload.shot != nil } ? tray.arriving : nil
        let task = Task {
            await earlier?.value
            for (upload, source) in chosen {
                guard isWanted(upload) else { continue }
                do {
                    let reading = Task {
                        switch source {
                        case .file(let ready): ready
                        case .later(let read): try await read()
                        case .item(let provider, let type): try await provider.file(of: type)
                        }
                    }
                    upload.reading = reading
                    let file = try await reading.value
                    let picture =
                        file.type.hasPrefix("image/") ? await Self.small(file.data) : nil
                    guard isWanted(upload) else { continue }
                    upload.picture = picture
                    upload.share = 0
                    let attachment = try await server.upload(file, to: projectID) { upload.share = $0 }
                    // The person may have taken it out meanwhile.
                    guard isWanted(upload) else { continue }
                    if let picture { pictures[attachment.path] = picture }
                    if let shot = upload.shot { tray.arrived[shot] = attachment.path }
                    attachments.append(attachment)
                } catch {
                    if isWanted(upload) { problem = "\(upload.name): \(error.localizedDescription)" }
                }
                uploads.removeAll { $0.id == upload.id }
                save()
            }
        }
        if chosen.contains(where: { $0.upload.shot != nil }) { tray.arriving = task }
        return task
    }

    private func isWanted(_ upload: FileUpload) -> Bool { uploads.contains { $0.id == upload.id } }

    func remove(_ upload: FileUpload) {
        uploads.removeAll { $0.id == upload.id }
        // The next one waits for it, and a long recording takes its time.
        upload.reading?.cancel()
    }

    func remove(_ attachment: MessageDraft.Attachment) {
        attachments.removeAll { $0.id == attachment.id }
        save()
    }

    /// A small picture of one the server has already, as after a launch.
    func loadPicture(of attachment: MessageDraft.Attachment) async {
        guard attachment.isPicture, pictures[attachment.path] == nil,
            let data = await server.content(of: attachment, in: projectID)
        else { return }
        pictures[attachment.path] = await Self.small(data)
    }

    /// Where it can be looked at.
    func file(of attachment: MessageDraft.Attachment) async -> URL? {
        guard let data = await server.content(of: attachment, in: projectID) else { return nil }
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let file = folder.appending(path: (attachment.name as NSString).lastPathComponent)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file)
            return file
        } catch {
            return nil
        }
    }

    private static func small(_ data: Data) async -> UIImage? {
        await UIImage(data: data)?.byPreparingThumbnail(ofSize: CGSize(width: 252, height: 174))
    }
}

extension NSItemProvider {
    @MainActor
    fileprivate func file(of type: UTType) async throws -> MessageFile {
        if type.conforms(to: .image) { return try await picture(of: type) }
        let url = try await copy(of: type)
        defer { try? FileManager.default.removeItem(at: url) }
        return try await MessageFile.reading(url, of: type, named: suggestedName)
    }

    @MainActor
    private func picture(of type: UTType) async throws -> MessageFile {
        guard var data = await data(for: type) else { throw MessageFile.Unfit.unreadable }
        var type = type
        if SharedPicture.isNeeded(for: type), let picture = await SharedPicture.converting(data) {
            (data, type) = (picture.data, picture.type)
        }
        return MessageFile(
            name: SharedPicture.name(suggestedName, for: type),
            type: type.preferredMIMEType ?? "application/octet-stream", data: data)
    }

    @MainActor
    private func data(for type: UTType) async -> Data? {
        await withCheckedContinuation { continuation in
            _ = loadDataRepresentation(for: type) { data, _ in
                continuation.resume(returning: data)
            }
        }
    }

    /// The system takes its own away as soon as it has told of it.
    @MainActor
    private func copy(of type: UTType) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            _ = loadFileRepresentation(for: type) { url, _, error in
                continuation.resume(
                    with: Result {
                        guard let url else { throw error ?? MessageFile.Unfit.unreadable }
                        let copy = URL.temporaryDirectory
                            .appending(path: "\(UUID().uuidString).\(url.pathExtension)")
                        try FileManager.default.copyItem(at: url, to: copy)
                        return copy
                    })
            }
        }
    }
}
