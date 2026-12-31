import Foundation
import Testing
import UIKit

@testable import BBVision

/// The canvas moves by itself only until somebody moves it.
@MainActor
struct DiagramBoardTests {
    private static let look = DiagramLook(ink: .init(isDark: true), fonts: .current)
    private static let bars = UIEdgeInsets(top: 60, left: 0, bottom: 30, right: 0)
    private static let withKeyboard = UIEdgeInsets(top: 60, left: 0, bottom: 420, right: 0)

    private let staged: StagedWindow
    private let board = DiagramBoard()
    private let scroll: UIScrollView
    private let sheet: UIView

    /// One node far down in a diagram, which the keyboard would cover.
    private static func diagram(_ width: Double = 400, _ height: Double = 700, more: String = "") throws -> Diagram {
        let answer = """
            {"ok":true,"result":{"diagram":{"title":"T","box":[0,0,\(width),\(height)],"shapes":[],"parts":[
             \(more){"kind":"box","on":"box “Till”","id":"till","box":[150,600,60,40],"points":null}],
             "whole":"the whole diagram","problems":[]},"why":""}}
            """
        guard case .drawn(let diagram) = try DiagramStore.read(Data(answer.utf8)) else { throw CocoaError(.coderInvalidValue) }
        return diagram
    }

    init() throws {
        staged = try StagedWindow(size: CGSize(width: 400, height: 800))
        board.frame = staged.window.bounds
        staged.window.addSubview(board)
        staged.window.isHidden = false
        board.show(try Self.diagram(), Self.look)
        board.lay(rest: Self.bars, clear: Self.bars)
        board.layoutIfNeeded()
        scroll = try #require(board.subviews.lazy.compactMap { $0 as? UIScrollView }.first)
        sheet = try #require(board.viewForZooming(in: scroll))
    }

    /// Which of the diagram's points is in the middle.
    private var middle: CGPoint { board.convert(CGPoint(x: board.bounds.midX, y: board.bounds.midY), to: sheet) }

    private func lay(_ rest: UIEdgeInsets, _ clear: UIEdgeInsets) {
        board.lay(rest: rest, clear: clear)
        board.layoutIfNeeded()
    }

    private func light(_ pick: DiagramPick?) {
        board.light(pick, [])
        board.layoutIfNeeded()
    }

    /// Two fingers and then one.
    private func goElsewhere() {
        scroll.zoomScale = 2
        scroll.contentOffset = CGPoint(x: 120, y: 90)
    }

    /// The bar beside the camera of an iPhone Duo goes and comes as one moves around.
    @Test func staysWhereItWasMovedWhileANoteIsOpen() {
        light(.part(0))
        lay(Self.bars, Self.withKeyboard)
        goElsewhere()
        let place = scroll.contentOffset
        for top in [0.0, 60, 0] {
            lay(.init(top: top, left: 0, bottom: 30, right: 0), .init(top: top, left: 0, bottom: 420, right: 0))
            #expect(scroll.contentOffset == place)
        }
        light(nil)
        lay(Self.bars, Self.bars)
        #expect(scroll.contentOffset == place)
        #expect(scroll.zoomScale == 2)
    }

    @Test func bringsAPartIntoViewAndAllBack() {
        let place = scroll.contentOffset
        light(.part(0))
        #expect(scroll.contentOffset == place)
        lay(Self.bars, Self.withKeyboard)
        let part = board.convert(CGRect(x: 150, y: 600, width: 60, height: 40), from: sheet)
        #expect(part.maxY <= 800 - 420)
        light(nil)
        #expect(abs(scroll.contentOffset.y - place.y) < 0.5)
    }

    @Test func stopsUnderAFinger() {
        let scale = scroll.zoomScale
        board.zoom(by: 3)
        (board as any UIScrollViewDelegate).scrollViewWillBeginDragging?(scroll)
        #expect(scroll.zoomScale < scale * 2)
        #expect(abs(scroll.contentSize.width - 400 * scroll.zoomScale) < 0.5)
    }

    @Test func staysInTheNextDiagram() throws {
        goElsewhere()
        light(.part(0))
        goElsewhere()
        let last = middle
        board.show(
            try Self.diagram(900, 1000, more: #"{"kind":"box","on":"box “Shelf”","id":"shelf","box":[1,2,30,20],"points":null},"#),
            Self.look)
        light(.part(1))
        #expect(scroll.zoomScale == 2)
        #expect(hypot(middle.x - last.x, middle.y - last.y) < 1)
    }

    @Test func keepsTheMiddleInAnotherWindow() {
        goElsewhere()
        let last = middle
        for size in [CGSize(width: 800, height: 400), CGSize(width: 400, height: 800)] {
            board.frame.size = size
            board.layoutIfNeeded()
            #expect(scroll.zoomScale == 2)
            #expect(hypot(middle.x - last.x, middle.y - last.y) < 1)
        }
    }
}
