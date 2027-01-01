import Testing
import UIKit

@testable import BBVision

/// Who has a texture drawn, and when.
@MainActor
struct DrawingLineTests {
    /// Draws nothing until it's told to.
    @MainActor
    private final class Painter {
        private(set) var begun: [String] = []
        private var open: [String: CheckedContinuation<Void, Never>] = [:]

        func paint(_ name: String) async -> UIImage? {
            begun.append(name)
            await withCheckedContinuation { open[name] = $0 }
            return UIImage()
        }

        func finish(_ name: String) { open.removeValue(forKey: name)?.resume() }
    }

    private let painter = Painter()

    private func ask(
        _ line: DrawingLine, _ name: String, first isFirst: Bool = false, isInView: Bool = true
    ) -> (task: Task<UIImage?, Never>, sight: DrawingLine.Sight) {
        let sight = DrawingLine.Sight(isIn: isInView)
        let task = Task { [painter] in
            await line.draw(name, first: isFirst, for: sight) { await painter.paint(name) }
        }
        return (task, sight)
    }

    @Test func drawsWhatIsInViewFirst() async {
        let line = DrawingLine(most: 2)
        _ = ask(line, "below", isInView: false)
        let scrolled = ask(line, "scrolled to", isInView: false)
        _ = ask(line, "far below", isInView: false)
        _ = ask(line, "tile")
        #expect(await soon { painter.begun.count == 2 })
        #expect(Set(painter.begun) == ["below", "tile"], "Those out of view have all the places")
        _ = ask(line, "second tile")
        _ = ask(line, "behind the thread", first: true)
        #expect(await soon { line.waiting == 4 })

        scrolled.sight.isIn = true
        for (done, next) in [
            ("tile", "behind the thread"), ("behind the thread", "scrolled to"), ("scrolled to", "second tile"),
        ] {
            painter.finish(done)
            #expect(await soon { painter.begun.last == next }, "\(painter.begun)")
        }
        painter.finish("second tile")
        #expect(await soon { line.waiting == 1 })
        #expect(painter.begun.last == "second tile", "The place isn't kept free")
        painter.finish("below")
        #expect(await soon { painter.begun.last == "far below" })
        painter.finish("far below")
    }

    @Test func drawsForAllWhoAskAndForNobodyElse() async {
        let line = DrawingLine(most: 1)
        let one = ask(line, "a")
        let other = ask(line, "a")
        let gone = ask(line, "b")
        let last = ask(line, "c")
        #expect(await soon { painter.begun == ["a"] })
        gone.task.cancel()
        #expect(await gone.task.value == nil)
        one.task.cancel()
        #expect(await one.task.value == nil)
        painter.finish("a")
        #expect(await other.task.value != nil)
        #expect(await soon { painter.begun == ["a", "c"] })
        painter.finish("c")
        #expect(await last.task.value != nil)
    }
}
