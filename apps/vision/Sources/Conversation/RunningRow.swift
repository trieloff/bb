import SwiftUI

/// How far the agent's to-do list is, and what it's at right now and for how long.
/// While a call runs, that shows it well enough. This then only keeps its room, so
/// that nothing moves from one call to the next. What else goes on for the agent is
/// in the message box.
struct RunningRow: View {
    @Environment(Conversation.self) private var conversation
    @Environment(AppModel.self) private var model: AppModel?
    @State private var showsThoughts = false
    @State private var showsWork = false
    /// Whether a call ended only just now. The next one often follows at once.
    @State private var hasJustRun = false

    private static let height = 28.0

    var body: some View {
        let outline = conversation.work.part(.todos).first?.progress
            .map { (words: "To-do \($0.done)/\($0.total)", spoken: "To-do \($0.done) of \($0.total)") }
        if conversation.working != nil || outline != nil {
            let run = conversation.lastRun
            let runsCall = run?.calls.contains { $0.state == .running } == true
            let isQuiet = (runsCall || hasJustRun) && !showsThoughts
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    if let outline { more(outline) }
                    if let working = conversation.working {
                        title(working)
                            .opacity(isQuiet ? 0 : 1)
                            .animation(.default, value: isQuiet)
                            .allowsHitTesting(!isQuiet)
                            .accessibilityHidden(isQuiet)
                    }
                }
                if showsThoughts, let details = conversation.working?.details {
                    MessageTextView(text: MessageText(details), isQuiet: true).padding(.leading, 24)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .comesIntoView(showsThoughts)
            .padding(.top, conversation.entries.last?.row.gap(before: (Self.height - 20) / 2) ?? 0)
            .task(id: runsCall) {
                if !runsCall, (try? await Task.sleep(for: .seconds(1))) == nil { return }
                hasJustRun = runsCall
            }
        }
    }

    private func title(_ working: TimelineEngine.Working) -> some View {
        Button {
            conversation.willUnfold()
            showsThoughts.toggle()
        } label: {
            // Like what's left of its thoughts later, and less than what it says.
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "brain").font(.footnote).frame(minWidth: 18)
                    .accessibilityHidden(true)
                // The time goes along with the last word of a long line.
                Text("\(model?.board.told(working.words) ?? working.words)\(time(since: working.start))")
                    .monospacedDigit()
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(minHeight: Self.height)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(working.details == nil)
        // A clock in it would have it talk on and on.
        .accessibilityLabel(
            [model?.board.told(working.words) ?? working.words, working.start.map { "since \($0.moment(from: .now))" }].compactMap(\.self)
                .joined(separator: ", "))
        .learnsNames(in: working.words)
        .accessibilityHint(working.details == nil ? "" : "Shows what it thinks")
        .accessibilityIdentifier("working")
    }

    private func time(since start: Date?) -> Text {
        guard let start else { return Text(verbatim: "") }
        return Text(", \(Text(start, style: .timer))")
    }

    private func more(_ outline: (words: String, spoken: String)) -> some View {
        Button { showsWork = true } label: {
            HStack(spacing: 5) {
                Text(outline.words).multilineTextAlignment(.leading).accessibilityLabel(outline.spoken)
                Image(systemName: "chevron.forward").font(.caption.bold())
                    .accessibilityHidden(true)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(minHeight: conversation.working == nil ? Reach.hand : 32, alignment: .leading)
            .contentShape(.rect.inset(by: -6))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("work")
        .popover(isPresented: $showsWork) {
            WorkPanel(part: .todos).environment(conversation)
        }
    }
}

extension TimelineEngine.Working {
    /// Without the dots: the running time says that it goes on.
    var words: String {
        label.trimmingCharacters(in: CharacterSet(charactersIn: "….").union(.whitespaces))
    }
}
