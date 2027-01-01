import SwiftUI

/// What waits to be sent, at the end of the conversation: one on the other, what the
/// person wrote last on top. It says once why they wait. The arrow sends them anyway,
/// and a touch leads to each of them.
struct WaitingPile: View {
    @Environment(AppModel.self) private var model
    @Environment(Conversation.self) private var conversation
    @Environment(\.messageActions) private var actions
    let messages: [QueuedMessage]
    @State private var isSending = false

    private var pending: Pending { conversation.pending }
    private var top: QueuedMessage { messages.last(where: \.isOwn) ?? messages[messages.count - 1] }
    /// How many edges look out from behind it.
    private var edges: Int { min(messages.count - 1, 2) }

    private static let radius = 20.0
    private static let step = 10.0
    private static let foot = 46.0

    var body: some View {
        AnchoredView { frame in
            Button { actions.queue?(frame()) } label: { card }
                .buttonStyle(.plain)
                .accessibilityHint("Shows all that waits")
                .accessibilityIdentifier("waiting")
        }
        .overlay(alignment: .bottomTrailing) { if messages.contains(where: \.canSend) { arrow } }
        .background(alignment: .top) { behind }
        .padding(.leading, top.isOwn ? 48 : 0)
        .padding(.top, Rhythm.turn + Double(edges) * Self.step)
        .accessibilityElement(children: .contain)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                if let letter = top.notice {
                    LetterName(letter: letter, isOnItsPaper: true)
                    if let words = Excerpt.lines(of: letter.text.source).nonEmpty {
                        Text(model.board.told(words)).learnsNames(in: words)
                    }
                } else {
                    UnsentText(words: top.text ?? top.title)
                }
            }
            .lineLimit(4)
            HStack(spacing: 6) {
                Image(systemName: "text.append").accessibilityHidden(true)
                Text(pending.failure ?? caption)
                    .lineLimit(2)
                    .foregroundStyle(pending.failure == nil ? Shade.softWords : .alarming)
            }
            .font(.subheadline)
            .foregroundStyle(Shade.softWords)
            .frame(minHeight: Self.foot)
            .padding(.trailing, 40)
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(Stationery(letter: top.notice, radius: Self.radius))
        .contentShape(.rect(cornerRadius: Self.radius))
        .lightsUp(in: .rect(cornerRadius: Self.radius))
    }

    private var arrow: some View {
        Button {
            isSending = true
            Task {
                await pending.sendNow(messages)
                isSending = false
            }
        } label: {
            Image(systemName: "arrow.up")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .opacity(isSending ? 0 : 1)
                .overlay { if isSending { ProgressView().tint(.white).controlSize(.small) } }
                .frame(width: 32, height: 32)
                .background(Shade.suggestion, in: .circle)
                .frame(width: Self.foot, height: Self.foot)
                .contentShape(.circle)
                .lightsUp(in: .circle)
        }
        .buttonStyle(.plain)
        .disabled(isSending)
        .padding(.trailing, 2)
        .accessibilityLabel(pending.isRunning ? "Steer now" : "Send now")
        .accessibilityIdentifier("send-waiting")
    }

    /// What shows of the others.
    private var behind: some View {
        let paper = top.notice?.colours(on: model.board)?.letter ?? .paper
        return ZStack(alignment: .top) {
            ForEach(0..<edges, id: \.self) { index in
                UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14)
                    .fill(paper)
                    .opacity(index == 0 ? 0.6 : 0.35)
                    .frame(height: Self.step)
                    .padding(.horizontal, 18 * Double(index + 1))
                    .offset(y: -Self.step * Double(index + 1))
            }
        }
        .accessibilityHidden(true)
    }

    private var caption: String {
        let cause = messages.lazy.compactMap(\.cause).first
        return Self.caption(messages.count, for: cause, else: messages[0].caption() ?? "Queued")
    }

    /// Whom or what they wait for, without the figures the server has for it.
    static func caption(_ count: Int, for cause: String?, else turn: String) -> String {
        guard let cause else { return count == 1 ? turn : "\(count) wait" }
        let reason = cause.replacing(#/\s*\([^()]*\)$/#, with: "")
        let name = reason.firstMatch(of: #/^(.+) is busy$/#)?.output.1
            ?? reason.firstMatch(of: #/^Waits for (.+)$/#)?.output.1
        guard let name else { return count == 1 ? reason : "\(count) wait · \(reason)" }
        return count == 1 ? "Waits for \(name)" : "\(count) wait for \(name)"
    }
}
