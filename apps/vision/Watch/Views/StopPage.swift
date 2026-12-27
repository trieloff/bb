import SwiftUI

/// One of the things that wait, and what to do about it.
struct StopPage: View {
    @Environment(WristDesk.self) private var desk
    let stop: Attention.Stop
    let place: String?
    let pace: Pace?

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                WristCard(tone: stop.kind.tone, pace: pace) {
                    CardWords(stop: stop, place: place)
                }
                .accessibilityIdentifier("card")
                ReadAt()
                switch stop {
                case .one(let entry):
                    Choices(entry: entry, isShown: desk.page == .stop(stop.id))
                case .loose(let entries):
                    ForEach(entries) { entry in
                        NavigationLink {
                            LoosePage(entry: entry)
                        } label: {
                            Text(entry.text)
                                .wristFont(.body)
                                .lineLimit(3)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .wristButton()
                    }
                }
            }
            .belowWristTitle()
        }
    }
}

/// What the card says, on its own ground.
private struct CardWords: View {
    let stop: Attention.Stop
    var place: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(stop.title).wristFont(.title).privacySensitive()
            if case .one(let entry) = stop {
                if entry.kind == .approval, let command = entry.detail {
                    // All of it: nobody should allow what they haven't seen.
                    Text(command).font(.system(size: 15, design: .monospaced)).privacySensitive()
                }
                TimelineView(.everyMinute) { now in
                    // In one row if there's room for it.
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            Text(entry.standing(at: now.date))
                            Spacer(minLength: 8)
                            place.map { Text($0) }
                        }
                        HStack(alignment: .lastTextBaseline) {
                            Text(entry.standing(at: now.date)).lineLimit(2)
                            Spacer(minLength: 8)
                            place.map { Text($0).fixedSize() }
                        }
                    }
                }
                .wristFont(.small)
                .foregroundStyle(stop.kind.tone.softWords)
            } else if let place {
                Text(place).wristFont(.small).foregroundStyle(stop.kind.tone.softWords)
            }
        }
        .monospacedDigit()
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
    /// Whether it's in front, so that a double tap means this one.
    var isShown = true
    /// Closes a page of its own.
    var done: () -> Void = {}

    var body: some View {
        let all = entry.choices
        let choices = all.filter(\.isMain) + all.filter { !$0.isMain }
        let needsPhone = !entry.isAnswerable || entry.kind == .secret || entry.saysOnlyInThread
        if needsPhone {
            Label("On your iPhone", systemImage: "iphone")
                .wristFont(.body)
                .foregroundStyle(Shade.softWords)
                .frame(maxWidth: .infinity, minHeight: 36)
        }
        ForEach(choices) { button($0) }
        if entry.writtenAction != .deny {
            TalkLink(
                name: entry.name, subject: .init(threadID: entry.threadID, entryID: entry.id),
                done: done
            ) { words in
                Task { await desk.say(words, about: entry) }
                done()
            }
        }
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
            VStack(spacing: 6) {
                WristCard { Text(entry.text).wristFont(.title) }
                Choices(entry: entry) { dismiss() }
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
