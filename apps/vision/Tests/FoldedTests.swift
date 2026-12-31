import SwiftUI
import Testing
import UIKit

@testable import BBVision

/// What's folded keeps all of its height. If how much of it shows had a say in that, it
/// would fold and unfold without end, and the app hang as a thread opens.
@MainActor
struct FoldedTests {
    private final class Heights {
        var content: [Double] = []
        var shown = 0.0
    }

    private func heights(of lines: Int, once isSo: (Heights) -> Bool) async throws -> Heights {
        let model = AppModel(
            defaults: UserDefaults(suiteName: "FoldedTests")!,
            credentials: CredentialStore(service: "FoldedTests"))
        let profile = ServerProfile(
            id: "p", label: "P", serverURL: URL(string: "http://127.0.0.1:9")!, mode: .direct)
        let conversation = Conversation(
            threadID: "thr_a", projectID: nil, session: model.session(for: profile))
        let text = Array(repeating: "A line of it.", count: lines).joined(separator: "\n")
        let heights = Heights()
        let staged = try StagedWindow(size: CGSize(width: 400, height: 900))
        staged.window.rootViewController = UIHostingController(
            rootView: ScrollView {
                Folded(most: 170) {
                    Text(text).font(.system(size: 16))
                        .onGeometryChange(for: Double.self) { $0.size.height } action: {
                            heights.content.append($0)
                        }
                }
                .onGeometryChange(for: Double.self) { $0.size.height } action: { heights.shown = $0 }
            }
            .environment(conversation))
        staged.window.isHidden = false
        #expect(await soon { isSo(heights) }, "\(heights.content), of which \(heights.shown) shows")
        // It would go on folding and unfolding now.
        try await Task.sleep(for: .milliseconds(400))
        return heights
    }

    @Test(arguments: [12, 16, 40]) func foldsSomethingLong(lines: Int) async throws {
        let heights = try await heights(of: lines) { !$0.content.isEmpty && (170...215).contains($0.shown) }
        #expect(heights.content.count == 1 && heights.content[0] > 170 * 1.25)
        #expect((170...215).contains(heights.shown))
    }

    @Test func leavesSomethingShortAsItIs() async throws {
        let heights = try await heights(of: 9) { $0.content.last == $0.shown }
        #expect(heights.content == [heights.shown])
    }
}
