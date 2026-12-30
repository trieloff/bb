import SwiftUI

/// A diagram an agent wrote in a message. Elsewhere, as on cards, nobody could draw it.
struct DiagramInMessage: View {
    @Environment(Conversation.self) private var conversation: Conversation?
    let dot: String

    var body: some View {
        if let conversation {
            DiagramInThread(conversation: conversation, dot: dot)
        } else {
            CodeBlock(language: "fmc", code: dot)
        }
    }
}

/// One the agent is still at: only its place, as half of one says little.
struct DiagramBeingWritten: View {
    @Environment(\.isBeingWritten) private var isBeingWritten
    let dot: String

    var body: some View {
        if isBeingWritten {
            DiagramPlace(height: DiagramTile.usual).modifier(Pulsing(isOn: true)).accessibilityLabel("Drawing…")
        } else {
            DiagramInMessage(dot: dot)
        }
    }
}

private struct DiagramPlace: View {
    let height: Double

    var body: some View {
        GalleryCard.shape.fill(Shade.paper)
            .overlay { GalleryCard.shape.strokeBorder(.separator, lineWidth: 0.5) }
            .frame(height: height)
            .accessibilityElement()
            .accessibilityLabel("Diagram")
    }
}

private struct DiagramInThread: View {
    @Environment(\.threadColumn) private var column
    let conversation: Conversation
    let dot: String
    @State private var answer: DiagramAnswer?
    @State private var nearness = Nearness.far

    private struct Need: Equatable {
        let dot: String
        let isNear: Bool
    }

    var body: some View {
        let server = conversation.session.profile.id
        Group {
            switch answer ?? DiagramStore.shared.known(dot, at: server, in: .current) {
            case .drawn(let diagram)?:
                DiagramTile(
                    diagram: diagram, dot: dot,
                    place: .init(
                        server: server, threadID: conversation.threadID, source: DiagramStore.name(of: Data(dot.utf8))),
                    width: column.width,
                    send: send)
            case .refused(let why)?:
                VStack(alignment: .leading, spacing: 6) {
                    DiagramRefusal(why: why)
                    CodeBlock(language: "fmc", code: dot)
                }
            case .absent?: CodeBlock(language: "fmc", code: dot)
            case nil:
                let room = DiagramStore.shared.room(for: dot, at: server)
                DiagramPlace(height: room.map { DiagramTile.height(of: $0, in: column.width) } ?? DiagramTile.usual)
            }
        }
        .onGeometryChange(for: Nearness.self, of: Nearness.init) { nearness = $0 }
        .task(id: Need(dot: dot, isNear: nearness != .far)) {
            guard nearness != .far, answer == nil || answer == .absent else { return }
            let found = await DiagramStore.shared.answer(dot, at: server, in: .current, send)
            // Out of reach there's the source, until it comes near again.
            if !Task.isCancelled { answer = found ?? .absent }
        }
        .onChange(of: dot) { answer = nil }
    }

    private var send: DiagramStore.Send {
        let session = conversation.session
        return { try await ThreadBoard.send($0, session) }
    }
}

/// All of a diagram in small, which opens large. It's a picture, so that a thread scrolls over it as
/// over any other.
private struct DiagramTile: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    let diagram: Diagram
    let dot: String
    let place: DiagramNotes.Place
    let width: Double
    let send: DiagramStore.Send
    @State private var picture: UIImage?
    @State private var isOpen = false
    @Namespace private var space

    /// As high as pictures are at most.
    static let most = PictureStrip.height
    /// Before anyone knows.
    static var usual: Double { most - 20 }
    private static let margin = 10.0
    /// One that's small stays so.
    private static let largest = 1.25

    static func height(of size: CGSize, in width: Double) -> Double {
        let fit = min((width - 2 * margin) / max(1, size.width), largest)
        return min(most, (size.height * max(0, fit) + 2 * margin).rounded(.up))
    }

    private var need: DiagramPictures.Need {
        let height = Self.height(of: diagram.box.size, in: width) - 2 * Self.margin
        let fit = min(height / diagram.box.height, (width - 2 * Self.margin) / diagram.box.width, Self.largest)
        return .init(
            dot: dot,
            size: CGSize(width: max(1, diagram.box.width * fit), height: max(1, diagram.box.height * fit)),
            scale: displayScale, look: .init(ink: .init(isDark: colorScheme.isDarkHere), fonts: .current))
    }

    var body: some View {
        let need = need
        let name = diagram.title.isEmpty ? "Diagram" : "Diagram, \(diagram.title)"
        Button { isOpen = true } label: {
            Rectangle().fill(Color(cgColor: need.look.ink.colour(.paper)))
                .overlay {
                    if let picture = DiagramPictures.known(need) ?? picture {
                        Image(uiImage: picture).resizable().scaledToFit()
                            .frame(width: need.size.width, height: need.size.height)
                    }
                }
                .frame(height: Self.height(of: diagram.box.size, in: width))
                .clipShape(GalleryCard.shape)
                .overlay { GalleryCard.shape.strokeBorder(.separator, lineWidth: 0.5) }
                .contentShape(GalleryCard.shape)
                .lightsUp(in: GalleryCard.shape)
        }
        .buttonStyle(.plain)
        .contentShape(.contextMenuPreview, GalleryCard.shape)
        .contextMenu { DiagramMenuItems(diagram: diagram, dot: dot) }
        .grows("diagram", isOpen: isOpen, in: space)
        .accessibilityLabel(name)
        .accessibilityIdentifier("diagram")
        .isOneStop(SpokenCard(label: name, traits: [.isButton, .isImage], open: { isOpen = true }))
        .presentsCover(isPresented: $isOpen) {
            DiagramScreen(diagram: diagram, dot: dot, place: place, send: send).grown(from: "diagram", in: space)
        }
        .holdsRow(isOpen)
        .task(id: need) { picture = await DiagramPictures.picture(of: diagram, need) }
    }
}
