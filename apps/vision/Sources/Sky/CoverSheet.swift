import SwiftUI

/// Where the person picks a thread's cover: one of its pictures, or only a colour.
struct CoverSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let thread: ThreadReference
    @State var cover: Cover
    let onChoose: (Cover) -> Void
    @State private var failure: String?

    init(thread: ThreadReference, cover: Cover, onChoose: @escaping (Cover) -> Void) {
        self.thread = thread
        _cover = State(initialValue: cover)
        self.onChoose = onChoose
    }

    private static let hues = Array(stride(from: 15, to: 360, by: 30))
    private static let side = 104.0
    private static let dot = 44.0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if !cover.pictures.isEmpty { pictures }
                    colours
                    if let failure {
                        Label(failure, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline).foregroundStyle(Shade.alarming)
                    }
                }
                .padding(20)
            }
            .navigationTitle("Cover")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Automatic") { choose(picture: .some(nil), hue: .some(nil)) }
                        .disabled(!cover.isByHand)
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .accessibilityIdentifier("cover-sheet")
    }

    private var pictures: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.side), spacing: 8)], spacing: 8) {
            ForEach(Array(cover.pictures.enumerated()), id: \.element.id) { index, picture in
                Button { choose(picture: picture.hash) } label: {
                    CoverPicture(
                        hash: picture.hash, size: CGSize(width: Self.side, height: Self.side),
                        ground: SkyColours(hue: cover.hue).hills[2].dark
                    )
                    .boxCorners(14)
                    .clipShape(.rect(cornerRadius: 14))
                    .glowsInFront(in: .rect(cornerRadius: 14))
                    .overlay(alignment: .bottomTrailing) { if index == 0 { Tick().inFront().padding(6) } }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Picture \(index + 1)")
                .accessibilityAddTraits(index == 0 ? .isSelected : [])
            }
        }
    }

    private var colours: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.dot), spacing: 14)], spacing: 14) {
            ForEach(Self.hues, id: \.self) { hue in
                let isChosen = cover.hueFrom == "hand" && cover.hue == hue
                Button { choose(hue: hue) } label: {
                    Circle().fill(SkyColours(hue: hue).hills[1])
                        .frame(width: Self.dot, height: Self.dot)
                        .overlay { if isChosen { Tick() } }
                }
                .buttonStyle(.plain)
                .lightsUp(in: .circle)
                .accessibilityLabel(Self.names[hue / 30])
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
    }

    /// In the order of `hues`.
    private static let names = [
        "Pink", "Red", "Orange", "Amber", "Olive", "Green", "Mint", "Teal", "Sky", "Blue", "Violet",
        "Magenta",
    ]

    private struct Tick: View {
        var body: some View {
            Image(systemName: "checkmark.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.black, .white)
                .font(.title3)
                .accessibilityHidden(true)
        }
    }

    private func choose(picture: String?? = nil, hue: Int?? = nil) {
        Task {
            failure = await model.board.covers.choose(
                picture: picture, hue: hue, for: thread.threadID)
            guard failure == nil, let chosen = model.board.covers.covers[thread.threadID] else { return }
            cover = chosen
            onChoose(chosen)
        }
    }
}
