import SwiftUI

/// What there is to know about a thread beside its messages. Each has a place of
/// its own above the message box, as long as there's something to tell.
enum Pill: String, CaseIterable, Identifiable {
    /// That the server doesn't answer.
    case connection
    /// What waits for an answer.
    case decisions
    /// That the thread sleeps.
    case snooze
    /// What the page can't leave unsaid.
    case notice
    /// What runs in the background.
    case jobs
    /// The messages still to be sent.
    case queue
    /// The agents that work for the thread's own.
    case agents

    var id: Self { self }

    /// Whether it has the first place, with a button of its own if there's room. Of
    /// these there's never more than one.
    var leads: Bool { [.connection, .decisions, .snooze].contains(self) }
}

/// What one of them says at the moment.
struct PillWords {
    let symbol: String
    var shade = Shade.softWords
    /// What it's about, such as the message that goes out next.
    let title: String
    /// How many there are, in two words.
    let words: String
    var count: Int?
    /// What touching it offers instead of doing it at once.
    var offer: String?
}

/// The pills of a thread. They share the width equally, and all say as much as
/// the narrowest has room for: what it's about, how many there are, or only a sign.
struct PillRow<Lead: View>: View {
    private enum Extent: CaseIterable { case detail, words, count, sign }

    let shell: WebShell
    let pills: [(pill: Pill, words: PillWords, action: () -> Void)]
    /// The first with its button, where there's room for that.
    @ViewBuilder let lead: Lead
    @State private var id = UUID()

    private var hasLead: Bool { pills.contains { $0.pill.leads } }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(Extent.allCases, id: \.self) { extent in
                EqualRow {
                    ForEach(pills, id: \.pill) { pill, words, action in
                        cell(pill, words, extent, action)
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .overlay {
            // Where each one is, for what it leads to.
            EqualRow {
                ForEach(pills, id: \.pill) { pill, _, _ in
                    Color.clear
                        .onGeometryChange(for: CGRect.self) {
                            $0.frame(in: .global)
                        } action: {
                            shell.composer.place(pill, at: $0, in: id)
                        }
                        .onDisappear { shell.composer.remove(pill, of: id) }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func cell(
        _ pill: Pill, _ words: PillWords, _ extent: Extent, _ action: @escaping () -> Void
    ) -> some View {
        switch extent {
        case .detail:
            Group {
                if pill.leads {
                    lead
                } else if hasLead {
                    // As high as the one that leads.
                    StripLine(symbol: words.symbol, shade: words.shade, spoken: "", action: action) {
                        Text(words.title).bold()
                        HStack(spacing: 4) {
                            Text(words.words == words.title ? "Details" : words.words)
                            Image(systemName: "chevron.forward").font(.caption.bold())
                                .accessibilityHidden(true)
                        }
                        .font(.subheadline)
                        .foregroundStyle(Shade.softWords)
                    } button: {
                        EmptyView()
                    }
                    .accessibilityIdentifier("pill-\(pill)")
                } else {
                    button(pill, words, action) {
                        Text(words.title)
                        Spacer(minLength: 4)
                        if words.words != words.title {
                            Text(words.words).foregroundStyle(Shade.softWords).layoutPriority(1)
                        }
                        Image(systemName: "chevron.forward").font(.caption.bold())
                            .foregroundStyle(Shade.softWords)
                    }
                }
            }
            .frame(minWidth: 0, idealWidth: 280, maxWidth: .infinity)
        case .words:
            button(pill, words, action) { Text(words.words) }
        case .count:
            button(pill, words, action) {
                if let count = words.count { Text(count, format: .number).monospacedDigit() }
            }
        case .sign:
            button(pill, words, action) { EmptyView() }
        }
    }

    private func button(
        _ pill: Pill, _ words: PillWords, _ action: @escaping () -> Void,
        @ViewBuilder says: () -> some View
    ) -> some View {
        Touched(words: words, action: action) {
            HStack(spacing: 7) {
                Image(systemName: words.symbol).foregroundStyle(words.shade)
                says()
            }
            .font(.subheadline.bold())
            .foregroundStyle(Shade.words)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(minWidth: BoxSize.target, maxWidth: .infinity, minHeight: BoxSize.target)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .floats(in: .capsule, isButton: true)
        .accessibilityLabel(words.words == words.title ? words.title : "\(words.words), \(words.title)")
        .accessibilityIdentifier(pill == .decisions ? "thread-strip" : "pill-\(pill)")
    }

    /// Does what the pill is for, or asks first.
    private struct Touched<Label: View>: View {
        let words: PillWords
        let action: () -> Void
        @ViewBuilder let label: Label

        var body: some View {
            if let offer = words.offer {
                Menu { Section(words.title) { Button(offer, action: action) } } label: { label }
            } else {
                Button(action: action) { label }
            }
        }
    }
}

/// Gives each the same share of the width, however much they have to say.
struct EqualRow: Layout {
    var spacing = 8.0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let gaps = spacing * Double(subviews.count - 1)
        let ideal = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil }
            ?? ideal * Double(subviews.count) + gaps
        let share = Self.share(of: width, for: subviews.count, spacing: spacing)
        let height = subviews.map {
            $0.sizeThatFits(ProposedViewSize(width: share, height: proposal.height)).height
        }.max()
        return CGSize(width: width, height: height ?? 0)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        let share = Self.share(of: bounds.width, for: subviews.count, spacing: spacing)
        for (index, subview) in subviews.enumerated() {
            subview.place(
                at: CGPoint(x: bounds.minX + (share + spacing) * Double(index), y: bounds.midY),
                anchor: .leading, proposal: ProposedViewSize(width: share, height: bounds.height))
        }
    }

    static func share(of width: Double, for count: Int, spacing: Double) -> Double {
        max(0, (width - spacing * Double(count - 1)) / Double(max(count, 1)))
    }
}

/// Lies behind the page, as `WorkPlace` does, and shows what a pill leads to.
struct PillPlace: View {
    @Bindable var shell: WebShell
    /// The last one opened, for it to close into.
    @State private var last: Pill?

    var body: some View {
        GeometryReader { proxy in
            let place = proxy.frame(in: .global)
            let frame = (shell.openPill ?? last).flatMap { shell.composer.pillFrames[$0] } ?? .zero
            Color.clear.popover(
                item: $shell.openPill,
                attachmentAnchor: .rect(.rect(frame.offsetBy(dx: -place.minX, dy: -place.minY)))
            ) { pill in
                if let conversation = shell.conversation.current {
                    Group {
                        switch pill {
                        case .connection, .decisions, .snooze, .notice: EmptyView()
                        case .jobs: WorkPanel(part: .jobs, open: open)
                        case .queue: QueuePanel()
                        case .agents: WorkPanel(part: .agents, open: open)
                        }
                    }
                    .environment(conversation)
                    .environment(shell.look)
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
