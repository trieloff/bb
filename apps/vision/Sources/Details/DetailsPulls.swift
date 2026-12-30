import SwiftUI

/// The pull requests of a thread and of those it started, each with how it
/// stands. Merging asks first.
struct DetailsPulls: View {
    @Environment(\.openURL) private var openURL
    let facts: ThreadFacts
    let pulls: [FamilyPull]
    /// Asks the thread to see to one.
    let onFix: (FamilyPull) -> Void
    /// Whose message box is at hand.
    let threadID: String
    let shell: WebShell
    /// Makes way for the message box.
    let onLeave: () -> Void
    @State private var isOpen = false
    @State private var asked: FamilyPull?

    private static let most = 3

    var body: some View {
        DetailsGroup(title: "Pull requests", count: pulls.count > 1 ? pulls.count : nil) {
            ForEach(isOpen ? pulls : Array(pulls.prefix(Self.most))) { row($0) }
            if pulls.count > Self.most {
                DetailsMore(count: pulls.count - Self.most, isOpen: $isOpen)
            }
        }
        .modifier(MergePrompt(facts: facts, asked: $asked))
    }

    private func row(_ entry: FamilyPull) -> some View {
        let pull = entry.pull
        let standing = pull.standingBesideChecks
        return DetailsRow(
            symbol: pull.sign.symbol, tint: pull.sign.shade, title: pull.title,
            detail: "#\(pull.number), \(standing.prefix(1).lowercased() + standing.dropFirst())",
            checks: pull.checksSign.map { ChecksBadge(sign: $0, words: pull.checksWords, progress: pull.checksProgress) },
            action: { openURL(pull.url) }
        ) {
            if facts.merging.contains(entry.environmentID) {
                ProgressView().frame(minWidth: Reach.hand, minHeight: Reach.hand)
            } else if pull.canMerge, facts.merged.contains(entry.environmentID) {
                Text("Merging…").font(.subheadline).foregroundStyle(Shade.softWords)
            } else if pull.canMerge {
                Button("Merge") { asked = entry }
                    .buttonStyle(.onDetailsRow)
                    .accessibilityLabel("Merge number \(pull.number)")
                    .accessibilityIdentifier("merge-\(pull.number)")
            } else if entry.threadID == threadID, pull.state != .merged, pull.state != .closed,
                pull.checks.state == "failing" || pull.attention == "conflicts"
            {
                Button("Fix") { onFix(entry) }
                    .buttonStyle(.onDetailsRow)
                    .accessibilityLabel("Have number \(pull.number) fixed")
            }
        }
        .contextMenu {
            Button("Open on GitHub", systemImage: "arrow.up.right.square") { openURL(pull.url) }
            Button("Copy link", systemImage: "link") { UIPasteboard.general.url = pull.url }
            PassingItems(
                parcel: Parcel("#\(pull.number) \(pull.title)", page: pull.url, in: shell.thread), shell: shell,
                open: onLeave)
        }
    }
}

/// Asks before a pull request is merged, and how.
struct MergePrompt: ViewModifier {
    @Environment(AppModel.self) private var model
    let facts: ThreadFacts
    @Binding var asked: FamilyPull?

    func body(content: Content) -> some View {
        content.confirmationDialog(
            asked.map { "Merge #\($0.pull.number)?" } ?? "",
            isPresented: Binding { asked != nil } set: { if !$0 { asked = nil } },
            titleVisibility: .visible, presenting: asked
        ) { pull in
            ForEach(ThreadFacts.MergeMethod.allCases) { method in
                Button(method.title) { merge(pull, by: method) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { pull in
            Text("\(pull.pull.title)\n\(pull.pull.standing). This can’t be undone.")
        }
    }

    private func merge(_ entry: FamilyPull, by method: ThreadFacts.MergeMethod) {
        Task {
            if await facts.merge(entry.environmentID, by: method) { await model.board.refreshAll() }
        }
    }
}
