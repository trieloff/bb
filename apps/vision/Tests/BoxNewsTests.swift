import SwiftUI
import Testing

@testable import BBVision

/// What the message box says of all that goes on around it, and where.
@MainActor
struct BoxNewsTests {
    private let agents = BoxNews.Subject.agents(count: 3, title: "Check the links", needsYou: false)

    private func notice(isAlert: Bool = false, message: String? = nil) -> BoxNews.Subject {
        .notice(
            .init(
                id: "1", title: "The host is offline", message: message, icon: nil, isAlert: isAlert,
                toggle: nil, isOpen: nil, items: nil, actions: [], dismiss: nil))
    }

    private func names(
        _ subjects: [BoxNews.Subject], isCrowded: Bool = false, isAsking: Bool = false, hasWords: Bool = false
    ) -> (head: String?, signs: [String]) {
        let (head, signs) = BoxNews.arrange(subjects, isCrowded: isCrowded, isAsking: isAsking, hasWords: hasWords)
        return (head?.name, signs.map(\.name))
    }

    /// A second tap would answer the next request, unread.
    @Test func takesNoTapForARequestUntilTheBoxHasGrownForIt() {
        func waits(_ settled: String?, still: Bool = false) -> Bool {
            TapsOnceSettled.waits(for: "b", settled: settled, reducesMotion: still)
        }
        #expect(waits(nil) && waits("a"), "One that's new, or in place of another")
        #expect(!waits("b"))
        #expect(!waits("a", still: true), "Nothing grows with Reduce Motion")
    }

    @Test func givesOnlyOneALineOfItsOwn() {
        let all = names([.cutOff, notice(isAlert: true), .jobs([]), agents])
        #expect(all.head == "pill-connection")
        #expect(all.signs == ["pill-notice", "pill-jobs", "pill-agents"])
        // What only goes on has none, even if there's nothing else.
        let quiet = names([.jobs([]), agents])
        #expect(quiet.head == nil && quiet.signs == ["pill-jobs", "pill-agents"])
    }

    /// One question at a time. Whatever else needs the person keeps its line.
    @Test func stepsBackWhileTheAgentAsks() {
        let entry = Attention.Entry(
            id: "q", kind: .question, threadID: "t", projectID: "p", title: "Harbor", since: .now, text: "Which teal?")
        let waits = BoxNews.Subject.entry(entry, count: 6, hasFailed: false)
        #expect(names([waits, agents]).head == "thread-strip")
        let asked = names([waits, agents], isAsking: true)
        #expect(asked.head == nil && asked.signs == ["thread-strip", "pill-agents"])
        #expect(waits.label == "6")
        for other in [BoxNews.Subject.talk, .cutOff, notice(isAlert: true)] {
            let both = names([waits, other], isAsking: true)
            #expect(both.head == other.name && both.signs == ["thread-strip"])
        }
    }

    @Test func makesRoomForWhatIsWritten() {
        let subjects = [BoxNews.Subject.cutOff, notice(), .jobs([]), agents]
        let empty = names(subjects, isCrowded: true)
        #expect(empty.head == nil)
        #expect(empty.signs == ["pill-connection", "pill-notice", "pill-jobs", "pill-agents"])
        #expect(names(subjects, isCrowded: true, hasWords: true).signs == ["pill-connection"])
        // Where there's room enough, writing changes nothing.
        #expect(names(subjects, hasWords: true).signs == ["pill-notice", "pill-jobs", "pill-agents"])
    }

    /// The box goes on to the next thread as it is. An answer given in the last one isn't to be
    /// taken back there.
    @Test func forgetsWhatWaitedInTheLastThread() {
        func place(_ id: String) -> MessageBox.Place {
            .thread(ThreadReference(profileID: "p", threadID: id, projectID: nil))
        }
        var known = BoxNews.Known()
        known.note(["a", "b"], at: place("one"))
        // Once it's answered it doesn't wait any more.
        known.note(["b"], at: place("one"))
        #expect(known.entries(at: place("one")) == ["a", "b"])
        #expect(known.entries(at: place("two")).isEmpty)
        known.note(["c"], at: place("two"))
        #expect(known.entries(at: place("two")) == ["c"])
        #expect(known.entries(at: place("one")).isEmpty)
    }

    @Test func keepsWhatCannotWaitWhileOneWrites() {
        #expect(names([.talk, agents], isCrowded: true, hasWords: true).head == "pill-talk")
        let alert = notice(isAlert: true, message: "Start it to go on with this thread.")
        #expect(names([.cutOff, alert], isCrowded: true).head == "pill-notice")
    }
}

/// What the pile at the end of a conversation says.
struct WaitingPileTests {
    @Test(arguments: [
        (1, nil, "Next"),
        (3, nil, "3 wait"),
        (1, "Demo Mac is busy (CPU 96% busy)", "Waits for Demo Mac"),
        (2, "Demo Mac is busy (CPU 96% busy)", "2 wait for Demo Mac"),
        (2, "Waits for Demo Mac", "2 wait for Demo Mac"),
        (1, "After bb's update", "After bb's update"),
        (2, "Too many threads (4 of 4)", "2 wait · Too many threads"),
    ])
    func saysWhyTheyWait(count: Int, cause: String?, expected: String) {
        #expect(WaitingPile.caption(count, for: cause, else: "Next") == expected)
    }
}

/// How the pills above the page's message box share a line.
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
