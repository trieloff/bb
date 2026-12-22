import SwiftUI

/// First launch: what the app needs, and the way to add it.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model

    #if os(visionOS)
        private static let symbol = "visionpro"
    #else
        private static let symbol = "bubble.left.and.text.bubble.right"
    #endif

    var body: some View {
        ContentUnavailableView {
            Label("Connect to your bb", systemImage: Self.symbol)
        } description: {
            Text(
                "Pair with a code from bb Settings → Mobile, or enter the address of a bb on your network."
            )
        } actions: {
            Button("Add a server") { model.isShowingServers = true }
                .buttonStyle(.borderedProminent)
                .controlSize(.extraLarge)
        }
    }
}

/// The servers this app knows, and adding one by bb connect or by address.
struct ServersView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var pairingText = ""
    @State private var address = ""
    @State private var accountServers: [ConnectClient.AccountServer] = []
    @State private var problem: String?
    @State private var isWorking = false

    var body: some View {
        NavigationStack {
            Form {
                if !model.profiles.isEmpty { known }
                if !accountServers.isEmpty { account }
                connect
                direct
            }
            .disabled(isWorking)
            .navigationTitle("Servers")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                if isWorking {
                    ToolbarItem(placement: .topBarLeading) { ProgressView() }
                }
            }
            .alert(
                "Couldn't add the server",
                isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }
            ) {
                Button("OK") {}
            } message: {
                Text(problem ?? "")
            }
        }
        #if os(visionOS)
            .frame(minWidth: 620, minHeight: 640)
        #endif
        .task { accountServers = (try? await model.accountServers()) ?? [] }
        .onChange(of: model.offeredPairing, initial: true) { _, offered in
            guard let offered else { return }
            pairingText = offered.code
            pairing = offered
            model.offeredPairing = nil
        }
        .onChange(of: pairingText) { _, text in
            if text != pairing?.code { pairing = ConnectPairing.parse(text) }
        }
    }

    @State private var pairing: ConnectPairing?

    private var known: some View {
        Section("Your servers") {
            ForEach(model.profiles) { profile in
                HStack {
                    Button {
                        model.activate(profile.id)
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(profile.label)
                                Text(profile.serverURL.absoluteString)
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if profile.id == model.activeProfileID {
                                Image(systemName: "checkmark").accessibilityLabel("Active")
                            }
                        }
                    }
                    Button("Remove \(profile.label)", systemImage: "trash", role: .destructive) {
                        model.remove(profile)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    private var account: some View {
        Section("Also on your bb connect account") {
            ForEach(accountServers) { server in
                Button {
                    run { try model.add(server) }
                } label: {
                    LabeledContent(server.name.isEmpty ? server.handle : server.name) {
                        Text(server.isLive ? "Online" : "Offline")
                    }
                }
            }
        }
    }

    private var connect: some View {
        Section {
            HStack {
                TextField("Pairing code", text: $pairingText)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .onSubmit(pair)
                PasteButton(payloadType: String.self) { strings in
                    if let text = strings.first {
                        Task { @MainActor in
                            pairing = ConnectPairing.parse(text)
                            pairingText = pairing?.code ?? text
                        }
                    }
                }
                .labelStyle(.iconOnly)
            }
            #if os(iOS)
                PairingScanButton { code in
                    pairing = ConnectPairing.parse(code)
                    pairingText = pairing?.code ?? ""
                    if pairing == nil { problem = "That isn't a pairing code from bb." } else { pair() }
                }
            #endif
            Button("Pair", action: pair).disabled(pairing == nil)
        } header: {
            Text("bb connect")
        } footer: {
            if let base = pairing?.base, base != ConnectPairing.defaultBase {
                Text("This code pairs with \(base.absoluteString).")
            } else {
                Text(
                    "Get a code from bb Settings → Mobile, or run “bb connect machine-code” on the server."
                )
            }
        }
    }

    private var direct: some View {
        Section {
            TextField("http://192.168.1.20:18524", text: $address)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                .autocorrectionDisabled()
                .onSubmit(addDirect)
            Button("Connect", action: addDirect).disabled(address.isEmpty)
        } header: {
            Text("Direct address")
        } footer: {
            Text("For a bb on your network or tailnet. If it needs a sign-in code, its page asks for it.")
        }
    }

    private func pair() {
        guard let pairing else { return }
        run { try await model.pair(pairing, label: "") }
    }

    private func addDirect() {
        run { try await model.addDirect(url: ServerAddress.validateDirect(address).get(), label: "") }
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        guard !isWorking else { return }
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await action()
                dismiss()
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}
