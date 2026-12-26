import SwiftUI

/// The pages a message leads to, as cards below it.
struct LinkStrip: View {
    @Environment(Conversation.self) private var conversation
    @ScaledMetric(relativeTo: .subheadline) private var scale = 1.0
    let text: MessageText
    var alignment = HorizontalAlignment.leading
    @State private var place = Nearness.far
    /// Those without a preview that were in view by the time that was known.
    @State private var plain: Set<URL> = []

    private struct Card: Identifiable { let id: URL }

    private var previews: LinkPreviews { conversation.session.links }

    private var cards: [Card] {
        previews.cards(for: text, on: conversation.session.profile.serverURL)
            .filter { previews.answers[$0] != LinkPreviews.Answer.none || plain.contains($0) }
            .map(Card.init)
    }

    var body: some View {
        let cards = cards
        if !cards.isEmpty {
            NearGate(height: LinkCard.height(scale), place: $place) {
                GalleryStrip(items: cards, alignment: alignment) { LinkCard(url: $0.id, scale: scale) }
            }
            .task(id: place == .far ? [] : cards.map(\.id)) {
                if place != .far { await load(cards.map(\.id)) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(cards.count == 1 ? "1 link" : "\(cards.count) links")
            .accessibilityIdentifier("links")
        }
    }

    private func load(_ urls: [URL]) async {
        await withTaskGroup(of: Void.self) { group in
            for url in urls {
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
        if place == .near, .now - start > .milliseconds(400) { plain.insert(url) }
        if cards.isEmpty, place == .above { conversation.willShrinkAbove() }
    }
}

private struct LinkCard: View {
    @Environment(Conversation.self) private var conversation
    @Environment(\.threadColumn) private var column
    @Environment(\.openURL) private var openURL
    @Environment(\.displayScale) private var displayScale
    let url: URL
    let scale: Double
    @State private var picture: UIImage?
    @State private var sign: UIImage?

    #if os(visionOS)
        private static let size = CGSize(width: 380, height: 280)
    #else
        private static let size = CGSize(width: 300, height: 224)
    #endif

    static func height(_ scale: Double) -> Double { size.height * min(max(scale, 0.9), 1.8) }

    private var previews: LinkPreviews { conversation.session.links }
    private var pull: PullRequestLink? { PullRequestLink(url) }

    private var preview: LinkPreviews.Preview? {
        if case .preview(let preview) = previews.answers[url] { preview } else { nil }
    }

    /// What a pull request is about matters more than the picture GitHub makes of it.
    private var hasPicture: Bool { preview?.image != nil && pull == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { openURL(url) } label: {
                VStack(alignment: .leading, spacing: 0) {
                    if hasPicture { image }
                    words
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isLink)
            .accessibilityLabel(title)
            .accessibilityValue(preview?.description ?? "")
            .accessibilityIdentifier("link-card")
            if let pull {
                PullActions(pull: pull)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }
        }
        .frame(width: min(Self.size.width * min(max(scale, 1), 1.4), column.width), height: Self.height(scale))
        .background(.fill.quaternary)
        .clipShape(GalleryCard.shape)
        .overlay { GalleryCard.shape.strokeBorder(.separator, lineWidth: 0.5) }
        .contentShape(GalleryCard.shape)
        .lightsUp(in: GalleryCard.shape)
        .contextMenu {
            Button("Copy link", systemImage: "link") { UIPasteboard.general.url = url }
            ShareLink(item: url)
        }
        .task(id: preview) {
            guard let preview else { return }
            let side = Self.size.width * scale * displayScale
            async let sign = image(preview.favicon, fitting: 32 * displayScale)
            if hasPicture { picture = await image(preview.image?.src, fitting: side) }
            self.sign = await sign
        }
    }

    private func image(_ source: String?, fitting side: Double) async -> UIImage? {
        guard let source else { return nil }
        return await previews.image(source, fitting: side, conversation.session)
    }

    private var image: some View {
        Rectangle().fill(.fill.tertiary)
            .overlay {
                if let picture { Image(uiImage: picture).resizable().scaledToFill() }
            }
            .frame(height: Self.height(scale) * 0.52)
            .clipped()
    }

    /// Of a page without one, the end of its address.
    private var title: String {
        if let preview { return preview.title }
        let path = url.path(percentEncoded: false)
        return pull?.name ?? (path.count > 1 ? path : url.host() ?? url.absoluteString)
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
                .font(.subheadline.weight(.semibold))
                .lineLimit(hasPicture ? 2 : 3)
            if let description = preview?.description {
                Text(description)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var site: String {
        let domain = preview?.domain ?? url.host()?.replacing(/^www\./, with: "") ?? ""
        return [preview?.siteName ?? domain, preview?.detail].compactMap(\.self).joined(separator: " · ")
    }
}

/// How a pull request stands, and what the agent can be asked to do with it.
private struct PullActions: View {
    @Environment(Conversation.self) private var conversation
    let pull: PullRequestLink
    @State private var asked: PullRequestLink.Action?
    @State private var outcome: Outcome?

    #if os(visionOS)
        private static let (button, row) = (44.0, 60.0)
    #else
        private static let (button, row) = (32.0, 44.0)
    #endif

    private enum Outcome {
        case asking
        case sent(PullRequestLink.Action, waits: Bool)
        case failed(String)
    }

    private var previews: LinkPreviews { conversation.session.links }
    private var state: PullRequest.State? { previews.states[pull.url] }

    var body: some View {
        HStack(spacing: 8) {
            if let state {
                Label(state.rawValue.capitalized, systemImage: state.symbol)
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(state.shade)
            }
            Spacer(minLength: 0)
            switch outcome {
            case .asking: ProgressView()
            case .sent(let action, let waits):
                Text(waits ? "Asked to \(action.rawValue) after this" : "Asked to \(action.rawValue)")
                    .foregroundStyle(.secondary)
            case .failed(let reason): Text(reason).foregroundStyle(Shade.alarming)
            case nil:
                if previews.limits?.prActions == true, state == nil || state == .open {
                    ForEach(PullRequestLink.Action.allCases.reversed()) { action in
                        Button(action.title) { asked = action }
                            .buttonStyle(AttentionButtonStyle(tone: .plain, height: Self.button))
                            .accessibilityLabel("\(action.title) \(pull.name)")
                            .accessibilityIdentifier("\(action.rawValue)-link")
                    }
                }
            }
        }
        .font(.footnote.weight(.medium))
        .lineLimit(1)
        .frame(minHeight: Self.row)
        .task { await previews.loadState(of: pull, conversation.session) }
        .confirmationDialog(
            asked.map { "\($0.title) \(pull.name)?" } ?? "",
            isPresented: Binding { asked != nil } set: { if !$0 { asked = nil } },
            titleVisibility: .visible, presenting: asked
        ) { action in
            Button(action.title, role: action == .close ? .destructive : nil) { ask(action) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The agent of this thread does it.")
        }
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
