import SwiftUI

/// The threads an answer names, low below it.
struct MentionStrip: View {
    @ScaledMetric(relativeTo: .subheadline) private var scale = 1.0
    @Environment(AppModel.self) private var model
    @Environment(\.threadColumn) private var column
    let ids: [String]
    @State private var place = Nearness.far

    private struct Mention: Identifiable { let id: String }

    private static let size = CGSize(width: 250, height: 60)

    private var height: Double { Self.size.height * min(max(scale, 0.9), 1.8) }
    private var width: Double { min(Self.size.width * min(max(scale, 1), 1.4), column.width) }

    var body: some View {
        NearGate(height: height, place: $place) {
            GalleryStrip(items: ids.map(Mention.init), isOneStop: true) { _ in
                width
            } card: { mention in
                MentionCard(id: mention.id).frame(width: width, height: height).modifier(PaperCard())
            }
        }
        .task(id: Need(isNear: place != .far, hasLoaded: model.board.hasLoaded)) {
            if place != .far { model.board.readThreads(ids) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ids.count == 1 ? "1 thread" : "\(ids.count) threads")
        .accessibilityIdentifier("mentions")
    }

    private struct Need: Equatable { let isNear, hasLoaded: Bool }
}

private struct MentionCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let id: String

    private func follow() { if let url = MessageLink.thread(id).url { openURL(url) } }

    var body: some View {
        let thread = model.board.anyThread(id)
        let title = thread?.title ?? (model.board.others.gone.contains(id) ? "A thread that’s gone" : " ")
        Button(action: follow) {
            ThreadLine(thread: thread, title: title)
                .padding(.leading, 12)
                .padding(.trailing, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .edge(ofThread: thread?.id, named: title, corner: GalleryCard.corner)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(thread == nil)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isLink)
        .accessibilityLabel(title)
        .accessibilityValue(thread.map(model.board.standing)?.spoken ?? "")
        .accessibilityIdentifier("mention")
        .speaks(
            SpokenCard(
                label: title, value: thread.map(model.board.standing)?.spoken ?? "", traits: .isLink,
                open: thread == nil ? nil : { follow() }))
    }
}
