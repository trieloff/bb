import SwiftUI

/// Where a partly closed iPhone Duo folds a view in two. The system names the
/// region only while the device is folded, so a flat display has none.
struct Fold: Equatable, Sendable {
    enum Direction: Sendable {
        /// Held like a book, with a side to the left and one to the right.
        case upright
        /// Standing like a laptop, one half upright and the other flat.
        case across
    }

    /// The part to keep clear, in the coordinates of the view it divides.
    let frame: CGRect
    let direction: Direction

    init?(region: CGRect, isActive: Bool, within size: CGSize) {
        guard isActive else { return nil }
        direction = region.height > region.width ? .upright : .across
        let bounds = CGRect(origin: .zero, size: size)
        frame = region.intersection(bounds)
        // A fold along the view's own edge leaves it whole.
        let isInside =
            direction == .upright
            ? region.minX > 1 && region.maxX < size.width - 1
            : region.minY > 1 && region.maxY < size.height - 1
        guard isInside else { return nil }
    }

    /// The fold through the view `proxy` measures.
    static func dividing(_ proxy: GeometryProxy) -> Fold? {
        #if os(iOS)
            #if DEBUG
                if let fold = pretended(proxy) { return fold }
            #endif
            if #available(iOS 27.1, *) {
                return proxy.reservedRegions(kind: .division, layoutDirectionBehavior: .fixed)
                    .lazy.compactMap {
                        Fold(region: $0.frame, isActive: $0.isActive, within: proxy.size)
                    }.first
            }
        #endif
        return nil
    }

    /// Whether an iPad stands in for an iPhone Duo, whose tabs aren't in its list.
    static var isPretended: Bool {
        #if DEBUG
            UserDefaults.standard.double(forKey: "pretendFold") > 0
        #else
            false
        #endif
    }

    #if os(iOS) && DEBUG
        /// A fold across the window at the height `-pretendFold` names. No
        /// script or test can close a simulated iPhone Duo halfway.
        private static func pretended(_ proxy: GeometryProxy) -> Fold? {
            let middle = UserDefaults.standard.double(forKey: "pretendFold")
            guard middle > 0 else { return nil }
            let origin = proxy.frame(in: .global).origin
            let region = CGRect(x: 0, y: middle - 20 - origin.y, width: proxy.size.width, height: 40)
            return Fold(region: region, isActive: true, within: proxy.size)
        }
    #endif
}

extension View {
    /// Follows the fold through this view, nil while the display is flat.
    func onFoldChange(_ action: @escaping (Fold?) -> Void) -> some View {
        background {
            // A keyboard ends the view near the fold, which still divides it.
            Color.clear
                .onGeometryChange(for: Fold?.self, of: Fold.dividing, action: action)
                .ignoresSafeArea(.keyboard)
        }
    }
}
