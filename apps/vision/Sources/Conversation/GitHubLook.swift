import SwiftUI

/// A pull request or an issue as it stands by now, as far as the board and its preview know.
struct GitHubSubject {
    let item: CallLook.GitHub.Item
    let url: URL?
    let title: String?
    /// Nil if it isn't known how it stands.
    let sign: GitHubSign?
    let checks: ChecksSign?
    /// How many failed or run, if that's known.
    let checksWords: String?
    let progress: ProgressSign?

    var name: String {
        let repo = url.map { $0.pathComponents[2] } ?? ""
        return "\(repo)#\(item.number)"
    }
    var symbol: String { (sign ?? (item.sort == .issue ? .issue : .pull)).symbol }
    var shade: Shade { sign?.shade ?? .pullDraft }

    /// A command in the repository's folder leaves out its name.
    @MainActor init(
        _ item: CallLook.GitHub.Item, did: CallLook.GitHub.Did, in folder: String?, _ board: ThreadBoard,
        _ previews: LinkPreviews, project: String?
    ) {
        let repo = item.repo ?? board.repository(of: item.number, in: project, folder)
        let url = repo.flatMap {
            URL(string: "https://github.com/\($0)/\(item.sort == .pull ? "pull" : "issues")/\(item.number)")
        }
        let known = url.flatMap { url in board.pullRequests.values.first { $0.url == url } }
        var title = known?.title ?? item.title
        var sign = known?.sign
        var checks = known?.checksSign
        if let url, case .preview(let preview) = previews.answers[url] {
            title = title ?? GitHubLook.withoutPlace(preview.title)
            sign = sign ?? preview.github?.sign
            if known == nil { checks = preview.github?.checksSign }
        }
        if let state = url.flatMap({ previews.states[$0] }) { sign = state.sign(knowing: sign) }
        // What's known may be from before the call.
        if did == .merged { sign = .pullMerged }
        if checks == .running, sign?.isDone == true { checks = nil }
        self.item = item
        self.url = url
        self.title = title
        self.sign = sign
        self.checks = checks
        checksWords = checks == nil ? nil : known?.checksWords
        progress = checks == .running ? known?.checksProgress : nil
    }
}

/// The pull requests or issues a call opened, merged or did something else with, as they
/// stand by now.
struct GitHubLook: View {
    @Environment(AppModel.self) private var model
    @Environment(Conversation.self) private var conversation
    @Environment(\.openURL) private var openURL
    @Environment(\.displayScale) private var displayScale
    let call: AgentCall
    let look: CallLook.GitHub
    let scale: Double
    let open: () -> Void
    /// The author of the only one.
    @State private var face: UIImage?

    /// As many as there's room for.
    private static let most = 3

    private var previews: LinkPreviews { conversation.session.links }

    var body: some View {
        let subjects = look.items.map(subject)
        let isOne = subjects.count == 1
        LookFrame(
            call: call, symbol: look.did.symbol(of: look.items.first?.sort), title: title, called: called,
            note: look.did == .listed ? .init(text: String(look.items.count)) : nil, spoken: spoken(subjects),
            lead: isOne ? subjects.first?.url.map { url in { openURL(url) } } : nil,
            others: isOne ? [] : subjects.compactMap { subject in
                subject.url.map { url in ("Open \(subject.name)", { openURL(url) }) }
            },
            open: open
        ) {
            if isOne, let subject = subjects.first {
                if let (preview, github) = facts(of: subject) {
                    GitHubFace(preview: preview, github: github, hasActions: false, face: face)
                } else {
                    one(subject)
                }
            } else if look.did == .listed {
                lines(subjects)
            } else {
                several(subjects)
            }
        }
        .task {
            for url in subjects.prefix(look.did == .listed ? 4 : Self.most).compactMap(\.url) {
                if let pull = PullRequestLink(url) { await previews.loadState(of: pull, conversation.session) }
                await previews.load(url, conversation.session)
            }
        }
        .onChange(of: page(of: subjects), initial: true) { _, url in
            if let url { conversation.note(url, of: call) }
        }
        .task(id: avatar) {
            guard let avatar else { return }
            face = await previews.image(avatar, fitting: 34 * displayScale, conversation.session)
        }
    }

    // MARK: - What's known of them

    private func subject(_ item: CallLook.GitHub.Item) -> GitHubSubject {
        GitHubSubject(item, did: look.did, in: look.folder, model.board, previews, project: conversation.projectID)
    }

    /// The page it stands for as much as a link's card would. That of an open pull request can
    /// close and merge it, too.
    private func page(of subjects: [GitHubSubject]) -> URL? {
        guard subjects.count == 1, let subject = subjects.first, let url = subject.url else { return nil }
        return PullRequestLink(url) == nil || subject.sign?.isDone == true ? url : nil
    }

    /// All a link's card has to say of it, unless that's from before the call.
    private func facts(of subject: GitHubSubject) -> (LinkPreviews.Preview, LinkPreviews.GitHub)? {
        guard let url = subject.url, case .preview(let preview) = previews.answers[url], let github = preview.github,
            look.did != .merged || github.sign == .pullMerged
        else { return nil }
        return (preview, github)
    }

    private var avatar: String? {
        guard look.items.count == 1, let item = look.items.first else { return nil }
        return facts(of: subject(item))?.0.avatar
    }

    /// GitHub's pages have who wrote it, its number and the repository in their titles, too.
    nonisolated static func withoutPlace(_ title: String) -> String {
        title.replacing(/(?: by \S+)? · (?:Pull Request|Issue) #\d+.*$/, with: "")
    }

    /// A word, as what it's about is below. Of several it's how many.
    private var title: String {
        let count = look.did == .listed ? 1 : look.items.count
        let did =
            switch look.did {
            case .opened: "Opened"
            case .merged: "Merged"
            case .queued: "Queued"
            case .sent: "Sent off"
            case .ready: "Ready"
            case .closed: "Closed"
            case .commented: "Commented"
            case .seen: "Read"
            case .listed: look.items.first?.sort == .issue ? "Issues" : "Pull requests"
            }
        return count == 1 ? did : "\(did) \(count)"
    }

    /// The same as a sentence, for VoiceOver.
    private var called: String {
        let sort = look.items.first?.sort ?? .pull
        let isAll = look.items.allSatisfy { $0.sort == sort }
        let what =
            look.items.count == 1
            ? (sort == .issue ? "an issue" : "a pull request")
            : "\(look.items.count) \(isAll ? (sort == .issue ? "issues" : "pull requests") : "on GitHub")"
        return switch look.did {
        case .opened: "Opened \(what)"
        case .merged: "Merged \(what)"
        case .queued: "Queued \(what)"
        case .sent: "Sent off \(what)"
        case .ready: "Readied \(what)"
        case .closed: "Closed \(what)"
        case .commented: "Wrote on \(what)"
        case .seen, .listed: "Looked at \(what)"
        }
    }

    private func spoken(_ subjects: [GitHubSubject]) -> String {
        if subjects.count == 1, let subject = subjects.first, let (preview, github) = facts(of: subject) {
            return github.sentence(preview.title, by: preview.author)
        }
        return subjects.map { subject in
            [subject.title, subject.name, subject.sign?.spoken, subject.checks?.spoken].compactMap(\.self).joined(separator: ", ")
        }.joined(separator: "; ")
    }

    // MARK: - Drawing

    private func one(_ subject: GitHubSubject) -> some View {
        LookColumns(scale: scale) {
            LookSign(symbol: subject.symbol, shade: subject.shade)
        } words: {
            Text(subject.title ?? subject.name).font(.subheadline.bold()).lineLimit(4)
            Text(subject.title == nil ? " " : subject.name).font(.footnote).foregroundStyle(Shade.softWords).lineLimit(1)
            if let sign = subject.sign {
                HStack(spacing: 8) {
                    Text(sign.word).foregroundStyle(sign.shade)
                    if let checks = subject.checks { ChecksBadge(sign: checks, words: subject.checksWords, progress: subject.progress) }
                }
                .font(.footnote)
            }
        }
    }

    /// Of a list there's more to see with a line for each.
    private func lines(_ subjects: [GitHubSubject]) -> some View {
        LookRows(items: subjects) { subject in
            Button { subject.url.map { openURL($0) } ?? open() } label: {
                HStack(spacing: 8) {
                    Image(sign: subject.symbol).foregroundStyle(subject.shade).frame(width: 20)
                    Text(verbatim: "#\(subject.item.number)").monospacedDigit().foregroundStyle(Shade.softWords).fixedSize()
                    Text(subject.title ?? " ").fontWeight(.semibold)
                    Spacer(minLength: 0)
                    if let checks = subject.checks { ChecksBadge(sign: checks, progress: subject.progress) }
                }
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
            }
        }
    }

    private func several(_ subjects: [GitHubSubject]) -> some View {
        let shown = subjects.prefix(subjects.count > Self.most ? Self.most - 1 : Self.most)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(shown.indices, id: \.self) { index in
                let subject = shown[index]
                Button { subject.url.map { openURL($0) } ?? open() } label: {
                    HStack(spacing: 10) {
                        Image(sign: subject.symbol).foregroundStyle(subject.shade).frame(width: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(subject.title ?? subject.name).font(.footnote.bold())
                            Text(subject.title == nil ? " " : subject.name).font(.caption).foregroundStyle(Shade.softWords)
                        }
                        .lineLimit(1)
                        Spacer(minLength: 0)
                        if let checks = subject.checks { ChecksBadge(sign: checks, progress: subject.progress).font(.footnote) }
                    }
                    .padding(.horizontal, GalleryCard.margin)
                    .frame(maxHeight: .infinity)
                    .contentShape(.rect)
                }
            }
            if shown.count < subjects.count {
                Button(action: open) {
                    Text("\(subjects.count - shown.count) more")
                        .font(.footnote)
                        .foregroundStyle(Shade.softWords)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .padding(.horizontal, GalleryCard.margin)
                        .contentShape(.rect)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

extension CallLook.GitHub.Did {
    fileprivate func symbol(of sort: CallLook.GitHub.Item.Sort?) -> String {
        switch self {
        case .opened: "plus.circle"
        case .merged: GitHubSign.pullMerged.symbol
        case .queued: GitHubSign.pullQueued.symbol
        case .sent: "paperplane"
        case .ready: "checkmark.circle"
        case .closed: (sort == .issue ? GitHubSign.issueCompleted : .pullClosed).symbol
        case .commented: "text.bubble"
        case .seen: "eye"
        case .listed: (sort == .issue ? GitHubSign.issue : .pull).symbol
        }
    }
}

extension ThreadBoard {
    /// Whose pull request or issue a bare number is. The folder it was called in may be
    /// named after the repository, or be a copy for one thread with a name of its own.
    func repository(of number: Int, in projectID: String?, _ folder: String?) -> String? {
        let known = Set(
            pullRequests.values.filter { $0.number == number }.compactMap { PullRequestLink($0.url)?.repository })
        let project = projects.first { $0.id == projectID }
        let own = project?.page?.host() == "github.com" ? project?.repository : nil
        return Self.repository(among: known, own: own, ownFolder: project?.folder, folder: folder)
    }

    /// - Parameters:
    ///   - known: those that have one with that number, as far as the board knows.
    ///   - own: that of the thread's project.
    nonisolated static func repository(
        among known: Set<String>, own: String?, ownFolder: String?, folder: String?
    ) -> String? {
        let name = { (path: String) in path.split(separator: "/").last.map(String.init) }
        if let folder {
            let named = known.filter { name($0) == folder }
            if named.count == 1 { return named.first }
        }
        guard let own else { return folder == nil && known.count == 1 ? known.first : nil }
        let isOwn = folder == nil || folder == name(own) || folder == ownFolder.flatMap(name)
        return isOwn || known.contains(own) ? own : nil
    }

    /// Whether there's more to say of them than their numbers.
    func knows(_ look: CallLook.GitHub, in projectID: String?) -> Bool {
        look.items.contains {
            $0.title != nil || $0.repo != nil || repository(of: $0.number, in: projectID, look.folder) != nil
        }
    }
}

extension PullRequestLink {
    /// "owner/name".
    var repository: String { url.pathComponents.dropFirst().prefix(2).joined(separator: "/") }
}
