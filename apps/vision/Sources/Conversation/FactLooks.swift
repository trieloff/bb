import SwiftUI

/// How long the thread sleeps or slept, on a dial of twelve hours, and what for.
struct SnoozeLook: View {
    @Environment(AppModel.self) private var model
    @Environment(Conversation.self) private var conversation
    @Environment(\.openURL) private var openURL
    let call: AgentCall
    let look: CallLook.Snooze
    let scale: Double
    let open: () -> Void

    private static let night = Shade(Color(hex: 0x5356A8), dark: Color(hex: 0xA9ABEE), glass: Color(hex: 0xC6C8FF))

    private var start: Date { Date(milliseconds: call.startedAt) }
    private var planned: Date { Date(milliseconds: look.until) }
    private var woke: Date? { look.woke.map { Date(milliseconds: $0.at) } }
    private var link: PullRequestLink? { look.pull.flatMap(PullRequestLink.init) }
    private var links: LinkPreviews { conversation.session.links }

    private var pull: GitHubSubject? {
        guard let link, let number = Int(link.url.lastPathComponent) else { return nil }
        return GitHubSubject(
            .init(sort: .pull, number: number, repo: link.repository, title: nil), did: .seen, in: nil,
            model.board, links, project: conversation.projectID)
    }

    var body: some View {
        let pull = pull
        LookFrame(
            call: call, symbol: "moon.zzz", title: "Snoozed", note: look.isAgain ? .init(text: "Again") : nil,
            spoken: spoken(pull), lead: link.map { link in { openURL(link.url) } }, open: open
        ) {
            LookColumns(scale: scale) {
                Rectangle().fill(Self.night.opacity(0.13))
                    .overlay { Dial(start: start, end: woke ?? planned, shade: Self.night).padding(16) }
            } words: {
                Text(time).font(.title2.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                if woke != nil, look.woke?.by != .time {
                    Text("Until \(planned.when(from: start, in: .sentence))")
                        .font(.footnote).strikethrough().foregroundStyle(Shade.softWords).lineLimit(1)
                }
                if let pull {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Image(sign: pull.symbol).foregroundStyle(pull.shade)
                        Text(pull.title.map { "#\(pull.item.number) \($0)" } ?? pull.name).lineLimit(2)
                    }
                    .font(.footnote)
                }
                if let reason {
                    Label(reason, systemImage: "sunrise").font(.footnote).foregroundStyle(Self.night).lineLimit(2)
                }
            }
        }
        .task {
            guard let link else { return }
            await links.loadState(of: link, conversation.session)
            await links.load(link.url, conversation.session)
        }
    }

    /// "23:00 – 0:03", or only the end while that's to come.
    private var time: String {
        guard let woke else { return planned.when(from: start) }
        return "\(start.formatted(date: .omitted, time: .shortened)) – \(woke.when(from: start))"
    }

    /// What woke it, unless that was the time.
    private var reason: String? {
        switch look.woke?.by {
        case .pull: look.woke?.what ?? "Changed"
        case .message: "Message"
        case .time, nil: nil
        }
    }

    private func spoken(_ pull: GitHubSubject?) -> String {
        let name = pull.map { $0.title ?? $0.name }
        if let woke {
            return ["Until \(woke.when(from: start, in: .sentence))", reason.map { "woken by: \($0)" }, name]
                .compactMap(\.self).joined(separator: ", ")
        }
        return ["Until \(planned.when(from: start, in: .sentence))", name.map { "or when \($0) changes" }]
            .compactMap(\.self).joined(separator: " ")
    }

    private struct Dial: View {
        let start, end: Date
        let shade: Shade

        private static let halfDay = 12.0 * 60 * 60

        var body: some View {
            let begin = Self.turn(start)
            let share = min(1, max(0.02, end.timeIntervalSince(start) / Self.halfDay))
            ZStack {
                Circle().stroke(shade.opacity(0.22), lineWidth: 5)
                Circle().trim(from: 0, to: share)
                    .stroke(shade, style: .init(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(begin * 360 - 90))
                Image(systemName: "moon.fill").font(.title3).foregroundStyle(shade)
            }
        }

        /// Where the hour hand is, as a share of its round.
        private static func turn(_ date: Date) -> Double {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            return (Double((parts.hour ?? 0) % 12) + Double(parts.minute ?? 0) / 60) / 12
        }
    }
}

/// How tests or checks went, as a ring.
struct ResultsLook: View {
    let call: AgentCall
    let look: CallLook.Results
    let scale: Double
    let open: () -> Void

    private struct Part: Identifiable {
        let count: Int
        let word: String
        let shade: Shade
        var id: String { word }
    }

    private var progress: ProgressSign {
        .results(passed: look.passed, failed: look.failed, running: look.running, skipped: look.skipped)
    }

    private var parts: [Part] {
        [
            Part(count: look.failed, word: "failed", shade: ChecksSign.failed.shade),
            Part(count: look.running, word: "running", shade: ChecksSign.running.shade),
            Part(count: look.passed, word: "passed", shade: ChecksSign.passed.shade),
            Part(count: look.skipped, word: "skipped", shade: .pullDraft),
        ].filter { $0.count > 0 }
    }

    var body: some View {
        let words = ((look.running > 0 ? [progress.spoken] : []).compactMap(\.self) + [look.sum]).joined(separator: ", ")
        LookFrame(
            call: call, symbol: CallSign.symbols[look.of == .tests ? "test" : "checks"] ?? "testtube.2",
            title: look.of.title, note: LookNote(length: call.length), spoken: ([words] + look.failures).joined(separator: ", "), open: open
        ) {
            LookColumns(scale: scale) {
                RingParts(parts: progress.parts(), width: 8)
                    .overlay {
                        Text(verbatim: "\(look.failed > 0 ? look.failed : look.passed)")
                            .font(.title3.bold())
                            .monospacedDigit()
                            .foregroundStyle(look.failed > 0 ? Shade.alarming : Shade.words)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .padding(10)
                    }
                    .padding(.leading, 14)
                    .padding(.vertical, 14)
            } words: {
                ForEach(parts) { part in
                    HStack(spacing: 6) {
                        Circle().fill(part.shade).frame(width: 8, height: 8)
                        Text("\(part.count) \(part.word)").monospacedDigit()
                    }
                    .font(.subheadline)
                }
                ForEach(look.failures, id: \.self) { name in
                    Text(name).font(.code(.caption)).foregroundStyle(Shade.softWords).lineLimit(2)
                }
            }
        }
    }
}

extension CallLook.Results {
    /// "1 failed, 6 passed"
    var sum: String {
        [(failed, "failed"), (running, "running"), (passed, "passed"), (skipped, "skipped")]
            .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: ", ")
    }
}

extension CallLook.Results.Subject {
    var title: String {
        switch self {
        case .tests: "Tests"
        case .checks: "Checks"
        case .runs: "Runs"
        }
    }
}

/// A commit by its subject and size.
struct CommitLook: View {
    let call: AgentCall
    let look: CallLook.Commit
    let scale: Double
    let open: () -> Void

    var body: some View {
        LookFrame(
            call: call, symbol: "arrow.trianglehead.branch", title: look.branch == nil ? "Committed" : "Pushed",
            called: look.branch == nil ? nil : "Committed and pushed",
            spoken: [look.subject, size.isEmpty ? nil : size, look.branch.map { "to \($0)" }].compactMap(\.self).joined(separator: ", "),
            open: open
        ) {
            LookColumns(scale: scale) {
                if look.files == nil {
                    LookSign(symbol: "arrow.trianglehead.branch", shade: .pullDraft)
                } else {
                    Rectangle().fill(.fill.quaternary).overlay { Size(added: look.added, removed: look.removed) }
                }
            } words: {
                Text(look.subject).font(.subheadline.bold()).lineLimit(4)
                if let files = look.files {
                    Text(files == 1 ? "1 file" : "\(files) files").font(.footnote).foregroundStyle(Shade.softWords)
                }
                if let branch = look.branch {
                    Text(branch).font(.code(.caption)).foregroundStyle(Shade.softWords).lineLimit(1).truncationMode(.middle)
                }
            }
        }
    }

    private var size: String {
        guard let files = look.files else { return "" }
        return "\(files == 1 ? "1 file" : "\(files) files"), \(look.added) lines added, \(look.removed) removed"
    }

    /// The lines that came and went, and in which proportion.
    private struct Size: View {
        let added, removed: Int

        var body: some View {
            VStack(spacing: 5) {
                Text(verbatim: "+\(added)").foregroundStyle(Shade.pullOpen)
                Text(verbatim: "−\(removed)").foregroundStyle(Shade.alarming)
                SizeBlocks(added: added, removed: removed).padding(.top, 3)
            }
            .font(.headline)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 6)
        }
    }
}

/// What bb is to do by itself, and when.
struct AutomationLook: View {
    @Environment(AppModel.self) private var model
    let call: AgentCall
    let look: CallLook.Automation
    let scale: Double
    let open: () -> Void

    var body: some View {
        let name = look.id.flatMap { model.board.news.automations[$0] } ?? look.name ?? "Automation"
        let next = look.next.map { Date(milliseconds: $0).when(from: Date(milliseconds: call.startedAt)) }
        LookFrame(
            call: call, symbol: Agenda.symbol, title: look.did == .created ? "New automation" : "Changed automation",
            spoken: [name, look.schedule, next.map { "first \($0)" }].compactMap(\.self).joined(separator: ", "),
            open: open
        ) {
            LookColumns(scale: scale) {
                LookSign(symbol: Agenda.symbol, shade: .link)
            } words: {
                Text(name).font(.subheadline.bold()).lineLimit(3)
                if let schedule = look.schedule { Text(schedule).font(.footnote).lineLimit(2) }
                if let next {
                    Text("\(look.did == .created ? "First" : "Next") \(next)")
                        .font(.footnote).foregroundStyle(Shade.softWords).lineLimit(2)
                }
            }
        }
    }
}

/// What a coordinator tells the person of its work.
struct StatusLook: View {
    @Environment(AppModel.self) private var model
    let call: AgentCall
    let headline: String
    let open: () -> Void

    var body: some View {
        let words = model.board.told(headline)
        LookFrame(call: call, symbol: Coordinator.symbol, title: "Status", spoken: words, open: open) {
            Text(words)
                .font(.headline)
                .multilineTextAlignment(.leading)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, GalleryCard.margin)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .learnsNames(in: headline)
    }
}

/// What was looked for on the web, and the first that was found.
struct SearchLook: View {
    @Environment(\.openURL) private var openURL
    let call: AgentCall
    let look: CallLook.Search
    let open: () -> Void

    private static let most = 3

    var body: some View {
        let pages = look.pages.prefix(Self.most)
        LookFrame(
            call: call, symbol: "magnifyingglass", title: look.query, note: nil,
            spoken: pages.map(\.title).joined(separator: "; "),
            others: pages.map { page in ("Open \(page.title)", { openURL(page.url) }) }, open: open
        ) {
            VStack(spacing: 0) {
                ForEach(pages.indices, id: \.self) { index in
                    let page = pages[index]
                    Button { openURL(page.url) } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(page.title).font(.footnote.bold())
                            Text(page.url.host()?.replacing(/^www\./, with: "") ?? "")
                                .font(.caption).foregroundStyle(Shade.softWords)
                        }
                        .lineLimit(1)
                        .padding(.horizontal, GalleryCard.margin)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .contentShape(.rect)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }
}
