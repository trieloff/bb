import SwiftUI
import Testing

@testable import BBVision

/// How the pills above a message box share its width.
@MainActor
struct ThreadPillsTests {
    @Test func sharesTheWidthEqually() {
        #expect(EqualRow.share(of: 368, for: 4, spacing: 8) == 86)
        #expect(EqualRow.share(of: 368, for: 1, spacing: 8) == 368)
        #expect(EqualRow.share(of: 10, for: 4, spacing: 8) == 0)
    }

    /// With the width up to them, all get what the widest needs.
    @Test(arguments: [(nil, 316.0), (200.0, 200.0)])
    func isAsWideAsItsWidestNeeds(width: Double?, expected: Double) {
        let row = EqualRow {
            ForEach([20.0, 100.0, 60.0], id: \.self) {
                Color.clear.frame(minWidth: 0, idealWidth: $0, maxWidth: .infinity).frame(height: 44)
            }
        }
        let size = UIHostingController(rootView: row.fixedSize(horizontal: width == nil, vertical: true))
            .sizeThatFits(in: CGSize(width: width ?? 1000, height: 1000))
        #expect(size.width == expected && size.height == 44)
    }
}

/// How the pills above the message box share a line.
struct ChipRowTests {
    @Test func cutsTheLongestShort() {
        #expect(ChipRow.widths([90, 200], whole: [false, false], in: 400) == [90, 200])
        #expect(ChipRow.widths([90, 200], whole: [false, false], in: 268) == [90, 170])
        #expect(ChipRow.widths([240, 90, 200], whole: [false, false, false], in: 396) == [145, 90, 145])
        #expect(ChipRow.widths([], whole: [], in: 300).isEmpty)
    }

    @Test func leavesWhatMattersWhole() {
        #expect(ChipRow.widths([208, 225], whole: [true, false], in: 358) == [208, 142])
        // Nothing gets so short that it says nothing.
        #expect(ChipRow.widths([208, 225], whole: [true, false], in: 300) == [208, 100])
        #expect(ChipRow.widths([225, 60], whole: [false, false], in: 100) == [100, 60])
    }
}
