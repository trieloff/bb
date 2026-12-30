import PaperKit
import SwiftUI

/// The designs a question lets the person choose from, and what they drew on them. All
/// windows share one, for the drawing to go along wherever the answer is given.
@MainActor
@Observable
final class DesignDesk {
    typealias Entry = Attention.Entry

    struct Place: Hashable {
        let entry: Entry.ID
        let index: Int
    }

    /// A design's file here, and how wide it is for its height.
    struct Look: Equatable, Sendable {
        let file: URL
        let shape: Double
    }

    struct Sketch {
        /// To go on drawing.
        let marks: DesignMarks
        /// The design with what was drawn on it.
        let look: Look
        fileprivate var upload: Task<AttentionAnswer.Picture, any Error>
    }

    enum Finding: Equatable {
        case there(Look)
        /// A film or a model, which nobody can draw on.
        case moving(Still)
        case missing
    }

    private var findings: [Place: Finding] = [:]
    private var sketches: [Place: Sketch] = [:]
    @ObservationIgnored private var work: Task<Void, Never>?
    /// What ends drawing and keeps what's there, while somebody draws.
    @ObservationIgnored private var drawing: (entry: Entry.ID, end: () -> Void)?

    subscript(entry: Entry, index: Int) -> Finding? {
        findings[Place(entry: entry.id, index: index)]
    }

    func sketch(on index: Int, of entry: Entry) -> Sketch? {
        sketches[Place(entry: entry.id, index: index)]
    }

    func hasSketches(for entry: Entry) -> Bool { !drawnOn(entry).isEmpty }

    private func drawnOn(_ entry: Entry) -> [Int] {
        entry.options.indices.filter { sketch(on: $0, of: entry) != nil }
    }

    /// Has the designs brought here, as far as they aren't yet.
    func fetch(_ entry: Entry, from board: ThreadBoard) async {
        await withTaskGroup(of: Void.self) { group in
            for index in entry.options.indices where self[entry, index] == nil {
                group.addTask { await self.fetch(index, of: entry, from: board) }
            }
        }
    }

    private func fetch(_ index: Int, of entry: Entry, from board: ThreadBoard) async {
        let item = ThreadBoard.item(index, of: entry)
        let still = if let item { await board.still(of: item) } else { nil as Still? }
        guard !Task.isCancelled else { return }
        var finding = Finding.missing
        if let still, let item {
            if item.showing != .picture {
                finding = .moving(still)
            } else if let file = still.file {
                finding = .there(Look(file: file, shape: still.shape))
            }
        }
        findings[Place(entry: entry.id, index: index)] = finding
    }

    // MARK: - Drawing on them

    func beginDrawing(for entry: Entry, _ end: @escaping () -> Void) { drawing = (entry.id, end) }
    func hasEndedDrawing() { drawing = nil }

    /// Keeps what was drawn, and has it on its way before it's needed. Nothing drawn
    /// leaves the design as it was.
    func keep(_ marks: DesignMarks, on index: Int, of entry: Entry, for board: ThreadBoard) {
        work = Task { [work] in
            await work?.value
            await put(marks, on: index, of: entry, for: board)
        }
    }

    private func put(
        _ marks: DesignMarks, on index: Int, of entry: Entry, for board: ThreadBoard
    ) async {
        let place = Place(entry: entry.id, index: index)
        guard !marks.markup.contentsRenderFrame.isEmpty else { return sketches[place] = nil }
        guard case .there(let look) = findings[place], let session = board.session,
            let data = await marks.markup.flattened(on: look.file)
        else { return }
        let name = "\(entry.options[index].title), drawn on.png"
        let folder = URL.temporaryDirectory.appending(path: "sketches/\(UUID().uuidString)")
        guard let file = try? ThreadBoard.keep(data, as: name, in: folder) else { return }
        sketches[place] = Sketch(
            marks: marks, look: Look(file: file, shape: look.shape),
            upload: Self.upload(file, for: entry, to: session))
    }

    private static func upload(
        _ file: URL, for entry: Entry, to session: ServerSession
    ) -> Task<AttentionAnswer.Picture, any Error> {
        Task {
            let picture = MessageFile(
                name: file.lastPathComponent, type: "image/png", data: try Data(contentsOf: file))
            let kept = try await PromptServer(session: session)
                .upload(picture, to: entry.projectID) { _ in }
            return .init(path: kept.path, sourceProjectId: kept.projectID)
        }
    }

    /// Lets go of what was drawn for anything that no longer waits. The same question
    /// can come again, with other designs.
    func forget(allBut waiting: Set<Entry.ID>) {
        let old = Set(sketches.keys.map(\.entry)).union(findings.keys.map(\.entry)).subtracting(waiting)
        guard !old.isEmpty else { return }
        sketches = sketches.filter { !old.contains($0.key.entry) }
        findings = findings.filter { !old.contains($0.key.entry) }
    }

    /// The answer with what was drawn, and words that say on which of the designs. It may
    /// be given in another window while the person still draws.
    func completing(
        _ answer: AttentionAnswer, to entry: Entry, for board: ThreadBoard
    ) async throws -> AttentionAnswer {
        if let drawing, drawing.entry == entry.id { drawing.end() }
        await work?.value
        let drawn = drawnOn(entry)
        guard answer.action == .answer, !drawn.isEmpty else { return answer }
        var answer = answer
        for index in drawn {
            answer.pictures.append(try await uploaded(Place(entry: entry.id, index: index), entry, board))
        }
        let names = drawn.map { entry.options[$0].title }.formatted(.list(type: .and))
        answer.text = [answer.text, "I drew on \(names)."].compactMap(\.self).joined(separator: "\n")
        return answer
    }

    /// Tries again with one that didn't get there.
    private func uploaded(
        _ place: Place, _ entry: Entry, _ board: ThreadBoard
    ) async throws -> AttentionAnswer.Picture {
        guard let sketch = sketches[place] else { throw CancellationError() }
        do {
            return try await sketch.upload.value
        } catch {
            guard let session = board.session else { throw error }
            let upload = Self.upload(sketch.look.file, for: entry, to: session)
            sketches[place]?.upload = upload
            return try await upload.value
        }
    }
}

extension PaperMarkup {
    /// The picture in a file with this over it. A small one gets larger, for thin lines
    /// to be there as well.
    @concurrent
    func flattened(on file: URL) async -> Data? {
        guard let picture = await PictureReader.image(in: file, fitting: 2400)?.cgImage else {
            return nil
        }
        let scale = max(1, 1800 / Double(max(picture.width, picture.height)))
        let size = CGSize(
            width: (Double(picture.width) * scale).rounded(),
            height: (Double(picture.height) * scale).rounded())
        guard
            let context = CGContext(
                data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(picture, in: CGRect(origin: .zero, size: size))
        // What's drawn counts from the top, and stays its own size in any frame.
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: size.width / bounds.width, y: -size.height / bounds.height)
        await draw(in: context, frame: bounds)
        return context.makeImage().flatMap { UIImage(cgImage: $0).pngData() }
    }
}
