import SwiftUI

/// The pages a message leads to, as cards below it. Several messages from others that
/// came one after the other are cards themselves, each in front of its pages.
struct LinkStrip: View {
    @Environment(Conversation.self) private var conversation
    @ScaledMetric(relativeTo: .subheadline) private var scale = 1.0
    @Environment(\.threadColumn) private var column
    @Environment(\.repeatedPages) private var repeated
    private let letters: [Notice]
    private let texts: [MessageText]
    private let alignment: HorizontalAlignment
    @State private var place = Nearness.far
    /// Those without a preview that were in view by the time that was known.
    @State private var plain: Set<URL> = []
    @State private var opened: Notice?
    @Namespace private var space

    init(text: MessageText, alignment: HorizontalAlignment = .leading) {
        (letters, texts, self.alignment) = ([], [text], alignment)
    }

    init(letters: [Notice]) {
        (self.letters, texts, alignment) = (letters, letters.map(\.text), .leading)
    }

    private enum Card: Identifiable {
        case letter(Notice), page(URL)

        var id: String {
            switch self {
            case .letter(let letter): letter.id
            case .page(let url): url.absoluteString
            }
        }
    }

    /// How many are asked for at a time.
    private static let few = 4

    private var previews: LinkPreviews { conversation.session.links }

    private var cards: [Card] {
        var known: Set<URL> = []
        return texts.enumerated().flatMap { index, text in
            let pages = previews.cards(for: text, on: conversation.session.profile.serverURL)
                .filter { previews.answers[$0] != LinkPreviews.Answer.none || plain.contains($0) }
                .filter { !repeated.contains($0) && known.insert($0).inserted }
            return (letters.isEmpty ? [] : [.letter(letters[index])]) + pages.map(Card.page)
        }
    }

    var body: some View {
        let cards = cards
        let pages = Self.pages(of: cards)
        if !cards.isEmpty {
            NearGate(height: LinkCard.height(scale), place: $place) {
                GalleryStrip(items: cards, alignment: alignment, isOneStop: true) { _ in
                    LinkCard.width(scale, in: column)
                } card: { card in
                    switch card {
                    case .letter(let letter): LetterCard(letter: letter, scale: scale) { opened = letter }
                            .grows(letter.id, isOpen: opened?.id == letter.id, in: space)
                    case .page(let url): LinkCard(url: url, scale: scale)
                    }
                }
            }
            .task(id: place == .far || conversation.waits ? [] : pages) {
                if place != .far, !conversation.waits { await load(pages) }
            }
            .presentsSheet(item: $opened) { LetterSheet(letter: $0).grown(from: $0.id, in: space) }
            .holdsRow(opened != nil || !plain.isEmpty)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(letters.isEmpty ? Self.count(pages.count, "link") : Self.count(letters.count, "message"))
            .accessibilityIdentifier(letters.isEmpty ? "links" : "mail")
        }
    }

    private static func count(_ count: Int, _ what: String) -> String {
        count == 1 ? "1 \(what)" : "\(count) \(what)s"
    }

    private static func pages(of cards: [Card]) -> [URL] {
        cards.compactMap { if case .page(let url) = $0 { url } else { nil } }
    }

    private func load(_ urls: [URL]) async {
        await withTaskGroup(of: Void.self) { group in
            for (index, url) in urls.enumerated() {
                if index >= Self.few { await group.next() }
                group.addTask { await load(url) }
            }
        }
    }

    private func load(_ url: URL) async {
        let start = ContinuousClock.now
        let wasKnown = previews.answers[url] != nil
        await previews.load(url, conversation.session)
        guard !wasKnown, previews.answers[url] == LinkPreviews.Answer.none else { return }
        // Nothing moves under someone's eyes, so it stays as it is.
        if place == .near, .now - start > Self.moment { plain.insert(url) }
    }

    #if DEBUG
        /// UI tests on a slow Mac give it longer.
        static var moment = Duration.milliseconds(400)
    #else
        private static let moment = Duration.milliseconds(400)
    #endif
}

struct LinkCard: View {
    @Environment(Conversation.self) private var conversation
    @Environment(\.threadColumn) private var column
    @Environment(\.openURL) private var openURL
    @Environment(\.sendingShell) private var shell
    let url: URL
    let scale: Double

    #if os(visionOS)
        private static let size = CGSize(width: 380, height: 280)
    #else
        private static let size = CGSize(width: 300, height: 224)
    #endif
    private static let mostWidening = 1.4

    /// How high its picture is for its width.
    static var pictureShape: Double { size.height * LinkFace.pictureShare / size.width }
    static var widest: Double { size.width * mostWidening }

    static func height(_ scale: Double) -> Double { size.height * min(max(scale, 0.9), 1.8) }

    static func width(_ scale: Double, in column: ThreadColumn) -> Double {
        min(size.width * min(max(scale, 1), mostWidening), column.width)
    }

    private var previews: LinkPreviews { conversation.session.links }
    private var pull: PullRequestLink? { PullRequestLink(url).flatMap { $0.isOnlyPart ? nil : $0 } }

    var body: some View {
        let sentence = previews.sentence(of: url)
        VStack(alignment: .leading, spacing: 0) {
            Button { openURL(url) } label: {
                LinkFace(url: url, height: Self.height(scale), side: Self.size.width * scale)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isLink)
            .accessibilityLabel(sentence)
            .accessibilityIdentifier("link-card")
            .speaks(
                SpokenCard(
                    label: sentence, traits: .isLink, open: { openURL(url) },
                    others: [.init(name: "Copy link") { UIPasteboard.general.url = url }]))
            if let pull {
                PullActions(pull: pull, known: previews.preview(of: url)?.github?.sign)
                    .padding(.horizontal, GalleryCard.margin)
                    .padding(.bottom, 8)
            }
        }
        .frame(width: Self.width(scale, in: column), height: Self.height(scale))
        .modifier(PaperCard())
        .contextMenu {
            Button("Copy link", systemImage: "link") { UIPasteboard.general.url = url }
            PassingItems(parcel: Parcel("", page: url, in: conversation), shell: shell)
        }
    }
}

/// How the cards look that have words on them.
struct PaperCard: ViewModifier {
    var paper = Shade.paper

    func body(content: Content) -> some View {
        content
            .background(paper)
            .clipShape(GalleryCard.shape)
            .overlay { GalleryCard.shape.strokeBorder(.separator, lineWidth: 0.5) }
            .contentShape(GalleryCard.shape)
            .lightsUp(in: GalleryCard.shape)
    }
}

/// How a pull request stands, and what the agent can be asked to do with it.
private struct PullActions: View {
    @Environment(Conversation.self) private var conversation
    let pull: PullRequestLink
    /// As its card came.
    let known: GitHubSign?
    @State private var asked: PullRequestLink.Action?
    @State private var outcome: Outcome?

    #if os(visionOS)
        private static let (button, row) = (44.0, 60.0)
    #else
        private static let (button, row) = (32.0, Reach.hand)
    #endif

    private enum Outcome {
        case asking(PullRequestLink.Action)
        case sent(PullRequestLink.Action, waits: Bool)
        case failed(String)

        /// Whether it's over, however it went.
        var isKnown: Bool { if case .asking = self { false } else { true } }
        func isAsking(_ action: PullRequestLink.Action) -> Bool {
            if case .asking(action) = self { true } else { false }
        }
    }

    private var previews: LinkPreviews { conversation.session.links }

    private var sign: GitHubSign? { previews.states[pull.url]?.sign(knowing: known) ?? known }

    var body: some View {
        HStack(spacing: 8) {
            if let sign {
                Label {
                    Text(sign.word).accessibilityLabel(sign.spoken.capitalizedFirst)
                } icon: {
                    Image(sign: sign.symbol)
                }
                .labelStyle(.titleAndIcon)
                .foregroundStyle(sign.shade)
            }
            Spacer(minLength: 0)
            // While one takes the place of the other, both are there.
            ZStack(alignment: .trailing) {
                switch outcome {
                case .sent(let action, let waits):
                    Text(waits ? "Asked, after this turn" : "Asked")
                        .accessibilityLabel("Asked to \(action.rawValue)\(waits ? " after this turn" : "")")
                        .foregroundStyle(Shade.softWords)
                        .transition(.opacity)
                case .failed(let reason): Text(reason).foregroundStyle(Shade.alarming).transition(.opacity)
                case nil, .asking:
                    if previews.wishes?.prActions == true { actions.transition(.opacity) }
                }
            }
            .animation(.swap, value: outcome?.isKnown == true)
        }
        .font(.footnote)
        .lineLimit(1)
        .frame(minHeight: Self.row)
        .holdsRow(asked != nil || outcome != nil)
        .speaks(spoken)
        .task { await previews.loadState(of: pull, conversation.session) }
        .confirmationDialog(
            asked.map { "\($0.title) \(pull.name)?" } ?? "",
            isPresented: Binding { asked != nil } set: { if !$0 { asked = nil } },
            titleVisibility: .visible, presenting: asked
        ) { action in
            Button(action.title, role: action == .close ? .destructive : nil) { ask(action) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This thread’s agent does it.")
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            ForEach(PullRequestLink.Action.offered(for: sign)) { action in
                let isBusy = outcome?.isAsking(action) == true
                Button { if outcome == nil { asked = action } } label: {
                    Text(action.title).modifier(Waits(isBusy: isBusy))
                }
                .buttonStyle(AttentionButtonStyle(tone: .plain, height: Self.button))
                .accessibilityLabel("\(action.title) \(pull.name)")
                .accessibilityIdentifier("\(action.rawValue)-link")
                .opacity(outcome == nil || isBusy ? 1 : 0.45)
                .disabled(outcome != nil)
                .waits(isBusy)
            }
        }
    }

    private var spoken: SpokenCard {
        var state = sign?.spoken ?? ""
        var others: [SpokenCard.Other] = []
        switch outcome {
        case .asking: state = Word.sending
        case .sent(let action, let waits): state = "Asked to \(action.rawValue)\(waits ? " after this turn" : "")"
        case .failed(let reason): state = reason
        case nil:
            // What GitHub says of it is in the card's sentence, unless that's only a name.
            if known != nil, sign == known { state = "" }
            if previews.wishes?.prActions == true {
                others = PullRequestLink.Action.offered(for: sign).map { action in
                    .init(name: "\(action.title) \(pull.name)") { asked = action }
                }
            }
        }
        return SpokenCard(label: state, others: others)
    }

    private func ask(_ action: PullRequestLink.Action) {
        guard outcome == nil else { return }
        outcome = .asking(action)
        Task {
            do {
                let waits = try await previews.ask(
                    action, pull, in: conversation.threadID, conversation.session)
                outcome = .sent(action, waits: waits)
            } catch {
                outcome = .failed(error.localizedDescription)
            }
        }
    }
}
