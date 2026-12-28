import SwiftUI

/// A Mac's latest screenshots side by side, the newest first, each in its own proportions.
struct ShotStrip: View {
    let composer: Composer
    let folder: ShotFolder
    let height: Double

    var body: some View {
        let chosen = composer.chosenShots
        HStack(spacing: 8) {
            ForEach(folder.shots) { shot in
                ShotCard(folder: folder, shot: shot, height: height, isChosen: chosen.contains(shot.id)) {
                    composer.choose(shot, in: folder)
                }
            }
        }
    }
}

private struct ShotCard: View {
    @Environment(\.displayScale) private var displayScale
    let folder: ShotFolder
    let shot: ShotFile
    let height: Double
    let isChosen: Bool
    let choose: () -> Void
    @State private var image: UIImage?

    private static let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

    /// A menu bar or a long page would be a line.
    private var width: Double { min(max(height * shot.shape, height * 0.42), height * 2.1) }

    var body: some View {
        Button(action: choose) {
            Rectangle().fill(Shade.paper)
                .overlay {
                    if let image { Image(uiImage: image).resizable().scaledToFill() }
                }
                .overlay { if isChosen { Color.white.opacity(0.25) } }
                .frame(width: width, height: height)
                .clipShape(Self.shape)
                .overlay { Self.shape.strokeBorder(.separator, lineWidth: 0.5) }
                .overlay(alignment: .bottomTrailing) {
                    if isChosen {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 22))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color.accentColor)
                            .background { Circle().fill(.white).padding(1) }
                            .padding(5)
                    }
                }
                .contentShape(Self.shape)
                .lightsUp(in: Self.shape)
        }
        .buttonStyle(.plain)
        .task(id: shot.url) {
            image = await folder.picture(of: shot, fitting: max(width, width / shot.shape, height) * displayScale)
        }
        .accessibilityLabel(shot.words)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("shot")
    }
}
