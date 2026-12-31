import SwiftUI

/// Something one answers to, sends to another thread or gives to somebody: what waits, a pull
/// request, an error. Passing it on doesn't settle it.
struct Parcel {
    typealias Picture = @MainActor @Sendable () async -> URL?

    /// As it was said. A menu is made long before it's opened, so it's only gone through then.
    private let words: String
    /// The same as a message, with its links as Markdown.
    private let message: String
    /// Where it's from.
    var threadID: String?
    var projectID: String?
    var projectName: String?
    /// Its own on the web. Then that's all somebody needs who has no bb.
    var page: URL?
    /// Those it's about, as files.
    var pictures: [Picture] = []
    /// Whether it may leave bb.
    var isForOthers = true

    /// - Parameter message: the same with its links as Markdown, if it has any.
    init(
        _ text: String, message: String? = nil, page: URL? = nil, threadID: String?, projectID: String?,
        projectName: String? = nil
    ) {
        words = text
        self.message = message ?? text
        (self.page, self.threadID, self.projectID, self.projectName) = (page, threadID, projectID, projectName)
    }

    /// Without anything secret.
    private func veiled(_ words: String) -> String { Veil.over(words.trimmed ?? "") }

    /// For a quote in the message box.
    var quote: String { [veiled(message).trimmed, page?.absoluteString].compactMap(\.self).joined(separator: "\n") }

    /// For another thread, with where it's from.
    var matter: SharedMatter {
        SharedMatter(
            text: veiled(message), links: [page].compactMap(\.self), origin: threadID.map { .init(threadID: $0) })
    }

    /// For somebody who can't open it in bb. Nil for what's nobody else's business.
    /// - Parameter address: the thread's, for those who can.
    func shared(from address: URL?, tell: (String) -> String = { $0 }) -> Shared? {
        guard isForOthers else { return nil }
        if let page { return .link(page) }
        let project = projectID == ThreadReference.personalProjectID ? nil : projectName?.trimmed
        let place = [project, address?.absoluteString].compactMap(\.self).joined(separator: "\n")
        return .words([tell(veiled(words)).trimmed, place.trimmed].compactMap(\.self).joined(separator: "\n\n"))
    }

    /// The pictures that can be had soon. One that can't mustn't hold up the words.
    @MainActor
    func files(within limit: Duration = .seconds(6)) async -> [URL] {
        guard !pictures.isEmpty else { return [] }
        return await withTaskGroup(of: (Int, URL?)?.self) { group in
            for (index, picture) in pictures.enumerated() { group.addTask { (index, await picture()) } }
            group.addTask {
                try? await Task.sleep(for: limit)
                return nil
            }
            var found: [Int: URL] = [:]
            for _ in pictures {
                guard case (let index, let file)?? = await group.next() else { break }
                found[index] = file
            }
            group.cancelAll()
            return found.sorted { $0.key < $1.key }.map(\.value)
        }
    }
}

// MARK: - What waits

extension Attention.Entry {
    /// All it says for a thread, with its links as Markdown.
    var message: String { passage(CardLinks.markdown) }

    /// The same for any other app: a single address comes at the end, and several each after its words.
    var letter: String {
        var addresses: [String] = []
        let words = passage {
            addresses.append($1)
            return $0
        }
        guard addresses.count > 1 else { return ([words] + addresses).joined(separator: "\n") }
        return passage { "\($0) (\($1))" }
    }

    /// With its answers as a list.
    private func passage(_ write: (String, String) -> String) -> String {
        // A key would be taken out of the address, and then that leads nowhere.
        func written(_ text: String, _ links: CardLinks) -> String {
            links.written(in: text) { Veil.over($1) == $1 ? write($0, $1) : $0 }
        }
        // Several questions leave out the entry's own words, and so its links.
        if let questions, questions.count > 1 {
            return questions.map { Self.asked($0.prompt, $0.options) }.joined(separator: "\n\n")
        }
        let text = written(text, links)
        if kind == .question {
            return Self.asked([text, recordings].compactMap(\.self).joined(separator: "\n\n"), options, recommended)
        }
        // What's on a card has the words of all the card there.
        let more = isOnCard || kind == .secret || detail == self.text
            ? nil : detail.flatMap(detailLinks.trimming).map { written($0.text, $0.links) }
        let isOwn = kind == .stuck || kind == .failed
        return [isOwn ? "\(title): \(text)" : text, more].compactMap(\.self).joined(separator: "\n\n")
    }

    /// Those it's about, by name, as nobody could tell their files apart from the words.
    private var recordings: String? {
        let names = contextImages.filter { $0.showing == .recording }.map(\.title)
        return names.isEmpty ? nil : (names.count == 1 ? "Recording: " : "Recordings: ") + names.joined(separator: ", ")
    }

    private static func asked(_ prompt: String, _ options: [Option], _ recommended: String? = nil) -> String {
        let answers = options.map { option in
            let isSuggested = option.isSuggested || option.value == recommended
            return "- \(option.title)\(isSuggested ? " (recommended)" : "")"
                + (option.description?.trimmed.map { ": \($0)" } ?? "")
        }
        return ([prompt] + (answers.isEmpty ? [] : ["", answers.joined(separator: "\n")])).joined(separator: "\n")
    }
}

@MainActor
extension Parcel {
    init(_ entry: Attention.Entry, on board: ThreadBoard) {
        self.init(
            entry.letter, message: entry.message, threadID: entry.threadID, projectID: entry.projectID,
            projectName: entry.projectName)
        isForOthers = entry.kind != .secret
        if let question = entry.questionMedia {
            pictures += question.images.indices.map { index in { await board.file(of: ThreadBoard.item(index, of: question)) } }
        }
        if entry.isOnCard {
            pictures += entry.options.indices.filter { entry.options[$0].image != nil }
                .map { index in { await board.file(of: ThreadBoard.item(index, of: entry)) } }
        }
    }

    /// One of the things on a thread's card.
    init(_ item: DecisionInbox.Card.Item, of card: DecisionInbox.Card, on board: ThreadBoard) {
        self.init(card.entry(for: item), on: board)
    }

    /// Something in a thread.
    init(_ text: String, page: URL? = nil, in thread: ThreadReference?) {
        self.init(text, page: page, threadID: thread?.threadID, projectID: thread?.projectID)
    }

    init(_ text: String, page: URL? = nil, in conversation: Conversation) {
        self.init(text, page: page, threadID: conversation.threadID, projectID: conversation.projectID)
    }
}

// MARK: - Doing it

extension EnvironmentValues {
    /// The window's, for what's in a thread to be passed on from there.
    @Entry var sendingShell: WebShell?
}

/// Reply, Send to thread… and Share…, in this order wherever something can be passed on.
struct PassingItems: View {
    let parcel: Parcel
    let shell: WebShell?
    /// Not where there's a field for it already.
    var hasReply = true
    /// Goes to the thread first, for its message box to be there.
    var open: () -> Void = {}

    var body: some View {
        if let shell { MenuParts([.section(shell.passing(parcel, hasReply: hasReply, open: open))]) }
    }
}

/// The same screen as for a message. It needs none of the app's objects, so it can open over
/// whatever has the menu, also from UIKit.
private struct ParcelScreen: View {
    @Environment(\.dismiss) private var dismiss
    let desk: SharingDesk

    /// What waits is gone through one by one, so a new thread doesn't come in between.
    var body: some View { SharingScreen(desk: desk) { _ in dismiss() } }
}

extension WebShell {
    func passing(_ parcel: Parcel, hasReply: Bool = true, open: @escaping () -> Void = {}) -> [MenuPart] {
        var parts: [MenuPart] = []
        if hasReply, let id = parcel.threadID, conversation.known(id)?.about?.isClosed != true {
            parts.append(
                .deed(
                    Deed(title: "Reply", symbol: "arrowshape.turn.up.left") { [weak self] in
                        open()
                        self?.quote(parcel, in: id)
                    }))
        }
        parts.append(
            .deed(Deed(title: "Send to thread…", symbol: "paperplane") { [weak self] in self?.send(parcel) }))
        if let shared = shared(parcel) {
            // The system's own button takes words or files, not both.
            parts.append(
                parcel.pictures.isEmpty
                    ? .share(shared)
                    : .deed(
                        Deed(title: "Share…", symbol: "square.and.arrow.up") { [weak self] in
                            self?.share(shared, with: parcel)
                        }))
        }
        return parts
    }

    private func reference(_ parcel: Parcel, _ id: String) -> ThreadReference {
        ThreadReference(profileID: profile.id, threadID: id, projectID: parcel.projectID)
    }

    private func shared(_ parcel: Parcel) -> Shared? {
        var parcel = parcel
        let board = model.board
        let thread = parcel.threadID.map { reference(parcel, $0) }
        parcel.projectName = parcel.projectName ?? thread.flatMap { board.anyThread($0.threadID)?.projectName }
        return parcel.shared(
            from: thread.flatMap { ServerAddress.pageURL(server: profile.serverURL, path: $0.path) },
            tell: board.told)
    }

    private func quote(_ parcel: Parcel, in id: String) {
        let composer = composer(at: .thread(reference(parcel, id)))
        composer.quote(parcel.quote)
        composer.expectWriting()
    }

    private func send(_ parcel: Parcel) {
        Task {
            let files = await parcel.files().map { url in
                var file = SharedFile(at: url)
                file.preview = { await PictureReader.image(in: url, fitting: 240)?.cgImage }
                return file
            }
            let desk = SharingDesk(
                parcel.matter, files: files, project: parcel.projectID, server: SharingServer(server))
            let screen = UIHostingController(rootView: ParcelScreen(desk: desk))
            #if os(visionOS)
                screen.preferredContentSize = CGSize(width: 560, height: 680)
            #endif
            _ = present(screen)
        }
    }

    private func share(_ shared: Shared, with parcel: Parcel) {
        Task { share(shared, files: await parcel.files()) }
    }

    func share(_ shared: Shared, files: [URL] = [], from frame: CGRect? = nil) {
        let items = [shared.item] + files
        _ = present(UIActivityViewController(activityItems: items, applicationActivities: nil), from: frame)
    }
}
