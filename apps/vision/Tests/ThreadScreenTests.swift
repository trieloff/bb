import SwiftUI
import Testing
import UIKit

@testable import BBVision

/// How the messages are laid out while one goes from thread to thread.
@MainActor
struct ThreadScreenTests {
    @MainActor
    @Observable
    final class Way {
        var thread: ThreadReference?
    }

    private struct Room: View {
        let shell: WebShell
        let way: Way

        var body: some View {
            ZStack {
                if let thread = way.thread {
                    ThreadScreen(shell: shell, thread: thread, isOnShow: false, cover: nil, look: SkyLook())
                }
            }
        }
    }

    /// Looks at each frame, as an eye would.
    @MainActor
    private final class Eye: NSObject {
        private(set) var widths: [Double] = []
        private let window: UIWindow
        private var link: CADisplayLink?

        init(_ window: UIWindow) {
            self.window = window
            super.init()
            link = CADisplayLink(target: self, selector: #selector(look))
            link?.add(to: .main, forMode: .common)
        }

        func close() { link?.invalidate() }

        @objc private func look() {
            var views: [UIView] = [window]
            while let view = views.popLast() {
                if view.accessibilityIdentifier == ScrollKeeperPlace.column {
                    let width = Double(view.bounds.width)
                    if width != widths.last { widths.append(width) }
                }
                views += view.subviews
            }
        }
    }

    private let model: AppModel
    private let shell: WebShell
    private let way = Way()
    private let staged: StagedWindow

    init() throws {
        model = AppModel(
            defaults: UserDefaults(suiteName: "ThreadScreenTests")!,
            credentials: CredentialStore(service: "ThreadScreenTests"))
        let profile = ServerProfile(
            id: "p", label: "P", serverURL: URL(string: "http://127.0.0.1:9")!, mode: .direct)
        shell = WebShell(profile: profile, path: "/", model: model, style: PageStyle(usesGlass: false))
        staged = try StagedWindow(size: CGSize(width: 700, height: 600))
        staged.window.rootViewController = UIHostingController(
            rootView: Room(shell: shell, way: way).environment(model).environment(AppPlaces()))
        staged.window.isHidden = false
    }

    private func fill(_ id: String) throws -> ThreadReference {
        let thread = ThreadReference(profileID: "p", threadID: id, projectID: nil)
        let rows = (0..<8).map {
            """
            {"kind":"answer","id":"\(id)\($0)","startedAt":1,"text":"\(String(repeating: "The tide is out. ", count: 30))",
             "attachments":{"images":[],"files":[]},"isLive":false,"messageSeq":1,"seqEnd":1}
            """
        }
        let order = (0..<8).map { "\"\(id)\($0)\"" }.joined(separator: ",")
        let json = """
            {"order":[\(order)],"rows":[\(rows.joined(separator: ","))],"working":null,"hasOlder":false,"requests":[]}
            """
        try #require(shell.conversation.of(thread)).show(
            try JSONDecoder().decode(TimelineEngine.Update.self, from: Data(json.utf8)))
        return thread
    }

    /// The words stood in a narrow column that grew for half a second, with each line broken anew.
    @Test func hasItsWidthFromTheFirstFrameHoweverTheThreadComes() async throws {
        let threads = try ["a", "b"].map(fill)
        let eye = Eye(staged.window)
        defer { eye.close() }
        for thread in threads {
            withAnimation(.linear(duration: 0.4)) { way.thread = thread }
            try await Task.sleep(for: .milliseconds(900))
        }
        #expect(eye.widths == [660])
    }
}
