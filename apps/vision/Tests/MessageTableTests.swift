import SwiftUI
import Testing
import UIKit

@testable import BBVision

/// How a table is laid out in a window, by where its words are drawn.
@MainActor
struct MessageTableTests {
    private func model() -> AppModel {
        AppModel(
            defaults: UserDefaults(suiteName: "MessageTableTests")!,
            credentials: CredentialStore(service: "MessageTableTests"))
    }

    /// Where each cell with words is, from top to bottom.
    private func drawn(
        _ source: String, width: Double = 362, text size: DynamicTypeSize = .large
    ) async throws -> [CGRect] {
        let staged = try StagedWindow(size: CGSize(width: width, height: 1600))
        var column = ThreadColumn(in: width)
        (column.width, column.lead, column.trail) = (width, 0, 0)
        let host = UIHostingController(
            rootView: ScrollView {
                MessageTextView(text: MessageText(source)).frame(width: width)
            }
            .environment(model()).environment(\.threadColumn, column).dynamicTypeSize(size))
        host.safeAreaRegions = []
        staged.window.rootViewController = host
        staged.window.isHidden = false
        func frames() -> [CGRect] {
            var frames: [CGRect] = []
            func look(_ layer: CALayer) {
                if layer.contents != nil, layer.bounds.height > 6 {
                    frames.append(layer.convert(layer.bounds, to: staged.window.layer))
                }
                (layer.sublayers ?? []).forEach(look)
            }
            look(staged.window.layer)
            return frames
        }
        #expect(await soon { !frames().isEmpty })
        await rest { frames() }
        return frames().sorted { ($0.minY, $0.minX) < ($1.minY, $1.minX) }
    }

    private func overlaps(_ frames: [CGRect]) -> Int {
        frames.enumerated().reduce(0) { count, one in
            count + frames[(one.offset + 1)...].count {
                // Apple Vision Pro draws a link by itself, over the words of its cell. Only
                // that cell begins a point further out.
                if one.element.minX < 0, $0.minX < 0 { return false }
                let shared = one.element.intersection($0)
                return !shared.isNull && shared.height > 4 && shared.width > 4
            }
        }
    }

    /// A link among words in a column that has to wrap made its row as high as one line.
    @Test(arguments: [
        ("a gate that nobody has opened in years, probably for [the path to the old water mill](https://example.com/mill)", 362.0),
        ("a gate that nobody has opened in years, probably for [the path to the old water mill](https://example.com/mill)", 760),
        ("a gate that nobody has opened in years, probably for the path that leads to the old water mill", 760),
    ])
    func rowsNeverOverlap(cell: String, width: Double) async throws {
        let source = """
            | What (of the garden) | Share (100 % is one bed) |
            | --- | --- |
            | Roses | about 170% |
            | \(cell) | about 130% |
            | Beans | about 60% |
            """
        for size in [DynamicTypeSize.large, .accessibility1] {
            let frames = try await drawn(source, width: width, text: size)
            #expect(frames.count >= 8)
            #expect(overlaps(frames) == 0, "at \(size): \(frames)")
        }
    }
}
