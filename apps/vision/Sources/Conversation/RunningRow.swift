import SwiftUI

/// What the agent is at right now and for how long, how far its to-do list is, and
/// the way to end it. What else goes on for it is above the message box.
struct RunningRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(Conversation.self) private var conversation
    @State private var showsThoughts = false
    @State private var showsWork = false
    @State private var isStopping = false

    var body: some View {
        let outline = conversation.work.part(.todos).first?.progress
            .map { "To-do \($0.done) of \($0.total)" }
        if conversation.working != nil || outline != nil {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 12))
            VStack(alignment: .leading, spacing: 8) {
                layout {
                    VStack(alignment: .leading, spacing: 0) {
                        if let working = conversation.working { title(working) }
                        if let outline { more(outline) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if conversation.working != nil { stop }
                }
                if showsThoughts, let details = conversation.working?.details {
                    MessageTextView(text: MessageText(details), isQuiet: true)
                }
            }
            .padding(.top, 14)
        }
    }

    private func title(_ working: TimelineEngine.Working) -> some View {
        Button {
            conversation.willUnfold()
            showsThoughts.toggle()
        } label: {
            // The time goes along with the last word of a long line.
            Text("\(Text(working.words).fontWeight(.semibold))\(time(since: working.start))")
                .monospacedDigit()
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(minHeight: 28)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(working.details == nil)
        .accessibilityHint(working.details == nil ? "" : "Shows what it thinks")
        .accessibilityIdentifier("working")
    }

    private func time(since start: Date?) -> Text {
        guard let start else { return Text(verbatim: "") }
        return Text(", \(Text(start, style: .timer))").foregroundStyle(.secondary)
    }

    private func more(_ outline: String) -> some View {
        Button { showsWork = true } label: {
            HStack(spacing: 5) {
                Text(outline).multilineTextAlignment(.leading)
                Image(systemName: "chevron.forward").font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(minHeight: conversation.working == nil ? 44 : 32, alignment: .leading)
            .contentShape(.rect.inset(by: -6))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("work")
        .popover(isPresented: $showsWork) {
            WorkPanel(part: .todos).environment(conversation)
        }
    }

    private var stop: some View {
        Button {
            isStopping = true
            Task {
                await conversation.pending.stop()
                isStopping = false
            }
        } label: {
            Label(isStopping ? "Stopping…" : "Stop", systemImage: "stop.fill")
                .labelStyle(.titleAndIcon)
                .font(.callout.weight(.semibold))
                .imageScale(.small)
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(.fill.tertiary, in: .capsule)
                .contentShape(.rect.inset(by: -4))
                .lightsUp(in: .capsule)
        }
        .buttonStyle(.plain)
        .disabled(isStopping)
        .accessibilityIdentifier("stop-run")
    }
}

extension TimelineEngine.Working {
    /// Without the dots: the running time says that it goes on.
    var words: String {
        guard let label else { return "Working" }
        return label.trimmingCharacters(in: CharacterSet(charactersIn: "….").union(.whitespaces))
    }
}
