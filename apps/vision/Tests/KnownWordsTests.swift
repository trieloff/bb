import Foundation
import Testing

@testable import BBVision

struct KnownWordsTests {
    private let words = KnownWords(["cdp", "worktree"])

    private func refuses(_ new: String, for old: String, in text: String, selected: NSRange? = nil) -> Bool {
        let text = text as NSString
        return words.refuses(
            new, for: text.range(of: old), in: text,
            selected: selected ?? NSRange(location: text.length, length: 0))
    }

    @Test func keepsKnownWordsFromBeingCorrected() {
        #expect(refuses("cup", for: "cdp", in: "use cdp"))
        #expect(refuses("cup ", for: "cdp", in: "use cdp"))
        #expect(refuses("Cup", for: "CDP", in: "use CDP"))
        #expect(refuses("corktree", for: "worktree", in: "a worktree"))
    }

    @Test func leavesOtherChangesAlone() {
        #expect(!refuses("the", for: "teh", in: "teh"))
        // Its capitals may change, and it can be deleted.
        #expect(!refuses("CDP", for: "cdp", in: "use cdp"))
        #expect(!refuses("", for: "cdp", in: "use cdp"))
        #expect(!refuses(" ", for: "", in: "use cdp"))
    }

    @Test func letsThePersonWriteOverAKnownWord() {
        #expect(!refuses("cup", for: "cdp", in: "use cdp", selected: NSRange(location: 4, length: 3)))
    }

    @Test func findsTheWordThatWasCorrected() throws {
        let lost = try #require(words.lost(from: "use cdp now", to: "use cup now"))
        #expect(lost.word == "cdp")
        #expect(lost.range == NSRange(location: 4, length: 3))
        let split = try #require(words.lost(from: "a worktree ", to: "a work tree "))
        #expect(split.word == "worktree")
        #expect(split.range == NSRange(location: 2, length: 9))
        // The space that came with it stays.
        #expect(words.lost(from: "cdp", to: "cup ")?.range == NSRange(location: 0, length: 3))
        // Behind characters that take two places.
        #expect(words.lost(from: "🙂 cdp ", to: "🙂 cup ")?.range == NSRange(location: 3, length: 3))
    }

    @Test func findsNothingInOtherChanges() {
        #expect(words.lost(from: "teh ", to: "the ") == nil)
        #expect(words.lost(from: "cdp", to: "cdp ") == nil)
        #expect(words.lost(from: "cdp ", to: "CDP ") == nil)
        #expect(words.lost(from: "use cdp ", to: "use ") == nil)
        #expect(words.lost(from: "cdp", to: "cdp") == nil)
    }
}
