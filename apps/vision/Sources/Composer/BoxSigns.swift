import SwiftUI

/// Where in the message box something opens a panel of its own from.
enum Pill: String, CaseIterable, Identifiable {
    /// What waits for an answer.
    case decisions
    /// What runs in the background.
    case jobs
    /// The messages still to be sent.
    case queue
    /// Its workers: sub-agents, and threads it started.
    case agents

    var id: Self { self }
}

/// What goes on around a thread and has no line of its own: a sign for each, before the
/// arrow. They say how many there are if there's room, and the last of them go into a
/// menu if there's hardly any.
struct BoxSigns: View {
    @Environment(\.accessibilityDifferentiateWithoutColor) private var needsMoreThanColour
    let news: BoxNews
    let lift: (PageNotices.Notice.ID) -> Void

    private struct Extent: Hashable {
        var hasLabels = false
        /// How many stand by themselves.
        var shown: Int
    }

    var body: some View {
        if !news.signs.isEmpty {
            ViewThatFits(in: .horizontal) {
                ForEach(extents, id: \.self) { extent in
                    HStack(spacing: 0) {
                        ForEach(news.signs.prefix(extent.shown)) { sign($0, hasLabel: extent.hasLabels) }
                        let rest = Array(news.signs.dropFirst(extent.shown))
                        if !rest.isEmpty { more(rest) }
                    }
                    // Those beside a number that gets wider make room as it rolls.
                    .animation(.unlessStill(), value: news.signs.map(\.label))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var extents: [Extent] {
        let count = news.signs.count
        return [Extent(hasLabels: true, shown: count), Extent(shown: count)]
            + (0..<max(count - 1, 0)).reversed().map { Extent(shown: $0) }
    }

    @ViewBuilder
    private func sign(_ subject: BoxNews.Subject, hasLabel: Bool) -> some View {
        Group {
            if case .asleep(let thread, _) = subject {
                Menu {
                    Section(subject.spoken) { Button("Wake") { news.wake(thread) } }
                } label: {
                    face(subject, hasLabel: hasLabel)
                }
            } else {
                Button { news.open(subject, lift: lift) } label: { face(subject, hasLabel: hasLabel) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(subject.spoken)
        .accessibilityIdentifier(subject.name)
        .modifier(frame(of: [subject]))
    }

    private func face(_ subject: BoxNews.Subject, hasLabel: Bool) -> some View {
        SignFace(
            progress: news.progress(of: subject),
            symbol: needsMoreThanColour ? subject.plainSymbol : subject.symbol, shade: subject.shade, label: hasLabel ? subject.label : nil)
    }

    private func more(_ subjects: [BoxNews.Subject]) -> some View {
        Menu {
            ForEach(subjects) { subject in
                if case .asleep = subject {
                    Section(subject.spoken) { Button("Wake") { news.open(subject, lift: lift) } }
                } else {
                    Button(subject.spoken, sign: needsMoreThanColour ? subject.plainSymbol : subject.symbol) { news.open(subject, lift: lift) }
                }
            }
        } label: {
            SignFace(symbol: "ellipsis", shade: .softWords, label: nil)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("More")
        .accessibilityIdentifier("pill-more")
        .modifier(frame(of: subjects))
    }

    private func frame(of subjects: [BoxNews.Subject]) -> some ViewModifier {
        PillFrame(
            composer: news.shell.composer, pills: subjects.compactMap(\.pill))
    }
}

private struct SignFace: View {
    var progress: ProgressSign?
    let symbol: String
    let shade: Shade
    let label: String?

    var body: some View {
        HStack(spacing: 4) {
            if let progress { ProgressRing(sign: progress) } else { Image(sign: symbol).signed(in: shade) }
            if let label {
                Text(AttributedString(changes: label)).monospacedDigit().modifier(Rolls(value: Int(label) ?? 0))
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Shade.softWords)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 6)
        .frame(minWidth: BoxSize.sign, minHeight: BoxSize.target)
        .contentShape(.rect)
        .lightsUp(in: .rect(cornerRadius: BoxSize.radius))
    }
}

/// Tells where in the window something is, for what it leads to.
struct PillFrame: ViewModifier {
    let composer: Composer
    let pills: [Pill]
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                for pill in pills { composer.place(pill, at: frame, in: id) }
            }
            .onDisappear { for pill in pills { composer.remove(pill, of: id) } }
    }
}

/// Lies behind the page, as `WorkPlace` does, and shows what a sign leads to.
struct PillPlace: View {
    @Bindable var shell: WebShell
    /// The last one opened, for it to close into.
    @State private var last: Pill?

    var body: some View {
        GeometryReader { proxy in
            let place = proxy.frame(in: .global)
            let frame = (shell.openPill ?? last).flatMap { shell.composer.pillFrames[$0] } ?? .zero
            Color.clear.presentsPopover(
                item: $shell.openPill,
                attachmentAnchor: .rect(.rect(frame.offsetBy(dx: -place.minX, dy: -place.minY)))
            ) { pill in
                if let conversation = shell.conversation.current {
                    Group {
                        switch pill {
                        case .decisions: EmptyView()
                        case .jobs: WorkPanel(part: .jobs, open: open)
                        case .queue: QueuePanel()
                        case .agents: WorkPanel(part: .agents, open: open)
                        }
                    }
                    .environment(conversation)
                    .environment(shell.look)
                    .environment(\.sendingShell, shell)
                }
            }
        }
        .onChange(of: shell.openPill) { _, pill in if let pill { last = pill } }
        .onChange(of: shell.conversation.current?.threadID) { shell.openPill = nil }
    }

    private func open(_ thread: String) {
        shell.openPill = nil
        shell.open(threadID: thread)
    }
}
