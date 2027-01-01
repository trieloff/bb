import SwiftUI

/// What a call did, on paper and as large as a terminal. Its title line opens the whole
/// call; the rest leads to what it's about, or opens it as well.
struct LookCard: View {
    let call: AgentCall
    /// Nil while that's still to be read.
    let look: CallLook?
    let scale: Double
    let open: () -> Void

    var body: some View {
        switch look {
        case .threads(let threads): ThreadsLook(call: call, look: threads, scale: scale, open: open)
        case .decision(let decision): DecisionLook(call: call, look: decision, scale: scale, open: open)
        case .snooze(let snooze): SnoozeLook(call: call, look: snooze, scale: scale, open: open)
        case .github(let github): GitHubLook(call: call, look: github, scale: scale, open: open)
        case .results(let results): ResultsLook(call: call, look: results, scale: scale, open: open)
        case .commit(let commit): CommitLook(call: call, look: commit, scale: scale, open: open)
        case .automation(let automation):
            AutomationLook(call: call, look: automation, scale: scale, open: open)
        case .status(let headline): StatusLook(call: call, headline: headline, open: open)
        case .search(let search): SearchLook(call: call, look: search, open: open)
        case .page(let page): VisitLook(call: call, look: page, scale: scale, open: open)
        case .commits(let commits): CommitsLook(call: call, look: commits, open: open)
        case .copy(let copy): CopyLook(call: call, look: copy, scale: scale, open: open)
        case .changes(let changes): ChangesLook(call: call, look: changes, open: open)
        case .build(let build): BuildLook(call: call, look: build, scale: scale, open: open)
        case .file(let file): ReadingLook(call: call, look: file, scale: scale, open: open)
        case .tickets(let tickets): TicketsLook(call: call, look: tickets, open: open)
        case .secret(let secret): SecretLook(call: call, look: secret, scale: scale, open: open)
        case .answer(let answer): AnswerLook(call: call, look: answer, scale: scale, open: open)
        case .download(let download): DownloadLook(call: call, look: download, scale: scale, open: open)
        case .several(let several): SeveralLook(call: call, look: several, open: open)
        case nil:
            Rectangle().fill(Shade.paper).modifier(PaperCard())
                .accessibilityElement()
                .accessibilityLabel(call.title)
                .speaks(SpokenCard(label: call.title, value: call.spokenState, open: open))
        }
    }
}

/// What else its title line says of a call: how it stands, or how long it took.
struct LookNote {
    let text: String
    var shade = Shade.softWords
}

/// The paper with its title line, and what's done where it's touched.
struct LookFrame<Content: View>: View {
    let call: AgentCall
    let symbol: String
    let title: String
    /// The title for VoiceOver, where that says more.
    var called: String?
    var note: LookNote?
    /// All of it in one sentence.
    let spoken: String
    /// Leads to what it's about; nil if there's nothing but the call itself.
    var lead: (() -> Void)?
    /// What else one can go to, by name.
    var others: [(name: String, action: () -> Void)] = []
    /// What a long press leads to besides the call.
    var menu: [(name: String, action: () -> Void)] = []
    let open: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Button(action: open) {
                line
                    .padding(.horizontal, GalleryCard.margin)
                    .frame(minHeight: CallCard.bar)
                    .background(.fill.quaternary)
                    .contentShape(.rect)
            }
            if others.isEmpty {
                Button(action: lead ?? open) { room }
            } else {
                room
            }
        }
        .buttonStyle(.plain)
        .modifier(PaperCard())
        .contextMenu {
            Button("Show the call", systemImage: "apple.terminal", action: open)
            ForEach(menu.indices, id: \.self) { index in
                Button(menu[index].name, action: menu[index].action)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(called ?? title)
        .accessibilityValue(value)
        .accessibilityAction(.default, leading)
        .accessibilityActions {
            ForEach(others.indices, id: \.self) { index in
                Button(others[index].name, action: others[index].action)
            }
            Button("Show the call", action: open)
        }
        .speaks(
            SpokenCard(
                label: called ?? title, value: value, open: leading,
                others: others.map { .init(name: $0.name, action: $0.action) }
                    + [.init(name: "Show the call", action: open)]))
    }

    private var value: String {
        [spoken, note?.text].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private var leading: () -> Void { lead ?? others.first?.action ?? open }

    private var room: some View {
        Color.clear
            .overlay(alignment: .topLeading) { content }
            .clipped()
            .contentShape(.rect)
    }

    private var line: some View {
        HStack(spacing: 7) {
            Image(sign: call.state == .failed ? "xmark.circle.fill" : symbol)
                .foregroundStyle(call.state == .failed ? AnyShapeStyle(Shade.alarming) : AnyShapeStyle(.secondary))
                .frame(minWidth: 16)
            Text(title).fontWeight(.semibold)
            Spacer(minLength: 4)
            HStack(spacing: 6) {
                if let note {
                    let ink = note.shade.ink
                    Text(note.text)
                        .foregroundStyle(ink ?? note.shade)
                        .padding(.horizontal, ink == nil ? 0 : 6)
                        .background(ink == nil ? AnyShapeStyle(.clear) : AnyShapeStyle(note.shade), in: .capsule)
                }
                if call.state == .running {
                    Text(Date(milliseconds: call.startedAt), style: .timer).foregroundStyle(Shade.softWords)
                }
                Image(systemName: "apple.terminal").foregroundStyle(.tertiary)
            }
            .monospacedDigit()
            .fixedSize()
        }
        .font(.caption)
        .lineLimit(1)
    }
}

/// A picture down the left side of it, and words beside that.
struct LookColumns<Picture: View, Words: View>: View {
    let scale: Double
    @ViewBuilder let picture: Picture
    @ViewBuilder let words: Words

    #if os(visionOS)
        private static var side: Double { 124 }
    #else
        private static var side: Double { 96 }
    #endif

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            picture
                .frame(width: Self.side * min(max(scale, 1), 1.25))
                .frame(maxHeight: .infinity)
                .clipped()
                .environment(\.boxCorners, .init(topLeading: GalleryCard.corner, bottomLeading: GalleryCard.corner))
            VStack(alignment: .leading, spacing: 4) { words }
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The picture of something that has none: a sign on its colour.
struct LookSign: View {
    @ScaledMetric(relativeTo: .caption) private var size = 34.0
    let symbol: String
    let shade: Shade

    var body: some View {
        Rectangle().fill(shade.opacity(0.13))
            .overlay {
                Image(sign: symbol)
                    .font(.system(size: size, weight: .regular))
                    .foregroundStyle(shade)
            }
    }
}
