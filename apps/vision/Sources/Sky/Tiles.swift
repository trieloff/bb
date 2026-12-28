import CoreGraphics

/// Where the pictures of an open header go: one large, the others in thirds of its
/// width, with hairlines between them.
enum Tiles {
    static let gap = 2.0
    static let most = 6

    /// How high they'd like to be. With less they're as wide, and lower.
    static func height(_ count: Int, width: Double) -> Double {
        let third = (width - 2 * gap) / 3
        return switch count {
        case ...0: width * 0.74
        case 1: width * 0.72
        case 2, 3: 2 * third + gap
        default: width
        }
    }

    static func frames(_ count: Int, in size: CGSize) -> [CGRect] {
        let count = min(count, most)
        guard size.width > size.height * flat, count > 2 else { return mosaic(count, in: size) }
        // Where it's much wider than high, a large one and rows of others beside it.
        let large = CGRect(x: 0, y: 0, width: (size.width * 0.4).rounded(), height: size.height)
        let far = large.maxX + gap
        let rest = count - 1
        let rows = rest < 4 ? [rest] : [rest / 2, rest - rest / 2]
        let height = (size.height - gap * Double(rows.count - 1)) / Double(rows.count)
        return [large]
            + rows.enumerated().flatMap { row, columns in
                let width = (size.width - far - gap * Double(columns - 1)) / Double(columns)
                return (0..<columns).map {
                    CGRect(
                        x: far + Double($0) * (width + gap), y: Double(row) * (height + gap),
                        width: width, height: height)
                }
            }
    }

    private static let flat = 1.9

    private static func mosaic(_ count: Int, in size: CGSize) -> [CGRect] {
        let column = (size.width - 2 * gap) / 3
        let rows = count > 3 ? 3.0 : 2
        let row = (size.height - (rows - 1) * gap) / rows
        let (far, below) = (2 * (column + gap), 2 * (row + gap))
        let (wide, tall) = (2 * column + gap, 2 * row + gap)
        func frame(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> CGRect {
            CGRect(x: x, y: y, width: width, height: height)
        }
        let first = frame(0, 0, wide, tall)
        let beside = [frame(far, 0, column, row), frame(far, row + gap, column, row)]
        switch count {
        case ...0: return []
        case 1: return [CGRect(origin: .zero, size: size)]
        case 2: return [first, frame(far, 0, column, tall)]
        case 3: return [first] + beside
        case 4: return [first] + beside + [frame(0, below, size.width, row)]
        case 5: return [first] + beside + [frame(0, below, wide, row), frame(far, below, column, row)]
        default:
            return [first] + beside
                + (0..<3).map { frame(Double($0) * (column + gap), below, column, row) }
        }
    }
}
