import SwiftUI

/// Where what there is to know about a thread shows: in a sheet where the
/// thread has all of the display, and in a column beside it elsewhere. It goes
/// around the thread's navigation stack, whose bar the system's column would
/// otherwise keep to itself.
struct DetailsPlace: ViewModifier {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    let tab: AppTab
    @State private var width = 0.0

    func body(content: Content) -> some View {
        Group {
            if places.isStacked {
                content.sheet(isPresented: isPresented) {
                    NavigationStack {
                        details
                            .navigationTitle("Details")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button("Close", systemImage: "xmark", role: .cancel) {
                                        places.showsDetails = false
                                    }
                                }
                            }
                    }
                    .presentationDetents([.medium, .large])
                }
            } else {
                #if os(visionOS)
                    // The system has no inspector there.
                    HStack(spacing: 0) {
                        content
                        if isPresented.wrappedValue {
                            Divider()
                            details.frame(width: 340).transition(.move(edge: .trailing))
                        }
                    }
                    .animation(.default, value: isPresented.wrappedValue)
                #else
                    content.inspector(isPresented: isPresented) {
                        details.inspectorColumnWidth(min: 270, ideal: 320, max: 400)
                    }
                #endif
            }
        }
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .onChange(of: places.showsDetails) { _, isShown in
            // The messages need room, too.
            if isShown, isOnShow, !places.isStacked, width < 700 { places.showsList = false }
        }
    }

    @ViewBuilder
    private var details: some View {
        if let thread = places.threads[tab] { ThreadDetails(shell: shell, thread: thread) }
    }

    private var isOnShow: Bool { places.tab == tab && places.threads[tab] != nil }

    private var isPresented: Binding<Bool> {
        Binding { places.showsDetails && isOnShow } set: { isShown in
            if isOnShow { places.showsDetails = isShown }
        }
    }
}

/// What there is to know about a thread, with what the board and the page's
/// header have of it.
struct ThreadDetails: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.openURL) private var openURL
    let shell: WebShell
    let thread: ThreadReference

    var body: some View {
        let summary = model.board.thread(thread.threadID)
        List {
            if let summary {
                Section {
                    LabeledContent("Project", value: summary.projectName)
                    LabeledContent("Status", value: summary.state.label)
                }
                let pulls = model.board.pullRequests(of: summary)
                if !pulls.isEmpty {
                    Section("Pull requests") {
                        ForEach(pulls) { pull in
                            Button("Pull request #\(String(pull.number))") { openURL(pull.url) }
                        }
                    }
                }
                let others = related(to: summary)
                if !others.isEmpty {
                    Section("Related threads") {
                        ForEach(others) { other in
                            Button(other.title) { open(other) }
                        }
                    }
                }
            }
            Section {
                ForEach(shell.toolbar.header?.items ?? []) { HeaderButton(shell: shell, item: $0) }
                if shell.toolbar.header?.panel != nil {
                    PanelButton(shell: shell) { if places.isStacked { places.showsDetails = false } }
                }
            }
        }
        .accessibilityIdentifier("thread-details")
    }

    /// The one that started it, and those it started.
    private func related(to thread: ThreadSummary) -> [ThreadSummary] {
        model.board.threads.filter { $0.id == thread.parentID || $0.parentID == thread.id }
    }

    private func open(_ other: ThreadSummary) {
        if places.isStacked { places.showsDetails = false }
        places.follow(
            ThreadReference(
                profileID: thread.profileID, threadID: other.id, projectID: other.projectID))
    }
}
