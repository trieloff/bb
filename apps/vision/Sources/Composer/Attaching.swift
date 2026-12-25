import SwiftUI
import UniformTypeIdentifiers

/// Something chosen that isn't with the page yet, as a long recording takes a
/// while to get small enough.
struct IncomingFile: Identifiable, Equatable {
    let id = UUID()
    let name: String
}

extension PageComposer {
    /// Attaches what was chosen, pasted or dropped, as far as it's a file. What
    /// isn't ready by the time someone leaves the thread is dropped, as the page
    /// would put it into the next one's message.
    @discardableResult
    func attach(_ providers: [NSItemProvider]) -> Task<Void, Never>? {
        let chosen = providers.compactMap { provider in
            provider.registeredContentTypes.first {
                !$0.isDynamic && ($0.conforms(to: .image) || $0.conforms(to: .data))
            }.map { type in
                (provider, type, IncomingFile(name: SharedPicture.name(provider.suggestedName, for: type)))
            }
        }
        guard !chosen.isEmpty else { return nil }
        incoming += chosen.map(\.2)
        problem = nil
        // One after the other, to keep their order.
        return Task {
            for (provider, type, file) in chosen where incoming.contains(file) {
                let result: Result<File, any Error>
                do {
                    result = .success(try await provider.file(of: type))
                } catch {
                    result = .failure(error)
                }
                guard incoming.contains(file) else { return }
                switch result {
                case .success(let ready): attach(ready)
                case .failure(let error): problem = "\(file.name): \(error.localizedDescription)"
                }
                incoming.removeAll { $0 == file }
            }
        }
    }

    /// In pieces, as all of a recording at once is more than the page may have
    /// the memory for.
    func attach(_ file: File) {
        let id = UUID().uuidString
        // Three bytes make four letters, and only the last ones may be fewer.
        let size = 3 << 19
        for start in stride(from: 0, to: file.data.count, by: size) {
            let piece = file.data[start..<min(start + size, file.data.count)]
            page?("addPiece", [id, piece.base64EncodedString()])
        }
        page?("attach", [id, file.name, file.type])
    }

    struct File: Sendable {
        let name: String
        let type: String
        let data: Data
    }

    enum Unfit: LocalizedError {
        case unreadable
        case tooLarge
        case tooLong

        var errorDescription: String? {
            switch self {
            case .unreadable: "This couldn't be read."
            case .tooLarge: "It's larger than 35 MB, which is all bb takes of a file."
            case .tooLong: "It's too long to fit into the 35 MB bb takes. Trim it in Photos first."
            }
        }
    }
}

extension NSItemProvider {
    @MainActor
    fileprivate func file(of type: UTType) async throws -> PageComposer.File {
        if type.conforms(to: .image) { return try await picture(of: type) }
        let url = try await copy(of: type)
        defer { try? FileManager.default.removeItem(at: url) }
        if try url.byteCount <= SharedMovie.limit { return try file(at: url, type) }
        guard type.conforms(to: .movie) else { throw PageComposer.Unfit.tooLarge }
        guard let small = try await SharedMovie.fitting(url) else { throw PageComposer.Unfit.tooLong }
        defer { try? FileManager.default.removeItem(at: small) }
        return try file(at: small, .mpeg4Movie)
    }

    @MainActor
    private func file(at url: URL, _ type: UTType) throws -> PageComposer.File {
        PageComposer.File(
            name: SharedPicture.name(suggestedName, for: type),
            type: type.preferredMIMEType ?? "application/octet-stream",
            data: try Data(contentsOf: url, options: .mappedIfSafe))
    }

    @MainActor
    private func picture(of type: UTType) async throws -> PageComposer.File {
        guard var data = await data(for: type) else { throw PageComposer.Unfit.unreadable }
        var type = type
        if SharedPicture.isNeeded(for: type), let picture = await SharedPicture.converting(data) {
            (data, type) = (picture.data, picture.type)
        }
        return PageComposer.File(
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
                        guard let url else { throw error ?? PageComposer.Unfit.unreadable }
                        let copy = URL.temporaryDirectory
                            .appending(path: "\(UUID().uuidString).\(url.pathExtension)")
                        try FileManager.default.copyItem(at: url, to: copy)
                        return copy
                    })
            }
        }
    }
}
