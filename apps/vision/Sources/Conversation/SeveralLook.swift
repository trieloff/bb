import SwiftUI

/// What one command did one after the other, a line for each.
struct SeveralLook: View {
    @Environment(AppModel.self) private var model
    @Environment(Conversation.self) private var conversation
    @Environment(\.openURL) private var openURL
    let call: AgentCall
    let look: CallLook.Several
    let open: () -> Void

    private struct Line {
        let symbol: String
        var shade = Shade.softWords
        let name: String
        var words = ""
        var url: URL?
    }

    /// As many as there's room for.
    private static let most = 5

    /// If there isn't room for all, those of which only the name is known are left out first.
    private var parts: [CallLook.Several.Part] {
        guard look.parts.count > Self.most else { return look.parts }
        return look.parts.filter { $0.look != nil } + look.parts.filter { $0.look == nil }
    }

    private var links: LinkPreviews { conversation.session.links }

    var body: some View {
        let lines = parts.map(line)
        LookFrame(
            call: call, symbol: "list.bullet", title: "\(lines.count) steps", note: LookNote(length: call.length),
            spoken: lines.map { $0.words.isEmpty ? $0.name : "\($0.name) \($0.words)" }.joined(separator: "; "),
            others: lines.compactMap { line in line.url.map { url in ("Open \(line.name)", { openURL(url) }) } },
            open: open
        ) {
            LookRows(items: lines, most: Self.most) { line in
                Button { line.url.map { openURL($0) } ?? open() } label: {
                    HStack(spacing: 9) {
                        Image(sign: line.symbol).foregroundStyle(line.shade).frame(width: 20)
                        Text(line.name).fontWeight(.semibold).fixedSize()
                        Text(line.words).foregroundStyle(Shade.softWords)
                        Spacer(minLength: 0)
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(.rect)
                }
            }
        }
        .task {
            for part in parts.prefix(Self.most) {
                switch part.look {
                case .github(let github) where github.items.count == 1:
                    guard let url = subject(of: github)?.url else { continue }
                    if let pull = PullRequestLink(url) { await links.loadState(of: pull, conversation.session) }
                    await links.load(url, conversation.session)
                case .page(let page):
                    if let url = page.pages.first?.url { await links.load(url, conversation.session) }
                default: break
                }
            }
        }
        .task(id: model.board.hasLoaded) {
            model.board.readThreads(
                look.parts.flatMap { part -> [String] in
                    if case .threads(let look) = part.look { look.threads.map(\.id) } else { [] }
                })
        }
    }

    private func subject(of look: CallLook.GitHub) -> GitHubSubject? {
        look.items.first.map {
            GitHubSubject($0, did: look.did, in: look.folder, model.board, links, project: conversation.projectID)
        }
    }

    private func line(_ part: CallLook.Several.Part) -> Line {
        let symbol = part.sign.flatMap { CallSign.symbols[$0] } ?? "apple.terminal"
        switch part.look {
        case .github(let look):
            guard look.items.count == 1, let subject = subject(of: look) else {
                return Line(
                    symbol: look.sort.symbol, shade: .softWords, name: look.sum,
                    words: look.items.prefix(4).map { "#\($0.number)" }.joined(separator: ", "))
            }
            return Line(
                symbol: subject.symbol, shade: subject.shade, name: "#\(subject.item.number)",
                words: subject.title ?? subject.sign?.word ?? "", url: subject.url)
        case .threads(let look):
            let titles = look.threads.map { model.board.anyThread($0.id)?.title ?? $0.title }
            return Line(
                symbol: "text.bubble", name: look.threads.count == 1 ? "Thread" : "\(look.threads.count) threads",
                words: titles.compactMap(\.self).joined(separator: ", "),
                url: look.threads.count == 1 ? look.threads.first.flatMap { MessageLink.thread($0.id).url } : nil)
        case .page(let look):
            guard let page = look.pages.first else { return Line(symbol: "globe", name: "Web page") }
            return Line(
                symbol: "globe", shade: .link, name: "Web page",
                words: links.title(of: page.url, or: page.title), url: page.url)
        case .results(let look):
            return Line(
                symbol: look.failed > 0 ? "xmark.circle" : look.running > 0 ? "circle.dotted" : "checkmark.circle",
                shade: (look.failed > 0 ? ChecksSign.failed : look.running > 0 ? .running : .passed).shade,
                name: look.of.title, words: look.sum)
        case .commits(let look):
            return Line(
                symbol: CallSign.symbols["history"] ?? symbol, name: look.count == 1 ? "Commit" : "\(look.count) commits",
                words: look.items.first?.subject ?? "")
        case .copy(let look):
            return Line(
                symbol: CallSign.symbols["branch"] ?? symbol, name: "Working copy",
                words: look.isClean ? "Clean" : look.parts.map { "\($0.count) \($0.word)" }.joined(separator: ", "))
        case .changes(let look):
            return Line(
                symbol: CallSign.symbols["changes"] ?? symbol, name: "Changes",
                words: "\(look.count == 1 ? "1 file" : "\(look.count) files"), +\(look.added) −\(look.removed)")
        case .build(let look): return Line(symbol: look.of.symbol, shade: look.shade, name: look.of.title, words: look.sum)
        case .answer(let look):
            return Line(
                symbol: "globe", shade: look.shade, name: look.status.map(String.init) ?? "Answer",
                words: look.host == "npmjs.com" ? look.path : look.host)
        case .download(let look): return Line(symbol: "arrow.down.circle", name: "Downloaded", words: look.name)
        default: return Line(symbol: symbol, name: part.name)
        }
    }
}

extension CallLook.GitHub {
    fileprivate var sort: GitHubSign { items.first?.sort == .issue ? .issue : .pull }
    fileprivate var sum: String { "\(items.count) \(items.first?.sort == .issue ? "issues" : "pull requests")" }
}
