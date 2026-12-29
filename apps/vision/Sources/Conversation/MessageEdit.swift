import Observation

/// A message as someone changes it.
@MainActor
@Observable
final class MessageEdit {
    var text: String
    private(set) var failure: String?
    /// Also once it's saved, for as long as its sheet takes to close.
    private(set) var isSaving = false
    @ObservationIgnored private let save: (String) async -> String?

    /// - Parameter save: answers why it couldn't be done.
    init(_ text: String, save: @escaping (String) async -> String?) {
        self.text = text
        self.save = save
    }

    /// Answers whether it's done. A second press meanwhile does nothing.
    func finish() async -> Bool {
        guard !isSaving else { return false }
        isSaving = true
        failure = await save(text)
        isSaving = failure == nil
        return failure == nil
    }
}
