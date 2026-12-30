import SwiftUI
import UIKit

/// How far one has gone through the rows below the band.
struct ListProgress: Equatable, Sendable {
    /// Whether the band has become the strip.
    var isPast = false
    /// How many coordinators are above the strip's lower edge.
    var count = 0

    /// At the end, those that belong to nobody are among them.
    func passed(of rows: Int) -> Int { count + (rows > 0 && count == rows ? 1 : 0) }
}

/// Where the rows of a list end. It's asked once when that changes, so that scrolling
/// only has to compare numbers.
@MainActor
@Observable
final class ListRuler {
    @ObservationIgnored fileprivate weak var mark: UIView?
    /// Where the title over the list ends.
    fileprivate(set) var top = 0.0

    struct Ends: Equatable, Sendable {
        var band = Double.infinity
        /// Of each coordinator.
        var rows: [Double] = []
    }

    /// - Parameter sections: how many coordinators each row has, by section, from the one below
    ///   the band on.
    func ends(of sections: [[Int]]) -> Ends? {
        find()
        guard let list, let band, band.section + sections.count < list.numberOfSections,
            let end = list.layoutAttributesForItem(at: band)?.frame.maxY
        else { return nil }
        var ends = Ends(band: end, rows: [])
        for (index, rows) in sections.enumerated() {
            let section = band.section + 1 + index
            // While one selects several, those that share a row have one each.
            let rows = list.isEditing ? rows.flatMap { Array(repeating: 1, count: $0) } : rows
            // Some lists have the heading as a row.
            let first = list.numberOfItems(inSection: section) - rows.count
            guard first == 0 || first == 1 else { return nil }
            for (row, count) in rows.enumerated() {
                let place = IndexPath(item: row + first, section: section)
                guard let frame = list.layoutAttributesForItem(at: place)?.frame else { return nil }
                // Several in one row go by one after the other.
                ends.rows += (1...max(1, count)).map {
                    frame.minY + frame.height * Double($0) / Double(max(1, count))
                }
            }
        }
        return ends
    }

    /// The band's row is only there while it's on show.
    private func find() {
        var view = mark?.superview
        while let next = view, !(next is UICollectionViewCell) { view = next.superview }
        guard let cell = view as? UICollectionViewCell else { return }
        while let next = view, !(next is UICollectionView) { view = next.superview }
        guard let list = view as? UICollectionView, let place = list.indexPath(for: cell) else { return }
        (self.list, band) = (list, place)
    }

    @ObservationIgnored private weak var list: UICollectionView?
    @ObservationIgnored private var band: IndexPath?

    /// Goes behind the band.
    struct Mark: UIViewRepresentable {
        let ruler: ListRuler

        func makeUIView(context: Context) -> UIView {
            let view = UIView()
            view.isUserInteractionEnabled = false
            return view
        }

        func updateUIView(_ view: UIView, context: Context) { ruler.mark = view }
    }
}

/// Leaves a strip of the band at the top of a list while one goes through it.
struct WaterProgress: ViewModifier {
    let pictures: WaterPictures
    let ruler: ListRuler
    let measures: WaterMeasures
    let sides: Sides
    /// Nil while there's no band.
    let sections: [[Int]]?
    /// How many coordinators are above the band.
    let above: Int
    @State private var ends = ListRuler.Ends()
    @State private var length = 0.0
    @State private var progress = ListProgress()
    /// When it last changed, and whether rows go by faster than one could see each fill in.
    @State private var changed = ContinuousClock.now
    @State private var isQuick = false
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    func body(content: Content) -> some View {
        let ends = ends
        let strip = measures.stripHeight
        content
            .onScrollGeometryChange(for: Double.self) { $0.contentSize.height } action: { _, height in
                length = height
            }
            .onScrollGeometryChange(for: Double.self) { $0.contentInsets.top } action: { _, top in
                if ruler.top != top { ruler.top = top }
            }
            .onChange(of: [length, Double(sections?.joined().reduce(0, +) ?? -1), Double(sections?.count ?? 0)]) { measure() }
            .onScrollPhaseChange { _, phase in if phase == .interacting { measure() } }
            .onScrollGeometryChange(for: ListProgress.self) {
                Self.progress($0, ends, strip: strip)
            } action: { _, next in
                let now = ContinuousClock.now
                isQuick = now - changed < .milliseconds(150)
                changed = now
                progress = next
            }
            .overlay(alignment: .top) {
                if sections != nil, progress.isPast {
                    WaterStrip(
                        pictures: pictures, measures: measures, sides: sides, count: count, isQuick: isQuick
                    )
                        .transition(reducesMotion ? .opacity : .identity)
                }
            }
            .animation(reducesMotion ? .default : nil, value: progress.isPast)
    }

    private var count: Int { above + progress.passed(of: ends.rows.count) }

    private func measure() {
        guard let sections, let next = ruler.ends(of: sections), next != ends else { return }
        ends = next
    }

    nonisolated static func progress(
        _ list: ScrollGeometry, _ ends: ListRuler.Ends, strip: Double
    ) -> ListProgress {
        let top = list.contentOffset.y + list.contentInsets.top
        let start = ends.band - strip
        guard top >= start else { return ListProgress() }
        // The last rows never get up to the strip, so on the last stretch the mark comes
        // down to them.
        let bottom = list.contentSize.height + list.contentInsets.bottom - list.containerSize.height
        let last = max(start, bottom + list.contentInsets.top)
        let room = list.containerSize.height - list.contentInsets.top - list.contentInsets.bottom - strip
        let stretch = min(room, last - start)
        let share = stretch > 0 ? max(0, 1 - (last - top) / stretch) : 0
        let mark = top + strip + min(1, share) * room + 14
        return ListProgress(isPast: true, count: ends.rows.partition { $0 > mark })
    }
}

extension [Double] {
    /// How many come before the first for which it's so.
    fileprivate func partition(_ isAfter: (Double) -> Bool) -> Int {
        var (low, high) = (0, count)
        while low < high {
            let middle = (low + high) / 2
            if isAfter(self[middle]) { high = middle } else { low = middle + 1 }
        }
        return low
    }
}
