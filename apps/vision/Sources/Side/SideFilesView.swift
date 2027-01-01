import SwiftUI

/// The files a thread has to do with: what its agent put aside, and the folder it
/// works in, to look around or search in.
struct SideFilesView: View {
    let room: SideRoom
    /// Nil for where one begins.
    let folder: String?
    @State private var entries: [Entry]?
    @State private var stored: [String] = []
    @State private var found: [Entry]?
    @State private var words = ""
    @State private var failure: String?

    struct Entry: Identifiable, Equatable, Decodable {
        enum Kind: String, Decodable { case file, directory }
        let kind: Kind
        let name, path: String
        var id: String { path }
    }

    var body: some View {
        content
            .task(id: room.place) { await load() }
    }

    @ViewBuilder
    private var content: some View {
        if folder == nil {
            list
                .modifier(FileSearch(words: $words))
                .task(id: words) { await search() }
                .safeAreaBar(edge: .bottom, spacing: 0) { if room.hasRex { terminal } }
        } else {
            list
        }
    }

    private var list: some View {
        List {
            if let found {
                ForEach(found) { row($0, isFound: true) }
            } else {
                if folder == nil {
                    // It has a ground and a margin of its own.
                    SideTabRows(room: room, pane: .files)
                        .listRowInsets(.init(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
                if folder == nil, !stored.isEmpty {
                    Section("Saved by the agent") {
                        ForEach(stored, id: \.self) { path in
                            button((path as NSString).lastPathComponent, file(storage: path))
                        }
                    }
                    if entries?.isEmpty == false {
                        Section("Folder") { ForEach(entries ?? []) { row($0) } }
                    }
                } else {
                    ForEach(entries ?? []) { row($0) }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshedByPulling { await load() }
        .overlay {
            if let failure {
                ContentUnavailableView(
                    "Can’t read this folder", systemImage: "exclamationmark.triangle",
                    description: Text(failure))
            } else if let found, found.isEmpty {
                ContentUnavailableView.search(text: words)
            } else if entries == nil {
                PatientProgress()
            } else if found == nil, entries?.isEmpty == true, stored.isEmpty {
                ContentUnavailableView("No files", systemImage: "folder")
            }
        }
    }

    /// The thread's session in Rex, in the same folder.
    private var terminal: some View {
        Button { Task { await room.openRex() } } label: {
            HStack(spacing: 8) {
                if room.isOpening {
                    ProgressView()
                } else {
                    Image(systemName: "apple.terminal").accessibilityHidden(true)
                }
                Text("Open in Terminal")
            }
        }
        .buttonStyle(.onDetailsRow)
        .disabled(room.isOpening)
        .padding(.vertical, 8)
        .accessibilityIdentifier("side-terminal")
    }

    @ViewBuilder
    private func row(_ entry: Entry, isFound: Bool = false) -> some View {
        if entry.kind == .directory {
            NavigationLink(value: SideRoom.Stop.folder(entry.path)) {
                Label(entry.name, systemImage: "folder").foregroundStyle(Shade.words)
            }
            .listRowBackground(Color.clear)
        } else {
            button(entry.name, file(of: entry, isFound: isFound), isFound: isFound)
        }
    }

    private func button(_ name: String, _ file: SideFile?, isFound: Bool = false) -> some View {
        Button {
            if let file { room.open(.file(file)) }
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).lineLimit(2)
                    if isFound, let folder = file?.folder {
                        Text(folder).font(.subheadline).foregroundStyle(Shade.softWords).lineLimit(1)
                            .truncationMode(.head)
                    }
                }
            } icon: {
                Image(systemName: file?.kind.symbol ?? "document").foregroundStyle(Shade.softWords)
            }
            .foregroundStyle(Shade.words)
        }
        .listRowBackground(Color.clear)
    }

    private func file(storage path: String) -> SideFile {
        .init(
            place: .storage(
                environmentID: room.place.environmentIDs.first, threadID: room.thread.threadID),
            path: path)
    }

    /// One found comes with its path in the folder, others with their whole one.
    private func file(of entry: Entry, isFound: Bool) -> SideFile? {
        if isFound { return room.workspace(entry.path) }
        return FileLink(whole: entry.path).flatMap { room.file(.link($0)) }
    }

    // MARK: - Reading

    private func load() async {
        guard room.place != .init() else { return }
        struct Listing: Decodable { let entries: [Entry] }
        struct Stored: Decodable {
            struct File: Decodable { let path: String }
            let files: [File]
        }
        if folder == nil,
            let data = try? await room.send(
                .init(method: "GET", path: "threads/\(room.thread.threadID)/thread-storage/files")),
            let answer = try? JSONDecoder().decode(Stored.self, from: data)
        {
            stored = answer.files.map(\.path)
        }
        guard let hostID = room.place.hostID, let path = folder ?? room.place.root else {
            entries = []
            return
        }
        do {
            let data = try await room.send(
                .init(
                    method: "GET", path: "hosts/\(hostID)/directory",
                    query: [.init(name: "path", value: path)]))
            entries = try JSONDecoder().decode(Listing.self, from: data).entries
            failure = nil
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            if entries == nil { failure = error.localizedDescription }
        }
    }

    private func search() async {
        let words = words.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return found = nil }
        guard (try? await Task.sleep(for: .milliseconds(200))) != nil,
            let id = room.place.environmentIDs.first
        else { return }
        struct Answer: Decodable { let paths: [Entry] }
        let query = [
            URLQueryItem(name: "query", value: words), .init(name: "limit", value: "60"),
            .init(name: "includeFiles", value: "true"),
            .init(name: "includeDirectories", value: "false"),
        ]
        guard
            let data = try? await room.send(
                .init(method: "GET", path: "environments/\(id)/paths", query: query)),
            let answer = try? JSONDecoder().decode(Answer.self, from: data), !Task.isCancelled
        else { return }
        found = answer.paths
    }
}

/// Where the folder is searched from. On a Mac there's no bar for the system's field.
private struct FileSearch: ViewModifier {
    @Binding var words: String
    private static let prompt = "Name or path"

    func body(content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
            content.safeAreaBar(edge: .top, spacing: 0) {
                SideField(symbol: "magnifyingglass", prompt: Self.prompt, text: $words)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
            }
        #else
            content
                .searchable(text: $words, placement: Self.place, prompt: Self.prompt)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
        #endif
    }

    #if os(visionOS)
        /// The bar has the panes.
        private static let place = SearchFieldPlacement.navigationBarDrawer(displayMode: .always)
    #elseif !targetEnvironment(macCatalyst)
        private static let place = SearchFieldPlacement.automatic
    #endif
}
