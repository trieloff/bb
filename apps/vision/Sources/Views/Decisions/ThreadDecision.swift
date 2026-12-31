import SwiftUI

/// The card of the thread a page shows, up close.
struct ThreadDecisionPanel: View {
    @Environment(\.dismiss) private var dismiss
    let board: ThreadBoard
    let card: DecisionInbox.Card
    var shell: WebShell?
    @State private var request: DecisionRequest?
    @State private var width = 360.0

    var body: some View {
        NavigationStack {
            ScrollViewReader { list in
                List {
                    Group {
                        LinkedWords(card.summary, card.summaryLinks)
                            .font(.subheadline)
                            .foregroundStyle(Shade.softWords)
                            .opensLinks(in: card.subject.id, of: card.subject.projectID, shell: shell)
                            .listRowSeparator(.hidden)
                            .listRowInsets(.top, 0)
                        DecisionCardItems(
                            board: board, card: card, hasHeadings: true, width: max(200, width - 40),
                            shell: shell
                        ) { request = $0 }
                    }
                    .listRowBackground(Color.clear)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .contentMargins(.top, 0, for: .scrollContent)
                .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
                .accessibilityIdentifier("decision-card")
                // Its pictures go once it's answered, and it would move out of view.
                .onChange(of: card.items) { before, items in
                    let answered = items.first { item in
                        item.kind == .question && item.state != .open
                            && before.contains { $0.id == item.id && $0.state == .open }
                    }
                    if let answered { withAnimation(.unlessStill(.large)) { list.scrollTo(answered.id) } }
                }
            }
            .navigationTitle("Decision")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                #if !os(visionOS)
                    ToolbarSpacer(.flexible, placement: .bottomBar)
                    ToolbarItem(placement: .bottomBar) { ClearCardButton(board: board, card: card) }
                #endif
            }
            #if os(visionOS)
                // A bar at the bottom would leave it no margin.
                .contentMargins(.bottom, 80, for: .scrollContent)
                .overlay(alignment: .bottomTrailing) {
                    ClearCardButton(board: board, card: card)
                        .labelStyle(.iconOnly)
                        .buttonBorderShape(.circle)
                        .padding(24)
                }
            #endif
        }
        .presentsDecisions($request)
        .restsRecordings(
            of: Set(card.items(.question).map(\.id)), in: card.subject.id, posted: card.subject.date)
        #if os(visionOS)
            .frame(width: 520, height: 560)
        #else
            // The size of a popover; a sheet has its own.
            .frame(idealWidth: 420, idealHeight: 520)
            .presentationDetents([.medium, .large])
            // The conversation has the reasons, and can still be read.
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        #endif
    }
}

/// Shows the panel for the card of a page's thread while it's asked for.
struct ThreadDecisionPopover: ViewModifier {
    @Environment(AppModel.self) private var model
    let shell: WebShell
    let anchor: PopoverAttachmentAnchor
    /// The card as it was last, to stay while the last of it settles.
    @State private var shown: DecisionInbox.Card?

    func body(content: Content) -> some View {
        content
            .presentsPopover(isPresented: isPresented, attachmentAnchor: anchor) {
                if let shown { ThreadDecisionPanel(board: model.board, card: shown, shell: shell) }
            }
            .onChange(of: shell.card, initial: true) { _, card in
                if let card { shown = card }
                guard shell.isShowingCard, card?.isOpen != true else { return }
                // Long enough to see the tick.
                Task {
                    try? await Task.sleep(for: .seconds(card == nil ? 0 : 0.8))
                    // It can also be asked for before the thread is there.
                    if !shell.hasOpenCard { shell.isShowingCard = false }
                }
            }
    }

    private var isPresented: Binding<Bool> {
        Binding {
            shell.isShowingCard && shown?.subject.id == shell.thread?.threadID
                && shell.composer.pillFrames[.decisions] != nil
        } set: {
            shell.isShowingCard = $0
        }
    }
}
