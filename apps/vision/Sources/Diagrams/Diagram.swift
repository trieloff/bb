import CoreGraphics
import Foundation

/// A diagram as the plugin `fmc` lays it out: shapes and texts to paint one after the other, and
/// the parts of it that a note can be about. What the app doesn't know in it is left out.
struct Diagram: Equatable, Sendable {
    let title: String
    /// What of its plane there is to see.
    let box: CGRect
    let shapes: [Shape]
    let parts: [Part]
    /// What a note on all of it is about.
    let whole: String
    let problems: [String]

    /// Something to pick: a node, a line or a frame around others.
    struct Part: Equatable, Sendable {
        enum Kind: String, Sendable { case node, line, frame, other }

        let kind: Kind
        /// What it's called, such as "agent “Reservation desk”".
        let on: String
        /// Its name in the source, if it has one.
        let id: String?
        let box: CGRect
        /// Where a line goes; none for anything else.
        let points: [CGPoint]
    }

    struct Shape: Equatable, Sendable {
        /// A path never changes once it is read, but Core Graphics does not say so.
        enum Form: Equatable, @unchecked Sendable {
            case path(CGPath, Stroke?)
            case text(Text)
        }

        struct Stroke: Equatable, Sendable {
            let role: Role
            let width: Double
            let dash: [CGFloat]
        }

        struct Text: Equatable, Sendable {
            struct Run: Equatable, Sendable, Decodable {
                let text: String
                let code: Bool
            }

            /// Where the first line stands: in its middle, or at one of its ends.
            let place: CGPoint
            let size: Double
            let weight: Int
            /// How much of a line is before that place, from 0 to 1.
            let anchor: Double
            /// In degrees around that place.
            let turn: Double
            /// From one line to the next.
            let lead: Double
            let lines: [[Run]]
            let halo: Role?
        }

        let form: Form
        let fill: Role?
        /// The one of `parts` it belongs to.
        let part: Int?
    }

    /// What something is painted in. The app has the colours.
    enum Role: Hashable, Sendable {
        enum Hue: String, Sendable, CaseIterable { case yellow, green, cyan, blue, pink, gray }
        case ink, paper, area, deepArea
        case tint(Hue), name(Hue)

        init?(_ word: String) {
            switch word {
            case "ink": self = .ink
            case "paper": self = .paper
            case "area": self = .area
            case "area2": self = .deepArea
            default:
                let parts = word.split(separator: "-", maxSplits: 1)
                guard parts.count == 2, let hue = Hue(rawValue: String(parts[1])) else { return nil }
                switch parts[0] {
                case "tint": self = .tint(hue)
                case "name": self = .name(hue)
                default: return nil
                }
            }
        }
    }
}

// MARK: - The plugin's answer

extension Diagram: Decodable {
    private enum Key: CodingKey { case title, box, shapes, parts, whole, problems }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        title = try values.decode(String.self, forKey: .title)
        box = try CGRect(numbers: values.decode([Double].self, forKey: .box))
        guard box.width > 0, box.height > 0 else {
            throw DecodingError.dataCorruptedError(forKey: .box, in: values, debugDescription: "Nothing to see")
        }
        shapes = try values.decode(KnownElements<Shape>.self, forKey: .shapes).elements
        // Shapes name them by their place, so none is left out.
        parts = try values.decode([Part].self, forKey: .parts)
        whole = try values.decodeIfPresent(String.self, forKey: .whole) ?? "the whole diagram"
        problems = try values.decodeIfPresent([String].self, forKey: .problems) ?? []
    }
}

extension Diagram.Part: Decodable {
    private enum Key: CodingKey { case kind, on, id, box, points }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        kind = Kind(rawValue: try values.decode(String.self, forKey: .kind)) ?? .other
        on = try values.decode(String.self, forKey: .on)
        id = try values.decodeIfPresent(String.self, forKey: .id)
        box = try CGRect(numbers: values.decode([Double].self, forKey: .box))
        points = (try values.decodeIfPresent([[Double]].self, forKey: .points) ?? [])
            .compactMap { $0.count == 2 ? CGPoint(x: $0[0], y: $0[1]) : nil }
    }
}

extension Diagram.Shape: Decodable {
    private enum Key: CodingKey {
        case kind, x, y, w, h, r, d, fill, stroke, width, dash, part
        case size, weight, anchor, turn, lead, lines, halo
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        func number(_ key: Key) throws -> Double { try values.decode(Double.self, forKey: key) }
        func role(_ key: Key) throws -> Diagram.Role? {
            try values.decodeIfPresent(String.self, forKey: key).flatMap(Diagram.Role.init)
        }
        part = try values.decodeIfPresent(Int.self, forKey: .part)
        fill = try role(.fill)
        let path: CGPath
        switch try values.decode(String.self, forKey: .kind) {
        case "rect":
            let place = try CGRect(x: number(.x), y: number(.y), width: number(.w), height: number(.h))
            let round = min(try number(.r), place.width / 2, place.height / 2)
            path = CGPath(roundedRect: place, cornerWidth: max(0, round), cornerHeight: max(0, round), transform: nil)
        case "circle":
            let round = try number(.r)
            path = try CGPath(
                ellipseIn: CGRect(x: number(.x) - round, y: number(.y) - round, width: 2 * round, height: 2 * round),
                transform: nil)
        case "path": path = try DiagramPath.read(try values.decode(String.self, forKey: .d))
        case "text":
            form = .text(
                Text(
                    place: try CGPoint(x: number(.x), y: number(.y)), size: try number(.size),
                    weight: try values.decode(Int.self, forKey: .weight),
                    anchor: ["middle": 0.5, "end": 1][try values.decode(String.self, forKey: .anchor)] ?? 0,
                    turn: try number(.turn), lead: try number(.lead),
                    lines: try values.decode([[Text.Run]].self, forKey: .lines), halo: try role(.halo)))
            return
        default:
            throw DecodingError.dataCorruptedError(forKey: .kind, in: values, debugDescription: "A new kind")
        }
        let width = try values.decodeIfPresent(Double.self, forKey: .width) ?? 1
        let dash = try values.decodeIfPresent([Double].self, forKey: .dash) ?? []
        form = .path(
            path,
            try role(.stroke).map {
                Stroke(role: $0, width: width, dash: dash.allSatisfy { $0 > 0 } ? dash.map { CGFloat($0) } : [])
            })
    }
}

extension CGRect {
    fileprivate init(numbers: [Double]) throws {
        guard numbers.count == 4, numbers.allSatisfy(\.isFinite) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "No box"))
        }
        self.init(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
    }
}

// MARK: - What a finger finds

extension Diagram {
    /// The part at a place: the smallest node there, else the nearest line or node within reach,
    /// else the innermost frame around it.
    func part(at point: CGPoint, reach: Double) -> Int? {
        func smallest(_ kinds: Set<Part.Kind>) -> Int? {
            parts.indices.filter { kinds.contains(parts[$0].kind) && parts[$0].box.contains(point) }
                .min { parts[$0].box.area < parts[$1].box.area }
        }
        if let node = smallest([.node, .other]) { return node }
        let near = parts.indices.compactMap { index -> (index: Int, distance: Double)? in
            let part = parts[index]
            let distance =
                switch part.kind {
                case .line: point.distance(toLine: part.points)
                case .node, .other: point.distance(to: part.box)
                case .frame: Double.infinity
                }
            return distance <= reach ? (index, distance) : nil
        }
        return near.min { $0.distance < $1.distance }?.index ?? smallest([.frame])
    }

    /// What lights up with a part: a line that's read and written both ways is two with one name.
    func together(with index: Int) -> [Int] {
        guard parts[index].kind == .line else { return [index] }
        return parts.indices.filter { parts[$0].kind == .line && parts[$0].on == parts[index].on }
    }
}

extension CGRect {
    fileprivate var area: Double { width * height }
}

extension CGPoint {
    fileprivate func distance(to box: CGRect) -> Double {
        hypot(max(box.minX - x, 0, x - box.maxX), max(box.minY - y, 0, y - box.maxY))
    }

    func distance(toLine points: [CGPoint]) -> Double {
        guard let first = points.first else { return .infinity }
        guard points.count > 1 else { return hypot(x - first.x, y - first.y) }
        return zip(points, points.dropFirst()).map { start, end in
            let (across, down) = (end.x - start.x, end.y - start.y)
            let length = across * across + down * down
            let share = length > 0 ? min(1, max(0, ((x - start.x) * across + (y - start.y) * down) / length)) : 0
            return hypot(x - start.x - share * across, y - start.y - share * down)
        }.min() ?? .infinity
    }
}

extension [CGPoint] {
    /// Halfway along a line.
    var middle: CGPoint? {
        let lengths = zip(self, dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
        var left = lengths.reduce(0, +) / 2
        for (index, length) in lengths.enumerated() {
            if left <= length, length > 0 {
                let (start, end, share) = (self[index], self[index + 1], left / length)
                return CGPoint(x: start.x + (end.x - start.x) * share, y: start.y + (end.y - start.y) * share)
            }
            left -= length
        }
        return first
    }
}
