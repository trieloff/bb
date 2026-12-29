import XCTest

/// Finds what accessibility can't reach: it looks for nothing beyond the edge of a container.
extension SmokeTests {
    struct Stray: Hashable, CustomStringConvertible {
        let child, container: String
        var description: String { "“\(child)” lies outside of “\(container)”" }
    }

    private static let controls: Set<XCUIElement.ElementType> = [
        .button, .link, .textField, .secureTextField, .textView, .searchField, .switch, .slider,
    ]
    private static let scrolling: Set<XCUIElement.ElementType> = [.scrollView, .collectionView, .table]

    /// The controls in view whose middle is outside of a container they're in.
    func strays() throws -> Set<Stray> {
        let screen = try app.snapshot()
        var strays: Set<Stray> = []
        func look(at element: any XCUIElementSnapshot, in containers: [any XCUIElementSnapshot]) {
            guard element.elementType != .webView else { return }
            let middle = CGPoint(x: element.frame.midX, y: element.frame.midY)
            if Self.controls.contains(element.elementType), element.isEnabled, !element.frame.isEmpty,
                screen.frame.contains(middle)
            {
                // What's scrolled out of view is outside of all around that as well.
                let scrolls = containers.lastIndex {
                    Self.scrolling.contains($0.elementType) && !$0.frame.contains(middle)
                }
                for container in containers.dropFirst(scrolls.map { $0 + 1 } ?? 0)
                where !container.frame.contains(middle) {
                    strays.insert(
                        Stray(
                            child: element.label.isEmpty ? element.identifier : element.label,
                            container: container.identifier.isEmpty ? container.label : container.identifier))
                }
            }
            var inner = containers
            if Self.scrolling.contains(element.elementType) { inner.append(element) }
            if element.elementType == .other, !(element.identifier + element.label).isEmpty { inner.append(element) }
            for child in element.children { look(at: child, in: inner) }
        }
        look(at: screen, in: [])
        return strays
    }

    /// While something changes, a container may be behind for a moment.
    func expectAllInReach(_ message: String, file: StaticString = #filePath, line: UInt = #line) throws {
        var left: Set<Stray> = []
        let isSo = try until(within: 2) {
            left = try strays()
            return left.isEmpty
        }
        XCTAssertTrue(isSo, "\(message): \(left.map(\.description).sorted())", file: file, line: line)
    }
}
