import Foundation
import Observation

/// The last few things the person looked for. They may be private: they stay on
/// this device, out of its backups, and unreadable while it's locked.
@MainActor
@Observable
final class RecentSearches {
    static let limit = 5
    static let shared = RecentSearches(
        file: URL.applicationSupportDirectory.appending(path: "recent-searches.json"))

    private(set) var searches: [String]
    @ObservationIgnored private let file: URL

    init(file: URL) {
        self.file = file
        let data = try? Data(contentsOf: file)
        searches = data.flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []
    }

    func add(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > 1 else { return }
        searches.removeAll { $0.localizedCaseInsensitiveCompare(text) == .orderedSame }
        searches = Array(([text] + searches).prefix(Self.limit))
        keep()
    }

    func clear() {
        searches = []
        try? FileManager.default.removeItem(at: file)
    }

    private func keep() {
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(searches),
            (try? data.write(to: file, options: [.atomic, .completeFileProtection])) != nil
        else { return }
        var file = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? file.setResourceValues(values)
    }
}
