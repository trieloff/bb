import SwiftUI
import UniformTypeIdentifiers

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
            let types = provider.registeredContentTypes.filter { !$0.isDynamic }
            let first = types.first { $0.conforms(to: .image) || $0.conforms(to: .data) }
            let isPicture = first?.conforms(to: .image) == true
            return (isPicture ? SharedPicture.best(of: types) : first).map { type in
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
