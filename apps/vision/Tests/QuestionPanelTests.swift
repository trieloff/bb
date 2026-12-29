import SwiftUI
import Testing

@testable import BBVision

@MainActor
struct QuestionPanelTests {
    private let model = AppModel(
        defaults: UserDefaults(suiteName: "QuestionPanelTests")!,
        credentials: CredentialStore(service: "QuestionPanelTests"))

    private func entry() throws -> Attention.Entry {
        let answer = """
            {"entries":[{"id":"a","kind":"question","threadId":"t","projectId":"p","title":"Lamps",
              "since":1000,"text":"Is the list right?",
              "contextImages":[{"image":"/lamps/list.jpg","size":{"width":1280,"height":720}}],
              "options":[{"value":"Yes","label":"Yes"}],"multiSelect":false,"allowsText":true,
              "waiting":0,"source":{"type":"card","itemId":"q0"}}],
             "held":[],"coordinators":{"total":1,"working":0}}
            """
        let queue = try JSONDecoder().decode(Attention.self, from: Data(answer.utf8))
        return try #require(queue.entries.first)
    }

    /// Its height went to and fro by a part of a pixel, and the app hung.
    @Test func findsItsHeightWithAPicture() async throws {
        let entry = try entry()
        let server = ServerProfile(
            id: "p", label: "P", serverURL: URL(string: "http://localhost:9")!, mode: .direct)
        let shell = WebShell(
            profile: server, path: "/threads/t", model: model, style: PageStyle(usesGlass: false))
        let staged = try StagedWindow(size: CGSize(width: 760, height: 1000))
        var height = 0.0
        let panel = InboxPanel(shell: shell, entries: [entry], entry: entry)
            .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
            .frame(maxHeight: .infinity, alignment: .bottom)
            .environment(model)
        staged.window.rootViewController = UIHostingController(rootView: panel)
        staged.window.isHidden = false
        for step in 0..<15 {
            shell.room = 500 + Double(step) * 33.7
            try await Task.sleep(for: .milliseconds(60))
        }
        #expect(await soon { height > 200 })
    }
}
