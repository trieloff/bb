import SwiftUI

/// The active server: its threads and its web app.
struct MainWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    @AppStorage(Preference.glass) private var usesGlass = true
    @SceneStorage("places") private var storedPlaces = ""
    @State private var shell: WebShell?
    @State private var places = AppPlaces()
    @State private var awaited = AwaitedCall()
    @Namespace private var barSpace

    var body: some View {
        @Bindable var model = model
        Group {
            if model.activeProfile == nil {
                WelcomeView()
            } else if let shell {
                AppTabs(shell: shell).id(ObjectIdentifier(shell))
            } else {
                // Without any view, nothing below would ever run, and the window stay empty.
                Color.clear
            }
        }
        .modifier(TalkStage(shell: shell))
        .modifier(GrantsTalks(shell: shell))
        .keepsKeysOut()
        .modifier(AnswersCalls(shell: shell, awaited: awaited, open: follow))
        .environment(places)
        .environment(\.barSpace, barSpace)
        .focusedSceneValue(places)
        #if os(iOS)
            .windowTheme(shell?.theme)
        #endif
        .background { if let shell { PageParking(shell: shell) } }
        #if os(visionOS)
            .frame(minWidth: 900, minHeight: 600)
        #endif
        .readsBarDirection()
        .presentsSheet(isPresented: $model.isShowingServers) { ServersView().grownFromBar(places, in: barSpace) }
        .presentsSheet(isPresented: $model.isShowingLinkKey) { LinkKeyView().grownFromBar(places, in: barSpace) }
        .presentsSheet(isPresented: $model.isShowingOpenSource) { OpenSourceView().grownFromBar(places, in: barSpace) }
        .onOpenURL { follow($0) }
        #if DEBUG
            // The Simulator asks before it opens a link, so scripts pass theirs
            // at launch: -openLinks "bbvision://projects bbvision://window/…".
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
            // A project's own page is the one for a new thread there.
            let parts = page.path.split(separator: "/")
            if parts.count == 2, parts[0] == "projects", !parts[1].contains("?") {
                places.begin(in: String(parts[1]), with: shell)
            } else {
                places.page = page.path
            }
            return
        }
        if let message = page.message { shell.conversation.find(message, in: thread.threadID) }
        places.reveal(
            thread, isCoordinator: model.board.decisions?.coordinators[thread.threadID] != nil)
        if page.showsCard { shell.open(page) }
    }

    private func follow(_ url: URL) {
        guard let link = AppModel.link(url, on: model.activeProfileID) else { return }
        // It may close what the last one opened, which isn't the person's doing.
        awaited.forget()
        follow(link)
    }

    private func follow(_ link: AppModel.Link) {
        switch link {
        case .pair(let pairing):
            model.offeredPairing = pairing
            model.isShowingServers = true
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
        case .page(let path, let message):
            model.requestedPage = .init(path: path, message: message)
        case .call(let call):
            model.requestedCall = call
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
            profile: profile, path: "/", model: model, style: PageStyle(usesGlass: usesGlass))
        if supportsMultipleWindows {
            next.onOpenThread = { openWindow(id: WindowID.thread, value: $0) }
        }
        shell = next
        if let page, page.path != "/" { go(to: page, in: next) }
    }
}
