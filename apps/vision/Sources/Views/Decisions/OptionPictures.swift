import QuickLook
import SwiftUI

/// What an option looks like, as the thread's machine has it.
struct OptionPicture: View {
    @Environment(AppModel.self) private var model
    let entry: Attention.Entry
    let index: Int
    /// The longest side to draw it for.
    var size = 400.0
    var isWhole = false
    var found: (URL) -> Void = { _ in }
    @State private var picture: UIImage?
    @State private var isMissing = false

    var body: some View {
        ZStack {
            Rectangle().fill(Shade.hollow)
            if let picture {
                Color.clear.overlay {
                    if isWhole {
                        Image(uiImage: picture).resizable().scaledToFit()
                    } else {
                        Image(uiImage: picture).resizable().scaledToFill()
                    }
                }
                .clipped()
            } else if isMissing {
                Image(systemName: "photo.badge.exclamationmark").foregroundStyle(Shade.softWords)
                    .accessibilityLabel("Picture unavailable")
            } else {
                ProgressView()
            }
        }
        .task(id: "\(entry.id)/\(index)") {
            guard let file = await model.board.picture(index, of: entry) else {
                isMissing = true
                return
            }
            found(file)
            picture = await UIImage(contentsOfFile: file.path)?.byPreparingThumbnail(fitting: size * 2)
        }
    }
}

extension UIImage {
    /// As large as fits, without changing its shape.
    fileprivate func byPreparingThumbnail(fitting side: Double) async -> UIImage? {
        let scale = min(1, side / max(size.width, size.height))
        return await byPreparingThumbnail(
            ofSize: CGSize(width: size.width * scale, height: size.height * scale))
    }
}

/// An option as a picture with its name below, for a row of them.
struct PictureChoice: View {
    @Environment(\.isInPanel) private var isInPanel
    let entry: Attention.Entry
    let index: Int
    let choice: AttentionChoice
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                OptionPicture(entry: entry, index: index)
                    .aspectRatio(4 / 3, contentMode: .fit)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 7) {
                        Swatch(code: choice.swatch)
                        Text(choice.title).fontWeight(.semibold)
                    }
                    if choice.isMain { Text("Suggested").font(.subheadline) }
                }
                .multilineTextAlignment(.leading)
                .padding(12)
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            }
            .foregroundStyle(choice.isMain ? Shade(.white) : .words)
            .background(choice.isMain ? .suggestion : isInPanel ? .hollow : Shade.paper)
            .clipShape(shape)
            .contentShape(shape)
            .lightsUp(in: shape)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(choice.isMain ? .init(.return, modifiers: .command) : nil)
        .accessibilityIdentifier("answer-\(choice.id)")
        .accessibilityHint(choice.isMain ? "Suggested" : "")
    }
}

/// The options' pictures, large, with a way to take the one on show.
struct PicturesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    let focus: InboxFocus
    let entry: Attention.Entry
    @State var index: Int
    @State private var files: [Int: URL] = [:]
    @State private var closer: URL?

    private var option: Attention.Entry.Option { entry.options[index] }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                TabView(selection: $index) {
                    ForEach(entry.options.indices, id: \.self) { index in
                        Button { closer = files[index] } label: {
                            OptionPicture(entry: entry, index: index, size: 1200, isWhole: true) {
                                files[index] = $0
                            }
                            .clipShape(.rect(cornerRadius: 22, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(entry.options[index].title)
                        .accessibilityHint("Shows it by itself, to look closer")
                        .padding(.horizontal, 20)
                        .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                VStack(alignment: .leading, spacing: 16) {
                    picker
                    words
                    Button(action: take) {
                        Text(option.title.count > 18 ? "Take this one" : "Take \(option.title)")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .foregroundStyle(.white)
                            .background(Shade.suggestion, in: .capsule)
                            .contentShape(.capsule)
                            .lightsUp(in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.return, modifiers: .command)
                    .accessibilityIdentifier("take")
                }
                .padding(.horizontal, 20)
            }
            .padding(.bottom, 16)
            .navigationTitle(entry.short ?? "\(entry.name) asks")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark", role: .cancel) { dismiss() }
                }
            }
        }
        .quickLookPreview($closer, in: files.sorted { $0.key < $1.key }.map(\.value))
        .presentationSizing(.page)
    }

    @ViewBuilder
    private var picker: some View {
        let picker = Picker("Option", selection: $index) {
            ForEach(entry.options.indices, id: \.self) { Text(entry.options[$0].title).tag($0) }
        }
        // More names than that don't fit side by side.
        if entry.options.count <= 4, entry.options.allSatisfy({ $0.title.count <= 14 }) {
            picker.pickerStyle(.segmented)
        } else {
            picker.pickerStyle(.menu)
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            if option.value == entry.recommended {
                Label("\(entry.name) suggests this", systemImage: "checkmark")
                    .fontWeight(.semibold)
                    .foregroundStyle(Shade.going)
            }
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Swatch(code: option.title.colorCode)
                Text(option.description ?? option.title).foregroundStyle(Shade.softWords)
            }
        }
        // So that the picture keeps its size from one to the next.
        .frame(maxWidth: .infinity, minHeight: 50, alignment: .topLeading)
    }

    private func take() {
        if let choice = entry.choices.first(where: { $0.id == option.value }) {
            focus.take(choice, for: entry, on: model.board) { _ in }
        }
        dismiss()
    }
}
