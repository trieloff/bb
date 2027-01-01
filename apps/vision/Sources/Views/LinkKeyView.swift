import SwiftUI
import UniformTypeIdentifiers

/// The key with which links act without asking.
struct LinkKeyView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var isThere = LinkKey().isThere
    @State private var isCopied = false
    @State private var isReplacing = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if isThere {
                        Button(isCopied ? "Copied" : "Copy", systemImage: isCopied ? "checkmark" : "doc.on.doc", action: copy)
                            .contentTransition(.symbolEffect(.replace))
                            .sensoryFeedback(.success, trigger: isCopied) { $1 }
                            .task(id: isCopied) {
                                guard isCopied, (try? await Task.sleep(for: CodeTouches.time)) != nil else { return }
                                isCopied = false
                            }
                        Button("Replace…", systemImage: "arrow.trianglehead.2.clockwise") { isReplacing = true }
                        Button("Remove", systemImage: "trash", role: .destructive) {
                            LinkKey().remove()
                            isThere = false
                        }
                    } else {
                        Button("Create key", systemImage: "key", action: renew)
                    }
                } footer: {
                    Text("Links with this key send and answer without asking you, approvals too.")
                }
            }
            .navigationTitle("Key for links")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done", role: .close) { dismiss() } }
            }
            .alert("Replace the key?", isPresented: $isReplacing) {
                Button("Cancel", role: .cancel) {}
                Button("Replace", role: .destructive, action: renew)
            } message: {
                Text("Links with the old one stop working.")
            }
            .alert(
                "That didn't work", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }
            ) {
                Button("OK") {}
            } message: {
                Text(problem ?? "")
            }
        }
        .accessibilityIdentifier("link-key")
        #if os(visionOS)
            .frame(minWidth: 520, minHeight: 360)
        #endif
    }

    private func renew() {
        do { try LinkKey().renew() } catch { problem = error.localizedDescription }
        isThere = LinkKey().isThere
        isCopied = false
    }

    /// It's no good on another device, and mustn't lie around.
    private func copy() {
        guard let key = LinkKey().current else { return }
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: key]],
            options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(600)])
        isCopied = true
    }
}
