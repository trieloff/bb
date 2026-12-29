import SwiftUI

/// The threads a call started, told something, read, waited for or put away.
struct ThreadsLook: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let call: AgentCall
    let look: CallLook.Threads
    let scale: Double
    let open: () -> Void

    private struct Subject: Identifiable {
        let id: String
        /// Nil until it's read, and for one that's gone.
        let thread: ThreadSummary?
        let title: String?
    }

    /// As many as there's room for.
    private static let most = 3

    private var board: ThreadBoard { model.board }

    private var subjects: [Subject] {
        look.threads.map { known in
            let thread = board.anyThread(known.id)
            return Subject(id: known.id, thread: thread, title: thread?.title ?? known.title)
        }
    }

    var body: some View {
        let subjects = subjects
        let isOne = subjects.count == 1
        LookFrame(
            call: call, symbol: look.did.symbol(board.ending),
            title: look.did.title(subjects.count, isRunning: call.state == .running, board.ending),
            called: look.did.called(subjects.count, isRunning: call.state == .running, board.ending),
            spoken: spoken(subjects), lead: isOne ? subjects.first.flatMap(leads) : nil,
            others: isOne ? [] : subjects.compactMap { subject in
                leads(to: subject).map { ("Open \(subject.title ?? "thread")", $0) }
            },
            open: open
        ) {
            if isOne, let subject = subjects.first { one(subject) } else { several(subjects) }
        }
        .task(id: board.hasLoaded) { board.readThreads(look.threads.map(\.id)) }
    }

    private func leads(to subject: Subject) -> (() -> Void)? {
        guard subject.thread != nil, let url = MessageLink.thread(subject.id).url else { return nil }
        return { openURL(url) }
    }

    private func spoken(_ subjects: [Subject]) -> String {
        let names = subjects.map { subject in
            [subject.title ?? "a thread", subject.thread?.standing(board.ending).label].compactMap(\.self).joined(separator: ", ")
        }
        return ([names.joined(separator: "; ")] + [look.text].compactMap(\.self)).joined(separator: ": ")
    }

    private func one(_ subject: Subject) -> some View {
        LookColumns(scale: scale) {
            if let thread = subject.thread {
                ThreadPicture(thread: thread)
            } else {
                Rectangle().fill(.fill.quaternary)
            }
        } words: {
            Text(subject.title ?? name(of: subject.id))
                .font(.subheadline.bold())
                .lineLimit(2)
            // Its line is there from the start, for the text below it to stay.
            ThreadStanding(thread: subject.thread).font(.caption)
            if let text = look.text {
                Text(text).font(.footnote).foregroundStyle(.secondary).padding(.top, 2)
            }
        }
    }

    /// Of one that may still come there's nothing to say yet.
    private func name(of id: String) -> String { board.others.gone.contains(id) ? "A thread that’s gone" : " " }

    private func several(_ subjects: [Subject]) -> some View {
        let shown = subjects.prefix(subjects.count > Self.most ? Self.most - 1 : Self.most)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(shown) { subject in
                Button(action: leads(to: subject) ?? open) {
                    ThreadLine(thread: subject.thread, title: subject.title ?? name(of: subject.id))
                        .padding(.horizontal, 10)
                        .frame(maxHeight: .infinity)
                        .contentShape(.rect)
                }
            }
            if shown.count < subjects.count {
                Button(action: open) {
                    Text("\(subjects.count - shown.count) more")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .contentShape(.rect)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

extension CallLook.Threads.Did {
    fileprivate func symbol(_ ending: Ending) -> String {
        switch self {
        case .started: "plus.bubble"
        case .told: "paperplane"
        case .archived: ending.symbol
        case .stopped: "stop.circle"
        case .waited: "hourglass"
        case .read: "text.bubble"
        }
    }

    /// A word, as the thread is below. Of several it's how many.
    fileprivate func title(_ count: Int, isRunning: Bool, _ ending: Ending) -> String {
        let did =
            switch self {
            case .started: "Started"
            case .told: "Told"
            case .archived: ending.word
            case .stopped: "Stopped"
            case .waited: isRunning ? "Waits" : "Waited"
            case .read: isRunning ? "Reads" : "Read"
            }
        return count == 1 ? did : "\(did) \(count)"
    }

    /// The same as a sentence, for VoiceOver.
    fileprivate func called(_ count: Int, isRunning: Bool, _ ending: Ending) -> String {
        let threads = count == 1 ? "a thread" : "\(count) threads"
        return switch self {
        case .started: "Started \(threads)"
        case .told: "Told \(threads)"
        case .archived: "\(ending.word) \(threads)"
        case .stopped: "Stopped \(threads)"
        case .waited: "\(isRunning ? "Waits" : "Waited") for \(threads)"
        case .read: "\(isRunning ? "Looks" : "Looked") at \(threads)"
        }
    }
}

extension ThreadSummary {
    struct Standing {
        let label: String
        /// Nil if there's nothing to say.
        let symbol: String?
        let shade: Shade
    }

    /// How it stands, in a word.
    func standing(_ ending: Ending) -> Standing {
        archivedAt == nil || state == .running
            ? .init(label: state.label, symbol: state == .idle ? nil : state.symbol, shade: state.shade)
            : .init(label: ending.word, symbol: ending.symbol, shade: .softWords)
    }
}

/// Whom a thread works for, and how it stands.
struct ThreadStanding: View {
    @Environment(AppModel.self) private var model
    let thread: ThreadSummary?

    var body: some View {
        HStack(spacing: 4) {
            if let thread {
                let standing = thread.standing(model.board.ending)
                // The sign says the rest, unless there's nothing else to say.
                let tells = thread.state.wantsWord || thread.projectName.isEmpty
                if thread.state == .unread, thread.archivedAt == nil {
                    NewsDot().accessibilityHidden(true)
                } else if let symbol = standing.symbol {
                    Image(systemName: symbol).signed(in: standing.shade).imageScale(.small)
                        .accessibilityHidden(true)
                }
                Text([tells ? standing.label : "", thread.projectName].filter { !$0.isEmpty }.joined(separator: " · "))
                    .accessibilityLabel([standing.label, thread.projectName].filter { !$0.isEmpty }.joined(separator: ", "))
            } else {
                Text(verbatim: " ")
            }
        }
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
}

/// A thread in a line, with its tile.
struct ThreadLine: View {
    @Environment(AppModel.self) private var model
    let thread: ThreadSummary?
    let title: String

    var body: some View {
        HStack(spacing: 10) {
            tile
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.bold()).lineLimit(1)
                ThreadStanding(thread: thread).font(.caption)
            }
            Spacer(minLength: 0)
        }
    }

    /// Of one that's still to be read, or gone, there's only the room for it.
    private var tile: some View {
        let known = thread.map { $0.projectName.isEmpty ? $0.title : $0.projectName }
        let colours = thread.map { model.board.colours(of: $0) }
        return ThreadTile(
            image: thread.flatMap { model.board.news.pictures.images[$0.id] }, place: known ?? "",
            colours: colours ?? SkyColours(hue: 0)
        )
        .opacity(thread == nil ? 0 : 1)
    }
}

/// What a thread looks like, as its header has it: the picture of its cover, or the hill
/// in its colour.
struct ThreadPicture: View {
    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var displayScale
    let thread: ThreadSummary
    @State private var drawn: UIImage?

    /// The longer side of what it's shown at, at most.
    private static let side = 280.0

    var body: some View {
        let cover = model.board.cover(of: thread)
        let hash = cover.pictures.first?.hash
        Color.clear
            .overlay {
                if let image = drawn ?? model.board.news.pictures.images[thread.id] {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    let colours = SkyColours(hue: cover.hue)
                    if hash == nil {
                        Hill(texture: Texture(threadID: thread.id), turns: cover.turns, colours: colours)
                    } else {
                        PlainSky(colours: colours)
                    }
                }
            }
            .clipped()
            .task(id: hash) {
                guard let hash else { return }
                drawn = await model.board.covers.image(hash, fitting: Self.side * displayScale)
            }
            .accessibilityHidden(true)
    }
}
