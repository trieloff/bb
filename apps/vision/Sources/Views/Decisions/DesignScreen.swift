import SwiftUI

/// One design as large as the window, with the others beside it. The person can take it,
/// look closer, or draw on it.
struct DesignScreen: View {
    @Environment(\.dismiss) private var dismiss
    #if os(visionOS)
        @Environment(\.scenePhase) private var phase
    #endif
    @Environment(AppModel.self) private var model
    let focus: InboxFocus
    let entry: Attention.Entry
    /// Where the small ones are, which it grows out of.
    let space: Namespace.ID?
    @State private var index: Int
    @State private var shown: Int?
    @State private var isDrawing = false
    @State private var pen = DesignPen()
    /// Whether somebody went closer to it.
    @State private var isClose = false

    init(focus: InboxFocus, entry: Attention.Entry, index: Int, in space: Namespace.ID? = nil) {
        (self.focus, self.entry, self.space) = (focus, entry, space)
        _index = State(initialValue: index)
        _shown = State(initialValue: index)
    }

    private var option: Attention.Entry.Option { entry.options[index] }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // The next one would show beside it on a folded iPhone Duo.
                GeometryReader { pages(in: $0.size) }.clipped()
                // The design stays where it is, and the tools get this room.
                controls.opacity(isDrawing ? 0 : 1).disabled(isDrawing)
                    .accessibilityHidden(isDrawing)
            }
            .background { Rectangle().fill(Shade.ground).ignoresSafeArea() }
            .navigationTitle(option.title)
            .navigationBarTitleDisplayMode(.inline)
            // On Vision Pro the tools have what ends drawing, and the window what closes it.
            #if os(iOS)
                .showsOnlyBarButtons()
                .toolbar { buttons }
            #endif
        }
        .interactiveDismissDisabled(isDrawing || isClose)
        .modifier(GrowsOut(id: .design(index, of: entry), space: space))
        #if os(visionOS)
            // Closing the window only sends it to the background, and keeps what's drawn.
            .onChange(of: phase) { if phase == .background, isDrawing { finish() } }
        #endif
        .onDisappear { if isDrawing { finish() } }
    }

    private func pages(in room: CGSize) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(entry.pictured, id: \.self) { page in
                    DesignPage(
                        designs: model.board.designs, entry: entry, index: page, isInFront: page == index,
                        isDrawing: isDrawing && page == index, pen: pen
                    ) { if page == index { isClose = $0 } }
                    .frame(width: room.width, height: room.height)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .scrollPosition(id: $shown)
        .scrollDisabled(isDrawing)
        #if os(iOS)
            // Nothing goes below the bar.
            .scrollEdgeEffectHidden(true, for: .all)
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        #endif
        .onChange(of: shown) { _, page in if let page { (index, isClose) = (page, false) } }
        .task(id: entry.id) { await model.board.designs.fetch(entry, from: model.board) }
    }

    #if os(iOS)
        @ToolbarContentBuilder
        private var buttons: some ToolbarContent {
            if isDrawing {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Undo", systemImage: "arrow.uturn.backward", action: pen.undo)
                        .disabled(!pen.canUndo)
                        .accessibilityIdentifier("undo-drawing")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark", action: finish)
                        .accessibilityIdentifier("finish-drawing")
                }
            } else {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark", role: .cancel) { dismiss() }
                }
                if option.showing == .picture { ToolbarItem(placement: .topBarTrailing) { drawButton } }
            }
        }
    #endif

    private var drawButton: some View {
        Button("Draw", systemImage: "pencil.tip.crop.circle") {
            pen.begin(finish)
            model.board.designs.beginDrawing(for: entry, finish)
            isDrawing = true
        }
        .disabled(model.board.designs[entry, index] == nil || model.board.designs[entry, index] == .missing)
        .accessibilityIdentifier("draw")
    }

    private func finish() {
        isDrawing = false
        model.board.designs.hasEndedDrawing()
        guard let marks = pen.marks else { return }
        model.board.designs.keep(marks, on: index, of: entry, for: model.board)
    }

    // MARK: - Below it

    private var controls: some View {
        VStack(spacing: 14) {
            if entry.pictured.count > 1 { picker }
            if let words = option.description {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Swatch(code: option.title.colorCode)
                    Text(words).foregroundStyle(Shade.softWords)
                }
            }
            HStack(spacing: 12) {
                takeButton
                #if os(visionOS)
                    if option.showing == .picture { drawButton.buttonStyle(RoundButtonStyle()) }
                #endif
            }
        }
        .frame(maxWidth: 520)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
    }

    private var takeButton: some View {
        Button(action: take) {
            Text(option.title.count > 18 ? "Take this one" : "Take \(option.title)")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 52)
                .foregroundStyle(isSuggested ? Shade(.white) : .link)
                .background(isSuggested ? Shade.suggestion : .linkGround, in: .capsule)
                .contentShape(.capsule)
                .lightsUp(in: .capsule)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.return, modifiers: .command)
        .accessibilityHint(isSuggested ? "Suggested" : "")
        .accessibilityIdentifier("take")
    }

    private var isSuggested: Bool { option.value == entry.recommended }

    @ViewBuilder
    private var picker: some View {
        // From one to the other at once, to see what differs.
        let picker = Picker("Option", selection: Binding { index } set: { shown = $0 }) {
            ForEach(entry.pictured, id: \.self) { Text(entry.options[$0].title).tag($0) }
        }
        // More names than that don't fit side by side.
        if entry.pictured.count <= 4, entry.pictured.allSatisfy({ entry.options[$0].title.count <= 14 }) {
            picker.pickerStyle(.segmented)
        } else {
            picker.pickerStyle(.menu)
        }
    }

    private func take() {
        if let choice = entry.choices.first(where: { $0.id == option.value }) {
            focus.take(choice, for: entry, on: model.board) { _ in }
        }
        dismiss()
    }
}

private struct DesignPage: View {
    let designs: DesignDesk
    let entry: Attention.Entry
    let index: Int
    let isInFront: Bool
    let isDrawing: Bool
    let pen: DesignPen
    let onZoom: (Bool) -> Void
    @State private var picture: UIImage?
    /// The same with what was drawn on it.
    @State private var drawnOn: UIImage?
    /// Whether the canvas shows: from when drawing begins to when there's a picture of it.
    @State private var showsCanvas = false

    var body: some View {
        ZStack {
            if entry.options[index].showing != .picture {
                MovingDesign(item: ThreadBoard.item(index, of: entry), isInFront: isInFront, onZoom: onZoom)
            } else if let picture {
                DesignCanvas(
                    picture: picture, marks: designs.sketch(on: index, of: entry)?.marks,
                    isDrawing: isDrawing, pen: pen
                )
                .opacity(showsCanvas || isDrawing ? 1 : 0)
                if !showsCanvas, !isDrawing {
                    ZoomingPicture(picture: drawnOn ?? picture, isInFront: isInFront, onZoom: onZoom)
                }
            } else if designs[entry, index] == .missing {
                Image(systemName: "photo.badge.exclamationmark").foregroundStyle(Shade.softWords)
                    .accessibilityLabel("Picture unavailable")
            } else {
                PatientProgress()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(entry.options[index].title)
        .accessibilityIdentifier("design-\(index)")
        .task(id: look) {
            guard let look else { return }
            picture = await PictureReader.image(in: look.file, fitting: 2400)
        }
        .task(id: sketch) {
            if let sketch {
                drawnOn = await PictureReader.image(in: sketch.file, fitting: 2400)
            } else {
                drawnOn = nil
            }
            if !isDrawing { showsCanvas = false }
        }
        .onChange(of: isDrawing) { showsCanvas = isDrawing || pen.marks != nil }
    }

    private var sketch: DesignDesk.Look? { designs.sketch(on: index, of: entry)?.look }

    private var look: DesignDesk.Look? {
        if case .there(let look) = designs[entry, index] { look } else { nil }
    }
}

/// A film or a model among the designs. It comes once it's in front.
private struct MovingDesign: View {
    @Environment(AppModel.self) private var model
    let item: ThreadBoard.CardItem?
    let isInFront: Bool
    let onZoom: (Bool) -> Void
    @State private var file: URL?
    @State private var isMissing = false

    var body: some View {
        MovingPage(
            showing: item?.showing ?? .film, file: file, state: isMissing ? .missing : .loading,
            isInFront: isInFront, onZoom: onZoom
        )
        .task(id: isInFront) {
            guard isInFront, file == nil else { return }
            let found = await model.board.file(of: item)
            if !Task.isCancelled { (file, isMissing) = (found, found == nil) }
        }
    }
}
