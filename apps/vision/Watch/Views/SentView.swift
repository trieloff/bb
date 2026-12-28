import SwiftUI

/// What was just answered, and the way back while there is one. Then the next card
/// comes by itself.
struct SentView: View {
    @Environment(WristDesk.self) private var desk
    let sent: WristDesk.Sent

    var body: some View {
        NavigationStack {
            ScrollView {
                WristCard(water: sent.water) {
                    VStack(spacing: 4) {
                        Text(sent.title).wristFont(.question)
                        if let words = sent.words {
                            Text(words).wristFont(.body).lineLimit(4)
                        }
                        if let next = sent.next {
                            Text("\(next) is next").wristFont(.small)
                                .foregroundStyle(Shade.softWords)
                        }
                    }
                }
            }
            .defaultScrollAnchor(.center, for: .alignment)
            .containerBackground(Shade.going.dark.gradient.opacity(0.25), for: .navigation)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    PlaceSign(symbol: "checkmark", shade: .going, spoken: "Sent")
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Spacer()
                    Button {
                        Task { await desk.undo() }
                    } label: {
                        Text("Undo").wristFont(.body)
                    }
                    .controlSize(.large)
                    .accessibilityIdentifier("undo-answer")
                    Spacer()
                }
            }
        }
        .background(.black)
        .onAppear { AccessibilityNotification.Announcement("\(sent.title). Undo?").post() }
    }
}
