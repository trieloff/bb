import ImageIO
import SwiftUI

/// What's known of a thread's pictures, for as long as the app has the thread.
@MainActor
@Observable
final class PictureFates {
    enum Fate: Equatable {
        /// Its file here, and how wide it is for its height.
        case there(URL, shape: Double)
        case gone
        /// It may come another time.
        case unreachable
    }

    private var fates: [String: Fate] = [:]

    subscript(source: String) -> Fate? {
        get { fates[source] }
        set { fates[source] = newValue }
    }
}

extension Conversation {
    func fate(of source: String) async -> PictureFates.Fate {
        do {
            let file = try await fetchFile(source)
            guard let shape = await PictureReader.shape(of: file) else { return .gone }
            return .there(file, shape: shape)
        } catch let failure as ThreadBoard.RequestFailure where (400..<500).contains(failure.status) {
            return .gone
        } catch {
            return .unreachable
        }
    }
}

/// Pictures side by side, all of one height, that open large. Those whose file is
/// gone are left out.
struct PictureStrip: View {
    struct Picture: Equatable, Identifiable, Sendable {
        /// An address, or a path on the server.
        let source: String
        var label = ""
        let id: String
    }

    @Environment(Conversation.self) private var conversation
    @Environment(PictureShow.self) private var show: PictureShow?
    @Environment(\.picturePlace) private var entry
    @Environment(\.threadColumn) private var column
    let pictures: [Picture]
    var alignment = HorizontalAlignment.leading
    @State private var place = Nearness.far
    /// Where nothing around it shows pictures.
    @State private var ownShow = PictureShow()

    #if os(visionOS)
        private static let height = 280.0
    #else
        private static let height = 220.0
    #endif
    /// How many are loaded at a time.
    private static let few = 4

    private var left: [Picture] { pictures.filter { conversation.pictures[$0.source] != .gone } }

    var body: some View {
        if show == nil {
            strip.opensPictures(in: ownShow)
        } else {
            strip
        }
    }

    private func slide(_ picture: Picture) -> PictureShow.Slide {
        .init(place: entry, source: picture.source, label: picture.label)
    }

    private func open(_ picture: Picture, _ look: UIImage?) {
        conversation.open(
            slide(picture).id, among: left.map(slide), look: look, in: show ?? ownShow)
    }

    @ViewBuilder
    private var strip: some View {
        if !left.isEmpty {
            NearGate(height: Self.height, place: $place) {
                GalleryStrip(items: left, alignment: alignment, isOneStop: true) { picture in
                    width(picture)
                } card: { picture in
                    PictureCard(
                        picture: picture, fate: conversation.pictures[picture.source],
                        size: CGSize(width: width(picture), height: Self.height)
                    ) { open(picture, $0) }
                    .grows(slide(picture).id)
                }
            }
            .task(id: place == .far ? [] : pictures) {
                if place != .far { await load() }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(left.count == 1 ? "1 picture" : "\(left.count) pictures")
            .accessibilityIdentifier("pictures")
        }
    }

    /// As its own proportions have it, but still to be recognised and tapped.
    private func width(_ picture: Picture) -> Double {
        let shape =
            if case .there(_, let shape) = conversation.pictures[picture.source] { shape } else { 4.0 / 3 }
        return min(max(Self.height * shape, 96), max(column.width, 96))
    }

    private func load() async {
        let known = conversation.pictures
        let wanted = pictures.map(\.source).filter { known[$0] == nil || known[$0] == .unreachable }
        await withTaskGroup(of: (String, PictureFates.Fate).self) { group in
            var next = wanted.makeIterator()
            func add() {
                guard let source = next.next() else { return }
                group.addTask { (source, await conversation.fate(of: source)) }
            }
            for _ in 0..<Self.few { add() }
            for await (source, fate) in group where !Task.isCancelled {
                known[source] = fate
                add()
            }
        }
    }
}

private struct PictureCard: View {
    @Environment(\.displayScale) private var displayScale
    let picture: PictureStrip.Picture
    let fate: PictureFates.Fate?
    let size: CGSize
    let open: (UIImage?) -> Void
    @State private var image: UIImage?

    var body: some View {
        Button { open(image) } label: {
            Rectangle().fill(Shade.paper)
                .overlay {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else if fate == .unreachable {
                        Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary)
                    }
                }
                .frame(width: size.width, height: size.height)
                .clipShape(GalleryCard.shape)
                .overlay { GalleryCard.shape.strokeBorder(.separator, lineWidth: 0.5) }
                .contentShape(GalleryCard.shape)
                .lightsUp(in: GalleryCard.shape)
        }
        .buttonStyle(.plain)
        .disabled(file == nil)
        .task(id: file) {
            guard let file else { return }
            image = await PictureReader.image(in: file, fitting: max(size.width, size.height) * displayScale)
        }
        .accessibilityLabel(picture.label.isEmpty ? "Picture" : picture.label)
        .accessibilityIdentifier("picture")
        .speaks(
            SpokenCard(
                label: picture.label.isEmpty ? "Picture" : picture.label,
                value: fate == .unreachable ? "Unavailable" : "", traits: [.isButton, .isImage],
                open: file == nil ? nil : { open(image) }))
    }

    private var file: URL? { if case .there(let file, _) = fate { file } else { nil } }
}

enum PictureReader {
    /// Its width by its height, the way it's held.
    @concurrent
    static func shape(of file: URL) async -> Double? { shapeNow(of: file) }

    static func shapeNow(of file: URL) -> Double? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Double,
            let height = properties[kCGImagePropertyPixelHeight] as? Double, width > 0, height > 0
        else { return nil }
        let isTurned = (properties[kCGImagePropertyOrientation] as? Int ?? 1) > 4
        return isTurned ? height / width : width / height
    }

    /// No larger than it shows, whatever the size of the file.
    @concurrent
    static func image(in file: URL, fitting side: Double) async -> UIImage? {
        CGImageSourceCreateWithURL(file as CFURL, nil).flatMap { image($0, side) }
    }

    @concurrent
    static func image(in data: Data, fitting side: Double) async -> UIImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { image($0, side) }
    }

    @concurrent
    static func jpeg(of image: UIImage) async -> Data? { image.jpegData(compressionQuality: 0.8) }

    private static func image(_ source: CGImageSource, _ side: Double) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            .map { UIImage(cgImage: $0) }
    }
}
