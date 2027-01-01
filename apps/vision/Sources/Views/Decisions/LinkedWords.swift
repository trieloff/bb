import SwiftUI

/// What a card says, with its links in the colour that those in messages have. They only open
/// with `opensLinks` around it, which goes outside of a button or of what's read out as one.
struct LinkedWords: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accents) private var accents
    @Environment(\.accessibilityDifferentiateWithoutColor) private var needsMoreThanColour
    private let text: String
    private let links: CardLinks?
    /// What stands on a band, in the colour of words.
    private let marked: [Range<String.Index>]
    private let band: Shade

    init(_ text: String, _ links: CardLinks?, marking marked: [Range<String.Index>] = [], in band: Shade = .hollow) {
        (self.text, self.links, self.marked, self.band) = (text, links, marked, band)
    }

    var body: some View {
        let places = links?.places(in: text) ?? []
        if places.isEmpty, marked.isEmpty {
            Text(text)
        } else {
            let drawn = drawn(places)
            Text(drawn).overlayPreferenceValue(Text.LayoutKey.self) { layouts in
                let words = LinkedLayout(
                    text: drawn, links: places.map { (String(text[$0.range]), $0.url) }, layouts: layouts)
                Color.clear.allowsHitTesting(false)
                    .preference(key: LinkedLayouts.self, value: places.isEmpty ? [] : [words])
            }
            .backgroundPreferenceValue(Text.LayoutKey.self) { layouts in
                if !marked.isEmpty { Bands(text: drawn, layouts: layouts, shade: band) }
            }
        }
    }

    private func drawn(_ places: [CardLinks.Place]) -> AttributedString {
        var drawn = AttributedString()
        var end = text.startIndex
        for (index, place) in places.enumerated() {
            drawn += AttributedString(text[end..<place.range.lowerBound])
            var link = AttributedString(text[place.range])
            link[CodeIndex.self] = index
            link.foregroundColor = Shade.inWords.color(in: colorScheme, accents)
            if needsMoreThanColour { link.underlineStyle = .single }
            drawn += link
            end = place.range.upperBound
        }
        drawn += AttributedString(text[end...])
        for (index, range) in marked.enumerated() {
            let letters = drawn.characters
            let start = letters.index(letters.startIndex, offsetBy: text.distance(from: text.startIndex, to: range.lowerBound))
            let end = letters.index(start, offsetBy: text.distance(from: range.lowerBound, to: range.upperBound))
            drawn[start..<end][MarkIndex.self] = index
            for run in drawn[start..<end].runs where run.foregroundColor == nil {
                drawn[run.range].foregroundColor = Shade.words.color(in: colorScheme)
            }
        }
        return drawn
    }
}

/// A text as it's drawn, for the links in it to be found.
struct LinkedLayout {
    let text: AttributedString
    let links: [(words: String, url: URL)]
    let layouts: Text.LayoutKey.Value

    /// A link that goes on in the next line has several.
    struct Spot: Identifiable {
        let id: String
        let words: String
        let url: URL
        let area: CGRect
        let isFirst: Bool
    }

    static func spots(of all: [Self], _ proxy: GeometryProxy) -> [Spot] {
        all.enumerated().flatMap { index, one in
            var known: Set<Int> = []
            return CodePlace.all(of: one.text, in: one.layouts, proxy).map { place in
                Spot(
                    id: "\(index)/\(place.id)", words: one.links[place.piece].words, url: one.links[place.piece].url,
                    area: place.area, isFirst: known.insert(place.piece).inserted)
            }
        }
    }
}

struct LinkedLayouts: PreferenceKey {
    static var defaultValue: [LinkedLayout] { [] }
    static func reduce(value: inout [LinkedLayout], nextValue: () -> [LinkedLayout]) { value += nextValue() }
}

extension View {
    /// Has the links in the words within open with a tap, and hold what can be done with them.
    /// They lie above everything else there, so nothing else happens with such a tap.
    /// - Parameter leave: goes first if a link leads to a page of the app.
    func opensLinks(
        in threadID: String?, of projectID: String?, shell: WebShell?, leave: @escaping () -> Void = {}
    ) -> some View {
        modifier(LinkTouches(threadID: threadID, projectID: projectID, shell: shell, leave: leave))
    }

    func opensLinks(
        of entry: Attention.Entry, shell: WebShell?, leave: @escaping () -> Void = {}
    ) -> some View {
        opensLinks(in: entry.threadID, of: entry.projectID, shell: shell, leave: leave)
    }
}

private struct LinkTouches: ViewModifier {
    @Environment(AppPlaces.self) private var places: AppPlaces?
    @Environment(\.openURL) private var openURL
    @Environment(\.sky) private var sky
    let threadID: String?
    let projectID: String?
    let shell: WebShell?
    let leave: () -> Void

    func body(content: Content) -> some View {
        content.overlayPreferenceValue(LinkedLayouts.self) { all in
            if !all.isEmpty {
                GeometryReader { proxy in
                    ZStack(alignment: .topLeading) {
                        ForEach(LinkedLayout.spots(of: all, proxy)) { touch($0) }
                    }
                }
            }
        }
    }

    private func touch(_ spot: LinkedLayout.Spot) -> some View {
        LinkTouch(spot: spot, sky: sky, parts: { parts(for: spot.url) }) { open(spot.url) } share: {
            shell?.share($0, from: $1)
        }
        .contentShape(.hoverEffect, .rect(cornerRadius: 4))
        .hoverEffect()
        .frame(width: spot.area.width, height: spot.area.height)
        .offset(x: spot.area.minX, y: spot.area.minY)
    }

    private func parts(for url: URL) -> [MenuPart] {
        let copy = Deed(title: "Copy link", symbol: "link") { UIPasteboard.general.url = url }
        let parcel = Parcel("", page: url, threadID: threadID, projectID: projectID)
        return [.deed(copy)] + (shell.map { [.section($0.passing(parcel, hasReply: false))] } ?? [])
    }

    private func open(_ url: URL) {
        guard let shell, let path = ServerAddress.pagePath(url, of: shell.profile.serverURL) else { return openURL(url) }
        leave()
        let message = MessageLink.message(url.fragment())
        guard let places, let thread = ThreadReference(profileID: shell.profile.id, path: path) else {
            return shell.open(path, message: message)
        }
        // The page may be there already, behind the Inbox.
        if let message { shell.conversation.find(message, in: thread.threadID) }
        places.follow(thread)
    }
}

/// Where a link takes a touch. It's UIKit's, since a menu within a row of a list otherwise gives
/// way to the row's own.
private struct LinkTouch: UIViewRepresentable {
    let spot: LinkedLayout.Spot
    let sky: SkyColours?
    let parts: () -> [MenuPart]
    let open: () -> Void
    /// With where the link is in the window.
    let share: (Shared, CGRect) -> Void

    func makeUIView(context: Context) -> Surface { Surface() }

    func updateUIView(_ view: Surface, context: Context) {
        view.touch = self
        view.isUserInteractionEnabled = context.environment.isEnabled
        view.isAccessibilityElement = spot.isFirst
        view.accessibilityLabel = spot.words
        view.accessibilityTraits = context.environment.isEnabled ? .link : [.link, .notEnabled]
    }

    final class Surface: UIView, UIContextMenuInteractionDelegate {
        var touch: LinkTouch?

        init() {
            super.init(frame: .zero)
            addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
            addInteraction(UIContextMenuInteraction(delegate: self))
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        @objc private func tapped() { touch?.open() }

        override func accessibilityActivate() -> Bool {
            touch?.open()
            return touch != nil
        }

        func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
        ) -> UIContextMenuConfiguration? {
            guard let touch else { return nil }
            return UIContextMenuConfiguration {
                let words = WordsPreview(words: touch.spot.words, font: .body, sky: touch.sky).colours(of: touch.sky)
                let lifted = UIHostingController(rootView: words)
                lifted.preferredContentSize = lifted.sizeThatFits(in: UIView.layoutFittingExpandedSize)
                return lifted
            } actionProvider: { [weak self] _ in
                UIMenu(touch.parts()) { shared in
                    guard let self else { return }
                    touch.share(shared, self.convert(self.bounds, to: nil))
                }
            }
        }
    }
}
