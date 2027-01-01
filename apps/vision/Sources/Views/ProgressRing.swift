import SwiftUI

/// The ring in the size of a sign among words, whose font it follows.
struct ProgressRing: View {
    let sign: ProgressSign

    var body: some View {
        // Takes as much room as any round sign does.
        Image(systemName: "circle.fill").hidden().overlay {
            GeometryReader { place in
                let side = min(place.size.width, place.size.height)
                ZStack {
                    RingParts(parts: sign.parts(), width: side * 0.16)
                    if let symbol = sign.symbol {
                        Image(systemName: symbol).resizable().scaledToFit()
                            .frame(width: side * 0.42, height: side * 0.42)
                    }
                }
                .frame(width: place.size.width, height: place.size.height)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The ring alone, as large as there's room for.
struct RingParts: View {
    let parts: [ProgressSign.Part]
    let width: Double

    var body: some View {
        ZStack {
            Circle().stroke(Shade.words.opacity(0.15), lineWidth: width)
            ForEach(parts.indices, id: \.self) { index in
                let before = parts[..<index].reduce(0) { $0 + $1.share }
                Circle()
                    .trim(from: before, to: before + parts[index].share)
                    .stroke(parts[index].shade.inRow, lineWidth: width)
                    .rotationEffect(.degrees(-90))
                    .modifier(Pulsing(isOn: parts[index].isRunning))
            }
        }
        .padding(width / 2)
    }
}

/// The dot of `NewsSign` on plain ground.
struct NewsDot: View {
    @ScaledMetric(relativeTo: .headline) private var side = 9.0
    /// How large it may be with large words.
    var most = Double.infinity

    var body: some View {
        Circle().fill(NewsSign.shade.inRow).frame(width: min(side, most), height: min(side, most))
            .accessibilityLabel(NewsSign.spoken)
    }
}

extension View {
    /// The dot in the margin of a list's row, before all that's in line, where nothing moves
    /// for it. It's between the words and the line of `ThreadEdge`, clear of both.
    /// - Parameter y: where its middle is, or nil for the middle of the row.
    func marksNews(_ isOn: Bool, y: Double? = nil) -> some View {
        overlay(alignment: y == nil ? .leading : .topLeading) {
            if isOn {
                NewsDot(most: 12).frame(width: 0, height: 0).offset(x: -7, y: y ?? 0).accessibilityHidden(true)
            }
        }
    }
}
