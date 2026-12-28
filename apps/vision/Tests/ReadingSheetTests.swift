import SwiftUI
import Testing
import UIKit

@testable import BBVision

/// A plan to read by itself. On a Mac a sheet gets nothing of what's around the view that
/// opens it, so here it stands alone as well.
@MainActor
struct ReadingSheetTests {
    @Test(arguments: [
        "Build the lamp shop, then see `thr_lamps00001`.",
        "Like this:\n\n![The shop](/demo/pictures/home-light.png)",
        "```inline-vis\n<p>The shop</p>\n```",
        "| A | B |\n| - | - |\n| 1 | 2 |",
    ])
    func needsNothingAroundIt(plan: String) async throws {
        let model = AppModel(
            defaults: UserDefaults(suiteName: "ReadingSheetTests")!,
            credentials: CredentialStore(service: "ReadingSheetTests"))
        let profile = ServerProfile(
            id: "p", label: "P", serverURL: URL(string: "http://127.0.0.1:9")!, mode: .direct)
        let conversation = Conversation(
            threadID: "thr_lamps00001", projectID: nil, session: model.session(for: profile))
        let staged = try StagedWindow(size: CGSize(width: 400, height: 700))
        staged.window.rootViewController = UIHostingController(
            rootView: ReadingSheet(
                title: "Plan", text: MessageText(plan), model: model, conversation: conversation))
        staged.window.isHidden = false
        try await Task.sleep(for: .milliseconds(500))
        #expect(staged.window.rootViewController?.view.window != nil)
    }
}
