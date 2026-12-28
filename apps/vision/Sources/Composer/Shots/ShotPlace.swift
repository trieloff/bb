import SwiftUI

/// Hangs the tray over the messages, from edge to edge above the message box. So nothing
/// moves as it comes and goes.
struct ShotPlace: ViewModifier {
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

    func body(content: Content) -> some View {
        let composer = shell.composer(at: place)
        content
            // The box has other uses for a touch.
            .simultaneousGesture(
                SpatialTapGesture(coordinateSpace: .global).onEnded {
                    if $0.location.y < composer.frame.minY { composer.tray.close() }
                }, isEnabled: composer.tray.isOpen)
            .overlay {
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
                            .frame(width: area.width, height: height)
                            .offset(y: end - height)
                        }
                    }
                }
            }
            .onDisappear { composer.tray.close() }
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
