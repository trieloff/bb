import SwiftUI

/// What others wrote and the app has in it, with the licence each comes under.
struct OpenSource: Identifiable, Hashable {
    let name, file: String
    var id: String { file }

    static let all = [
        Self(name: "A2UI", file: "license-a2ui"),
        // Its code for conversations, as the web app has it.
        Self(name: "bb", file: "license-bb"),
        Self(name: "Fira Code", file: "license-fira-code"),
        Self(name: "fzf", file: "license-fzf"),
        Self(name: "highlight.js", file: "license-highlight-js"),
        // Its own schemas, which swift-json-schema has in it.
        Self(name: "JSON Schema", file: "license-json-schema"),
        // GitHub's signs for pull requests and issues.
        Self(name: "Octicons", file: "license-octicons"),
        // Runs what a surface calculates.
        Self(name: "QuickJS-NG", file: "license-quickjs-ng"),
        Self(name: "swift-collections", file: "license-swift-collections"),
        Self(name: "swift-json-schema", file: "license-swift-json-schema"),
        Self(name: "zod", file: "license-zod"),
    ]

    /// The licence, with only its paragraphs broken: its lines are longer than a phone's.
    var license: String {
        guard let url = Bundle.main.url(forResource: file, withExtension: "txt"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return "" }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        return lines.split(separator: "").map { $0.joined(separator: " ") }.joined(separator: "\n\n")
    }
}

struct OpenSourceView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(OpenSource.all) { NavigationLink($0.name, value: $0) }
                .navigationTitle("Open source")
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for: OpenSource.self) { part in
                    ScrollView {
                        Text(part.license)
                            .font(.subheadline)
                            .textSelection(.enabled)
                            .frame(maxWidth: ThreadColumn.measure, alignment: .leading)
                            .padding(ThreadColumn.margin)
                            .frame(maxWidth: .infinity)
                    }
                    .navigationTitle(part.name)
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done", role: .close) { dismiss() } }
                }
        }
        .accessibilityIdentifier("open-source")
        #if os(visionOS)
            .frame(minWidth: 620, minHeight: 640)
        #endif
    }
}
