import SwiftUI

/// What an agent needs from the person's keys and passwords, and where it goes.
struct SecretsContent: View {
    let form: ThreadAsk.Secrets.Form

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(form.fields) { field in
                VStack(alignment: .leading, spacing: 2) {
                    if let description = field.description {
                        Text(description).font(.headline)
                        SecretName(field.name).foregroundStyle(.secondary)
                    } else {
                        Text(field.name).font(.headline.monospaced())
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if let purpose = form.purpose { Text(purpose).font(.subheadline) }
            Label {
                Text(place).lineLimit(1).truncationMode(.middle)
            } icon: {
                Image(systemName: "doc.badge.arrow.up")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Goes to \(place)")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var place: String {
        [form.destination.machine, form.destination.path].compactMap { $0 }.joined(separator: ": ")
    }
}

/// Takes what the agent needs without showing it to anyone, the agent included.
struct SecretSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let ask: ThreadAsk.Secrets
    let pending: Pending
    @State private var values: [String: String] = [:]
    @State private var shown: Set<String> = []
    @FocusState private var focus: String?

    private var fields: [ThreadAsk.Secrets.Field] { ask.form.fields }
    private var isBusy: Bool { pending.isBusy(.secrets(ask)) }
    /// Whether the agent still waits for it.
    private var isOpen: Bool { pending.asks?.contains { $0.id == ask.id } != false }

    var body: some View {
        NavigationStack {
            Form {
                ForEach(fields) { field in
                    Section {
                        SecretField(
                            name: field.name, text: value(field), isShown: showing(field),
                            focus: $focus
                        )
                        .submitLabel(field == fields.last ? .done : .next)
                        .onSubmit { goOn(from: field) }
                    } header: {
                        header(field)
                    } footer: {
                        if let complaint = complaint(field) {
                            Text(complaint).foregroundStyle(.red)
                        }
                    }
                }
                Section {
                    if let failure = pending.failure {
                        Label(failure, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                } footer: {
                    destination
                }
            }
            .disabled(isBusy)
            .navigationTitle(fields.count == 1 ? "Add Secret" : "Add Secrets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isBusy {
                        ProgressView()
                    } else {
                        Button("Add", systemImage: "checkmark") { add() }
                            .disabled(!isComplete)
                            .accessibilityIdentifier("add-secrets")
                    }
                }
            }
        }
        .onAppear {
            pending.forgetFailure()
            focus = fields.first?.name
        }
        // What the system keeps to show among the open apps is a picture.
        .onChange(of: scenePhase) { if scenePhase != .active { shown = [] } }
        .onChange(of: isOpen) { if !isOpen { dismiss() } }
        .interactiveDismissDisabled(values.contains { !$0.value.isEmpty })
        #if !os(visionOS)
            .presentationDetents([.medium, .large])
        #endif
    }

    private func header(_ field: ThreadAsk.Secrets.Field) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let description = field.description {
                Text(description).font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.primary)
            }
            SecretName(field.name)
        }
        .textCase(nil)
    }

    private var destination: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let machine = ask.form.destination.machine {
                Text("bb puts it into this file on \(machine). The agent isn’t shown what you enter.")
            } else {
                Text("bb puts it into this file. The agent isn’t shown what you enter.")
            }
            Text(ask.form.destination.path)
                .font(.caption.monospaced())
                .textSelection(.enabled)
        }
        .fixedSize(horizontal: false, vertical: true)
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
        Task { if await pending.add(values, for: .secrets(ask)) { dismiss() } }
    }
}

private struct SecretName: View {
    let name: String

    init(_ name: String) { self.name = name }

    var body: some View { Text(name).font(.caption.monospaced()) }
}

private struct SecretField: View {
    let name: String
    @Binding var text: String
    @Binding var isShown: Bool
    var focus: FocusState<String?>.Binding

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if isShown {
                    TextField("Required", text: $text).font(.body.monospaced())
                } else {
                    SecureField("Required", text: $text)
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
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .accessibilityLabel("\(isShown ? "Hide" : "Show") \(name)")
        }
    }
}
