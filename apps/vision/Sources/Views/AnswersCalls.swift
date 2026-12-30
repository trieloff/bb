import SwiftUI

/// Does what another app asked for by a link, and goes back to it once that's done.
struct AnswersCalls: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let shell: WebShell?
    let open: (AppModel.Link) -> Void
    /// What the person has yet to send.
    @State private var waiting: Waiting?

    private struct Waiting {
        let call: LinkCall
        let composer: Composer
        /// Nil for a new one.
        let threadID: String?
    }

    private struct Occasion: Equatable {
        let shell: ObjectIdentifier?
        let hasServer: Bool
        let call: LinkCall?
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: occasion, initial: true) { take() }
            .onChange(of: places.page == nil) { _, isClosed in
                guard isClosed, let waiting, waiting.threadID == nil else { return }
                forget()
                leave(for: waiting.call.cancelled)
            }
            .onChange(of: places.thread?.threadID) { _, id in
                // Whoever looks at something else isn't taken away from it later.
                if let thread = waiting?.threadID, thread != id { forget() }
            }
    }

    private var occasion: Occasion {
        Occasion(
            shell: shell.map { ObjectIdentifier($0) }, hasServer: model.activeProfile != nil,
            call: model.requestedCall)
    }

    private func take() {
        guard let call = model.requestedCall else { return }
        guard let shell else {
            // One that's known has its page in a moment.
            guard model.activeProfile == nil else { return }
            model.requestedCall = nil
            return leave(for: call.failed(.noServer))
        }
        model.requestedCall = nil
        forget()
        switch call.deed {
        case .failure(let problem):
            leave(for: call.failed(problem))
        case .success(.open(let link)):
            open(link)
            leave(for: call.succeeded(with: nil))
        case .success(.newThread(let text, let project)):
            if let project { places.begin(in: project, with: shell) } else { places.page = "/" }
            wait(for: call, writing: text, in: shell.composer(at: .newThread), of: nil)
        case .success(.reply(let text, let id)):
            let thread = ThreadReference(
                profileID: shell.profile.id, threadID: id,
                projectID: model.board.anyThread(id)?.projectID)
            open(.page(path: thread.path))
            wait(for: call, writing: text, in: shell.composer(at: .thread(thread)), of: id)
        }
    }

    private func wait(for call: LinkCall, writing text: String?, in composer: Composer, of id: String?) {
        // The same link may come twice, and what was there stays.
        if let text, !composer.message.words.contains(text) { composer.suggest(text) }
        composer.expectWriting()
        waiting = Waiting(call: call, composer: composer, threadID: id)
        composer.onSent = { thread in
            waiting = nil
            leave(for: call.succeeded(with: thread.threadID))
        }
    }

    private func forget() {
        waiting?.composer.onSent = nil
        waiting = nil
    }

    private func leave(for url: URL?) {
        if let url { UIApplication.shared.open(url) }
    }
}
