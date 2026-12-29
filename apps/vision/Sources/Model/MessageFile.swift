import Foundation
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

extension MessageFile {
    /// The body of a form with it as the only field.
    func form(_ boundary: String) -> Data {
        var body = head(boundary)
        body.append(data)
        body.append(Self.tail(boundary))
        return body
    }

    /// The same as a file, for where there's too little memory to have it twice.
    func writeForm(_ boundary: String) throws -> URL {
        let place = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try head(boundary).write(to: place)
        let file = try FileHandle(forWritingTo: place)
        defer { try? file.close() }
        try file.seekToEnd()
        try file.write(contentsOf: data)
        try file.write(contentsOf: Self.tail(boundary))
        return place
    }

    private func head(_ boundary: String) -> Data {
        // What would end the name, or its line.
        let name = name.replacing("\"", with: "%22").replacing("\r", with: " ")
            .replacing("\n", with: " ")
        return Data(
            ("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(name)\"\r\n"
                + "Content-Type: \(type)\r\n\r\n").utf8)
    }

    private static func tail(_ boundary: String) -> Data { Data("\r\n--\(boundary)--\r\n".utf8) }
}

extension NSItemProvider {
    /// What it has of this type, as bb takes it.
    /// - Parameter side: how long a picture's sides may be if it has to be converted, for
    ///   which all of it has to be in memory. Nil for as long as they are.
    @MainActor
    func file(of type: UTType, side: Int? = nil) async throws -> MessageFile {
        if type.conforms(to: .image) { return try await picture(of: type, side: side) }
        let url = try await copy(of: type)
        defer { try? FileManager.default.removeItem(at: url) }
        return try await MessageFile.reading(url, of: type, named: suggestedName)
    }

    @MainActor
    private func picture(of type: UTType, side: Int?) async throws -> MessageFile {
        guard var data = await data(for: type) else { throw MessageFile.Unfit.unreadable }
        var type = type
        if SharedPicture.isNeeded(for: type),
            let picture = await SharedPicture.converting(data, side: side)
        {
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
