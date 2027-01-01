import SwiftUI

/// Sends something to a thread or begins one with it: what it is, a word to go with it,
/// and where it's to go.
struct SharingScreen: View {
    @Bindable var desk: SharingDesk
    /// Nil if it wasn't sent.
    let onEnd: (SharingDesk.Arrival?) -> Void

    var body: some View {
        NavigationStack {
            List {
                if desk.search.isEmpty {
                    Section {
                        MatterPreview(matter: desk.matter, files: desk.files)
                        TextField("Message", text: $desk.note, axis: .vertical)
                            .lineLimit(1...5)
                            .frame(minHeight: Reach.hand)
                            .accessibilityIdentifier("sharing-note")
                    }
                    if desk.phase == .ready, desk.projectID != nil { Section { newThread } }
                }
                if desk.phase == .ready { threads }
            }
            .disabled(desk.isSending)
            .overlay { state }
            .searchable(text: $desk.search, isPresented: $desk.isSearching, prompt: "Threads")
            .navigationTitle("Send to thread")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { onEnd(nil) }.disabled(desk.isSending)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if desk.isSending {
                        ProgressView().accessibilityLabel("Sending")
                    } else {
                        Button("Send", systemImage: "arrow.up", action: send)
                            .disabled(!desk.canSend)
                            .keyboardShortcut(.return, modifiers: .command)
                            .accessibilityIdentifier("sharing-send")
                    }
                }
            }
        }
        .interactiveDismissDisabled(desk.isSending)
        .task { if desk.phase != .ready { await desk.load() } }
        .task(id: desk.phase) { await desk.readLooks() }
        .alert(
            "Couldn’t send it",
            isPresented: Binding { desk.problem != nil } set: { if !$0 { desk.problem = nil } }
        ) {
            Button("OK") {}
        } message: {
            Text(desk.problem ?? "")
        }
    }

    private func send() {
        Task {
            if let arrival = await desk.send() { onEnd(arrival) }
        }
    }

    private var newThread: some View {
        HStack {
            TargetButton(desk: desk, target: .new) { Text("New thread") }
                .accessibilityIdentifier("sharing-new-thread")
            Menu {
                Picker(
                    "Project",
                    selection: Binding { desk.projectID ?? "" } set: { desk.choose(project: $0) }
                ) {
                    ForEach(desk.projects) { Text($0.name).tag($0.id) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(desk.project?.name ?? "").lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                }
                .frame(minHeight: Reach.hand)
                .contentShape(.rect)
            }
            .accessibilityLabel("Project")
            .accessibilityValue(desk.project?.name ?? "")
        }
        // Or a touch anywhere on the row would do both.
        .buttonStyle(.borderless)
    }

    private var threads: some View {
        Section {
            ForEach(desk.found) { thread in
                TargetButton(desk: desk, target: .thread(thread.id)) {
                    HStack(spacing: 12) {
                        SharingTile(desk: desk, look: desk.look(of: thread))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(thread.title).lineLimit(1)
                            Text(thread.projectName)
                                .font(.subheadline)
                                .foregroundStyle(Shade.softWords)
                                .lineLimit(1)
                        }
                    }
                }
                .buttonStyle(.borderless)
                .rowEdge(desk.look(of: thread)?.colours)
                .accessibilityIdentifier("sharing-thread")
            }
        }
    }

    @ViewBuilder
    private var state: some View {
        switch desk.phase {
        case .loading: PatientProgress()
        case .failed(let reason):
            ContentUnavailableView {
                Label("Couldn’t reach bb", systemImage: "wifi.exclamationmark")
            } description: {
                Text(reason)
            } actions: {
                Button("Try again") { Task { await desk.load() } }
            }
        case .ready:
            if !desk.search.isEmpty, desk.found.isEmpty {
                ContentUnavailableView.search(text: desk.search)
            }
        }
    }
}

/// A thread's picture, or the room for it until it's known what it looks like.
private struct SharingTile: View {
    let desk: SharingDesk
    let look: ThreadLook?

    var body: some View {
        Group {
            if let look {
                // It looks for the picture only as it's made.
                LookTile(look: look, side: 30).id(desk.hasPicture(look))
            } else {
                Color.clear
            }
        }
        .frame(width: 30, height: 30)
        .task(id: look?.picture) { await desk.readPicture(of: look) }
    }
}

/// A place it can go, with a mark if it's to go there.
private struct TargetButton<Label: View>: View {
    let desk: SharingDesk
    let target: SharingDesk.Target
    @ViewBuilder let label: Label

    var body: some View {
        let isChosen = desk.target == target
        Button { desk.choose(target) } label: {
            HStack {
                label
                Spacer(minLength: 8)
                if isChosen { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
            // In a button, plain `.primary` is the accent colour.
            .foregroundStyle(Color.primary)
            .frame(minHeight: Reach.hand)
            .contentShape(.rect)
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

private struct MatterPreview: View {
    let matter: SharedMatter
    let files: [SharedFile]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let text = matter.text.trimmed { Text(text).lineLimit(3) }
            ForEach(matter.links, id: \.self) { link in
                Label(link.host() ?? link.absoluteString, systemImage: "link").lineLimit(1)
            }
            let pictures = files.filter(\.isPicture)
            if !pictures.isEmpty {
                ScrollView(.horizontal) {
                    HStack { ForEach(pictures) { PicturePreview(file: $0) } }
                }
                .scrollIndicators(.hidden)
            }
            ForEach(files.filter { !$0.isPicture }) { file in
                Label(file.name, systemImage: "document").lineLimit(1).truncationMode(.middle)
            }
        }
        .foregroundStyle(Shade.softWords)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

private struct PicturePreview: View {
    let file: SharedFile
    @State private var picture: CGImage?

    var body: some View {
        Group {
            if let picture {
                Image(decorative: picture, scale: 1).resizable().scaledToFill()
            } else {
                Image(systemName: "photo")
            }
        }
        .frame(width: 72, height: 72)
        .background(.quaternary)
        .clipShape(.rect(cornerRadius: 12))
        .accessibilityElement()
        .accessibilityLabel(file.name)
        .task { picture = await file.preview() }
    }
}
