import SwiftUI

/// Changes what a message says, one that waits or one that was sent.
struct MessageEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let original: String
    /// Whether it says something without any text, as with a picture.
    let canBeEmpty: Bool
    /// What comes of it, if that isn't plain.
    var note: String?
    var action = "Save"
    /// Answers why it couldn't be done.
    let save: (String) async -> String?
    @State private var text = ""
    @State private var failure: String?
    @State private var isSaving = false
    @FocusState private var isFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                if let line = failure ?? note {
                    Text(line)
                        .font(.footnote)
                        .foregroundStyle(failure == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                }
                TextEditor(text: $text)
                    .focused($isFocused)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 16)
                    .accessibilityIdentifier("edited-text")
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action, systemImage: "checkmark") {
                        guard !isSaving else { return }
                        isSaving = true
                        Task {
                            failure = await save(text)
                            isSaving = false
                            if failure == nil { dismiss() }
                        }
                    }
                    .disabled(isUnfinished || isSaving)
                }
            }
        }
        .onAppear {
            text = original
            isFocused = true
        }
        #if !os(visionOS)
            .presentationDetents([.medium, .large])
        #endif
    }

    private var isUnfinished: Bool {
        text == original
            || (!canBeEmpty && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
}
