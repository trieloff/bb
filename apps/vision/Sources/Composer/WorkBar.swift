import SwiftUI

/// What the page and its plugins have to say about a thread in a word or two,
/// in one line above the message box. What goes on in it is said in the thread.
struct WorkBar: View {
    let notices: PageNotices
    /// Whether there's only room for what can't wait.
    var isCrowded = false

    var body: some View {
        let cards = notices.state.cards.filter { $0.isShort && ($0.isAlert == true || !isCrowded) }
        // The title says which thread it belongs to.
        let chips = isCrowded ? [] : notices.state.chips.filter { $0.brief == nil }
        if !cards.isEmpty || !chips.isEmpty {
            ViewThatFits(in: .horizontal) {
                ChipRow { pills(cards, chips) }
                ScrollView(.horizontal) {
                    HStack(spacing: ChipRow.spacing) { pills(cards, chips) }
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func pills(_ cards: [PageNotices.Notice], _ chips: [PageNotices.Chip]) -> some View {
        // They say what's wrong, and are the last to be cut short.
        ForEach(cards) { NoticePill(notices: notices, notice: $0).layoutPriority(1) }
        ForEach(chips) { ChipButton(notices: notices, chip: $0) }
    }
}

/// A line of pills as wide as what they say. Where that's too much, the longest
/// are cut short, down to a width that still says something. One with a layout
/// priority always stays whole.
struct ChipRow: Layout {
    static let spacing: CGFloat = 8
    static let least: CGFloat = 100

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let widths = Self.widths(of: subviews, in: proposal.width ?? 0)
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: widths.reduce(Self.gaps(widths.count), +), height: height)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        var x = bounds.minX
        for (subview, width) in zip(subviews, Self.widths(of: subviews, in: bounds.width)) {
            subview.place(
                at: CGPoint(x: x, y: bounds.midY), anchor: .leading,
                proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + Self.spacing
        }
    }

    private static func widths(of subviews: Subviews, in width: CGFloat) -> [CGFloat] {
        widths(
            subviews.map { $0.sizeThatFits(.unspecified).width },
            whole: subviews.map { $0.priority > 0 }, in: width)
    }

    static func widths(_ ideal: [CGFloat], whole: [Bool], in width: CGFloat) -> [CGFloat] {
        var widths = ideal
        var room = width - gaps(ideal.count)
        for (index, isWhole) in whole.enumerated() where isWhole { room -= ideal[index] }
        // The shortest first, whose spare room goes to the longer ones.
        let others = ideal.indices.filter { !whole[$0] }.sorted { ideal[$0] < ideal[$1] }
        for (place, index) in others.enumerated() {
            let share = room / CGFloat(others.count - place)
            widths[index] = min(ideal[index], max(least, share))
            room -= widths[index]
        }
        return widths
    }

    private static func gaps(_ count: Int) -> CGFloat { spacing * CGFloat(max(0, count - 1)) }
}

/// A small button in the line above the message box.
struct ChipStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(ChipShape(isButton: true))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// What it looks like, whether it leads anywhere or not.
struct ChipShape: ViewModifier {
    let isButton: Bool

    func body(content: Content) -> some View {
        content
            .font(.subheadline)
            .padding(.horizontal, 14)
            .frame(maxWidth: 280)
            .frame(height: ButtonSize.side)
            .contentShape(.capsule)
            .floats(in: .capsule, isButton: isButton)
    }
}

/// Lies behind the page, as `ThreadDecisionPlace` does, and tells how full the
/// agent's context is where the line under the message box says so.
struct WorkPlace: View {
    @Bindable var shell: WebShell

    var body: some View {
        GeometryReader { proxy in
            let place = proxy.frame(in: .global)
            Color.clear.popover(
                isPresented: $shell.showsContext,
                attachmentAnchor: .rect(
                    .rect(shell.composer.contextFrame.offsetBy(dx: -place.minX, dy: -place.minY)))
            ) {
                if let conversation = shell.conversation.current {
                    ContextPanel().environment(conversation)
                }
            }
        }
    }
}

/// What a popover or sheet from around the message box looks like.
struct Panel<Content: View>: View {
    let title: String
    let height: Double
    @ViewBuilder let content: Content

    var body: some View {
        PanelFrame(title: title, height: height) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// The same for something that scrolls by itself.
struct PanelFrame<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    /// How high the popover is.
    let height: Double
    @ViewBuilder let content: Content

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { dismiss() }
                    }
                }
        }
        #if os(visionOS)
            .frame(width: 480, height: height + 140)
        #else
            // The size of a popover; a sheet has its own.
            .frame(idealWidth: 380, idealHeight: height)
            .presentationDetents([.medium, .large])
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        #endif
    }
}

/// Hands its content a way to tell where in the window it is, for a menu or
/// popover of the page's to open from it.
struct AnchoredView<Content: View>: View {
    @State private var frame = CGRect.zero
    @ViewBuilder let content: (@escaping () -> CGRect) -> Content

    var body: some View {
        content { frame }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
    }
}
