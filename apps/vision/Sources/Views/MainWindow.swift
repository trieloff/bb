import SwiftUI

/// The active server: its threads and its web app.
struct MainWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    @AppStorage(Preference.glass) private var usesGlass = true
    @AppStorage(Preference.textScale) private var textScale = 1.0
    @SceneStorage("path") private var storedPath = "/"
    @SceneStorage("pathServer") private var storedServer = ""
    @State private var shell: WebShell?

    var body: some View {
        @Bindable var model = model
        Group {
            if model.activeProfile == nil {
                WelcomeView()
            } else {
                Browser(shell: shell)
            }
        }
        .modifier(TalkPlace(shell: shell))
        .background { if let shell { PageParking(shell: shell) } }
        #if os(visionOS)
            .frame(minWidth: 900, minHeight: 600)
        #endif
        .readsBarDirection()
        .sheet(isPresented: $model.isShowingServers) { ServersView() }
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
            shell.open(page)
            model.requestedPage = nil
        }
        .onChange(of: shell?.path) { _, path in
            guard let path, let shell else { return }
            storedPath = path
            storedServer = shell.profile.id
        }
    }

    private func follow(_ url: URL) {
        switch AppModel.link(url) {
        case .pair(let pairing):
            model.offeredPairing = pairing
            model.isShowingServers = true
        case .overview:
            #if os(visionOS)
                openWindow(id: WindowID.overview, value: OverviewKey.only)
            #else
                break
            #endif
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
        // Another window may have asked for a thread before this one was open.
        let page = model.requestedPage
        let path = page?.path ?? (storedServer == profile.id ? storedPath : "/")
        model.requestedPage = nil
        let next = WebShell(
            profile: profile, path: path, model: model,
            style: PageStyle(usesGlass: usesGlass), textScale: textScale)
        if supportsMultipleWindows {
            next.onOpenThread = { openWindow(id: WindowID.thread, value: $0) }
        }
        next.isShowingCard = page?.showsCard == true
        shell = next
    }
}
