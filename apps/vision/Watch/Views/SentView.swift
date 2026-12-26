import SwiftUI

/// What was just answered, and the way back while there is one. Then the next card
/// comes by itself.
struct SentView: View {
    @Environment(WristDesk.self) private var desk
    let sent: WristDesk.Sent

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 8) {
                    WristCard(pace: sent.pace) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(sent.title).wristFont(.title)
                            if let words = sent.words {
                                Text(words).wristFont(.body).lineLimit(4)
                            }
                            if let next = sent.next {
                                Text("\(next) is next").wristFont(.small)
                                    .foregroundStyle(Shade.softWords)
                            }
                        }
                    }
                    Button {
                        Task { await desk.undo() }
                    } label: {
                        WristLabel(title: "Undo", symbol: "arrow.uturn.backward")
                    }
                    .wristButton()
                    .accessibilityIdentifier("undo-answer")
                }
                .belowWristTitle()
            }
            .wristTitle(
                WristTitle(
                    name: "bb", symbol: AttentionSymbol.calm, shade: .going, spoken: "Sent"))
        }
        .background(.black)
        .onAppear { AccessibilityNotification.Announcement("\(sent.title). Undo?").post() }
    }
}
