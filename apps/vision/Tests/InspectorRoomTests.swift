import SwiftUI
import Testing
import UIKit

@testable import BBVision

/// A thread stays clear of a Mac's inspector, also when the system doesn't say how much that covers.
@MainActor
struct InspectorRoomTests {
    private let room = InspectorRoom(window: 1000, inspector: 300)

    @Test func addsOnlyWhatIsMissing() {
        #expect(room.missing(at: 1000) == 300)
        #expect(room.missing(at: 700) == 0)
        #expect(room.missing(at: 900) == 200)
        // It's elsewhere for a moment as the window gets smaller.
        #expect(room.missing(at: 1600) == 300)
        #expect(InspectorRoom().missing(at: 1000) == 0)
        #expect(InspectorRoom(window: 1000).missing(at: 1000) == 0)
    }

    /// The words were in the middle of all of the window, with their end under the inspector.
    @Test(arguments: [(0.0, true, 700.0), (300, true, 700), (0, false, 1000)])
    func leavesTheInspectorItsRoom(told: Double, hasInspector: Bool, width: Double) async throws {
        let staged = try StagedWindow(size: CGSize(width: 1000, height: 600))
        var measured = 0.0
        staged.window.rootViewController = UIHostingController(
            rootView: Color.clear
                .onGeometryChange(for: Double.self) { $0.size.width } action: { measured = $0 }
                .modifier(ClearOfInspector())
                .safeAreaPadding(.trailing, told)
                .environment(\.inspectorRoom, hasInspector ? room : nil))
        staged.window.isHidden = false
        for _ in 0..<40 where measured != width { try await Task.sleep(for: .milliseconds(50)) }
        #expect(measured == width)
    }
}
