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
        /// One that only comes once somebody asks for it, with how many bytes it has.
        case waits(Int?)
    }

    private var fates: [String: Fate] = [:]
    /// How films and models look.
    var stills: [String: Still] = [:]
    /// Films and models that came without a still, as somebody only wanted to see them.
    @ObservationIgnored var undrawn: [String: URL] = [:]

    /// How wide one is for its height.
    func shape(of source: String) -> Double {
        if case .there(_, let shape) = fates[source] { return shape }
        return stills[source]?.shape ?? Showing(source).shape
    }

    subscript(source: String) -> Fate? {
        get { fates[source] }
        set { fates[source] = newValue }
    }
}

extension Conversation {
    /// - Parameter isAsked: whether the person asked for just this one. A large film or model
    ///   waits for that.
    func fate(of source: String, isAsked: Bool = false) async -> PictureFates.Fate {
        let showing = Showing(source)
        guard showing == .picture else { return await fate(of: source, showing, isAsked) }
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

    /// The same for a tile, for which the still from last time will do.
    func tile(of source: String) async -> PictureFates.Fate {
        if Showing(source) != .picture, let still = await Stills.kept(stillKey(source)) {
            pictures.stills[source] = still
            return .waits(nil)
        }
        let fate = await fate(of: source)
        guard let file = pictures.undrawn.removeValue(forKey: source) else { return fate }
        return .there(file, shape: await draw(file, of: source).shape)
    }

    /// What brings a model's file for its tile; nil for anything else, or one that can't be drawn.
    func model(_ source: String, _ still: Still?) -> (() async -> URL?)? {
        guard Showing(source) == .model, still?.file != nil else { return nil }
        return { try? await self.fetchLarge(source, isAsked: false) }
    }

    /// Makes the stills that are missing, once nobody looks at a film or a model any more.
    func drawStills() async {
        while let (source, file) = pictures.undrawn.popFirst() { _ = await draw(file, of: source) }
    }

    private func draw(_ file: URL, of source: String) async -> Still {
        let key = stillKey(source)
        let kept = await Stills.kept(key)
        let still = if let kept { kept } else { await Stills.make(of: file, Showing(source), as: key) }
        pictures.stills[source] = still
        return still
    }

    func stillKey(_ source: String) -> Stills.Key {
        .init(profileID: session.profile.id, name: "\(threadID) \(source)")
    }

    private func fate(of source: String, _ showing: Showing, _ isAsked: Bool) async -> PictureFates.Fate {
        do {
            let file = try await fetchLarge(source, isAsked: isAsked)
            if pictures.stills[source]?.file == nil { pictures.undrawn[source] = file }
            return .there(file, shape: pictures.shape(of: source))
        } catch let large as LargeFile.Waits {
            return .waits(large.bytes)
        } catch let failure as ThreadBoard.RequestFailure where (400..<500).contains(failure.status) {
            return .gone
        } catch {
            return .unreachable
        }
    }
}

/// Pictures, films and models side by side, all of one height, that open large. Those whose
/// file is gone are left out.
struct PictureStrip: View {
    struct Picture: Equatable, Identifiable, Sendable {
        /// An address, or a path on the server.
        let source: String
        var label = ""
        /// How large its file is, if somebody said so.
        var bytes: Int?
        let id: String

        var showing: Showing { Showing(source) }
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
        static let height = 280.0
    #else
        static let height = 220.0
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
                        still: conversation.pictures.stills[picture.source],
                        size: CGSize(width: width(picture), height: Self.height)
                    ) { open(picture, $0) }
                    .grows(slide(picture).id)
                }
            }
            .task(id: place == .far ? [] : pictures) {
                if place != .far { await load() }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(words)
            .accessibilityIdentifier("pictures")
        }
    }

    private var words: String {
        guard left.allSatisfy({ $0.showing == .picture }) else { return left.count == 1 ? "" : "\(left.count) items" }
        return left.count == 1 ? "1 picture" : "\(left.count) pictures"
    }

    /// As its own proportions have it, but still to be recognised and tapped.
    private func width(_ picture: Picture) -> Double {
        min(max(Self.height * conversation.pictures.shape(of: picture.source), 96), max(column.width, 96))
    }

    private func load() async {
        let known = conversation.pictures
        let wanted = pictures.map(\.source).filter { known[$0] == nil || known[$0] == .unreachable }
        await withTaskGroup(of: (String, PictureFates.Fate).self) { group in
            var next = wanted.makeIterator()
            func add() {
                guard let source = next.next() else { return }
                group.addTask { (source, await conversation.tile(of: source)) }
            }
            for _ in 0..<Self.few { add() }
            for await (source, fate) in group where !Task.isCancelled {
                known[source] = fate
                add()
            }
        }
    }
}

struct PictureCard: View {
    @Environment(Conversation.self) private var conversation
    @Environment(\.displayScale) private var displayScale
    let picture: PictureStrip.Picture
    let fate: PictureFates.Fate?
    let still: Still?
    let size: CGSize
    let open: (UIImage?) -> Void
    @State private var loaded: UIImage?
    /// Whether it's the first time anyone looks at it. Only then it fades in.
    @State private var isNew: Bool

    init(
        picture: PictureStrip.Picture, fate: PictureFates.Fate?, still: Still?, size: CGSize,
        open: @escaping (UIImage?) -> Void
    ) {
        (self.picture, self.fate, self.still, self.size, self.open) = (picture, fate, still, size, open)
        _isNew = State(initialValue: Self.fades(knowing: fate))
    }

    /// - Parameter fate: as it is when the card is made. With one, the thread had it before.
    static func fades(knowing fate: PictureFates.Fate?) -> Bool { fate == nil }

    private var side: Double { max(size.width, size.height) * displayScale }
    private var image: UIImage? { loaded ?? look.flatMap { PictureMemory.shared[$0, side] } }

    var body: some View {
        let image = image
        Button { open(image) } label: {
            Rectangle().fill(Shade.paper)
                .overlay {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
                    } else if fate == .unreachable, picture.showing == .picture {
                        Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary)
                    }
                }
                .lightbox(image, model: conversation.model(picture.source, still))
                .overlay {
                    ShowingSign(
                        showing: picture.showing, seconds: still?.seconds, bytes: bytes, hasStill: image != nil
                    )
                    .inFront()
                }
                .animation(isNew ? .swap : nil, value: image == nil)
                .boxCorners(GalleryCard.corner)
                .frame(width: size.width, height: size.height)
                .clipShape(GalleryCard.shape)
                .overlay { GalleryCard.shape.strokeBorder(.separator, lineWidth: 0.5) }
                .contentShape(GalleryCard.shape)
                .glowsInFront(in: GalleryCard.shape)
        }
        .buttonStyle(.plain)
        .disabled(!canOpen)
        .task(id: look) {
            guard let file = look else { return }
            let image = await PictureReader.image(in: file, fitting: side)
            guard !Task.isCancelled else { return }
            loaded = image
            PictureMemory.shared[file, side] = image
        }
        .accessibilityLabel(words)
        .accessibilityIdentifier(picture.showing == .picture ? "picture" : picture.showing.rawValue)
        .speaks(
            SpokenCard(
                label: words, value: fate == .unreachable ? "Unavailable" : "", traits: [.isButton, .isImage],
                open: canOpen ? { open(image) } : nil))
    }

    private var words: String { picture.showing.spoken(picture.label, seconds: still?.seconds) }

    /// What there is to see of it in small.
    private var look: URL? {
        guard picture.showing == .picture else { return still?.file }
        return if case .there(let file, _) = fate { file } else { nil }
    }

    private var bytes: Int? { if case .waits(let bytes) = fate { bytes ?? picture.bytes } else { nil } }

    /// A film or a model may be asked for again, whatever became of it.
    private var canOpen: Bool { picture.showing == .picture ? look != nil : fate != nil }
}

/// The pictures of threads as they were drawn last, for one that comes back into view to be there
/// from its first frame. The system takes them away when it needs the room.
@MainActor
final class PictureMemory {
    static let shared = PictureMemory()
    private let pictures = NSCache<NSString, UIImage>()

    /// Some twenty of them, on a phone.
    init(most bytes: Int = 64 << 20) { pictures.totalCostLimit = bytes }

    subscript(file: URL, side: Double) -> UIImage? {
        get { pictures.object(forKey: Self.key(file, side)) }
        set {
            guard let newValue else { return pictures.removeObject(forKey: Self.key(file, side)) }
            let cost = newValue.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
            pictures.setObject(newValue, forKey: Self.key(file, side), cost: cost)
        }
    }

    private static func key(_ file: URL, _ side: Double) -> NSString { "\(Int(side)) \(file.path)" as NSString }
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
