import SwiftUI

/// Takes the keys and passwords an agent needs without showing them to anyone,
/// the agent included. They go straight to where the agent wants them, and
/// nothing keeps them here.
struct SecretSheet: View {
    @Environment(\.dismiss) private var dismiss
    let ask: ThreadAsk.Secrets
    let pending: Pending
    /// Who asks, where that's known.
    var name: String?

    var body: some View {
        NavigationStack {
            SecretForm(ask: ask, pending: pending, name: name)
                .navigationTitle(Self.title(name, count: ask.form.fields.count))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark", role: .cancel) { dismiss() }
                    }
                }
        }
        #if !os(visionOS)
            .presentationDetents([.medium, .large])
        #endif
    }

    static func title(_ name: String?, count: Int) -> String {
        let things = count == 1 ? "a key" : "\(count) keys"
        return name.map { "\($0) needs \(things)" } ?? "Add \(things)"
    }
}

/// The same for an entry of the Inbox, which only says that something is
/// needed: what, and where it goes, the thread has to tell.
struct SecretEntrySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    let entry: Attention.Entry
    let open: (Attention.Entry) -> Void
    @State private var found: Found?

    private enum Found {
        case form(ThreadAsk.Secrets, Pending)
        case nothing
    }

    var body: some View {
        switch found {
        case .form(let ask, let pending):
            SecretSheet(ask: ask, pending: pending, name: entry.name)
                .onDisappear { Task { await model.board.refreshInbox() } }
        case .nothing:
            ContentUnavailableView {
                Label("Nothing to fill in here", systemImage: "key.slash")
            } description: {
                Text("It was filled in elsewhere, or the thread has to ask for it.")
            } actions: {
                Button("Open the thread") {
                    dismiss()
                    open(entry)
                }
            }
        case nil:
            ProgressView().task { found = await look() }
        }
    }

    private func look() async -> Found {
        guard case .interaction(let id) = entry.source, let session = model.board.session,
            let engine = try? TimelineEngine()
        else { return .nothing }
        let pending = Pending(threadID: entry.threadID, session: session)
        await pending.show(await pending.fetch(), status: "", displayStatus: "", with: engine)
        for case .secrets(let ask) in pending.asks ?? [] where ask.id == id && !ask.isAnswered {
            return .form(ask, pending)
        }
        return .nothing
    }
}

private struct SecretForm: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let ask: ThreadAsk.Secrets
    let pending: Pending
    let name: String?
    @State private var values: [String: String] = [:]
    @State private var shown: Set<String> = []
    @FocusState private var focus: String?

    private var fields: [ThreadAsk.Secrets.Field] { ask.form.fields }
    private var isBusy: Bool { pending.isBusy(.secrets(ask)) }
    /// Whether the agent still waits for it.
    private var isOpen: Bool { pending.asks?.contains { $0.id == ask.id } != false }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let purpose = ask.form.purpose {
                    Text(purpose).font(.title3.bold())
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(fields) { entry(for: $0) }
                destination
                if let failure = pending.failure {
                    Label(failure, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Shade.alarming)
                }
            }
            .foregroundStyle(Shade.words)
            .padding(20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background { ground }
        .scrollPutsKeyboardAway()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            WideButton(title: isBusy ? "Saving…" : fields.count == 1 ? "Save the key" : "Save the keys") {
                add()
            }
            .disabled(!isComplete || isBusy)
            .accessibilityIdentifier("add-secrets")
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .frame(maxWidth: 600)
        }
        .disabled(isBusy)
        .onAppear {
            pending.forgetFailure()
            focus = fields.first?.name
        }
        // What the system keeps to show among the open apps is a picture.
        .onChange(of: scenePhase) { if scenePhase != .active { shown = [] } }
        .onChange(of: isOpen) { if !isOpen { dismiss() } }
        .onDisappear { values = [:] }
        .interactiveDismissDisabled(values.contains { !$0.value.isEmpty })
    }

    @ViewBuilder
    private var ground: some View {
        #if os(iOS)
            Rectangle().fill(Shade.ground).ignoresSafeArea()
        #endif
    }

    private func entry(for field: ThreadAsk.Secrets.Field) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let description = field.description { Text(description).fontWeight(.semibold) }
            Text(field.name).font(.subheadline.monospaced()).foregroundStyle(Shade.softWords)
            SecretField(
                name: field.name, text: value(field), isShown: showing(field), focus: $focus
            )
            .submitLabel(field == fields.last ? .done : .next)
            .onSubmit { goOn(from: field) }
            if let complaint = complaint(field) {
                Text(complaint).font(.footnote).foregroundStyle(Shade.alarming)
            }
        }
    }

    private var destination: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                place("doc.text", ask.form.destination.path, isPath: true)
                if let machine = ask.form.destination.machine {
                    Divider().padding(.leading, 48)
                    place("desktopcomputer", machine)
                }
            }
            .background(Shade.paper, in: .rect(cornerRadius: 18, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityLabel(
                "Goes to \([ask.form.destination.path, ask.form.destination.machine].compactMap(\.self).joined(separator: " on "))")
            Text(
                "\(name ?? "The agent") never sees \(fields.count == 1 ? "the key, only that it’s" : "the keys, only that they’re") there."
            )
            .font(.subheadline)
            .foregroundStyle(Shade.softWords)
        }
    }

    private func place(_ symbol: String, _ text: String, isPath: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Shade.link).frame(width: 24)
            Text(text)
                .font(isPath ? .subheadline.monospaced() : .body)
                .lineLimit(3)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    private func value(_ field: ThreadAsk.Secrets.Field) -> Binding<String> {
        Binding { values[field.name] ?? "" } set: { values[field.name] = $0 }
    }

    private func showing(_ field: ThreadAsk.Secrets.Field) -> Binding<Bool> {
        Binding {
            shown.contains(field.name)
        } set: {
            if $0 { shown.insert(field.name) } else { shown.remove(field.name) }
        }
    }

    private func complaint(_ field: ThreadAsk.Secrets.Field) -> String? {
        guard let value = values[field.name], !value.isEmpty, !ThreadAsk.Secrets.canKeep(value)
        else { return nil }
        return "The file can’t hold this value: it’s too long, or mixes quotes with other signs."
    }

    private var isComplete: Bool {
        fields.allSatisfy { ThreadAsk.Secrets.canKeep(values[$0.name] ?? "") }
    }

    private func goOn(from field: ThreadAsk.Secrets.Field) {
        if isComplete {
            add()
        } else {
            focus = fields.first { !ThreadAsk.Secrets.canKeep(values[$0.name] ?? "") }?.name
        }
    }

    private func add() {
        Task {
            guard await pending.add(values, for: .secrets(ask)) else { return }
            values = [:]
            dismiss()
        }
    }
}

private struct SecretField: View {
    let name: String
    @Binding var text: String
    @Binding var isShown: Bool
    var focus: FocusState<String?>.Binding

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if isShown {
                    TextField("Paste or type", text: $text).font(.body.monospaced())
                } else {
                    SecureField("Paste or type", text: $text)
                }
            }
            .focused(focus, equals: name)
            .textContentType(.password)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .privacySensitive()
            .accessibilityLabel(name)
            .accessibilityIdentifier("secret-\(name)")
            Button(isShown ? "Hide" : "Show", systemImage: isShown ? "eye.slash" : "eye") {
                let isWriting = focus.wrappedValue == name
                isShown.toggle()
                // The other field takes its place, and has to be asked to.
                if isWriting { Task { focus.wrappedValue = name } }
            }
            .buttonStyle(RoundButtonStyle(ground: .clear))
            .accessibilityLabel("\(isShown ? "Hide" : "Show") \(name)")
        }
        .padding(.leading, 16)
        .frame(minHeight: 50)
        .background(Shade.paper, in: .rect(cornerRadius: 16, style: .continuous))
    }
}
