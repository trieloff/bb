import SwiftUI

/// The pull requests of a thread and of those it started, each with how it
/// stands. Merging asks first.
struct DetailsPulls: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let facts: ThreadFacts
    let pulls: [FamilyPull]
    /// Asks the thread to see to one.
    let onFix: (FamilyPull) -> Void
    /// Whose message box is at hand.
    let threadID: String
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
        .confirmationDialog(
            asked.map { "Merge #\($0.pull.number)?" } ?? "",
            isPresented: Binding { asked != nil } set: { if !$0 { asked = nil } },
            titleVisibility: .visible, presenting: asked
        ) { pull in
            ForEach(ThreadFacts.MergeMethod.allCases) { method in
                Button(method.title) { merge(pull, by: method) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { pull in
            Text("\(pull.pull.title)\n\(pull.pull.standing). This can’t be taken back.")
        }
    }

    private func row(_ entry: FamilyPull) -> some View {
        let pull = entry.pull
        return DetailsRow(
            symbol: pull.symbol, tint: pull.shade, title: pull.title,
            detail: "#\(pull.number), \(pull.standing.prefix(1).lowercased() + pull.standing.dropFirst())",
            action: { openURL(pull.url) }
        ) {
            if facts.merging.contains(entry.environmentID) {
                ProgressView().frame(minWidth: 44, minHeight: 44)
            } else if pull.canMerge, facts.merged.contains(entry.environmentID) {
                Text("Merging…").font(.subheadline).foregroundStyle(Shade.softWords)
            } else if pull.canMerge {
                Button("Merge") { asked = entry }
                    .buttonStyle(AttentionButtonStyle(tone: .plain))
                    .accessibilityLabel("Merge number \(pull.number)")
                    .accessibilityIdentifier("merge-\(pull.number)")
            } else if entry.threadID == threadID, pull.state != .merged, pull.state != .closed,
                pull.checks.state == "failing" || pull.attention == "conflicts"
            {
                Button("Fix it") { onFix(entry) }
                    .buttonStyle(AttentionButtonStyle(tone: .plain))
                    .accessibilityLabel("Have number \(pull.number) fixed")
            }
        }
        .contextMenu {
            Button("Open on GitHub", systemImage: "arrow.up.forward.square") { openURL(pull.url) }
            Button("Copy link", systemImage: "link") { UIPasteboard.general.url = pull.url }
        }
    }

    private func merge(_ entry: FamilyPull, by method: ThreadFacts.MergeMethod) {
        Task {
            if await facts.merge(entry.environmentID, by: method) { await model.board.refreshAll() }
        }
    }
}

extension PullRequest {
    var symbol: String {
        switch state {
        case .draft: "circle.dashed"
        case .open: "arrow.triangle.pull"
        case .merged: "arrow.triangle.merge"
        case .closed: "xmark.circle"
        }
    }

    var shade: Shade {
        switch state {
        case .draft: .pullDraft
        case .open: status?.tone == .problem ? .alarming : .pullOpen
        case .merged: .pullMerged
        case .closed: .alarming
        }
    }
}
