import SwiftUI

extension EnvironmentValues {
    /// How far it is from what's read to the edge of what's around it, for what goes from
    /// one edge to the other.
    @Entry var sideRoom = 16.0
    /// How high a design may be for its answers to stay in view below it.
    @Entry var designHeight = 200.0
}

/// The designs to choose from, whole and side by side. One tapped opens large, to look
/// closer or to draw on it.
struct DesignGallery: View {
    @Environment(AppModel.self) private var model
    @Environment(\.sideRoom) private var sideRoom
    @Environment(\.designHeight) private var designHeight
    let focus: InboxFocus
    let entry: Attention.Entry
    let take: (AttentionChoice) -> Void
    @State private var width = 0.0

    private struct Design: Identifiable {
        let index: Int
        let choice: AttentionChoice
        var id: Int { index }
    }

    /// How much of the next one shows.
    private static let glimpse = 36.0

    var body: some View {
        let height = height
        ZStack {
            if width > 0 {
                GalleryStrip(items: designs) { cardWidth($0, height) } card: { design in
                    DesignCard(
                        title: design.choice.title, finding: model.board.designs[entry, design.index],
                        sketch: model.board.designs.sketch(on: design.index, of: entry)?.look,
                        size: CGSize(width: cardWidth(design, height), height: height),
                        choice: design.choice, id: .design(design.index, of: entry)
                    ) {
                        focus.sheet = .pictures(entry, design.index)
                    } take: {
                        take(design.choice)
                    }
                }
                .environment(\.threadColumn, column)
            }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .task(id: entry.id) { await model.board.designs.fetch(entry, from: model.board) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("designs")
    }

    private var designs: [Design] {
        zip(entry.options.indices, entry.choices).map { Design(index: $0, choice: $1) }
    }

    private var column: ThreadColumn {
        var column = ThreadColumn()
        (column.width, column.lead, column.trail) = (width, sideRoom, sideRoom)
        return column
    }

    private func shape(_ index: Int) -> Double {
        if case .there(let look) = model.board.designs[entry, index] { look.shape } else { 4.0 / 3 }
    }

    /// The same for all, and as much as there's room for the widest.
    private var height: Double {
        let widest = entry.options.indices.map(shape).max() ?? 1
        let room = width - (entry.options.count > 1 ? Self.glimpse : 0)
        return max(120, min(designHeight, Self.highest, room / widest))
    }

    /// Its name still has to fit below it.
    private func cardWidth(_ design: Design, _ height: Double) -> Double {
        max(150, min(height * shape(design.index), width))
    }

    #if os(visionOS)
        private static let highest = 420.0
    #else
        private static let highest = 380.0
    #endif
}

extension PictureShow.Slide.ID {
    static func design(_ index: Int, of entry: Attention.Entry) -> Self {
        .init(place: entry.id, source: "design-\(index)")
    }
}

/// A design with its name below, which chooses it.
private struct DesignCard: View {
    @Environment(\.displayScale) private var displayScale
    @Environment(\.isInPanel) private var isInPanel
    let title: String
    let finding: DesignDesk.Finding?
    let sketch: DesignDesk.Look?
    let size: CGSize
    let choice: AttentionChoice
    let id: PictureShow.Slide.ID
    let open: () -> Void
    let take: () -> Void
    @State private var image: UIImage?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        VStack(spacing: 0) {
            Button(action: open) { picture }
                .buttonStyle(.plain)
                .disabled(look == nil)
                .accessibilityLabel(title)
                .grows(id)
                .accessibilityHint("Opens it large")
                .accessibilityIdentifier("design")
            Button(action: take) {
                HStack(spacing: 7) {
                    Swatch(code: choice.swatch)
                    Text(choice.title).bold().lineLimit(2).multilineTextAlignment(.center)
                }
                .foregroundStyle(choice.isMain ? Shade(.white) : .link)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: InboxSize.target)
                .background(choice.isMain ? Shade.suggestion : .linkGround, in: .rect(cornerRadius: 16))
                .contentShape(.rect(cornerRadius: 16))
                .lightsUp(in: .rect(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(choice.isMain ? .init(.return, modifiers: .command) : nil)
            .accessibilityIdentifier("answer-\(choice.id)")
            .accessibilityHint(choice.isMain ? "Suggested" : "")
            .padding(8)
        }
        .frame(width: size.width)
        .background(isInPanel ? .hollow : Shade.paper, in: shape)
        .clipShape(shape)
        .task(id: look) {
            guard let look else { return }
            let side = max(size.width, size.height, 380) * displayScale
            image = await PictureReader.image(in: look.file, fitting: side)
        }
    }

    private var look: DesignDesk.Look? {
        if let sketch { return sketch }
        return if case .there(let look) = finding { look } else { nil }
    }

    private var picture: some View {
        Rectangle().fill(Shade.hollow)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                } else if finding == .missing {
                    Image(systemName: "photo.badge.exclamationmark").foregroundStyle(Shade.softWords)
                        .accessibilityLabel("Picture unavailable")
                } else {
                    ProgressView()
                }
            }
            .overlay(alignment: .topTrailing) {
                if sketch != nil {
                    Image(systemName: "pencil.tip")
                        .font(.footnote.bold())
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Shade.suggestion, in: .circle)
                        .padding(10)
                        .accessibilityLabel("Drawn on")
                }
            }
            .frame(width: size.width, height: size.height)
            .contentShape(.rect)
            .lightsUp(in: .rect(cornerRadius: 22))
    }
}
