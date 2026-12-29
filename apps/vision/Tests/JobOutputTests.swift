import Foundation
import Testing

@testable import BBVision

struct JobOutputTests {
    @Test func leavesOutALineThatWasCutOff() {
        let line = String(repeating: "x", count: Conversation.outputEnd)
        #expect(Conversation.wholeLines(Data("ab\ncd".utf8)) == "ab\ncd")
        #expect(Conversation.wholeLines(Data((line + "\ncd\n").utf8)) == "cd\n")
        // Progress that is written over has no line of its own.
        #expect(Conversation.wholeLines(Data(line.utf8)) == line)
        #expect(Conversation.wholeLines(Data((line + "\n").utf8)) == line + "\n")
    }
}
