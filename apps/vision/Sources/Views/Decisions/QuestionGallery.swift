import SwiftUI

/// What a question is about, above its answers: pictures, films and models. One tapped opens large, with the others
/// beside it.
struct QuestionGallery: View {
    @Environment(\.sideRoom) private var sideRoom
    let board: ThreadBoard
    let question: QuestionPictures
    let width: Double
    /// How high they may be.
    let most: Double
    var alignment = HorizontalAlignment.leading
    @State private var show = PictureShow()

    private struct Place: Identifiable {
        let index: Int
        var id: Int { index }
    }

    /// How much of the next one shows.
    private static let glimpse = 36.0
    /// Enough to be tapped, whatever its shape.
    private static let least = 60.0

    var body: some View {
        GalleryStrip(items: question.pictured.map(Place.init), alignment: alignment, isOneStop: true) {
            cardWidth($0.index)
        } card: { place in
            QuestionPicture(
                board: board, count: question.pictured.count, item: ThreadBoard.item(place.index, of: question),
                index: question.pictured.firstIndex(of: place.index) ?? 0,
                size: CGSize(width: cardWidth(place.index), height: height)
            ) { open(place.index, $0) }
            .grows(slide(place.index).id)
        }
        // Others are loaded anew.
        .id(question)
        .environment(\.threadColumn, column)
        .opensPictures(in: show)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("question-pictures")
    }

    private var column: ThreadColumn {
        var column = ThreadColumn()
        (column.width, column.lead, column.trail) = (width, sideRoom, sideRoom)
        return column
    }

    private var height: Double { Self.height(of: question, width: width, most: most) }

    /// The same for all, and as much as there's room for the widest. In whole points, or what
    /// it's in could be rounded now up, now down, without end.
    static func height(of question: QuestionPictures, width: Double, most: Double) -> Double {
        let pictured = question.pictured
        let widest = pictured.map { question.images[$0].shape }.max() ?? 1
        let room = width - (pictured.count > 1 ? glimpse : 0)
        return max(least, min(most, room / widest)).rounded(.down)
    }

    private func cardWidth(_ index: Int) -> Double {
        min(max(Self.least, height * question.images[index].shape), width)
    }

    // MARK: - Large

    private func slide(_ index: Int) -> PictureShow.Slide {
        let name = PictureShow.Slide(place: "", source: question.images[index].image).title
        return .init(
            place: "\(question.threadID)/\(question.itemID)", source: String(index), label: name,
            showing: question.images[index].showing)
    }

    private func open(_ index: Int, _ look: UIImage?) {
        show.open(slide(index).id, among: question.pictured.map(slide), look: look) {
            [board, question] source, isAsked in
            guard let item = Int(source).flatMap({ ThreadBoard.item($0, of: question) }) else { return .gone }
            return await board.fate(of: item, isAsked: isAsked)
        }
    }
}

private struct QuestionPicture: View {
    @Environment(\.displayScale) private var displayScale
    let board: ThreadBoard
    let count: Int
    let item: ThreadBoard.CardItem?
    let index: Int
    let size: CGSize
    let open: (UIImage?) -> Void
    @State private var image: UIImage?
    @State private var still: Still?
    @State private var isMissing = false

    private var showing: Showing { item?.showing ?? .picture }
    /// Where a film or a model has no still, there's still the film or the model.
    private var canOpen: Bool { showing == .picture ? image != nil : still != nil }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        Button { open(image) } label: {
            PicturePlace(
                image: image, isMissing: isMissing, showing: showing, still: still, model: board.model(item, still)
            )
                .boxCorners(22)
                .frame(width: size.width, height: size.height)
                .clipShape(shape)
                .overlay { shape.strokeBorder(.separator, lineWidth: 0.5) }
                .contentShape(shape)
                .glowsInFront(in: shape)
        }
        .buttonStyle(.plain)
        .disabled(!canOpen)
        .accessibilityLabel(label)
        .accessibilityIdentifier("question-picture")
        // The strip says which one of them it is.
        .speaks(
            SpokenCard(
                label: isMissing ? label : showing.spoken("", seconds: still?.seconds), traits: [.isButton, .isImage],
                open: canOpen ? { open(image) } : nil))
        .task {
            guard image == nil, let item else { return }
            let still = await board.still(of: item)
            var found: UIImage?
            if let file = still?.file {
                let side = max(size.width, size.height, 500) * displayScale
                found = await PictureReader.image(in: file, fitting: side)
            }
            guard !Task.isCancelled else { return }
            (image, self.still, isMissing) = (found, still, found == nil && showing == .picture)
        }
    }

    private var label: String {
        if isMissing { return "Picture unavailable" }
        let name = showing.spoken("", seconds: still?.seconds)
        guard count > 1 else { return name }
        return showing == .picture ? "Picture \(index + 1) of \(count)" : "\(name), \(index + 1) of \(count)"
    }
}

/// Where a picture is or will be, whole, or a sign that it can't be had.
struct PicturePlace: View {
    let image: UIImage?
    let isMissing: Bool
    var showing = Showing.picture
    /// What's known of a film or a model by now.
    var still: Still?
    var model: (() async -> URL?)?

    var body: some View {
        Rectangle().fill(Shade.hollow)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                        .lightbox(image, model: model)
                        .overlay { ShowingSign(showing: showing, seconds: still?.seconds, hasStill: true).inFront() }
                } else if showing != .picture, let still, still.file == nil {
                    ShowingSign(showing: showing, seconds: still.seconds, hasStill: false)
                } else if isMissing {
                    Image(systemName: "photo.badge.exclamationmark").foregroundStyle(Shade.softWords)
                        .accessibilityLabel("Picture unavailable")
                } else {
                    PatientProgress()
                }
            }
    }
}

/// The same in all the width there is, with its height from the start: a scroll view that
/// stays at its end would move with it.
struct WideQuestionGallery: View {
    let board: ThreadBoard
    let question: QuestionPictures
    let most: Double

    var body: some View {
        Room(question: question, most: most) {
            GeometryReader { proxy in
                QuestionGallery(
                    board: board, question: question, width: proxy.size.width, most: most, alignment: .center)
            }
        }
    }

    private struct Room: Layout {
        let question: QuestionPictures
        let most: Double

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 0)).width
            return CGSize(width: width, height: QuestionGallery.height(of: question, width: width, most: most))
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            for view in subviews { view.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
        }
    }
}

/// The same as high as leaves the answers below it in view.
struct FittedQuestionGallery: View {
    /// What scrolls with it, from the top of which it's measured.
    static let space = "question"

    @Environment(AppModel.self) private var model
    let question: QuestionPictures
    /// Where it begins in that, if it's known. Otherwise it's measured, which must not depend on
    /// how high the pictures are.
    var start: Double?
    /// Where it has to end in that.
    let end: Double
    /// How high it is where there's no room for it.
    var least = 100.0
    var alignment = HorizontalAlignment.leading
    @State private var place: CGRect?

    var body: some View {
        ZStack {
            if let place, place.width > 0 {
                QuestionGallery(
                    board: model.board, question: question, width: place.width,
                    most: max(least, end - (start ?? place.minY)), alignment: alignment)
            }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGRect.self) { proxy in
            let frame = proxy.frame(in: .named(Self.space))
            return CGRect(x: 0, y: start == nil ? frame.minY : 0, width: frame.width, height: 0)
        } action: {
            place = $0
        }
    }
}
