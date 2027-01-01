import SwiftUI

/// The page an agent read or opened, as a link to it shows. Of several it's the first.
struct VisitLook: View {
    @Environment(Conversation.self) private var conversation
    @Environment(\.openURL) private var openURL
    let call: AgentCall
    let look: CallLook.Page
    let scale: Double
    let open: () -> Void

    private var previews: LinkPreviews { conversation.session.links }

    var body: some View {
        let more = look.pages.count - 1
        LookFrame(
            call: call, symbol: CallSign.symbols[look.did == .opened ? "browser" : "web"] ?? "globe",
            title: look.did == .opened ? "Opened" : "Read",
            called: look.did == .opened ? "Opened a page" : "Read a page",
            note: more > 0 ? .init(text: "\(more) more") : nil,
            spoken: spoken, lead: look.pages.first.map { page in { openURL(page.url) } },
            menu: look.pages.map { page in
                (previews.title(of: page.url, or: page.title), { openURL(page.url) })
            },
            open: open
        ) {
            if let page = look.pages.first {
                let height = CallCard.height(scale) - CallCard.bar
                LinkFace(
                    url: page.url, height: height, side: height * 2,
                    call: .init(title: page.title, asked: look.asked))
            }
        }
        .task(id: look.pages.first?.url) {
            guard let page = look.pages.first else { return }
            conversation.note(page.url, of: call)
            await previews.load(page.url, conversation.session)
        }
    }

    private var spoken: String {
        let page = look.pages.first.map { previews.sentence(of: $0.url, or: $0.title) }
        return [page, look.asked].compactMap(\.self).joined(separator: ", ")
    }
}
