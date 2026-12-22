import CoreGraphics
import Testing

@testable import BBVision

struct FoldTests {
    private let open = CGSize(width: 951, height: 669)
    private let upright = CGSize(width: 669, height: 951)

    @Test func tellsABookFromALaptop() {
        let book = Fold(
            region: CGRect(x: 455, y: 0, width: 40, height: 669), isActive: true, within: open)
        #expect(book?.direction == .upright)
        let laptop = Fold(
            region: CGRect(x: 0, y: 455, width: 669, height: 40), isActive: true, within: upright)
        #expect(laptop?.direction == .across)
        #expect(laptop?.frame.minY == 455)
    }

    @Test func leavesAFlatOrUndividedViewWhole() {
        #expect(
            Fold(region: CGRect(x: 475, y: 0, width: 0, height: 669), isActive: false, within: open)
                == nil)
        // Beside the fold, as the page is while the list has the other side.
        #expect(
            Fold(
                region: CGRect(x: -40, y: 0, width: 40, height: 669), isActive: true,
                within: CGSize(width: 455, height: 669)) == nil)
    }
}
