import CoreGraphics
import Foundation

/// Reads path data as SVG has it, all of it absolute: M, L, H, V, Q, C, A and Z.
enum DiagramPath {
    struct Unreadable: Error {}

    static func read(_ data: String) throws -> CGPath {
        var words = Words(Array(data.utf8))
        let path = CGMutablePath()
        var command: UInt8?
        while let next = words.command() {
            command = next
            guard next == UInt8(ascii: "M") || !path.isEmpty else { throw Unreadable() }
            if next == UInt8(ascii: "Z") {
                path.closeSubpath()
                continue
            }
            // What follows without a letter is the same again, or a line after the first move.
            repeat {
                try add(command ?? next, &words, to: path)
                if command == UInt8(ascii: "M") { command = UInt8(ascii: "L") }
            } while words.hasNumber
        }
        guard words.isAtEnd, !path.isEmpty else { throw Unreadable() }
        return path.copy() ?? path
    }

    private static func add(_ command: UInt8, _ words: inout Words, to path: CGMutablePath) throws {
        func point() throws -> CGPoint { try CGPoint(x: words.number(), y: words.number()) }
        switch command {
        case UInt8(ascii: "M"): path.move(to: try point())
        case UInt8(ascii: "L"): path.addLine(to: try point())
        case UInt8(ascii: "H"): path.addLine(to: CGPoint(x: try words.number(), y: path.currentPoint.y))
        case UInt8(ascii: "V"): path.addLine(to: CGPoint(x: path.currentPoint.x, y: try words.number()))
        case UInt8(ascii: "Q"):
            let control = try point()
            path.addQuadCurve(to: try point(), control: control)
        case UInt8(ascii: "C"):
            let (first, second) = (try point(), try point())
            path.addCurve(to: try point(), control1: first, control2: second)
        case UInt8(ascii: "A"):
            let (across, down, turn) = (try words.number(), try words.number(), try words.number())
            let (isLarge, isForward) = (try words.flag(), try words.flag())
            addArc(
                to: try point(), CGSize(width: abs(across), height: abs(down)), turn * .pi / 180, isLarge,
                isForward, to: path)
        default: throw Unreadable()
        }
    }

    /// SVG names an arc by its ends, and Core Graphics by its middle
    /// (w3.org/TR/SVG2/implnote.html#ArcImplementationNotes).
    private static func addArc(
        to end: CGPoint, _ size: CGSize, _ turn: Double, _ isLarge: Bool, _ isForward: Bool,
        to path: CGMutablePath
    ) {
        let start = path.currentPoint
        guard start != end else { return }
        guard size.width > 0, size.height > 0 else { return path.addLine(to: end) }
        let half = CGPoint(x: (start.x - end.x) / 2, y: (start.y - end.y) / 2)
            .applying(CGAffineTransform(rotationAngle: -turn))
        // Ends that are too far apart make it larger.
        let need = half.x * half.x / (size.width * size.width) + half.y * half.y / (size.height * size.height)
        let grown = max(1, need.squareRoot())
        let (across, down) = (size.width * grown, size.height * grown)
        let share = max(0, 1 / max(need, .leastNonzeroMagnitude) * grown * grown - 1).squareRoot()
        let side = isLarge == isForward ? -share : share
        let middle = CGPoint(x: side * across * half.y / down, y: -side * down * half.x / across)
        func angle(_ point: CGPoint) -> Double {
            atan2((point.y - middle.y) / down, (point.x - middle.x) / across)
        }
        let first = angle(half)
        var length = angle(CGPoint(x: -half.x, y: -half.y)) - first
        if isForward, length < 0 { length += 2 * .pi }
        if !isForward, length > 0 { length -= 2 * .pi }
        let center = middle.applying(CGAffineTransform(rotationAngle: turn))
        let place = CGAffineTransform(
            translationX: center.x + (start.x + end.x) / 2, y: center.y + (start.y + end.y) / 2
        ).rotated(by: turn).scaledBy(x: across, y: down)
        path.addRelativeArc(center: .zero, radius: 1, startAngle: first, delta: length, transform: place)
    }

    private struct Words {
        private let bytes: [UInt8]
        private var place = 0

        init(_ bytes: [UInt8]) { self.bytes = bytes }

        private mutating func skip() {
            while place < bytes.count, bytes[place] <= 0x20 || bytes[place] == UInt8(ascii: ",") { place += 1 }
        }

        var isAtEnd: Bool { place == bytes.count }

        /// Nil at the end, and before anything that's no letter.
        mutating func command() -> UInt8? {
            skip()
            guard place < bytes.count, (0x41...0x5A).contains(bytes[place] & 0xDF) else { return nil }
            place += 1
            return bytes[place - 1]
        }

        var hasNumber: Bool {
            mutating get {
                skip()
                return place < bytes.count && (Self.isDigit(bytes[place]) || "+-.".utf8.contains(bytes[place]))
            }
        }

        mutating func number() throws -> Double {
            skip()
            let start = place
            if place < bytes.count, "+-".utf8.contains(bytes[place]) { place += 1 }
            var hasPoint = false
            while place < bytes.count, Self.isDigit(bytes[place]) || bytes[place] == UInt8(ascii: ".") && !hasPoint {
                if bytes[place] == UInt8(ascii: ".") { hasPoint = true }
                place += 1
            }
            if place + 1 < bytes.count, bytes[place] & 0xDF == UInt8(ascii: "E") {
                let isSigned = "+-".utf8.contains(bytes[place + 1])
                let digits = place + (isSigned ? 2 : 1)
                if digits < bytes.count, Self.isDigit(bytes[digits]) {
                    place = digits
                    while place < bytes.count, Self.isDigit(bytes[place]) { place += 1 }
                }
            }
            guard let number = Double(String(decoding: bytes[start..<place], as: UTF8.self)), number.isFinite
            else { throw Unreadable() }
            return number
        }

        /// One digit, which may have the next right behind it.
        mutating func flag() throws -> Bool {
            skip()
            guard place < bytes.count, bytes[place] == 0x30 || bytes[place] == 0x31 else { throw Unreadable() }
            place += 1
            return bytes[place - 1] == 0x31
        }

        private static func isDigit(_ byte: UInt8) -> Bool { (0x30...0x39).contains(byte) }
    }
}
