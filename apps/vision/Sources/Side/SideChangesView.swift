import SwiftUI

/// The files that changed, each leading to what did.
struct SideChangesView: View {
    let room: SideRoom

    var body: some View {
        let changes = room.changes
        Group {
            switch changes.phase {
            case .loading: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let detail):
                ContentUnavailableView(
                    "Can’t read the changes", systemImage: "exclamationmark.triangle",
                    description: Text(detail))
            case .ready where changes.files.isEmpty:
                ContentUnavailableView("No changes", systemImage: "plus.forwardslash.minus")
            case .ready: list(changes)
            }
        }
        .refreshable { await load() }
        .task(id: room.place) { await load() }
        .modifier(ReloadsAfterWork { await load() })
    }

    private func load() async {
        guard room.place != .init() else { return }
        await room.changes.load(room.place.environmentIDs)
    }

    private func list(_ changes: SideChanges) -> some View {
        List {
            Section {
                ForEach(changes.files) { file in
                    NavigationLink(value: SideRoom.Stop.change(file.id)) { ChangedFileRow(file: file) }
                        .listRowBackground(Color.clear)
                }
            } header: {
                if let base = changes.base {
                    Text("Compared with \(base.replacing("refs/heads/", with: ""))")
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }
}

private struct ChangedFileRow: View {
    let file: ChangedFile

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: file.kind.symbol)
                .foregroundStyle(Shade.softWords)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(file.name).fontWeight(.medium).strikethrough(file.kind == .deleted)
                if let folder = file.folder {
                    Text(folder).font(.subheadline).foregroundStyle(Shade.softWords)
                        .truncationMode(.head)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            ChangeTally(additions: file.additions, deletions: file.deletions)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(file.name), \(file.kind.title)")
        .accessibilityValue(
            "\(file.additions) lines added, \(file.deletions) removed\(file.folder.map { ", in \($0)" } ?? "")")
    }
}

struct ChangeTally: View {
    let additions, deletions: Int

    var body: some View {
        HStack(spacing: 6) {
            if additions > 0 { Text("+\(additions)").foregroundStyle(Shade.pullOpen) }
            if deletions > 0 { Text("−\(deletions)").foregroundStyle(Shade.alarming) }
        }
        .font(.subheadline.weight(.semibold))
        .monospacedDigit()
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(additions) lines added, \(deletions) removed")
    }
}

/// What changed in one file.
struct SideChangeView: View {
    let room: SideRoom
    let id: ChangedFile.ID

    var body: some View {
        let file = room.changes[id]
        let title = file?.name ?? (id.path as NSString).lastPathComponent
        content(of: file)
            .task(id: file?.key) { if let file { await room.changes.loadPatch(of: file) } }
            .modifier(SideBar(room: room, title: title))
            .modifier(
                SideTitleMenu(title: title) {
                    if let file, file.kind != .deleted {
                        Button("Open file", systemImage: "doc.text") {
                            room.open(.file(.init(
                                place: .workspace(
                                    environmentID: id.environmentID, projectID: nil, .current),
                                path: id.path)))
                        }
                    }
                    Button("Copy path", systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = id.path
                    }
                })
    }

    @ViewBuilder
    private func content(of file: ChangedFile?) -> some View {
        if let file {
            if file.isBinary {
                nothing("Not a text")
            } else if file.isTooLarge {
                nothing("Too long to show")
            } else {
                switch room.changes.patches[file.key] {
                case nil: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                case .failed(let detail): nothing(detail)
                case .lines(let lines, _) where lines.isEmpty:
                    nothing(file.previousPath.map { "Renamed from \($0)" } ?? "Empty")
                case .lines(let lines, let isCut):
                    CodeLines(lines: lines, name: file.name)
                        .safeAreaInset(edge: .bottom) {
                            if isCut {
                                Text("There’s more to this change.").font(.footnote)
                                    .foregroundStyle(Shade.softWords).padding(8)
                            }
                        }
                }
            }
        } else {
            nothing("No longer changed")
        }
    }

    private func nothing(_ words: String) -> some View {
        ContentUnavailableView(words, systemImage: "plus.forwardslash.minus")
    }
}

/// Reads again what the agent may have changed, once it's done.
struct ReloadsAfterWork: ViewModifier {
    @Environment(Conversation.self) private var conversation: Conversation?
    let reload: () async -> Void
    @State private var turn = 0

    func body(content: Content) -> some View {
        content
            .onChange(of: conversation?.working == nil) { _, isDone in if isDone { turn += 1 } }
            .task(id: turn) { if turn > 0 { await reload() } }
    }
}
