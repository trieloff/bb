import SwiftUI

/// Closes the tray over what it hangs over, once that is touched or goes away.
struct ClosesShots: ViewModifier {
    let shell: WebShell
    let place: MessageBox.Place

    func body(content: Content) -> some View {
        let composer = shell.composer(at: place)
        content
            // The box has other uses for a touch.
            .simultaneousGesture(
                SpatialTapGesture(coordinateSpace: .global).onEnded {
                    if $0.location.y < composer.frame.minY { composer.tray.close() }
                }, isEnabled: composer.tray.isOpen)
            .onDisappear { composer.tray.close() }
    }
}

/// Has the tray over the messages, from edge to edge above the message box. So nothing
/// moves as it comes and goes.
///
/// It belongs above bb's page. Before the app is asked, the system gives a touch to the
/// process that has the topmost layer there, and that the page lets it through comes too
/// late for the system's picker.
struct ShotPlace: View {
    let shell: WebShell
    let place: MessageBox.Place

    #if os(visionOS)
        static let height = 170.0
    #elseif targetEnvironment(macCatalyst)
        static let height = 120.0
    #else
        static let height = 132.0
    #endif
    static let gap = 8.0
    /// With less, as over the keyboard of an iPhone Duo standing like a laptop, one couldn't
    /// tell one from another.
    private static let least = 56.0

    var body: some View {
        let composer = shell.composer(at: place)
        if composer.tray.isOpen {
            GeometryReader { proxy in
                let area = proxy.frame(in: .global)
                let end = composer.frame.minY - area.minY - Self.gap
                let height = min(Self.height, end - Self.gap)
                if height >= Self.least {
                    ShotTrayView(
                        shell: shell, composer: composer, height: height,
                        lead: composer.frame.minX - area.minX,
                        trail: area.maxX - composer.frame.maxX
                    )
                    .modifier(ComesIn(from: CGSize(width: 0, height: 20)))
                    .frame(width: area.width, height: height)
                    .inFront(Lift.panel)
                    .offset(y: end - height)
                }
            }
        }
    }
}

private struct ShotTrayView: View {
    let shell: WebShell
    let composer: Composer
    let height: Double
    /// Where the box begins and ends.
    let lead, trail: Double

    var body: some View {
        content
            .background {
                Rectangle().fill(.regularMaterial)
                    .mask {
                        LinearGradient(
                            stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.2)],
                            startPoint: .top, endPoint: .bottom)
                    }
                    .padding(.top, -24)
                    .padding(.bottom, -ShotPlace.gap)
                    .allowsHitTesting(false)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Recent screenshots")
            .accessibilityIdentifier("shots")
    }

    @ViewBuilder
    private var content: some View {
        if let folder = composer.tray.folder {
            ScrollView(.horizontal) {
                ShotStrip(composer: composer, folder: folder, height: height)
                    .padding(.leading, lead)
                    .padding(.trailing, trail)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onChange(of: folder.shots.isEmpty) { _, isEmpty in if isEmpty { composer.tray.close() } }
        } else {
            #if !targetEnvironment(macCatalyst)
                ShotPicker(composer: composer, chosen: composer.chosenShots)
            #endif
        }
    }
}
