import Testing
import UIKit

@testable import BBVision

/// What the message box does on a Mac when it's asked for a correction.
@MainActor
struct WordKeeperTests {
    @Test(arguments: [("cup", "use cdp"), ("cup ", "use cdp "), ("cup.", "use cdp.")])
    func keepsTheWordAndWhatWasTyped(correction: String, text: String) async throws {
        let view = UITextView()
        view.text = "use cdp"
        let keeper = WordKeeper({ KnownWords(["cdp"]) }, isOrdinary: { _ in false })
        keeper.begin(with: view)
        let range = NSRange(location: 4, length: 3)
        view.selectedRange = NSRange(location: 7, length: 0)
        if keeper.allows(correction, in: range, of: view) {
            view.textStorage.replaceCharacters(in: range, with: correction)
            view.selectedRange = NSRange(location: view.textStorage.length, length: 0)
            keeper.changed(view)
        }
        for _ in 0..<1500 where view.text != text { try await Task.sleep(for: .seconds(0.02)) }
        #expect(view.text == text)
        #expect(view.selectedRange == NSRange(location: text.utf16.count, length: 0))
    }
}
