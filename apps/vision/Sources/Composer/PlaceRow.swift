import SwiftUI

/// Where a thread yet to start will work: its project, machine and branch, as the
/// page has them in the line under its box.
struct PlaceRow: View {
    let shell: WebShell
    let places: [PageComposer.Control]

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 4) {
                ForEach(places) { place in
                    if place.kind == .label {
                        HStack(spacing: 5) {
                            ControlIcon(control: place, side: 15)
                            Text(place.title).lineLimit(1)
                        }
                        .font(.subheadline)
                        .foregroundStyle(Shade.softWords)
                        .padding(.horizontal, 8)
                        .frame(minHeight: BoxSize.target)
                        .accessibilityElement(children: .combine)
                    } else {
                        ControlButton(composer: shell.composer, control: place)
                    }
                }
            }
            .padding(.horizontal, 6)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }
}
