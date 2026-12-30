import SwiftUI

/// Rows of the same height, and how many there are besides.
struct LookRows<Item, Row: View>: View {
    let items: [Item]
    /// All there are, if that's more than is here.
    var count: Int?
    /// As many as there's room for.
    var most = 4
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        let total = max(count ?? 0, items.count)
        let shown = items.prefix(total > most ? most - 1 : most)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(shown.indices, id: \.self) { index in
                row(shown[index])
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            if shown.count < total {
                Text("\(total - shown.count) more")
                    .foregroundStyle(Shade.softWords)
                    .frame(maxHeight: .infinity)
            }
        }
        .font(.footnote)
        .padding(.horizontal, GalleryCard.margin)
        .padding(.vertical, 6)
    }
}

/// The lines that came and went, in five blocks.
struct SizeBlocks: View {
    let added, removed: Int
    var side = 9.0

    private static let count = 5

    var body: some View {
        let total = added + removed
        let green = total == 0 ? 0 : Int((Double(added) / Double(total) * Double(Self.count)).rounded())
        HStack(spacing: side / 3) {
            ForEach(0..<Self.count, id: \.self) { index in
                RoundedRectangle(cornerRadius: 2)
                    .fill(total == 0 ? Shade.pullDraft : index < green ? Shade.pullOpen : Shade.alarming)
                    .frame(width: side, height: side)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The commits an agent looked at, the latest first.
struct CommitsLook: View {
    let call: AgentCall
    let look: CallLook.Commits
    let open: () -> Void

    var body: some View {
        LookFrame(
            call: call, symbol: CallSign.symbols["history"] ?? "clock", title: "Commits",
            note: .init(text: String(look.count)), spoken: look.items.prefix(3).map(\.subject).joined(separator: "; "),
            open: open
        ) {
            LookRows(items: look.items, count: look.count) { item in
                HStack(spacing: 10) {
                    Circle().fill(Shade.pullDraft).frame(width: 8, height: 8)
                        .frame(maxHeight: .infinity)
                        .background { Rectangle().fill(.separator).frame(width: 1.5) }
                    Text(item.subject)
                    Spacer(minLength: 0)
                    if let at = item.at {
                        Text(Date(milliseconds: at).when(from: Date(milliseconds: call.startedAt), hasClock: false))
                            .font(.caption).foregroundStyle(Shade.softWords).fixedSize()
                    }
                }
            }
        }
    }
}

/// How a copy of a repository stands.
struct CopyLook: View {
    let call: AgentCall
    let look: CallLook.Copy
    let scale: Double
    let open: () -> Void

    var body: some View {
        LookFrame(
            call: call, symbol: CallSign.symbols["branch"] ?? "folder", title: "Working copy",
            spoken: ([look.branch] + look.parts.map { "\($0.count) \($0.word)" }).compactMap(\.self).joined(separator: ", "),
            open: open
        ) {
            LookColumns(scale: scale) {
                if look.ahead + look.behind > 0 {
                    Rectangle().fill(.fill.quaternary).overlay {
                        VStack(spacing: 6) {
                            if look.ahead > 0 { Text(verbatim: "↑\(look.ahead)").foregroundStyle(Shade.pullOpen) }
                            if look.behind > 0 { Text(verbatim: "↓\(look.behind)").foregroundStyle(Shade.softWords) }
                        }
                        .font(.title2.bold())
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .padding(8)
                    }
                } else if look.isClean {
                    LookSign(symbol: "checkmark", shade: .pullOpen)
                } else {
                    LookSign(symbol: CallSign.symbols["changes"] ?? "plus", shade: .pullDraft)
                }
            } words: {
                if let name = look.branch ?? look.folder {
                    Text(name).font(.subheadline.bold()).lineLimit(2).truncationMode(.middle)
                }
                if look.isClean { Text("Clean").font(.subheadline) }
                ForEach(look.parts) { part in
                    HStack(spacing: 6) {
                        Circle().fill(part.shade).frame(width: 8, height: 8)
                        Text("\(part.count) \(part.word)").monospacedDigit()
                    }
                    .font(.subheadline)
                }
                if look.branch != nil, let folder = look.folder {
                    Text(folder).font(.footnote).foregroundStyle(Shade.softWords).lineLimit(1)
                }
            }
        }
    }
}

extension CallLook.Copy {
    struct Part: Identifiable {
        let count: Int
        let word: String
        let shade: Shade
        var id: String { word }
    }

    var parts: [Part] {
        [
            Part(count: conflicts, word: "in conflict", shade: .alarming),
            Part(count: changed, word: "changed", shade: .pullQueued),
            Part(count: added, word: "new", shade: .pullOpen),
            Part(count: deleted, word: "deleted", shade: .pullDraft),
        ].filter { $0.count > 0 }
    }

    var isClean: Bool { parts.isEmpty }
}

/// Which files a diff is about, and how much of them.
struct ChangesLook: View {
    let call: AgentCall
    let look: CallLook.Changes
    let open: () -> Void

    var body: some View {
        LookFrame(
            call: call, symbol: CallSign.symbols["changes"] ?? "plus", title: "Changes",
            note: .init(text: look.count == 1 ? "1 file" : "\(look.count) files"),
            spoken: "\(look.added) lines added, \(look.removed) removed", open: open
        ) {
            LookRows(items: look.files, count: look.count) { file in
                HStack(spacing: 8) {
                    Text(file.name).truncationMode(.middle)
                    Spacer(minLength: 0)
                    HStack(spacing: 8) {
                        if file.isRough {
                            Text(verbatim: "\(file.added + file.removed)").foregroundStyle(Shade.softWords)
                        } else {
                            Text(verbatim: "+\(file.added)").foregroundStyle(Shade.pullOpen)
                            Text(verbatim: "−\(file.removed)").foregroundStyle(Shade.alarming)
                        }
                        SizeBlocks(added: file.added, removed: file.removed, side: 7)
                    }
                    .font(.caption)
                    .monospacedDigit()
                    .fixedSize()
                }
            }
        }
    }
}

extension CallLook.Changes.File {
    var name: String { path.split(separator: "/").last.map(String.init) ?? path }
}
