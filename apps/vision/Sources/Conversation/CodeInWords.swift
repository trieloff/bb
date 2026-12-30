import SwiftUI

/// Which of the pieces of code in a text a part of it belongs to, to find where it's drawn.
struct CodeMark: TextAttribute {
    let index: Int
}

/// The same in the text itself, before it's drawn.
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

    /// As a `Text` that tells where each piece with a `CodeIndex` is drawn.
    var marked: Text {
        let parts = runs[CodeIndex.self]
        guard parts.contains(where: { $0.0 != nil }) else { return Text(self) }
        var words = LocalizedStringKey.StringInterpolation(literalCapacity: 0, interpolationCount: 0)
        for (index, range) in parts {
            let part = Text(AttributedString(self[range]))
            words.appendInterpolation(index.map { part.customAttribute(CodeMark(index: $0)) } ?? part)
        }
        return Text(LocalizedStringKey(stringInterpolation: words))
    }
}

/// Takes the touches of the code in a text: a tap copies it, and holding it opens a menu.
struct CodeTouches: ViewModifier {
    @Environment(\.sky) private var sky
    let pieces: [CodePiece]
    /// Not where holding it does something else.
    let hasMenu: Bool
    /// The one that was just copied.
    @Binding var copied: Int?
    /// How often something was, as one may be again before it's over.
    @State private var count = 0

    func body(content: Content) -> some View {
        if pieces.isEmpty {
            content
        } else {
            content
                .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
                    GeometryReader { proxy in
                        let places = CodePlace.all(in: layouts, proxy)
                        ForEach(places) { place in
                            if pieces.indices.contains(place.piece) { touch(place) }
                        }
                        if let first = places.first(where: { $0.piece == copied }) {
                            CopiedSign(place: first.frame, width: proxy.size.width)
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
                    guard copied != nil, (try? await Task.sleep(for: .seconds(1.2))) != nil else { return }
                    withAnimation(.unlessStill()) { copied = nil }
                }
        }
    }

    @ViewBuilder
    private func touch(_ place: CodePlace) -> some View {
        let area = place.frame.insetBy(dx: -CodePlace.reach, dy: 0)
        let spot = Color.clear
            .contentShape([.interaction, .hoverEffect], .rect(cornerRadius: 4))
            // For eyes and a pointer.
            .hoverEffect()
            .onTapGesture { copy(place.piece) }
        Group {
            if hasMenu {
                spot.contextMenu {
                    CodeMenuItems(code: pieces[place.piece].text) { copy(place.piece) }
                } preview: {
                    CodePreview(code: pieces[place.piece].text, sky: sky).colours(of: sky)
                }
            } else {
                spot
            }
        }
        .frame(width: area.width, height: area.height)
        .offset(x: area.minX, y: area.minY)
    }

    private func copy(_ index: Int) {
        UIPasteboard.general.string = pieces[index].text
        count += 1
        copied = index
        AccessibilityNotification.Announcement("Copied").post()
    }
}

/// Where a piece of code stands in one line. One that goes on in the next has several.
struct CodePlace: Identifiable, Equatable {
    let id: Int
    let piece: Int
    let frame: CGRect

    /// How far beside it a finger still finds it: some are only a letter.
    static let reach = 4.0

    static func all(in layouts: Text.LayoutKey.Value, _ proxy: GeometryProxy) -> [Self] {
        var places: [Self] = []
        for layout in layouts {
            let origin = proxy[layout.origin]
            for line in layout.layout {
                let height = line.typographicBounds.rect
                for run in line {
                    guard let piece = run[CodeMark.self]?.index else { continue }
                    let run = run.typographicBounds.rect
                    let frame = CGRect(x: run.minX, y: height.minY, width: run.width, height: height.height)
                        .offsetBy(dx: origin.x, dy: origin.y)
                    // Signs from another font are a run of their own.
                    if let last = places.last, last.piece == piece, last.frame.minY == frame.minY {
                        places[places.count - 1] = .init(id: last.id, piece: piece, frame: last.frame.union(frame))
                    } else {
                        places.append(.init(id: places.count, piece: piece, frame: frame))
                    }
                }
            }
        }
        return places
    }
}

/// Says above the code that it's copied, within the text's width.
private struct CopiedSign: View {
    let place: CGRect
    let width: Double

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
            .transition(.opacity)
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

/// The code by itself, as it's lifted.
private struct CodePreview: View {
    let code: String
    let sky: SkyColours?

    var body: some View {
        Text(code)
            .font(.code(.body))
            .foregroundStyle(Shade.inWords)
            .lineLimit(6)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: 360)
            .fixedSize(horizontal: false, vertical: true)
            .background(Shade.linkGround)
            .background { Rectangle().fill(sky.map { AnyShapeStyle($0.ground) } ?? AnyShapeStyle(.background)) }
    }
}
