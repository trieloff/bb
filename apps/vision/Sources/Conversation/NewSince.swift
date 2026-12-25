import SwiftUI

/// Where the person left off, and the sentence that tells most of what
/// happened since.
struct NewSince: View {
    @Environment(Conversation.self) private var conversation
    @Environment(AppModel.self) private var model
    let since: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                line
                TimelineView(.everyMinute) { time in
                    Text("New since \(since.moment(from: time.date))")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Shade.link)
                        .multilineTextAlignment(.center)
                }
                .layoutPriority(1)
                line
            }
            .anchorPreference(key: NewSinceLine.self, value: .bounds) { $0 }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if let news {
                Text(news)
                    .fontWeight(.semibold)
                    .lineSpacing(2)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
                    .accessibilityIdentifier("news")
            }
        }
        .animation(.easeOut(duration: 0.25), value: news)
        .task(id: since) {
            // The thread itself comes first.
            guard headline == nil, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            await NewsWriter.shared.write(place, from: conversation.newAnswers)
        }
        .accessibilityIdentifier("new-since")
    }

    /// The coordinator's status, or what matters most of what the agent said.
    private var news: String? { headline ?? NewsWriter.shared.lines[place] }

    private var headline: String? {
        model.board.decisions?.coordinators[conversation.threadID]?.headline
    }

    private var place: NewsWriter.Place { .init(threadID: conversation.threadID, since: since) }

    private var line: some View { Rectangle().fill(Shade.link.opacity(0.45)).frame(height: 1) }
}

/// Where the line is, for what floats over the messages to keep off it.
struct NewSinceLine: PreferenceKey {
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

extension Conversation {
    /// What the agent said since the person left off.
    var newAnswers: [MessageText] {
        guard let start = entries.firstIndex(where: \.isDivider) else { return [] }
        return entries[start...].compactMap { entry in
            guard case .answer(let answer) = entry.row, !answer.isLive else { return nil }
            return answer.text
        }
    }
}
