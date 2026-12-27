import SwiftUI

/// The active server: its threads and its web app.
struct MainWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    @AppStorage(Preference.glass) private var usesGlass = true
    @AppStorage(Preference.textScale) private var textScale = 1.0
    @SceneStorage("places") private var storedPlaces = ""
    @State private var shell: WebShell?
    @State private var places = AppPlaces()

    var body: some View {
        @Bindable var model = model
        Group {
            if model.activeProfile == nil {
                WelcomeView()
            } else if let shell {
                AppTabs(shell: shell).id(ObjectIdentifier(shell))
            }
        }
        .modifier(TalkStage(shell: shell))
        .environment(places)
        .focusedSceneValue(places)
        #if os(iOS)
            .windowTheme(shell?.theme)
        #endif
        .background { if let shell { PageParking(shell: shell) } }
        #if os(visionOS)
            .frame(minWidth: 900, minHeight: 600)
        #endif
        .readsBarDirection()
        .sheet(isPresented: $model.isShowingServers) { ServersView() }
        .sheet(isPresented: $model.isShowingOpenSource) { OpenSourceView() }
        .onOpenURL { follow($0) }
        #if DEBUG
            // The Simulator asks before it opens a link, so scripts pass theirs
            // at launch: -openLinks "bbvision://overview bbvision://window/…".
            .task {
                let links = UserDefaults.standard.string(forKey: "openLinks") ?? ""
                for link in links.split(separator: " ") {
                    try? await Task.sleep(for: .seconds(2))
                    URL(string: String(link)).map(follow)
                }
            }
        #endif
        .onChange(of: model.activeProfile, initial: true) { _, profile in show(profile) }
        .onChange(of: model.requestedPage) { _, page in
            guard let page, let shell else { return }
            go(to: page, in: shell)
            model.requestedPage = nil
        }
        .onChange(of: model.requestedVisit, initial: true) { _, visit in
            guard let visit else { return }
            places.go(on: visit)
            model.requestedVisit = nil
        }
        .onChange(of: keptPlaces) { _, kept in if let kept { storedPlaces = kept } }
    }

    private var keptPlaces: String? { shell.map { places.kept(for: $0.profile.id) } }

    private func go(to page: AppModel.PageRequest, in shell: WebShell) {
        guard let thread = ThreadReference(profileID: shell.profile.id, path: page.path) else {
            places.page = page.path
            return
        }
        places.reveal(
            thread, isCoordinator: model.board.decisions?.coordinators[thread.threadID] != nil)
        if page.showsCard { shell.open(page) }
    }

    private func follow(_ url: URL) {
        switch AppModel.link(url, on: model.activeProfileID) {
        case .pair(let pairing):
            model.offeredPairing = pairing
            model.isShowingServers = true
        case .overview:
            #if os(visionOS)
                openWindow(id: WindowID.overview, value: RoomKey.only)
            #else
                break
            #endif
        case .visit(let visit):
            model.requestedVisit = visit
        case .thread(let path):
            guard let id = model.activeProfileID,
                let thread = ThreadReference(profileID: id, path: path)
            else { return }
            if supportsMultipleWindows {
                openWindow(id: WindowID.thread, value: thread)
            } else {
                model.requestedPage = .init(path: path)
            }
        case .page(let path):
            model.requestedPage = .init(path: path)
        case nil:
            break
        }
    }

    private func show(_ profile: ServerProfile?) {
        guard let profile else {
            shell = nil
            return
        }
        guard shell?.profile != profile else { return }
        // Another window may have asked for a thread before this one was open. A
        // request for the first page is for beginning anew.
        let page = model.requestedPage
        model.requestedPage = nil
        places = page?.path == "/" ? AppPlaces() : AppPlaces(kept: storedPlaces, for: profile.id)
        let next = WebShell(
            profile: profile, path: "/", model: model, style: PageStyle(usesGlass: usesGlass),
            textScale: textScale)
        if supportsMultipleWindows {
            next.onOpenThread = { openWindow(id: WindowID.thread, value: $0) }
        }
        shell = next
        if let page, page.path != "/" { go(to: page, in: next) }
    }
}
