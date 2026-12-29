import SwiftUI

/// The pages a message leads to, as cards below it. Several messages from others that
/// came one after the other are cards themselves, each in front of its pages.
struct LinkStrip: View {
    @Environment(Conversation.self) private var conversation
    @ScaledMetric(relativeTo: .subheadline) private var scale = 1.0
    @Environment(\.threadColumn) private var column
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
                .filter { known.insert($0).inserted }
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
    @Environment(\.displayScale) private var displayScale
    let url: URL
    let scale: Double
    @State private var picture: UIImage?
    @State private var sign: UIImage?
    @State private var face: UIImage?
    @State private var isVideo = false
    /// Whether it began with a place for a picture. It keeps that while it's there, so
    /// its words stay where they are when there's none after all.
    @State private var isHeld = false

    #if os(visionOS)
        private static let size = CGSize(width: 380, height: 280)
    #else
        private static let size = CGSize(width: 300, height: 224)
    #endif
    private static let pictureShare = 0.52
    private static let mostWidening = 1.4

    /// How high its picture is for its width.
    static var pictureShape: Double { size.height * pictureShare / size.width }
    static var widest: Double { size.width * mostWidening }

    static func height(_ scale: Double) -> Double { size.height * min(max(scale, 0.9), 1.8) }

    static func width(_ scale: Double, in column: ThreadColumn) -> Double {
        min(size.width * min(max(scale, 1), mostWidening), column.width)
    }

    private var previews: LinkPreviews { conversation.session.links }
    private var pull: PullRequestLink? { PullRequestLink(url).flatMap { $0.isOnlyPart ? nil : $0 } }

    private var preview: LinkPreviews.Preview? {
        if case .preview(let preview) = previews.answers[url] { preview } else { nil }
    }

    /// What a pull request is about matters more than the picture GitHub makes of it.
    private var hasPicture: Bool {
        guard let preview, pull == nil, preview.github == nil else { return false }
        return preview.image != nil || isHeld || previews.isPictured(preview, url)
            || previews.hasPhoto(preview, url)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { openURL(url) } label: {
                Group {
                    if let preview, let post = preview.post {
                        PostFace(
                            preview: preview, post: post, face: face, sign: sign, picture: picture,
                            hasPhoto: hasPicture, isVideo: isVideo, isMissing: previews.blanks.contains(url))
                    } else if let preview, let github = preview.github {
                        GitHubFace(preview: preview, github: github, hasActions: pull != nil, face: face)
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            if hasPicture { image }
                            words
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
                PullActions(pull: pull, known: preview?.github?.sign)
                    .padding(.horizontal, GalleryCard.margin)
                    .padding(.bottom, 8)
            }
        }
        .frame(width: Self.width(scale, in: column), height: Self.height(scale))
        .modifier(PaperCard())
        .contextMenu {
            Button("Copy link", systemImage: "link") { UIPasteboard.general.url = url }
            ShareLink(item: url)
        }
        .task(id: preview) {
            guard let preview else { return }
            let side = Self.size.width * scale * displayScale
            async let sign = preview.github == nil ? image(preview.favicon, fitting: 32 * displayScale) : nil
            async let face = image(preview.avatar, fitting: 34 * displayScale)
            if hasPicture { isHeld = true }
            async let shown = pictures(of: preview, fitting: side)
            self.sign = await sign
            self.face = await face
            (picture, isVideo) = await (shown.picture, shown.isVideo)
            if let face = await shown.face { self.face = face }
        }
    }

    /// The one it shows, and that of who wrote it if it comes along.
    private func pictures(
        of preview: LinkPreviews.Preview, fitting side: Double
    ) async -> (picture: UIImage?, face: UIImage?, isVideo: Bool) {
        guard hasPicture else { return (nil, nil, false) }
        if preview.image != nil { return (await image(preview.image?.src, fitting: side), nil, false) }
        if preview.post == nil { return (await previews.picture(ofPage: url), nil, false) }
        let shot = await previews.pictures(ofPost: url)
        return (shot?.photo, shot?.face, shot?.isVideo == true)
    }

    private func image(_ source: String?, fitting side: Double) async -> UIImage? {
        guard let source else { return nil }
        return await previews.image(source, fitting: side, conversation.session)
    }

    private var image: some View {
        Rectangle().fill(.fill.tertiary)
            .overlay(alignment: preview?.isPage == true ? .top : .center) {
                if let picture { Image(uiImage: picture).resizable().scaledToFill() }
            }
            .overlay {
                if previews.blanks.contains(url) {
                    Image(systemName: "globe").font(.largeTitle).fontWeight(.light).foregroundStyle(.tertiary)
                }
            }
            .frame(height: Self.height(scale) * Self.pictureShare)
            .clipped()
    }

    /// Of a page without one, the end of its address.
    private var title: String {
        if let preview { return preview.title }
        let path = url.path(percentEncoded: false)
        return pull?.name ?? (path.count > 1 ? path : url.host() ?? url.absoluteString)
    }

    /// What it says to someone who listens.
    private var sentence: String {
        guard let preview else { return title }
        if let post = preview.post { return post.sentence }
        if let github = preview.github { return github.sentence(preview.title, by: preview.author) }
        return [preview.title, site, preview.description].compactMap(\.self).joined(separator: ", ")
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if let sign {
                    Image(uiImage: sign).resizable().scaledToFit().frame(width: 16, height: 16)
                        .clipShape(.rect(cornerRadius: 3))
                } else {
                    Image(systemName: "globe").imageScale(.small)
                }
                Text(site)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            Text(title)
                .font(.subheadline.bold())
                .lineLimit(hasPicture ? 2 : 3)
            if let description = preview?.description {
                Text(description)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(preview?.code == nil ? nil : 3)
            }
            if let code = preview?.code { CodeFace(code: code) }
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, GalleryCard.margin)
        .padding(.vertical, 10)
    }

    private var site: String {
        let domain = preview?.domain ?? url.host()?.replacing(/^www\./, with: "") ?? ""
        return [preview?.siteName ?? domain, preview?.detail].compactMap(\.self).joined(separator: " · ")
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
        case asking
        case sent(PullRequestLink.Action, waits: Bool)
        case failed(String)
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
            switch outcome {
            case .asking: ProgressView()
            case .sent(let action, let waits):
                Text(waits ? "Asked, after this turn" : "Asked")
                    .accessibilityLabel("Asked to \(action.rawValue)\(waits ? " after this turn" : "")")
                    .foregroundStyle(.secondary)
            case .failed(let reason): Text(reason).foregroundStyle(Shade.alarming)
            case nil:
                if previews.wishes?.prActions == true {
                    ForEach(PullRequestLink.Action.offered(for: sign)) { action in
                        Button(action.title) { asked = action }
                            .buttonStyle(AttentionButtonStyle(tone: .plain, height: Self.button))
                            .accessibilityLabel("\(action.title) \(pull.name)")
                            .accessibilityIdentifier("\(action.rawValue)-link")
                    }
                }
            }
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

    private var spoken: SpokenCard {
        var state = sign?.spoken ?? ""
        var others: [SpokenCard.Other] = []
        switch outcome {
        case .asking: break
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
        outcome = .asking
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
