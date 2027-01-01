import A2UICore
import QuickLook
import SwiftUI

extension SurfaceModel {
    /// Where the conversation finds what an address of the surface means. Nil for one that
    /// leads anywhere it shouldn't.
    func source(_ address: String?) -> String? {
        // One that a function put together isn't the agent's to show in bb's web app either.
        if let calls = text.calls, let address, !calls.addresses.contains(address) { return nil }
        return switch address.flatMap(SurfaceAddress.init) {
        case .web(let url): url.absoluteString
        case .storage(let path): place.map { Self.server("threads/\($0.threadId)/thread-storage/files/", path) }
        case .workspace(let path): environmentID.map { Self.server("environments/\($0)/files/", path) }
        case nil: nil
        }
    }

    private static func server(_ folder: String, _ path: String) -> String {
        Conversation.onServer + folder + path
    }
}

/// The pictures of a surface go one after the other, as those of a thread do.
extension SurfaceModel {
    /// Of two that are the same, each has a small copy of its own.
    func slide(
        _ node: Node, _ address: String?, _ label: String, at place: String, showing: Showing = .picture
    ) -> PictureShow.Slide? {
        source(address).map {
            .init(place: "\(place) surface \(self.place?.index ?? 0) \(node.place)", source: $0, label: label,
                showing: showing)
        }
    }

    func movingSlide(_ node: Node, at place: String) -> PictureShow.Slide? {
        node.moving.flatMap { slide(node, node.string(for: "url"), node.pictureWords, at: place, showing: $0) }
    }

    /// Those one can open, also behind other tabs. What's in a button or a dialog isn't with them.
    func slides(at place: String) -> [PictureShow.Slide] {
        func walk(_ node: Node) -> [PictureShow.Slide?] {
            switch node.type {
            case "Button", "Modal": []
            case "Image": node.isSmallPicture ? [] : [slide(node, node.string(for: "url"), node.pictureWords, at: place)]
            case "Video", "Model": [movingSlide(node, at: place)]
            case "Compare":
                ["before", "after"].map {
                    let side = node.json($0)
                    return slide(node, side["url"]?.string, side["label"]?.word ?? "", at: place)
                }
            case "Tabs":
                (node.array(for: "tabs") ?? []).compactMap { ($0 as? ResolvedDictionary)?["child"] as? Node }
                    .flatMap(walk)
            default:
                (node.child(for: "child").map(walk) ?? []) + node.children(for: "children").flatMap(walk)
            }
        }
        return (root.map(walk) ?? []).compactMap(\.self)
    }
}

@MainActor
extension Node {
    fileprivate var pictureWords: String {
        explicitAccessibilityAttributes?.label ?? string(for: "description") ?? ""
    }

    /// What a `Video` or a `Model` is, by its address. Nil for one that's a page, or something
    /// the app can't show.
    var moving: Showing? {
        let showing = string(for: "url").flatMap(Showing.told)
        return showing == (type == "Model" ? .model : .film) ? showing : nil
    }

    /// One that's only a sign.
    fileprivate var isSmallPicture: Bool { ["icon", "avatar"].contains(string(for: "variant")) }
}

/// Opens one among the others of its surface.
private struct OpensSlide {
    let conversation: Conversation
    let surface: SurfaceModel
    let show: PictureShow?
    let place: String

    @MainActor
    func callAsFunction(_ slide: PictureShow.Slide?, _ look: UIImage?) {
        guard let slide, let show else { return }
        let all = surface.slides(at: place)
        conversation.open(
            slide.id, among: all.contains { $0.id == slide.id } ? all : [slide], look: look, in: show)
    }
}

/// Pictures that show at the shape they have, so that nothing of a drawing is cut off.
private struct SurfaceImage: View {
    @Environment(\.displayScale) private var displayScale
    let file: URL
    let side: Double
    @Binding var image: UIImage?

    var body: some View {
        ZStack {
            Rectangle().fill(Shade.hollow)
            if let image { Image(uiImage: image).resizable().scaledToFill() }
        }
        .task(id: file) { image = await PictureReader.image(in: file, fitting: side * displayScale) }
    }
}

/// Loads the pictures of one part, one time for the whole thread.
private struct LoadsPictures: ViewModifier {
    @Environment(Conversation.self) private var conversation
    let sources: [String]

    func body(content: Content) -> some View {
        content.task(id: sources) {
            for source in sources where [nil, .unreachable].contains(conversation.pictures[source]) {
                let fate = await conversation.tile(of: source)
                if !Task.isCancelled { conversation.pictures[source] = fate }
            }
        }
    }
}

struct SurfacePicture: View {
    @Environment(Conversation.self) private var conversation
    @Environment(SurfaceModel.self) private var surface
    @Environment(PictureShow.self) private var show: PictureShow?
    @Environment(\.picturePlace) private var place
    let node: Node
    @State private var look: UIImage?

    private var words: String { node.pictureWords }

    /// How large it is at most.
    private var most: CGSize {
        switch node.string(for: "variant") {
        case "icon": CGSize(width: 24, height: 24)
        case "avatar": CGSize(width: 40, height: 40)
        case "smallFeature": CGSize(width: 100, height: 160)
        case "mediumFeature": CGSize(width: 320, height: 320)
        case "largeFeature": CGSize(width: 760, height: 420)
        case "header": CGSize(width: 760, height: 220)
        default: CGSize(width: 760, height: 520)
        }
    }

    var body: some View {
        let source = surface.source(node.string(for: "url"))
        let fate = source.map { conversation.pictures[$0] } ?? .gone
        Group {
            switch fate {
            case .there(let file, let shape): picture(file, shape)
            case .gone, .unreachable, .waits: MissingPicture(words: words)
            case nil: frame(4.0 / 3) { Rectangle().fill(Shade.hollow) }
            }
        }
        .modifier(LoadsPictures(sources: source.map { [$0] } ?? []))
    }

    private var isSmall: Bool { node.isSmallPicture }

    @ViewBuilder
    private func picture(_ file: URL, _ shape: Double) -> some View {
        let picture = frame(shape) {
            SurfaceImage(file: file, side: max(most.width, most.height), image: $look).lightbox(isSmall ? nil : look)
        }
        .boxCorners(10)
        if isSmall {
            picture
                .accessibilityElement()
                .accessibilityLabel(words)
                .accessibilityAddTraits(.isImage)
                .accessibilityHidden(words.isEmpty)
        } else {
            let slide = surface.slide(node, node.string(for: "url"), words, at: place)
            Button {
                OpensSlide(conversation: conversation, surface: surface, show: show, place: place)(slide, look)
            } label: {
                picture
                    .contentShape(.rect)
                    .glowsInFront(in: outline)
            }
            .buttonStyle(.plain)
            .modifier(GrowsIfAny(slide: slide))
            .accessibilityIdentifier("surface-picture")
            .accessibilityLabel(words.isEmpty ? "Picture" : words)
            .accessibilityAddTraits(.isImage)
        }
    }

    private var outline: AnyShape {
        node.string(for: "variant") == "avatar" ? AnyShape(.circle) : AnyShape(.rect(cornerRadius: isSmall ? 4 : 10))
    }

    /// Everything of it at once: as wide as there's room, but not so high that it fills the
    /// screen.
    private func frame(_ shape: Double, @ViewBuilder _ content: () -> some View) -> some View {
        let isSquare = isSmall
        let shape = isSquare ? 1 : shape
        let width = min(most.width, most.height * shape)
        return Color.clear
            .aspectRatio(shape, contentMode: .fit)
            .overlay { content() }
            .clipShape(outline)
            .overlay { if !isSquare { outline.stroke(.separator, lineWidth: 0.5) } }
            .frame(idealWidth: min(width, 320), maxWidth: width)
    }
}

private struct GrowsIfAny: ViewModifier {
    let slide: PictureShow.Slide?

    func body(content: Content) -> some View {
        if let slide { content.grows(slide.id) } else { content }
    }
}

/// Says what one would see.
private struct MissingPicture: View {
    let words: String

    var body: some View {
        Label(words.isEmpty ? "This picture can’t be shown." : words, systemImage: "photo.badge.exclamationmark")
            .font(.subheadline)
            .foregroundStyle(Shade.softWords)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Two pictures on top of each other, and a line to move between them.
struct SurfaceCompare: View {
    @Environment(Conversation.self) private var conversation
    @Environment(SurfaceModel.self) private var surface
    @Environment(PictureShow.self) private var show: PictureShow?
    @Environment(\.picturePlace) private var place
    let node: Node
    @State private var at = 0.5
    @State private var start: Double?
    @State private var looks: [String: UIImage] = [:]

    private struct Side {
        let key: String
        let slide: PictureShow.Slide?
        let label: String
        var source: String? { slide?.id.source }
    }

    private func side(_ key: String) -> Side {
        let value = node.json(key)
        let label = value["label"]?.word ?? ""
        return Side(key: key, slide: surface.slide(node, value["url"]?.string, label, at: place), label: label)
    }

    private func image(_ side: Side, _ file: URL) -> some View {
        SurfaceImage(file: file, side: Self.highest, image: $looks[side.key])
    }

    private func open(_ side: Side) {
        OpensSlide(conversation: conversation, surface: surface, show: show, place: place)(
            side.slide, looks[side.key])
    }

    var body: some View {
        let (before, after) = (side("before"), side("after"))
        let sources = [before, after].compactMap(\.source)
        let fates = sources.map { conversation.pictures[$0] }
        Group {
            if sources.count == 2, case .there(let first, _)? = fates[0], case .there(let second, let shape)? = fates[1] {
                pictures(first, second, shape, before, after)
            } else if sources.count < 2 || fates.contains(where: { $0 == .gone || $0 == .unreachable }) {
                MissingPicture(words: node.string(for: "description") ?? "")
            } else {
                Color.clear.aspectRatio(4.0 / 3, contentMode: .fit).background(Shade.hollow, in: GalleryCard.shape)
            }
        }
        .modifier(LoadsPictures(sources: sources))
    }

    private static let highest = 520.0

    private func pictures(
        _ before: URL, _ after: URL, _ shape: Double, _ first: Side, _ second: Side
    ) -> some View {
        Color.clear
            .aspectRatio(shape, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    let line = proxy.size.width * at
                    ZStack(alignment: .topLeading) {
                        image(second, after).onTapGesture { open(second) }
                        image(first, before)
                            .mask(alignment: .leading) { Rectangle().frame(width: line) }
                            .contentShape(Rectangle().size(width: line, height: proxy.size.height))
                            .onTapGesture { open(first) }
                        HStack {
                            tag(first.label)
                            Spacer(minLength: 0)
                            tag(second.label)
                        }
                        handle(proxy.size).position(x: line, y: proxy.size.height / 2)
                    }
                }
            }
            .clipShape(GalleryCard.shape)
            .overlay { GalleryCard.shape.strokeBorder(.separator, lineWidth: 0.5) }
            .frame(idealWidth: min(320, Self.highest * shape), maxWidth: min(760, Self.highest * shape))
            // Before is on the left in every language, as in the pictures.
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityElement()
            .accessibilityLabel(node.string(for: "description") ?? "\(first.label), \(second.label)")
            .accessibilityValue("\(Int((at * 100).rounded())) percent \(first.label)")
            .accessibilityAdjustableAction { at = min(1, max(0, at + ($0 == .increment ? 0.1 : -0.1))) }
    }

    @ViewBuilder
    private func tag(_ words: String) -> some View {
        if !words.isEmpty {
            Text(words)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(.black.opacity(0.6), in: .capsule)
                .padding(10)
                .allowsHitTesting(false)
        }
    }

    /// Only it takes a drag, so that the thread still scrolls from the pictures.
    private func handle(_ size: CGSize) -> some View {
        ZStack {
            Rectangle().fill(.white).frame(width: 2)
            Circle().fill(.white).frame(width: 30, height: 30)
                .overlay {
                    Image(systemName: "chevron.left.chevron.right").font(.caption.bold()).foregroundStyle(.black)
                }
        }
        .shadow(color: .black.opacity(0.35), radius: 3)
        .frame(width: 48, height: size.height)
        .contentShape(.rect)
        .hoverEffect()
        .highPriorityGesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { drag in
                    let from = start ?? at
                    start = from
                    at = min(1, max(0, from + drag.translation.width / max(size.width, 1)))
                }
                .onEnded { _ in start = nil })
    }
}

/// A film or a model, as a tile that opens large.
struct SurfaceMoving: View {
    @Environment(\.displayScale) private var displayScale
    @Environment(Conversation.self) private var conversation
    @Environment(SurfaceModel.self) private var surface
    @Environment(PictureShow.self) private var show: PictureShow?
    @Environment(\.picturePlace) private var place
    let node: Node
    @State private var look: UIImage?

    /// As high as those of a message.
    private static let height = 220.0

    var body: some View {
        let slide = surface.movingSlide(node, at: place)
        let source = slide?.id.source
        let fate = source.map { conversation.pictures[$0] } ?? .gone
        Group {
            if fate == .gone {
                MissingPicture(words: node.pictureWords)
            } else if let slide, let source {
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        OpensSlide(conversation: conversation, surface: surface, show: show, place: place)(slide, look)
                    } label: {
                        tile(
                            source, slide.showing, conversation.pictures.stills[source],
                            conversation.pictures.shape(of: source), fate)
                    }
                    .buttonStyle(.plain)
                    .grows(slide.id)
                    .accessibilityIdentifier("surface-\(slide.showing.rawValue)")
                    .accessibilityLabel(
                        slide.showing.spoken(node.pictureWords, seconds: conversation.pictures.stills[source]?.seconds))
                    if let caption = node.string(for: "description"), !caption.isEmpty {
                        Text(caption).font(.footnote).foregroundStyle(Shade.softWords).accessibilityHidden(true)
                    }
                }
            }
        }
        .modifier(LoadsPictures(sources: source.map { [$0] } ?? []))
    }

    private func tile(
        _ source: String, _ showing: Showing, _ still: Still?, _ shape: Double, _ fate: PictureFates.Fate?
    ) -> some View {
        let bytes: Int? = if case .waits(let bytes) = fate { bytes } else { nil }
        let width = Self.height * shape
        return Color.clear
            .aspectRatio(shape, contentMode: .fit)
            .overlay {
                Rectangle().fill(Shade.hollow)
                if let look {
                    Image(uiImage: look).resizable().scaledToFill()
                        .lightbox(look, model: conversation.model(source, still))
                }
                ShowingSign(showing: showing, seconds: still?.seconds, bytes: bytes, hasStill: look != nil).inFront()
            }
            .boxCorners(GalleryCard.corner)
            .clipShape(GalleryCard.shape)
            .overlay { GalleryCard.shape.strokeBorder(.separator, lineWidth: 0.5) }
            .frame(idealWidth: width, maxWidth: width)
            .contentShape(GalleryCard.shape)
            .glowsInFront(in: GalleryCard.shape)
            .task(id: still?.file) {
                guard let file = still?.file else { return }
                look = await PictureReader.image(in: file, fitting: max(width, Self.height) * displayScale)
            }
    }
}

/// A sound, or a film or model that isn't a file the app knows, which the system opens.
struct SurfaceRecording: View {
    @Environment(Conversation.self) private var conversation
    @Environment(SurfaceModel.self) private var surface
    @Environment(\.openURL) private var openURL
    let node: Node
    @State private var isLoading = false
    @State private var hasFailed = false
    @State private var shown: URL?

    private var symbol: String {
        switch node.type {
        case "Video": "play.rectangle"
        case "Model": "cube"
        default: "waveform"
        }
    }

    private var name: String {
        switch node.type {
        case "Video": "Video"
        case "Model": "3D model"
        default: "Audio"
        }
    }

    var body: some View {
        let words = node.string(for: "description") ?? ""
        Button(action: play) {
            HStack(spacing: 10) {
                if isLoading {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: hasFailed ? "exclamationmark.triangle" : symbol)
                        .foregroundStyle(Shade.link)
                }
                Text(words.isEmpty ? name : words).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, GalleryCard.margin)
            .padding(.vertical, 10)
            .frame(minHeight: Reach.hand)
            .background(Shade.hollow, in: GalleryCard.shape)
            .contentShape(GalleryCard.shape)
            .lightsUp(in: GalleryCard.shape)
        }
        .buttonStyle(.plain)
        .accessibilityValue(hasFailed ? "Couldn’t be opened" : "")
        .quickLookPreview($shown)
    }

    private func play() {
        let address = node.string(for: "url")
        if case .web(let url)? = address.flatMap(SurfaceAddress.init) { return openURL(url) }
        guard let source = surface.source(address), !isLoading else { return hasFailed = true }
        Task {
            isLoading = true
            shown = await conversation.file(source)
            hasFailed = shown == nil
            isLoading = false
        }
    }
}
