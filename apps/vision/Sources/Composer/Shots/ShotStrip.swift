import SwiftUI

/// A Mac's latest screenshots and recordings side by side, the newest first, each in its own
/// proportions.
struct ShotStrip: View {
    let composer: Composer
    let folder: ShotFolder
    let height: Double

    var body: some View {
        let chosen = composer.chosenShots
        HStack(spacing: 8) {
            ForEach(folder.shots) { shot in
                ShotCard(
                    folder: folder, shot: shot, height: height, isChosen: chosen.contains(shot.id),
                    upload: shot.length == nil ? nil : composer.uploads.first { $0.shot == shot.id }
                ) {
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
    /// A recording on its way, which may take a while.
    let upload: FileUpload?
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
                .overlay(alignment: .bottom) {
                    if shot.length != nil {
                        LinearGradient(colors: [.clear, .black.opacity(0.5)], startPoint: .top, endPoint: .bottom)
                            .frame(height: 36)
                    }
                }
                .overlay {
                    if let upload {
                        Color.black.opacity(0.4).overlay { UploadProgress(upload: upload).tint(.white) }
                    }
                }
                .frame(width: width, height: height)
                .clipShape(Self.shape)
                .overlay { Self.shape.strokeBorder(.separator, lineWidth: 0.5) }
                .overlay(alignment: .bottomTrailing) {
                    HStack(spacing: 5) {
                        if let time = shot.time {
                            Text(time).font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.white)
                        }
                        if isChosen {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 22))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Color.accentColor)
                                .background { Circle().fill(.white).padding(1) }
                        }
                    }
                    .padding(isChosen ? 5 : 7)
                }
                .contentShape(Self.shape)
                .lightsUp(in: Self.shape)
        }
        .buttonStyle(.plain)
        .task(id: shot) {
            image = await folder.picture(of: shot, fitting: max(width, width / shot.shape, height) * displayScale)
        }
        .accessibilityLabel(shot.words)
        .accessibilityValue(upload == nil ? "" : "Attaching")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("shot")
    }
}
