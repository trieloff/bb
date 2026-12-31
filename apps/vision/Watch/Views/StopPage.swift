import SwiftUI

/// One of the things that wait, and what to do about it.
struct StopPage: View {
    @Environment(WristDesk.self) private var desk
    let stop: Attention.Stop
    let water: WaterLayers?

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                if let title = stop.title {
                    WristCard(water: water) { CardWords(stop: stop, title: title) }
                        .accessibilityIdentifier("card")
                }
                ReadAt()
                switch stop {
                case .one(let entry): under(entry)
                case .loose(let entries):
                    ForEach(entries) { entry in
                        NavigationLink {
                            LoosePage(entry: entry)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(entry.text)
                                    .wristFont(.body)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)
                                HStack(spacing: 6) {
                                    LookTile(look: entry.shown, side: 16)
                                    Text(entry.name).wristFont(.small).foregroundStyle(Shade.softWords)
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .wristButton()
                    }
                }
            }
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .endsAboveBar(stop.kind != .loose)
        .containerBackground(stop.kind.shade.inWriting.dark.gradient.opacity(0.3), for: .tabView)
    }

    /// What the bar at the bottom has no room for.
    @ViewBuilder
    private func under(_ entry: Attention.Entry) -> some View {
        if entry.barChoice != nil {
            if entry.choices.contains(where: { $0.effect == .readPlan }) {
                NavigationLink {
                    PlanPage(entry: entry)
                } label: {
                    WristLabel(title: "Read", symbol: "text.alignleft")
                }
                .wristButton()
            }
        } else {
            Choices(entry: entry, isShown: desk.page == .stop(stop.id))
        }
    }
}

/// What the card says.
private struct CardWords: View {
    let stop: Attention.Stop
    let title: String

    var body: some View {
        VStack(spacing: 4) {
            Text(title).wristFont(.question).privacySensitive()
            if case .one(let entry) = stop {
                if entry.needsPhone { Label("On your iPhone", systemImage: "iphone").wristFont(.body) }
                if entry.kind == .approval, let command = entry.detail {
                    // All of it: nobody should allow what they haven't seen.
                    Text(command).font(.code(size: 15)).multilineTextAlignment(.leading)
                        .privacySensitive()
                }
                TimelineView(.everyMinute) { now in
                    let standing = entry.standing(at: now.date)
                    HStack(spacing: 6) {
                        LookTile(look: entry.shown, side: 20)
                        ViewThatFits(in: .horizontal) {
                            Text(standing).lineLimit(1)
                            Text(standing).font(.caption2)
                        }
                    }
                    .accessibilityLabel(entry.spokenStanding(at: now.date))
                }
                .wristFont(.small)
                .foregroundStyle(Shade.softWords)
            }
        }
        .monospacedDigit()
    }
}

extension Attention.Entry {
    /// Whether only the iPhone can do it.
    fileprivate var needsPhone: Bool { !isAnswerable || kind == .secret || saysOnlyInThread }

    /// Whether one can talk or write about it. Where words turn a plan down, they're
    /// among its answers.
    fileprivate var takesWords: Bool { writtenAction != .deny }

    /// The suggestion, if the watch can give it and its words fit into the bar. If not, it
    /// stands under the card with the others: nobody should answer with what's cut off.
    fileprivate var barChoice: AttentionChoice? {
        guard let main = mainChoice else { return nil }
        return switch main.effect {
        case .answer, .answerQuestions:
            barTitle(of: main).count <= (main.swatch == nil ? 10 : 6) ? main : nil
        case .enterSecret, .openThread, .readPlan, .write: nil
        }
    }

    /// Without a colour's code, which the colour itself stands for, and without the name,
    /// which is the page's title.
    fileprivate func barTitle(of choice: AttentionChoice) -> String {
        [choice.swatch, " \(name)"].compactMap(\.self)
            .reduce(choice.short ?? choice.title) { $0.replacing($1, with: "") }
            .trimmingCharacters(in: .whitespaces)
    }
}

/// The suggestion in the middle, the talk about it on the left, all answers on the right.
struct StopBar: View {
    @Environment(WristDesk.self) private var desk
    let entry: Attention.Entry

    var body: some View { buttons.coloursBesideBars(of: entry.asker.colours) }

    @ViewBuilder
    private var buttons: some View {
        if entry.takesWords {
            TalkButton(
                name: entry.name, subject: .init(threadID: entry.threadID, entryID: entry.id)
            ) { Image(systemName: "waveform") }
        } else {
            Spacer()
        }
        if let main = entry.barChoice { suggestion(main) } else { Spacer() }
        if entry.barChoice != nil, entry.choices.count > 1 || entry.takesWords {
            NavigationLink {
                ChoicesPage(entry: entry)
            } label: {
                Image(systemName: "ellipsis")
            }
            .accessibilityLabel("All answers")
            .accessibilityIdentifier("more-answers")
        } else if entry.takesWords {
            WriteLink(name: entry.name) { words in Task { await desk.say(words, about: entry) } }
        }
    }

    @ViewBuilder
    private func suggestion(_ choice: AttentionChoice) -> some View {
        Group {
            if case .answer(let answer) = choice.effect {
                Button {
                    Task { await desk.give(answer, to: entry, saying: choice.receipt) }
                } label: {
                    label(choice)
                }
                .handGestureShortcut(
                    .primaryAction, isEnabled: choice.suitsDoubleTap && desk.sent == nil)
            } else {
                NavigationLink {
                    QuestionsPage(entry: entry)
                } label: {
                    label(choice)
                }
            }
        }
        .mainBarButton(isRound: false)
        .accessibilityLabel(choice.title)
        .accessibilityHint("Suggested")
        .accessibilityIdentifier("answer-\(choice.id)")
    }

    private func label(_ choice: AttentionChoice) -> some View {
        HStack(spacing: 5) {
            Swatch(code: choice.swatch)
            Text(entry.barTitle(of: choice)).wristFont(.body).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(minWidth: 40)
    }
}

/// All answers to one thing, the suggested one first.
private struct ChoicesPage: View {
    @Environment(\.dismiss) private var dismiss
    let entry: Attention.Entry

    var body: some View {
        ScrollView { Choices(entry: entry, hasWords: entry.takesWords) { dismiss() } }
            .navigationTitle(entry.name)
    }
}

extension AttentionChoice {
    /// A double tap is easily made by accident. So it never starts work, nor allows
    /// anything.
    var suitsDoubleTap: Bool {
        guard isMain, case .answer(let answer) = effect else { return false }
        return switch answer.action {
        case .answer, .ask, .done, .retry, .resume: true
        case .run, .allow, .allowAlways, .deny, .decline, .handBack, .later: false
        }
    }
}

/// The answers, the suggested one first and filled.
struct Choices: View {
    @Environment(WristDesk.self) private var desk
    let entry: Attention.Entry
    /// Whether one's own words are among them.
    var hasWords = false
    /// Whether it's in front, so that a double tap means this one.
    var isShown = true
    /// Closes a page of its own.
    var done: () -> Void = {}

    var body: some View {
        let all = entry.choices
        VStack(spacing: 6) {
            ForEach(all.filter(\.isMain) + all.filter { !$0.isMain }) { button($0) }
            if hasWords {
                TalkLink(
                    name: entry.name, subject: .init(threadID: entry.threadID, entryID: entry.id),
                    done: done
                ) { words in
                    Task { await desk.say(words, about: entry) }
                    done()
                }
            }
        }
        .coloursBesideBars(of: entry.asker.colours)
    }

    @ViewBuilder
    private func button(_ choice: AttentionChoice) -> some View {
        switch choice.effect {
        case .answer(let answer):
            Button {
                Task { await desk.give(answer, to: entry, saying: choice.receipt) }
                done()
            } label: {
                WristLabel(
                    title: choice.title, symbol: entry.kind == .question ? nil : choice.symbol,
                    swatch: choice.swatch, subtitle: choice.subtitle)
            }
            .wristButton(isMain: choice.isMain)
            .handGestureShortcut(
                .primaryAction, isEnabled: choice.suitsDoubleTap && isShown && desk.sent == nil)
            .accessibilityHint(choice.isMain ? "Suggested" : "")
            .accessibilityIdentifier("answer-\(choice.id)")
        case .answerQuestions:
            NavigationLink {
                QuestionsPage(entry: entry)
            } label: {
                WristLabel(title: choice.title, symbol: choice.symbol)
            }
            .wristButton(isMain: choice.isMain)
            .accessibilityIdentifier("answer-\(choice.id)")
        case .readPlan:
            NavigationLink {
                PlanPage(entry: entry)
            } label: {
                WristLabel(title: choice.title, symbol: choice.symbol)
            }
            .wristButton()
        case .write:
            SayLink(name: entry.name, title: choice.title, symbol: choice.symbol) { words in
                Task { await desk.say(words, about: entry) }
                done()
            }
        // The app on the iPhone has the form and the thread.
        case .enterSecret, .openThread: EmptyView()
        }
    }
}

extension Attention.Entry {
    /// Whether all there is to do is in the thread.
    fileprivate var saysOnlyInThread: Bool {
        !choices.isEmpty && choices.allSatisfy { $0.effect == .openThread }
    }
}

/// A small thing only the person can do.
private struct LoosePage: View {
    @Environment(\.dismiss) private var dismiss
    let entry: Attention.Entry

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                WristCard {
                    VStack(spacing: 6) {
                        Text(entry.text).wristFont(.question)
                        // The title has its name.
                        LookTile(look: entry.shown, side: 20)
                    }
                }
                Choices(entry: entry, hasWords: true) { dismiss() }
            }
        }
        .navigationTitle(entry.name)
    }
}

/// A plan as it was written, and the button that starts it at its end.
private struct PlanPage: View {
    @Environment(WristDesk.self) private var desk
    @Environment(\.dismiss) private var dismiss
    let entry: Attention.Entry

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line.words).wristFont(line.isHeading ? .title : .small)
                }
                if let choice = entry.mainChoice, case .answer(let answer) = choice.effect {
                    Button {
                        Task { await desk.give(answer, to: entry, saying: choice.receipt) }
                        dismiss()
                    } label: {
                        WristLabel(title: choice.title, symbol: choice.symbol)
                    }
                    .wristButton(isMain: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(entry.name)
        .coloursBesideBars(of: entry.asker.colours)
    }

    private var lines: [(words: AttributedString, isHeading: Bool)] {
        (entry.detail ?? entry.text).split(separator: "\n").map { line in
            let words = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
            let options = AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace)
            return (
                (try? AttributedString(markdown: words, options: options)) ?? .init(words),
                line.hasPrefix("#")
            )
        }
    }
}
