import SwiftUI

/// What another app has the person send. It's told of that, unless they went on to something else.
@MainActor
final class AwaitedCall {
    private(set) var call: LinkCall?
    /// Nil for a new one.
    private(set) var threadID: String?
    private var composer: Composer?

    func wait(for call: LinkCall, in composer: Composer, then leave: @escaping (URL?) -> Void) {
        forget()
        (self.call, self.composer, threadID) = (call, composer, composer.place.thread?.threadID)
        composer.watch = SendWatch { [weak self] thread in
            self?.forget()
            leave(call.succeeded(with: thread.threadID))
        }
    }

    func forget() {
        composer?.watch = nil
        (call, composer, threadID) = (nil, nil, nil)
    }
}

/// Does what another app asked for by a link, and goes back to it once that's done.
struct AnswersCalls: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let shell: WebShell?
    let awaited: AwaitedCall
    let open: (AppModel.Link) -> Void

    private struct Occasion: Equatable {
        let shell: ObjectIdentifier?
        let hasServer: Bool
        let call: LinkCall?
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: occasion, initial: true) { take() }
            .onChange(of: places.page == nil) { _, isClosed in
                guard isClosed, let call = awaited.call, awaited.threadID == nil else { return }
                awaited.forget()
                leave(for: call.cancelled, hasActed: true)
            }
            .onChange(of: places.thread?.threadID) { _, id in
                // Whoever looks at something else isn't taken away from it later.
                if let thread = awaited.threadID, thread != id { awaited.forget() }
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
        switch call.deed {
        case .failure(let problem):
            leave(for: call.failed(problem))
        case .success(.open(let link)):
            open(link)
            leave(for: call.succeeded(with: nil))
        case .success(.newThread(let text, let project)):
            wait(for: call, writing: text, in: shell.composer(at: .newThread)) {
                if let project { places.begin(in: project, with: shell) } else { places.page = "/" }
            }
        case .success(.reply(let text, let id)):
            let thread = ThreadReference(
                profileID: shell.profile.id, threadID: id,
                projectID: model.board.anyThread(id)?.projectID)
            wait(for: call, writing: text, in: shell.composer(at: .thread(thread))) {
                open(.page(path: thread.path))
            }
        }
    }

    private func wait(
        for call: LinkCall, writing text: String?, in composer: Composer, open: () -> Void
    ) {
        // The box is emptied once that's done, and the words would go with it.
        guard !composer.isStarting, !composer.isBooking else { return leave(for: call.failed(.busy)) }
        open()
        // The same link may come twice, and what was there stays.
        if let text, !composer.message.words.contains(text) { composer.suggest(text) }
        composer.expectWriting()
        awaited.wait(for: call, in: composer) { leave(for: $0, hasActed: true) }
    }

    private func leave(for url: URL?, hasActed: Bool = false) {
        guard let url else { return }
        guard LinkCall.asks(before: url, hasActed: hasActed) else { return UIApplication.shared.open(url) }
        Task {
            // A sheet the link has just closed would take the question along.
            try? await Task.sleep(for: .milliseconds(600))
            Question.ask("Open “\(url.scheme ?? "")”?", agree: "Open") { UIApplication.shared.open(url) }
        }
    }
}
