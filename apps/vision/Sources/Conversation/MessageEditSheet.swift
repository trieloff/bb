import SwiftUI

/// Changes what a message says, one that waits or one that was sent.
struct MessageEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let original: String
    let canBeEmpty: Bool
    let note: String?
    let action: String
    @State private var edit: MessageEdit
    @FocusState private var isFocused: Bool

    /// - Parameters:
    ///   - canBeEmpty: whether it says something without any text, as with a picture.
    ///   - note: what comes of it, if that isn't plain.
    ///   - save: answers why it couldn't be done.
    init(
        title: String, original: String, canBeEmpty: Bool, note: String? = nil, action: String = "Save",
        save: @escaping (String) async -> String?
    ) {
        self.title = title
        self.original = original
        self.canBeEmpty = canBeEmpty
        self.note = note
        self.action = action
        _edit = State(initialValue: MessageEdit(original, save: save))
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                if let line = edit.failure ?? note {
                    Text(line)
                        .font(.footnote)
                        .foregroundStyle(edit.failure == nil ? AnyShapeStyle(Shade.softWords) : AnyShapeStyle(.red))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                }
                TextEditor(text: $edit.text)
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
                        Task { if await edit.finish() { dismiss() } }
                    }
                    .disabled(isUnfinished || edit.isSaving)
                }
            }
        }
        .onAppear { isFocused = true }
        #if !os(visionOS)
            .presentationDetents([.medium, .large])
        #endif
    }

    private var isUnfinished: Bool {
        edit.text == original
            || (!canBeEmpty && edit.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
}
