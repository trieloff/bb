import SwiftUI

/// Makes a folder on one of the server's machines a project.
struct NewProjectSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var folders: ProjectFolders
    @State private var way: [String] = []
    /// Is given the project's id, before the sheet closes.
    let onAdd: (String) async -> Void

    init(send: @escaping ProjectFolders.Send, onAdd: @escaping (String) async -> Void) {
        _folders = State(initialValue: ProjectFolders(send: send))
        self.onAdd = onAdd
    }

    var body: some View {
        @Bindable var folders = folders
        NavigationStack(path: $way) {
            List {
                if folders.machines.count > 1 {
                    Picker("Machine", selection: $folders.machineID) {
                        ForEach(folders.machines) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .frame(minHeight: RowSize.least - 8)
                }
                if folders.machineID != nil {
                    NavigationLink(value: "") {
                        Label("Choose a folder", systemImage: "folder")
                            .frame(minHeight: RowSize.least - 8)
                    }
                    found
                }
            }
            .overlay { if folders.machines.isEmpty, folders.problem == nil { PatientProgress() } }
            .navigationTitle("New project")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark", role: .cancel) { dismiss() }
                }
            }
            .navigationDestination(for: String.self) { path in
                FolderPage(folders: folders, path: path.isEmpty ? nil : path, way: $way) { path in
                    guard let id = await folders.add(path) else { return }
                    await onAdd(id)
                    dismiss()
                }
            }
        }
        .task { await folders.readMachines() }
        .task(id: folders.machineID) { await folders.readRepositories() }
        .alert(
            "That didn't work",
            isPresented: Binding { folders.problem != nil } set: { if !$0 { folders.problem = nil } }
        ) {
            Button("OK") {}
        } message: {
            Text(folders.problem ?? "")
        }
        #if os(visionOS)
            .frame(width: 560, height: 680)
        #endif
    }

    /// Repositories the agents have been in, a tap from being a project.
    @ViewBuilder
    private var found: some View {
        if let repositories = folders.repositories, !repositories.isEmpty {
            Section("Recent") {
                ForEach(repositories) { repository in
                    NavigationLink(value: repository.path) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(repository.name).lineLimit(1)
                            Text(repository.path)
                                .font(.subheadline)
                                .foregroundStyle(Shade.softWords)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .accessibilityIdentifier("found-repository")
                }
            }
        }
    }
}

/// What's in a folder. The title leads to those around it.
private struct FolderPage: View {
    let folders: ProjectFolders
    /// Nil is where the person's own files are.
    let path: String?
    @Binding var way: [String]
    let add: (String) async -> Void
    @State private var folder: ProjectFolders.Folder?
    @State private var problem: String?
    @State private var isNaming = false
    @State private var name = ""

    private var title: String {
        folder?.name ?? path.map(ProjectFolders.Folder.name(of:)) ?? ""
    }

    var body: some View {
        List {
            ForEach(folder?.folders ?? []) { entry in
                NavigationLink(value: entry.path) {
                    Label(entry.name, systemImage: "folder").lineLimit(1)
                        .frame(minHeight: RowSize.least - 8)
                }
                .accessibilityIdentifier("folder")
            }
        }
        .overlay {
            if let problem {
                ContentUnavailableView(
                    "Couldn’t open it", systemImage: "folder.badge.questionmark",
                    description: Text(problem))
            } else if let folder {
                if folder.folders.isEmpty {
                    ContentUnavailableView("No folders", systemImage: "folder")
                }
            } else {
                PatientProgress()
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(
            SideTitleMenu(title: title) {
                ForEach(folder?.parents ?? [], id: \.self) { parent in
                    Button(ProjectFolders.Folder.name(of: parent), systemImage: "folder") {
                        way.append(parent)
                    }
                }
            })
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New folder", systemImage: "folder.badge.plus") {
                    name = ""
                    isNaming = true
                }
                .disabled(folder == nil)
            }
            // All of the person's files are no project.
            if path != nil {
                #if os(iOS)
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                #endif
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let folder else { return }
                        Task { await add(folder.directory) }
                    }
                    .disabled(folder == nil || folders.isAdding)
                    .accessibilityIdentifier("add-project")
                }
            }
        }
        .alert("New folder", isPresented: $isNaming) {
            TextField("Name", text: $name).textInputAutocapitalization(.never)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let folder, !name.isEmpty else { return }
                Task {
                    guard let path = await folders.makeFolder(named: name, in: folder) else { return }
                    way.append(path)
                    await read()
                }
            }
        }
        .task { await read() }
    }

    private func read() async {
        do {
            folder = try await folders.folder(at: path)
            problem = nil
        } catch is CancellationError {
        } catch {
            if folder == nil, !Task.isCancelled { problem = error.localizedDescription }
        }
    }
}
