import Foundation
import Observation
import SwiftUI
import UIKit
import WebKit

/// What every window shares: the known servers, the active one, its sign-in
/// and its threads.
@MainActor
@Observable
final class AppModel {
    private(set) var profiles: [ServerProfile] = []
    private(set) var activeProfileID: String?
    let board = ThreadBoard()

    struct PageRequest: Equatable {
        let path: String
        /// Whether to put the thread's card in front, to decide right away.
        var showsCard = false
        /// The number of a message to go to there.
        var message: Int?
    }

    /// What the main window should show next, asked for from elsewhere.
    var requestedPage: PageRequest?
    /// The same for one of its tabs.
    var requestedVisit: AppPlaces.Visit?
    /// What another app asked for.
    var requestedCall: LinkCall?
    /// A pairing link waiting for the person to confirm it.
    var offeredPairing: ConnectPairing?
    var isShowingServers = false
    var isShowingOpenSource = false
    var isShowingLinkKey = false
    /// Whether the eye is on the table, on Apple Vision Pro.
    var isEyeOpen = false
    #if os(visionOS)
        /// The design that's open in a window of its own.
        var openDesign: OpenDesign?
        /// The orb of a talk, in the room.
        let orb: OrbHost
    #endif

    @ObservationIgnored private var sessions: [String: ServerSession] = [:]
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let credentials: CredentialStore
    @ObservationIgnored let client: ConnectClient
    @ObservationIgnored private var widgetCalls: WidgetCalls?

    private static let profilesKey = "servers"
    private static let activeKey = "activeServer"
    private static let themesKey = "themes"

    init(
        defaults: UserDefaults = .standard, credentials: CredentialStore = CredentialStore(),
        client: ConnectClient = ConnectClient()
    ) {
        self.defaults = defaults
        self.credentials = credentials
        self.client = client
        #if os(visionOS)
            orb = OrbHost(defaults: defaults)
        #endif
        if let data = defaults.data(forKey: Self.profilesKey),
            let stored = try? JSONDecoder().decode([ServerProfile].self, from: data)
        {
            profiles = stored
        }
        let stored = defaults.string(forKey: Self.activeKey)
        activeProfileID = profiles.first { $0.id == stored }?.id ?? profiles.first?.id
        board.attach(activeProfile.map(session(for:)))
        for profile in profiles where profile.mode == .connect { credentials.share(profile.id) }
        leaveServer()
        if defaults === UserDefaults.standard { widgetCalls = WidgetCalls(board) }
    }

    var activeProfile: ServerProfile? { profile(activeProfileID) }

    func profile(_ id: String?) -> ServerProfile? { profiles.first { $0.id == id } }

    func session(for profile: ServerProfile) -> ServerSession {
        if let session = sessions[profile.id], session.profile.serverURL == profile.serverURL {
            return session
        }
        let session = ServerSession(profile: profile, credentials: credentials, client: client)
        sessions[profile.id] = session
        return session
    }

    func activate(_ id: String) {
        guard id != activeProfileID, let profile = profile(id) else { return }
        activeProfileID = id
        requestedPage = nil
        save()
        board.attach(session(for: profile))
    }

    /// Has the main window show a thread, whichever server it was at.
    func request(_ threadID: String, at profileID: String, showsCard: Bool = false) {
        activate(profileID)
        // The list may leave it out. A thread has an address without its project as well.
        let thread = ThreadReference(
            profileID: profileID, threadID: threadID, projectID: board.anyThread(threadID)?.projectID)
        requestedPage = .init(path: thread.path, showsCard: showsCard)
    }

    /// The theme chosen in this server's bb, as far as it's known; nil if none is.
    func theme(of id: String) -> ColorScheme? {
        switch themes[id] {
        case "dark": .dark
        case "light": .light
        default: nil
        }
    }

    func keep(_ theme: ColorScheme?, of id: String) {
        var themes = themes
        themes[id] = theme.map { $0 == .dark ? "dark" : "light" }
        defaults.set(themes, forKey: Self.themesKey)
    }

    private var themes: [String: String] {
        defaults.dictionary(forKey: Self.themesKey) as? [String: String] ?? [:]
    }

    // MARK: - Adding and removing servers

    func addDirect(url: URL, label: String) async throws {
        try await Self.checkServer(url)
        let profile = ServerProfile(
            id: existing(url)?.id ?? UUID().uuidString,
            label: label.isEmpty ? (url.host() ?? url.absoluteString) : label,
            serverURL: url, mode: .direct)
        add(profile)
    }

    func pair(_ pairing: ConnectPairing, label: String) async throws {
        let redeemed = try await client.redeem(
            pairing, deviceName: "DoubbleVision on \(UIDevice.current.name)")
        try addConnected(
            url: redeemed.serverURL, label: label.isEmpty ? redeemed.handle : label,
            credential: redeemed.credential)
    }

    /// Other servers on the same bb connect account, which the paired
    /// credential opens too.
    func accountServers() async throws -> [ConnectClient.AccountServer] {
        guard let profile = profiles.first(where: { $0.mode == .connect }),
            let credential = credentials.read(profile.id)
        else { return [] }
        let known = Set(profiles.compactMap { ServerAddress.origin($0.serverURL) })
        return try await client.accountServers(server: profile.serverURL, credential: credential)
            .filter { server in ServerAddress.origin(server.url).map { !known.contains($0) } ?? false }
    }

    func add(_ server: ConnectClient.AccountServer) throws {
        guard let base = ConnectPairing.connectBase(of: server.url),
            let sibling = profiles.first(where: {
                $0.mode == .connect && ConnectPairing.connectBase(of: $0.serverURL) == base
            }),
            let credential = credentials.read(sibling.id)
        else { throw ConnectClient.Failure.unauthorized }
        try addConnected(
            url: server.url, label: server.name.isEmpty ? server.handle : server.name,
            credential: credential)
    }

    private func addConnected(url: URL, label: String, credential: String) throws {
        let profile = ServerProfile(
            id: existing(url)?.id ?? UUID().uuidString, label: label, serverURL: url, mode: .connect)
        try credentials.write(credential, for: profile.id)
        add(profile)
    }

    private func existing(_ url: URL) -> ServerProfile? {
        profiles.first { ServerAddress.origin($0.serverURL) == ServerAddress.origin(url)
            && $0.serverURL.path() == url.path() }
    }

    private func add(_ profile: ServerProfile) {
        sessions.removeValue(forKey: profile.id)?.stop()
        if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[index] = profile
        } else {
            profiles.append(profile)
        }
        activeProfileID = profile.id
        requestedPage = nil
        save()
        board.attach(session(for: profile))
    }

    func remove(_ profile: ServerProfile) {
        sessions.removeValue(forKey: profile.id)?.stop()
        credentials.remove(profile.id)
        profiles.removeAll { $0.id == profile.id }
        if activeProfileID == profile.id { activeProfileID = profiles.first?.id }
        save()
        board.attach(activeProfile.map(session(for:)))
        PictureFinder.forget(profile.id)
        Stills.forget(profile.id)
        DiagramStore.shared.forget(profile.id)
        DiagramNotes.shared.forget(profile.id)
        ThreadCovers.forget(profile.id)
        PageToolbar.forget(profile.id, in: .standard)
        ProjectPictures.forget(profile.id)
        ThreadTopics.forget(profile.id)
        keep(nil, of: profile.id)
        guard let host = profile.serverURL.host() else { return }
        PageCookies.shared.forget(host: host)
        Task {
            let store = WKWebsiteDataStore.default()
            let types = WKWebsiteDataStore.allWebsiteDataTypes()
            let records = await store.dataRecords(ofTypes: types).filter {
                $0.displayName == host
            }
            await store.removeData(ofTypes: types, for: records)
            for cookie in await store.httpCookieStore.allCookies() where cookie.domain == host {
                await store.httpCookieStore.deleteCookie(cookie)
            }
        }
    }

    /// Tells the widgets where the app is. A test's model has settings of its own.
    private func leaveServer() {
        guard defaults === UserDefaults.standard else { return }
        let isAnother = AppGroup.server != activeProfile
        AppGroup.server = activeProfile
        NotificationCenter.default.post(name: AppGroup.serverWasLeft, object: nil)
        if isAnother { WidgetCalls.serverHasChanged() }
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(profiles), forKey: Self.profilesKey)
        defaults.set(activeProfileID, forKey: Self.activeKey)
        leaveServer()
    }

    /// Whether a bb server answers at the address, before it's saved.
    private static func checkServer(_ url: URL) async throws {
        struct Health: Decodable { let ok: Bool }
        var request = URLRequest(url: url.appending(path: "health"))
        request.timeoutInterval = 8
        let data: Data
        do {
            data = try await URLSession.shared.data(for: request).0
        } catch {
            throw ServerAddress.Problem(
                message: "Could not reach the server: \(error.localizedDescription)")
        }
        guard (try? JSONDecoder().decode(Health.self, from: data))?.ok == true else {
            throw ServerAddress.Problem(message: "That's not a bb server.")
        }
    }

    // MARK: - Links

    indirect enum Link: Equatable {
        case pair(ConnectPairing?)
        case visit(AppPlaces.Visit)
        case thread(path: String)
        case page(path: String, message: Int? = nil)
        case call(LinkCall)
    }

    /// Reads a `bb://` or `bbvision://` link: `pair?code=…`, `inbox`,
    /// `work`, `projects`, `window/` and a thread's path for a window of its own,
    /// `x-callback-url/` and an action, or a page's path.
    static func link(_ url: URL, on profileID: String? = nil) -> Link? {
        guard AppLink.isOne(url), let host = url.host()?.lowercased() else { return nil }
        switch host {
        // The official app's word for it is the second.
        case "pair", "connect": return .pair(ConnectPairing.parse(url.absoluteString))
        case LinkCall.host: return .call(LinkCall(url, on: profileID))
        case "work": return .visit(.tab(.work))
        // What follows it is a page's path: "projects/proj_…/threads/thr_…".
        case "projects" where url.pathComponents.allSatisfy { $0 == "/" }: return .visit(.tab(.projects))
        case "inbox":
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
            guard let profileID, let thread = value("thread") else { return .visit(.tab(.inbox)) }
            return .visit(
                .inbox(
                    first: .init(
                        profileID: profileID, threadID: thread, projectID: value("project")),
                    entry: value("entry")))
        default: break
        }
        let query = url.query().map { "?\($0)" } ?? ""
        let path = (host == "window" ? "" : "/" + host) + url.path() + query
        guard ServerAddress.isAppPath(path) else { return nil }
        return host == "window"
            ? .thread(path: path) : .page(path: path, message: MessageLink.message(url.fragment()))
    }
}
