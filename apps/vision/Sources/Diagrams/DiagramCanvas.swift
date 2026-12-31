import SwiftUI
import UniformTypeIdentifiers

/// A diagram in all the room there is, with what the person writes at its parts. Whatever is around
/// it has the bar for its buttons.
struct DiagramCanvas: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accents) private var accents
    @Environment(AppModel.self) private var model
    let diagram: Diagram
    let dot: String
    let place: DiagramNotes.Place
    let send: DiagramStore.Send
    /// Whether its bar has room for more than one button.
    var hasRoom = true
    /// Whether a move is for looking around in it, or somebody writes.
    var onHold: (Bool) -> Void = { _ in }
    @State private var notes = DiagramNotes.shared
    /// What's picked, by its name: in the next diagram it may be another part's place, or gone.
    @State private var picked: DiagramNotes.Note.ID?
    @State private var hand = DiagramHand()
    @State private var isClose = false
    @State private var isSending = false
    @State private var outcome: DiagramNotes.Outcome?
    @State private var showsProblems = false
    /// What bars take, without and with the keyboard and the row below.
    @State private var rest = EdgeInsets()
    @State private var clear = EdgeInsets()
    @FocusState private var isWriting: Bool

    private var look: DiagramLook { .init(ink: .init(isDark: colorScheme.isDarkHere), fonts: .current) }
    private var pick: DiagramPick? { picked.flatMap(diagram.pick(of:)) }
    private var written: [DiagramNotes.Note] { notes[place].filter(\.isWritten) }

    var body: some View {
        DiagramBoardView(
            diagram: diagram, look: look, accent: UIColor(Shade.link.color(in: colorScheme, accents)), pick: pick,
            marks: marks, rest: UIEdgeInsets(rest), clear: UIEdgeInsets(clear), hand: hand, onPick: choose,
            onZoom: { isClose = $0 }
        )
        .ignoresSafeArea()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(diagram.title.isEmpty ? "Diagram" : diagram.title)
        .accessibilityIdentifier("diagram-canvas")
        .background { Color.clear.onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { clear = $0 } }
        .safeAreaInset(edge: .bottom, spacing: 0) { row }
        .background {
            // Read within what ignores the keyboard: around it the keyboard would count.
            Color.clear
                .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { rest = $0 }
                .ignoresSafeArea(.keyboard)
        }
        .background { keys }
        // The bar goes and comes as one moves around, and all would move with it.
        .keepsRoomForBar()
        .toolbar { buttons }
        .onChange(of: isClose || pick != nil) { onHold($1) }
        .onChange(of: diagram) { if pick == nil { picked = nil } }
        .onDisappear { notes.tidy(place) }
        .sensoryFeedback(.success, trigger: outcome) { $1 == .sent }
    }

    // MARK: - Notes

    /// Those whose part is still there.
    private var marks: [DiagramMark] {
        notes[place].enumerated().compactMap { index, note in
            guard note.isWritten else { return nil }
            return diagram.pick(of: note.id).map { .init(number: index + 1, pick: $0) }
        }
    }

    private func choose(_ next: DiagramPick?) {
        guard !isSending else { return }
        notes.tidy(place)
        outcome = nil
        withAnimation(.unlessStill(.snappy(duration: 0.2))) { picked = next.map(diagram.id(of:)) }
        isWriting = next != nil
    }

    private func sendAll() {
        isSending = true
        Task {
            let result = await notes.send(title: diagram.title, at: place, send)
            isSending = false
            outcome = result
            AccessibilityNotification.Announcement(words(result)).post()
        }
    }

    private func words(_ outcome: DiagramNotes.Outcome) -> String {
        switch outcome {
        case .sent: "Sent"
        case .archived: model.board.ending.sentence
        case .failed: "Not sent"
        }
    }

    // MARK: - Below it

    private var row: some View {
        VStack(alignment: .leading, spacing: 8) {
            if pick != nil, let picked {
                note(on: picked)
            } else {
                if showsProblems {
                    ForEach(diagram.problems.prefix(8), id: \.self) { problem in
                        Text(problem).fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack(spacing: 12) {
                    if let outcome { Text(words(outcome)).foregroundStyle(Shade.softWords) }
                    if !diagram.problems.isEmpty, outcome == nil { problems }
                    Spacer(minLength: 0)
                    if !written.isEmpty { sendButton }
                }
            }
        }
        .font(.subheadline)
        .foregroundStyle(Shade.softWords)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: InboxSize.measure)
        .frame(maxWidth: .infinity)
    }

    private func note(on id: DiagramNotes.Note.ID) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(id.on == diagram.whole ? "All of it" : id.on).lineLimit(2)
                Spacer(minLength: 0)
                Button("Done", systemImage: "checkmark") { choose(nil) }
                    .buttonStyle(RoundButtonStyle(ground: .clear))
                    .keyboardShortcut(.return, modifiers: .command)
                    .accessibilityIdentifier("note-done")
            }
            .padding(.leading, 16)
            .floats(in: .rect(cornerRadius: InboxSize.target / 2, style: .continuous))
            WordsField(
                prompt: "Note",
                text: Binding { notes.comment(on: id, at: place) } set: { notes.write($0, on: id, at: place) },
                isWriting: $isWriting
            )
            .environment(\.isInBar, true)
            .foregroundStyle(Shade.words)
            .font(.body)
            .id(id)
        }
    }

    private var sendButton: some View {
        Button(action: sendAll) {
            Text(written.count == 1 ? "Send note" : "Send \(written.count) notes")
                .font(.headline)
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .frame(minHeight: InboxSize.target)
                .background(Shade.suggestion, in: .capsule)
                .contentShape(.capsule)
                .lightsUp(in: .capsule)
        }
        .buttonStyle(.plain)
        .disabled(isSending)
        .opacity(isSending ? 0.5 : 1)
        .keyboardShortcut(.return, modifiers: .command)
        .accessibilityIdentifier("send-notes")
    }

    /// What the plugin would have otherwise, for who wants to know.
    private var problems: some View {
        let count = diagram.problems.count
        return Button(count == 1 ? "1 problem" : "\(count) problems", systemImage: "info.circle") {
            withAnimation(.unlessStill()) { showsProblems.toggle() }
        }
        .buttonStyle(RoomyButtonStyle(height: InboxSize.target))
        .accessibilityValue(showsProblems ? "Expanded" : "Collapsed")
        .accessibilityIdentifier("diagram-problems")
    }

    // MARK: - Buttons

    @ToolbarContentBuilder
    private var buttons: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if hasRoom { noteOnAll }
            Menu("More", systemImage: "ellipsis") {
                if !hasRoom { Section { noteOnAll } }
                DiagramMenuItems(diagram: diagram, dot: dot)
            }
                .accessibilityIdentifier("diagram-menu")
        }
    }

    private var noteOnAll: some View {
        Button("Note on all of it", systemImage: "text.bubble") { choose(.whole) }
            .accessibilityIdentifier("note-on-all")
    }

    /// For a keyboard, which nothing else says.
    private var keys: some View {
        ZStack {
            Button("Zoom in") { hand.zoom(by: 1.4) }.keyboardShortcut("+")
            Button("Zoom in") { hand.zoom(by: 1.4) }.keyboardShortcut("=")
            Button("Zoom out") { hand.zoom(by: 1 / 1.4) }.keyboardShortcut("-")
            Button("Show all") { hand.showAll() }.keyboardShortcut("0")
        }
        .opacity(0)
        .isSilent()
    }
}

extension ColorScheme {
    /// Apple Vision Pro has one look, which is light on dark.
    var isDarkHere: Bool {
        #if os(visionOS)
            true
        #else
            self == .dark
        #endif
    }
}

extension UIEdgeInsets {
    fileprivate init(_ edges: EdgeInsets) {
        self.init(top: edges.top, left: edges.leading, bottom: edges.bottom, right: edges.trailing)
    }
}

extension Diagram {
    func id(of pick: DiagramPick) -> DiagramNotes.Note.ID {
        switch pick {
        case .whole: .init(on: whole, name: nil)
        case .part(let index): .init(on: parts[index].on, name: parts[index].id)
        }
    }

    /// Nil if there's no such part.
    func pick(of id: DiagramNotes.Note.ID) -> DiagramPick? {
        if id.on == whole { return .whole }
        return parts.firstIndex { $0.on == id.on && $0.id == id.name }.map(DiagramPick.part)
    }
}

/// What can be done with a diagram, where it's held and in its bar.
struct DiagramMenuItems: View {
    @Environment(\.colorScheme) private var colorScheme
    let diagram: Diagram
    let dot: String

    var body: some View {
        let look = DiagramLook(ink: .init(isDark: colorScheme.isDarkHere), fonts: .current)
        Button("Copy picture", systemImage: "photo.on.rectangle") {
            Task { UIPasteboard.general.image = await diagram.copy(look) }
        }
        ShareLink(
            item: DiagramFile(diagram: diagram, look: look),
            preview: SharePreview(diagram.title.isEmpty ? "Diagram" : diagram.title)
        ) {
            Label("Share…", systemImage: "square.and.arrow.up")
        }
        Button("Copy source", systemImage: "chevron.left.forwardslash.chevron.right") {
            UIPasteboard.general.string = dot
        }
    }
}

/// A diagram as a picture for others, painted once somebody wants it.
struct DiagramFile: Transferable, Sendable {
    let diagram: Diagram
    let look: DiagramLook

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .png) { file in
            guard let data = await file.diagram.copy(file.look).pngData() else { throw CocoaError(.fileWriteUnknown) }
            let folder = URL.temporaryDirectory.appending(path: "diagrams/\(UUID().uuidString)")
            let title = file.diagram.title.isEmpty ? "Diagram" : String(file.diagram.title.prefix(60))
            return SentTransferredFile(try ThreadBoard.keep(data, as: "\(title).png", in: folder))
        }
    }
}

// MARK: - Over the window

/// A diagram from a message, as large as the window.
struct DiagramScreen: View {
    @Environment(\.dismiss) private var dismiss
    let diagram: Diagram
    let dot: String
    let place: DiagramNotes.Place
    let send: DiagramStore.Send
    @State private var isHeld = false

    var body: some View {
        NavigationStack {
            DiagramCanvas(diagram: diagram, dot: dot, place: place, send: send) { isHeld = $0 }
                .navigationTitle(diagram.title.isEmpty ? "Diagram" : diagram.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark", role: .cancel) { dismiss() }
                            .keyboardShortcut(.cancelAction)
                            .accessibilityIdentifier("close-diagram")
                    }
                }
        }
        .interactiveDismissDisabled(isHeld)
        .accessibilityAction(.escape) { dismiss() }
    }
}

// MARK: - In a file

/// One in a file. Where it can't be drawn there's what it's written in, with the reason.
struct DiagramDocument<Source: View>: View {
    @Environment(AppModel.self) private var model
    let dot: String
    let path, threadID: String
    let profile: ServerProfile
    @ViewBuilder let source: Source
    /// The last one stays until a newer one is here.
    @State private var shown: (diagram: Diagram, dot: String)?
    @State private var refusal: DiagramAnswer?

    var body: some View {
        Group {
            if let refusal {
                VStack(alignment: .leading, spacing: 0) {
                    if case .refused(let why) = refusal { DiagramRefusal(why: why).padding(16) }
                    source
                }
            } else if let shown {
                DiagramCanvas(
                    diagram: shown.diagram, dot: shown.dot,
                    place: .init(server: profile.id, threadID: threadID, file: path), send: send,
                    hasRoom: false)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: dot) {
            let answer = await DiagramStore.shared.answer(dot, at: profile.id, in: .current, send)
            guard !Task.isCancelled else { return }
            if case .drawn(let diagram)? = answer {
                (shown, refusal) = ((diagram, dot), nil)
            } else {
                refusal = answer ?? .absent
            }
        }
    }

    private var send: DiagramStore.Send {
        let session = model.session(for: profile)
        return { try await ThreadBoard.send($0, session) }
    }
}

/// Why there's only the source.
struct DiagramRefusal: View {
    let why: String

    var body: some View {
        Text(why)
            .font(.subheadline)
            .foregroundStyle(Shade.softWords)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("diagram-refusal")
    }
}
