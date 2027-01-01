import SwiftUI

/// Which piece of the code in a text this is.
enum CodeIndex: AttributedStringKey {
    typealias Value = Int
    static let name = "codeIndex"
}

/// Code among other words, as it's copied.
struct CodePiece: Equatable {
    let range: Range<AttributedString.Index>
    let text: String
}

extension AttributedString {
    /// Its code, but for what leads somewhere: that's a link.
    var codePieces: [CodePiece] {
        runs[\.inlinePresentationIntent, \.link].compactMap { intent, link, range in
            guard link == nil, intent?.contains(.code) == true else { return nil }
            // Without the signs a table adds for it to break.
            let text = String(self[range].characters).replacing("\u{200B}", with: "")
            return text.trimmed == nil ? nil : CodePiece(range: range, text: text)
        }
    }
}

/// Takes the touches of the code in a text: a tap copies it, and holding it opens a menu.
struct CodeTouches: ViewModifier {
    let pieces: [CodePiece]
    /// The text as it's drawn, with a `CodeIndex` on each of them.
    let drawn: AttributedString
    /// Not where holding it does something else.
    let hasMenu: Bool
    /// The one that was just copied.
    @Binding var copied: Int?
    /// How often something was, as one may be again before it's over.
    @State private var count = 0

    /// How long anything says that it's copied.
    static let time = Duration.seconds(1.5)

    func body(content: Content) -> some View {
        if pieces.isEmpty {
            content
        } else {
            content
                .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
                    GeometryReader { proxy in
                        CodeLayer(pieces: pieces, hasMenu: hasMenu, copied: copied, width: proxy.size.width, copy: copy) {
                            CodePlace.all(of: drawn, in: layouts, proxy)
                        }
                    }
                    // The text has them as actions.
                    .accessibilityHidden(true)
                }
                .accessibilityActions {
                    ForEach(pieces.indices, id: \.self) { index in
                        if pieces.firstIndex(where: { $0.text == pieces[index].text }) == index {
                            Button("Copy \(pieces[index].text)") { copy(index) }
                        }
                    }
                }
                .sensoryFeedback(.success, trigger: count)
                .task(id: count) {
                    guard copied != nil, (try? await Task.sleep(for: Self.time)) != nil else { return }
                    withAnimation(.quick) { copied = nil }
                }
        }
    }

    private func copy(_ index: Int) {
        UIPasteboard.general.string = pieces[index].text
        count += 1
        withAnimation(.place) { copied = index }
        AccessibilityNotification.Announcement("Copied").post()
    }
}

/// One for all the code in a text, as a thread has hundreds of pieces. Only the one under the
/// finger or the pointer gets a view of its own, with its menu.
private struct CodeLayer: View {
    @Environment(\.sky) private var sky
    let pieces: [CodePiece]
    let hasMenu: Bool
    let copied: Int?
    let width: Double
    let copy: (Int) -> Void
    let places: () -> [CodePlace]
    @State private var near: CodePlace.ID?

    var body: some View {
        ZStack(alignment: .topLeading) {
            #if os(visionOS)
                // Nobody tells an app where someone looks, so what lights up has to be there.
                ForEach(places()) { touch($0) }
            #else
                Color.clear
                    .contentShape(.interaction, CodeOutline(places: places))
                    .onTapGesture { point in place(at: point).map { copy($0.piece) } }
                    .gesture(TouchDown { near = place(at: $0)?.id })
                    .onContinuousHover { phase in
                        if case .active(let point) = phase { near = place(at: point)?.id }
                    }
                if let near, let place = places().first(where: { $0.id == near }) { touch(place) }
            #endif
            if let copied, let first = places().first(where: { $0.piece == copied }) {
                // One for each, or it would glide from one piece to the next.
                CopiedSign(place: first.frame, width: width).id(copied)
            }
        }
    }

    private func place(at point: CGPoint) -> CodePlace? { places().first { $0.area.contains(point) } }

    @ViewBuilder
    private func touch(_ place: CodePlace) -> some View {
        let spot = Color.clear
            .contentShape([.interaction, .hoverEffect], .rect(cornerRadius: 4))
            .hoverEffect()
            .onTapGesture { copy(place.piece) }
        Group {
            if hasMenu {
                spot.contextMenu {
                    CodeMenuItems(code: pieces[place.piece].text) { copy(place.piece) }
                } preview: {
                    WordsPreview(words: pieces[place.piece].text, font: .code(.body), sky: sky).colours(of: sky)
                }
            } else {
                spot
            }
        }
        .frame(width: place.area.width, height: place.area.height)
        .offset(x: place.area.minX, y: place.area.minY)
        .id(place.id)
    }
}

/// Where the code is, which is only asked for once something touches the text.
private struct CodeOutline: Shape {
    nonisolated(unsafe) let places: () -> [CodePlace]

    nonisolated func path(in rect: CGRect) -> Path {
        places().reduce(into: Path()) { $0.addRect($1.area) }
    }
}

#if !os(visionOS)
/// Says where a finger comes down, and leaves the touch to others.
private struct TouchDown: UIGestureRecognizerRepresentable {
    let act: (CGPoint) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> CoordinateSpaceConverter { converter }

    func makeUIGestureRecognizer(context: Context) -> Recognizer { Recognizer() }

    func updateUIGestureRecognizer(_ recognizer: Recognizer, context: Context) {
        let converter = context.coordinator
        recognizer.act = { act(converter.localLocation) }
    }

    final class Recognizer: UIGestureRecognizer {
        var act: (() -> Void)?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            act?()
            state = .failed
        }
    }
}
#endif

/// Where a piece of code stands in one line. One that goes on in the next has several.
struct CodePlace: Identifiable, Equatable {
    let id: Int
    let piece: Int
    let frame: CGRect

    /// A finger finds it a little beside it too: some are only a letter.
    var area: CGRect { frame.insetBy(dx: -4, dy: 0) }

    /// - Parameter key: what those to find have, each its number.
    static func all<Key: AttributedStringKey>(
        of text: AttributedString, in layouts: Text.LayoutKey.Value, _ proxy: GeometryProxy,
        by key: Key.Type = CodeIndex.self
    ) -> [Self] where Key.Value == Int {
        guard let layout = layouts.first else { return [] }
        let origin = proxy[layout.origin]
        let code = CodeLetters(text, by: key)
        var places: [Self] = []
        var paragraph = 0
        var zero: Text.Layout.CharacterIndex?
        for line in layout.layout {
            // The letters are counted anew in each paragraph, and one without any draws nothing.
            guard let first = line.lazy.compactMap({ $0.characterIndices.min() }).min() else { continue }
            if zero == nil { zero = first } else if first == zero { paragraph += 1 }
            guard let zero else { continue }
            let height = line.typographicBounds.rect
            for run in line {
                guard let letter = run.characterIndices.first,
                    let piece = code.piece(at: zero.distance(to: letter), in: paragraph)
                else { continue }
                let bounds = run.typographicBounds.rect
                let frame = CGRect(x: bounds.minX, y: height.minY, width: bounds.width, height: height.height)
                    .offsetBy(dx: origin.x, dy: origin.y)
                // Signs from another font are a run of their own.
                if let last = places.last, last.piece == piece, last.frame.minY == frame.minY {
                    places[places.count - 1] = .init(id: last.id, piece: piece, frame: last.frame.union(frame))
                } else {
                    places.append(.init(id: places.count, piece: piece, frame: frame))
                }
            }
        }
        return places
    }
}

/// Which letters of a text are code, by paragraph as a layout counts them, in UTF-16.
struct CodeLetters {
    private let starts: [Int]
    private let code: [(range: Range<Int>, piece: Int)]

    init<Key: AttributedStringKey>(_ text: AttributedString, by key: Key.Type = CodeIndex.self) where Key.Value == Int {
        var length = 0
        code = text.runs[key].compactMap { piece, range in
            let start = length
            length += text[range].characters.reduce(0) { $0 + $1.utf16.count }
            return piece.map { (start..<length, $0) }
        }
        var starts: [Int] = []
        let words = String(text.characters) as NSString
        words.enumerateSubstrings(
            in: NSRange(location: 0, length: words.length), options: [.byParagraphs, .substringNotRequired]
        ) { _, range, _, _ in
            if range.length > 0 { starts.append(range.location) }
        }
        self.starts = starts
    }

    func piece(at letter: Int, in paragraph: Int) -> Int? {
        guard starts.indices.contains(paragraph) else { return nil }
        let place = starts[paragraph] + letter
        return code.first { $0.range.contains(place) }?.piece
    }
}

/// Says above the code that it's copied, within the text's width.
private struct CopiedSign: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let place: CGRect
    let width: Double

    /// Out of the code, a little.
    private var way: AnyTransition {
        reducesMotion
            ? .opacity
            : .asymmetric(
                insertion: .offset(y: Tempo.step).combined(with: .scale(scale: Tempo.scale)).combined(with: .opacity),
                removal: .opacity)
    }

    var body: some View {
        let isOnTheRight = place.midX > width / 2
        Color.clear
            .frame(width: place.width, height: place.height)
            .overlay(alignment: isOnTheRight ? .topTrailing : .topLeading) {
                Label("Copied", systemImage: "checkmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Shade.words)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(.regularMaterial, in: .capsule)
                    .overlay { Capsule().strokeBorder(Shade.hairline, lineWidth: 0.5) }
                    .fixedSize()
                    .alignmentGuide(.top) { $0[.bottom] + 4 }
                    .accessibilityIdentifier("copied")
            }
            .offset(x: place.minX, y: place.minY)
            .allowsHitTesting(false)
            .transition(way)
    }
}

/// What can be done with code, before what can be done with the message it's in.
struct CodeMenuItems: View {
    @Environment(\.messageMenu) private var message
    let code: String
    let copy: () -> Void

    var body: some View {
        Section {
            Button("Copy", systemImage: "document.on.document", action: copy)
            ShareLink(item: code)
        }
        if let message { Menu("Message", systemImage: "text.bubble") { message } }
    }
}

/// Code or a link by itself, as it's lifted.
struct WordsPreview: View {
    let words: String
    let font: Font
    let sky: SkyColours?

    var body: some View {
        NoWider(than: 300) { Text(words).font(font).foregroundStyle(Shade.inWords).lineLimit(6) }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Shade.linkGround)
            .background { Rectangle().fill(sky.map { AnyShapeStyle($0.ground) } ?? AnyShapeStyle(.background)) }
    }
}

/// As wide as what's in it, up to a limit. A menu asks what it lifts for its size without saying
/// how much room there is, and a long text would answer as if it had one line.
private struct NoWider: Layout {
    let than: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let words = subviews.first else { return .zero }
        let whole = words.sizeThatFits(.unspecified)
        return whole.width <= than ? whole : words.sizeThatFits(.init(width: than, height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: .init(bounds.size))
    }
}
