import Observation
import SwiftUI
import UIKit
import WebKit

/// One window's web page: a server's web app, and the native side of its bridge.
@MainActor
@Observable
final class WebShell: NSObject {
    enum Phase: Equatable {
        case connecting
        case loading
        case ready
        case needsPairing
        case failed(String)
    }

    let profile: ServerProfile
    private(set) var phase: Phase = .connecting
    private(set) var path: String {
        didSet {
            // Another thread's card is no longer asked for.
            if !isShowingCard { threadWithCard = nil }
            if !isAtNewThread { usesPageToBegin = false }
        }
    }

    /// The theme chosen in bb's settings, or nil while it follows the system. The page only
    /// says so once it has loaded, so until then it's the one from last time.
    private(set) var theme: ColorScheme? {
        didSet { if theme != oldValue { model.keep(theme, of: profile.id) } }
    }
    /// The buttons the page would have in a bar.
    let toolbar: PageToolbar
    @ObservationIgnored private var offering: Task<Void, Never>?
    /// Where the page can go besides its threads.
    let places = PagePlaces()
    /// What waits for the person, as far as they are with it.
    let inbox = InboxFocus()
    /// What the page's own message box has that the app's doesn't.
    let box = PageBox()
    /// How high the place for the messages and the box is.
    var room = 800.0
    /// Whether a fold runs across the window, so that it stands like a laptop.
    var isFoldedAcross = false
    /// Whether the person wants bb's own page for a new thread.
    var usesPageToBegin = false
    /// The project to begin a thread for, until the app's page for that has it. bb
    /// has no address for one.
    var projectToBegin: String?
    /// What the page asks in a dialog.
    let dialogs = PageDialogs()
    let notices = PageNotices()
    /// Talking with bb, which goes on wherever the page is.
    let talk = PageTalk()
    /// The place the page has for a thread's messages.
    let conversation: PageConversation
    /// Reads threads before the person gets to them.
    let ahead: ThreadsAhead
    /// What's open beside the thread.
    let side = Side()
    /// The colours of the thread on show, for what stands beside it.
    var sky: SkyColours?
    /// Whether the bar over that thread lies on its picture.
    var isBarOnPicture = false
    /// The colours and fonts of its theme.
    let look = PageLook()
    /// The thread whose card the person looks at, or wants to once it's there.
    private var threadWithCard: String?
    /// Whether the person looks into how full the agent's context is.
    var showsContext = false {
        didSet { if showsContext != oldValue { composer.follow(.memory, isOpen: showsContext) } }
    }
    /// The sign in the message box that the person looks into.
    var openPill: Pill? {
        didSet {
            if (openPill == nil) != (oldValue == nil) {
                composer.follow(.pill, isOpen: openPill != nil)
            }
        }
    }
    /// Closes what the person opened from the thread's message box.
    func closePanels() {
        guard openPill != nil || showsContext || isShowingCard else { return }
        (openPill, showsContext, isShowingCard) = (nil, false, false)
        // The box would take the keyboard back.
        composer.requestFocus(false)
    }
    /// What the page has the person choose from.
    private(set) var choices: PageChoices? {
        didSet { composer.follow(.choices, isOpen: choices != nil) }
    }

    /// Shows a thread's things in the Inbox, one of them in front. Nil in a
    /// window without one.
    @ObservationIgnored var onShowInbox: ((ThreadReference, Attention.Entry.ID) -> Void)?
    /// Opens a thread the page wants in a window of its own.
    @ObservationIgnored var onOpenThread: ((ThreadReference) -> Void)?
    /// The page's sidebar button, which the native list answers.
    @ObservationIgnored var onToggleList: (() -> Void)?

    @ObservationIgnored let webView: PageWebView
    /// Where the page can wait while no view shows it. What covers a window has
    /// a place of its own, and may take the window's out of it.
    @ObservationIgnored let parkings = NSHashTable<UIView>.weakObjects()
    /// The views that show the page, or did while they were in the window.
    @ObservationIgnored let hosts = NSHashTable<PageHost>.weakObjects()
    @ObservationIgnored let model: AppModel
    @ObservationIgnored private let session: ServerSession
    /// What's being written, by place.
    @ObservationIgnored private var composers: [String: Composer] = [:]
    @ObservationIgnored let server: PromptServer
    /// Looks for what the search didn't find.
    @ObservationIgnored let agentSearch: AgentSearch
    @ObservationIgnored private let voice = VoiceRecorder()
    @ObservationIgnored private var style: PageStyle
    /// Whether the page can go to a path without loading again.
    @ObservationIgnored private var pageNavigates = false
    /// Whether the server's web app has bb's larger touch targets. Without
    /// them the whole page is enlarged instead.
    @ObservationIgnored private var hasLargeTargets = true
    @ObservationIgnored private var departures = Departures()
    @ObservationIgnored private var hasStarted = false
    /// Whether it couldn't start because bb connect was out of reach.
    @ObservationIgnored private var lacksSignIn = false
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private var downloads: [ObjectIdentifier: URL] = [:]
    /// What of the page's header the app shows in its place.
    @ObservationIgnored private var barParts: [BarPart] = []
    @ObservationIgnored private lazy var menus = PageMenuPresenter(webView: webView) {
        [weak self] function, arguments in
        await self?.call("__bbVisionMenus", function, arguments)
    }

    /// Those of all windows.
    private static let all = NSHashTable<WebShell>.weakObjects()
    /// Whether somebody talks with bb in any of them, so that nothing else may make a sound.
    static var isTalking: Bool { all.allObjects.contains { $0.talk.call?.isLive == true } }

    static let handlerName = "bbShell"
    static let menuHandlerName = "bbMenus"
    static let pageHandlerName = "bbPage"
    static let enlargedPageScale = 1.25

    init(profile: ServerProfile, path: String, model: AppModel, style: PageStyle) {
        self.profile = profile
        self.path = path
        self.model = model
        self.style = style
        session = model.session(for: profile)
        server = PromptServer(session: session)
        agentSearch = AgentSearch(server: server)
        conversation = PageConversation()
        ahead = ThreadsAhead(conversations: conversation, board: model.board, profileID: profile.id)
        toolbar = PageToolbar(server: profile.id, memory: .standard)
        theme = model.theme(of: profile.id)

        #if DEBUG
            webView = Rehearsal.shared.takeWebView() ?? Self.makeWebView()
        #else
            webView = Self.makeWebView()
        #endif
        super.init()
        Self.all.add(self)

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
            [weak self] (_: PageWebView, _) in self?.applyZoom()
        }
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        // The app's own messages show through the page.
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        #if os(visionOS)
            webView.underPageBackgroundColor = .clear
            // The window is dark glass, so pages that follow the system match it.
            webView.overrideUserInterfaceStyle = .dark
        #else
            // The page keeps clear of the bar by itself, and the app's messages
            // have an edge of their own there.
            webView.scrollView.topEdgeEffect.isHidden = true
            // Behind a thread it would blur the box that stands over the messages.
            webView.scrollView.bottomEdgeEffect.isHidden = true
        #endif
        #if DEBUG
            webView.isInspectable = true
        #endif
        for name in [Self.handlerName, Self.menuHandlerName, Self.pageHandlerName] {
            webView.configuration.userContentController.add(MessageRelay(shell: self), name: name)
        }
        webView.configuration.userContentController.addScriptMessageHandler(
            PictureRelay(), contentWorld: .page, name: PictureRelay.name)
        toolbar.onLatePress = { [weak self] in self?.tellToolbar("run", [$0.id, $0.choice ?? NSNull()]) }
        box.page = { [weak self] function, arguments in
            self?.tell("__bbVisionBox", function, arguments)
        }
        box.ask = { [weak self] function, arguments in
            await self?.call("__bbVisionBox", function, arguments)
        }
        box.onOpenMenu = { [weak self] opener in self?.menus.expect(from: opener) }
        conversation.page = { [weak self] function, arguments in
            self?.tell("__bbVisionConversation", function, arguments)
        }
        conversation.make = { [weak self] thread in
            guard let self else { return nil }
            let conversation = Conversation(
                threadID: thread.threadID, projectID: thread.projectID, session: self.session)
            let board = self.model.board
            conversation.readBefore = { [weak board] in board?.thread(thread.threadID)?.readAt }
            conversation.onTabsChange = { [weak self] in self?.side.tabsDidChange(of: thread.threadID) }
            let server = self.profile.id
            conversation.onSignal = { [weak board] signal in
                guard let board, board.session?.profile.id == server else { return }
                if let signal { board.agenda.hear(signal) } else { board.agenda.reconnect() }
            }
            conversation.onLeave = { [weak self] in self?.ahead.lookSoon() }
            return conversation
        }
        look.read = { [weak self] names in
            await self?.call("__bbVisionConversation", "look", [names]) as? String
        }
        dialogs.page = { [weak self] function, arguments in
            self?.tell("__bbVisionDialogs", function, arguments)
        }
        dialogs.onOpenMenu = { [weak self] view in
            self?.menus.expect(
                from: .init(frame: view.convert(view.bounds, to: nil), view: view))
        }
        notices.page = { [weak self] function, arguments in
            self?.tell("__bbVisionNotices", function, arguments)
        }
        notices.ending = { [weak model] in model?.board.ending ?? .archived }
        notices.onOpenMenu = { [weak self] frame in
            self?.menus.expect(from: .init(frame: frame))
        }
        talk.page = { [weak self] function, arguments in
            self?.tell("__bbVisionTalk", function, arguments)
        }
        talk.ask = { [weak self] function in await self?.call("__bbVisionTalk", function) }
        talk.onAnswer = { [weak self] in self?.refreshInbox() }
        menus.onChoices = { [weak self] in self?.choices = $0 }
        menus.onMenu = { [weak self] in self?.composer.follow(.menu, isOpen: $0) }
        webView.onInsetsChange = { [weak self] insets in self?.sendInsets(insets) }
        webView.keyboardTaken = { [weak self] in self?.composer.editingSince }
        side.attach(to: self)
        inbox.shell = self
        installScripts()
    }

    static func makeWebView() -> PageWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.applicationNameForUserAgent = "bbVision/\(appVersion)"
        return PageWebView(
            frame: CGRect(x: 0, y: 0, width: 1000, height: 800), configuration: configuration)
    }

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    var thread: ThreadReference? { ThreadReference(profileID: profile.id, path: path) }

    /// What the message box or its place asks the window to show.
    var request: DecisionRequest?

    /// What the thread's agent stopped for, if the app is the one to ask.
    var ask: ThreadAsk? { conversation.current?.pending.ask }

    /// What the thread's agent put before the person.
    var card: DecisionInbox.Card? {
        guard takesCards, let thread else { return nil }
        return model.board.card(of: thread.threadID)
    }

    /// Whether the thread's card has something to decide, on show already or not.
    var hasOpenCard: Bool {
        thread.flatMap { model.board.card(of: $0.threadID) }?.isOpen == true
    }

    /// Whether the person looks at the thread's card.
    var isShowingCard: Bool {
        get { threadWithCard != nil && threadWithCard == thread?.threadID }
        set { threadWithCard = newValue ? thread?.threadID : nil }
    }

    /// Whether the app shows what waits for the person in the page's place. The
    /// board only knows that of the active server.
    var takesInbox: Bool { profile.id == model.activeProfileID && model.board.inbox != nil }

    /// The same for the thread's card. It shows with the message box.
    var takesCards: Bool { takesInbox && showsThread }

    // MARK: - Writing

    /// Whether the page's thread has the app's message box, and its messages as
    /// well unless only the page could load them.
    var showsThread: Bool {
        guard let thread else { return false }
        return conversation.current.map { $0.threadID == thread.threadID } ?? true
    }

    private var isAtNewThread: Bool {
        let parts = path.prefix { $0 != "?" && $0 != "#" }.split(separator: "/")
        return parts.isEmpty || parts.count == 2 && parts[0] == "projects"
    }

    /// Whether the app has a page of its own for a new thread here.
    var beginsThread: Bool { isAtNewThread && !usesPageToBegin }

    /// What's being written where the page is.
    var composer: Composer { composer(at: thread.map(MessageBox.Place.thread) ?? .newThread) }

    /// Has bb's code know the archived threads, for the palette to find them, too.
    func learnArchived(with engine: TimelineEngine) async { await server.learnArchived(with: engine) }

    func composer(at place: MessageBox.Place) -> Composer {
        if let known = composers[place.id] { return known }
        let composer = Composer(
            place: place, server: server, drafts: .of(profile.id),
            page: { [weak self] function, arguments in
                guard self?.phase == .ready else { return nil }
                return await self?.call("__bbVisionBox", function, arguments)
            })
        if case .thread(let thread) = place {
            composer.conversation = { [weak self] in self?.conversation.known(thread.threadID) }
        }
        composer.knownWords = { [weak self] in self?.model.board.words.known ?? KnownWords([]) }
        composer.coordinators = { [weak self] in
            self?.model.board.decisions?.coordinators.keys.sorted() ?? []
        }
        composer.onStart = { [weak self] thread, problem in
            guard let self else { return }
            open(thread.path)
            if let problem { self.composer(at: .thread(thread)).problem = problem }
            if profile.id == model.activeProfileID { Task { await self.model.board.refreshAll() } }
        }
        composer.onShortcut = { [weak self] key, modifiers in
            self?.tell("__bbVisionBox", "key", [key, modifiers])
        }
        composer.onHandOver = { [weak self] in
            // Only once the web view has the keyboard does WebKit take note of
            // where in the page it goes.
            guard let self, webView.takeKeyboard() else { return }
            tell("__bbVisionBox", "refocus", [])
        }
        composers[place.id] = composer
        return composer
    }

    /// What the page leaves to the app of its own message box.
    var boxRole: PageBox.Role {
        PageBox.Role(
            isTaken: showsThread || beginsThread,
            showsAsks: showsThread && conversation.current?.pending.isForPage != false,
            begins: beginsThread)
    }

    /// The person closed the page's choices.
    func leaveChoices() {
        choices?.dismiss()
        choices = nil
    }

    /// Keeps the page in the window, unseen, once no view shows it. Outside of
    /// one WebKit would cut off its microphone and sound, as in a voice call.
    func park() {
        guard let parking = parkings.allObjects.first(where: { $0.window != nil }) else { return }
        let size = webView.bounds.size
        webView.translatesAutoresizingMaskIntoConstraints = true
        webView.autoresizingMask = []
        parking.addSubview(webView)
        webView.frame = CGRect(origin: .zero, size: size)
    }

    // MARK: - Loading

    /// Opens the page, unless an earlier view of it already did.
    func startOnce() async {
        guard !hasStarted else { return }
        await start()
    }

    func start() async {
        hasStarted = true
        lacksSignIn = false
        phase = .connecting
        await session.prepare()
        switch session.state {
        case .ready:
            load(path)
        case .needsPairing:
            phase = .needsPairing
        case .failed(let detail):
            lacksSignIn = true
            phase = .failed(detail)
        case .idle, .connecting:
            break
        }
    }

    func reload() async { await start() }

    /// Whether the page's server lets the app in.
    var isSignedIn: Bool { session.state == .ready }

    /// The page that couldn't load for want of a sign-in does now.
    func signedIn() async {
        guard isSignedIn, lacksSignIn else { return }
        await start()
    }

    private func load(_ path: String) {
        guard let url = ServerAddress.pageURL(server: profile.serverURL, path: path) else { return }
        self.path = path
        phase = .loading
        pageNavigates = false
        voice.discard()
        choices = nil
        offering?.cancel()
        toolbar.clear()
        places.leave()
        box.clear()
        conversation.clear()
        dialogs.clear()
        notices.clear()
        talk.clear()
        webView.load(URLRequest(url: url))
    }

    func open(_ path: String) {
        guard ServerAddress.isAppPath(path) else { return }
        guard path != self.path || phase != .ready else { return }
        if path != self.path { departures.leave(self.path, for: path) }
        if phase == .ready, pageNavigates {
            self.path = path
            send(["type": "navigate", "path": path])
        } else if phase == .connecting {
            self.path = path
        } else {
            load(path)
        }
    }

    /// The same, and to a message there.
    func open(_ path: String, message: Int?) {
        if let message, let thread = ThreadReference(profileID: profile.id, path: path) {
            conversation.find(message, in: thread.threadID)
        }
        open(path)
    }

    func open(_ page: AppModel.PageRequest) {
        open(page.path)
        if page.showsCard { isShowingCard = true }
    }

    func open(threadID id: String, message: Int? = nil) {
        // The list may not be here yet, or leave it out. A thread has an address without its
        // project as well.
        let project = model.board.anyThread(id)?.projectID
        open(
            ThreadReference(profileID: profile.id, threadID: id, projectID: project).path,
            message: message)
    }

    /// The page's address, to share.
    var link: URL? { ServerAddress.pageURL(server: profile.serverURL, path: path) }

    /// The window came back to the front.
    func resume() async {
        await session.prepare()
        if session.state == .needsPairing {
            phase = .needsPairing
        } else if phase == .ready {
            send(["type": "resume"])
        }
    }

    // MARK: - Appearance

    func apply(style: PageStyle) {
        guard style != self.style else { return }
        self.style = style
        installScripts()
        webView.evaluateJavaScript(style.updateScript)
    }

    var pageStyle: PageStyle { style }

    private func applyZoom() {
        let scale = PageStyle.scale(for: webView.traitCollection)
        webView.evaluateJavaScript(
            PageStyle.scaleScript(scale * (hasLargeTargets ? 1 : Self.enlargedPageScale)))
    }

    private func readLargeTargets() async {
        #if !os(visionOS)
            // bb sizes its controls for fingers by itself.
            applyZoom()
        #else
            await readRoomTargets()
        #endif
    }

    private func readRoomTargets() async {
        let result = try? await webView.evaluateJavaScript(
            "document.documentElement.dataset.touchTargets === 'large'"
                + " || localStorage.getItem('bb.largeTouchTargets') === 'false'")
        hasLargeTargets = result as? Bool ?? false
        applyZoom()
    }

    private func installScripts() {
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()
        let handshake = BridgeHandshake(
            profile: profile, profiles: model.profiles, appVersion: Self.appVersion,
            safeArea: .init(webView.safeAreaInsets), hasHaptics: PageHaptic.isSupported)
        guard let bridge = Self.source("bridge"), let menus = Self.source("menus"),
            let page = Self.source("page"), let toolbar = Self.source("toolbar"),
            let places = Self.source("places"), let conversation = Self.source("conversation"),
            let box = Self.source("box"),
            let dialogs = Self.source("dialogs"), let notices = Self.source("notices"),
            let home = Self.source("home"), let pictures = Self.source("pictures"),
            let talk = Self.source("talk"),
            let script = try? handshake.script(bridge: bridge)
        else {
            assertionFailure("The app is missing its page scripts")
            return
        }
        var sources = [
            style.script, script, menus + "\ninstallMenus();", toolbar + "\ninstallToolbar();",
            places + "\ninstallPlaces();",
            conversation
                + "\ninstallConversation();",
            box + "\ninstallBox();",
            dialogs + "\ninstallDialogs();", notices + "\ninstallNotices();",
            home + "\ninstallHome();", pictures + "\ninstallPictures();",
            talk + "\ninstallTalk();",
        ]
        #if !os(visionOS)
            sources.append(page + "\ninstallPage();")
        #endif
        for source in sources {
            controller.addUserScript(
                WKUserScript(
                    source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
    }

    private static func source(_ name: String) -> String? {
        Bundle.main.url(forResource: name, withExtension: "js")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    // MARK: - Bridge

    func sendServers() {
        installScripts()
        guard
            let data = try? JSONEncoder().encode(
                BridgeHandshake.servers(model.profiles, active: profile.id)),
            let servers = try? JSONSerialization.jsonObject(with: data)
        else { return }
        send(["type": "servers", "servers": servers])
    }

    private func sendInsets(_ insets: UIEdgeInsets) {
        let safeArea = BridgeHandshake.Insets(insets)
        send([
            "type": "safe-area",
            "safeArea": [
                "top": safeArea.top, "right": safeArea.right, "bottom": safeArea.bottom,
                "left": safeArea.left,
            ],
        ])
    }

    private func send(_ event: [String: Any]) {
        webView.callAsyncJavaScript(
            "window.bb?.native?.__receive?.(event)", arguments: ["event": event], in: nil,
            in: .page)
    }

    /// Calls a function of what one of the app's scripts left in the page.
    func call(_ script: String, _ function: String, _ arguments: [Any] = []) async -> Any? {
        try? await webView.callAsyncJavaScript(
            "return await window[script]?.[name](...values)",
            arguments: ["script": script, "name": function, "values": arguments], in: nil,
            contentWorld: .page)
    }

    /// Doesn't wait for the function, nor lets a later call overtake it.
    private func tell(_ script: String, _ function: String, _ arguments: [Any]) {
        webView.callAsyncJavaScript(
            "window[script]?.[name](...values)",
            arguments: ["script": script, "name": function, "values": arguments], in: nil,
            in: .page)
    }

    // MARK: - Toolbar

    /// How long plugins may take to offer their buttons once the page is there.
    private static let pluginTime = Duration.seconds(10)

    private func awaitPlugins() {
        offering?.cancel()
        offering = Task { [weak self] in
            guard (try? await Task.sleep(for: Self.pluginTime)) != nil else { return }
            self?.toolbar.giveUp()
        }
    }

    private func tellToolbar(_ function: String, _ arguments: [Any] = []) {
        tell("__bbVisionToolbar", function, arguments)
    }

    /// The parts of the page's header that a bar can show in its place.
    enum BarPart: String { case list, panel, menu, header, card }

    func take(_ parts: [BarPart]) {
        guard parts != barParts else { return }
        barParts = parts
        applyBar()
    }

    func applyBar() {
        let parts = barParts + (takesCards ? [.card] : [])
        tellToolbar("take", [parts.map(\.rawValue)])
        tell("__bbVisionHome", "take", [takesInbox])
    }

    /// Runs what a plugin offered, or one of the choices in its menu.
    func run(_ item: PageToolbar.Item, choice: PageToolbar.Item? = nil) {
        guard !item.isDisabled, !toolbar.waits(item, choice: choice) else { return }
        tellToolbar("run", [item.id, choice?.id ?? NSNull()])
    }

    /// `frame` is where the button is in the window, for a menu to open from.
    func pressHeader(_ item: PageToolbar.Item, at frame: CGRect) {
        menus.expect(from: .init(frame: frame))
        tellToolbar("pressHeader", [item.id])
    }

    func togglePanel() { tellToolbar("togglePanel") }

    func toggleSections() { tell("__bbVisionPlaces", "toggleSections", []) }

    /// The tab the page has in front in its right panel.
    func openTab(of threadID: String) async -> SideTab? {
        let answer = try? await webView.callAsyncJavaScript(
            """
            const key = `bb.thread.fixedPanelTabsState-${encodeURIComponent(thread)}-1`;
            const { tabs, activeTabId } = JSON.parse(localStorage.getItem(key)).secondary;
            return JSON.stringify(tabs.find((tab) => tab.id === activeTabId));
            """, arguments: ["thread": threadID], in: nil, contentWorld: .page)
        guard let json = answer as? String else { return nil }
        return (try? JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))).flatMap(SideTab.init)
    }

    func scrollToTop() { tellToolbar("scrollToTop") }

    /// Opens the page's menu for its thread, with the app's own items above and
    /// below. It waits for a page that's still on the thread before. Without a page, it's
    /// the lists' menu for it.
    func openThreadMenu(
        at frame: CGRect, after first: [UIMenuElement], adding additions: [UIMenuElement],
        otherwise parts: [MenuPart]
    ) {
        guard phase == .ready else {
            let own = UIMenu(parts) { [weak self] _ in self?.shareLink(from: frame) }
            menus.show(ours: first, own.children, at: frame)
            return
        }
        guard let thread else { return }
        menus.expect(from: .init(frame: frame, first: first, additions: additions))
        tellToolbar("openMenu", [thread.threadID])
    }

    private func respond(_ id: String, _ result: Any = NSNull()) {
        send(["type": "response", "id": id, "response": ["ok": true, "result": result]])
    }

    private func fail(_ id: String, _ error: String) {
        send(["type": "response", "id": id, "response": ["ok": false, "error": error]])
    }

    fileprivate func receive(_ message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let url = message.frameInfo.request.url,
            ServerAddress.origin(url) == ServerAddress.origin(profile.serverURL),
            let json = message.body as? String
        else { return }
        if message.name == Self.menuHandlerName {
            if let parsed = PageMenuMessage(json: json) {
                menus.receive(parsed, scale: webView.scrollView.zoomScale)
            }
            return
        }
        if message.name == Self.pageHandlerName {
            guard let parsed = PageMessage(json: json) else { return }
            switch parsed {
            case .sidebar: onToggleList?()
            case .theme(let theme): self.theme = theme
            case .items, .level, .header: toolbar.receive(parsed)
            case .places(let places): self.places.receive(places)
            case .sections(let areOffered): places.hasSections = areOffered
            case .box(let state): box.receive(state)
            case .draft(let key, let draft):
                for composer in composers.values { composer.hear(draft, under: key) }
            case .conversation(let state):
                conversation.receive(state, scale: webView.scrollView.zoomScale)
            case .dialog(let dialog): dialogs.receive(dialog)
            case .notices(let state): notices.receive(state)
            case .card: refreshInbox()
            case .talk(let report): talk.receive(report)
            case .talkLevels(let levels): talk.hear(levels)
            }
            return
        }
        guard let parsed = BridgeMessage(json: json) else { return }
        switch parsed {
        case .ready(let path):
            // Another page is on its way already.
            if departures.isLate(path) { break }
            self.path = path
            phase = .ready
            awaitPlugins()
            applyBar()
            box.introduce()
            conversation.introduce()
            Task { await readLargeTargets() }
        case .title(_, let path):
            if departures.isLate(path) { break }
            departures.arrive()
            self.path = path
        case .capabilities(let capabilities):
            pageNavigates = capabilities.contains("navigate")
        case .haptic(let haptic):
            haptic.play(in: webView)
        case .openExternal(let url):
            UIApplication.shared.open(url)
        case .openNative:
            model.isShowingServers = true
        case .switchServer(let id):
            model.activate(id)
        case .request(let id, let request):
            Task { await answer(id, request) }
        }
    }

    /// Something changed about what waits.
    private func refreshInbox() {
        guard profile.id == model.activeProfileID else { return }
        Task { await model.board.refreshInbox() }
    }

    private func answer(_ id: String, _ request: BridgeMessage.Request) async {
        switch request {
        case .voice(let action):
            guard profile.serverURL.scheme == "https" else {
                fail(id, "Voice recording isn't available on this page")
                return
            }
            do {
                switch action {
                case .start:
                    SoundTurn.clear()
                    try await voice.start { [weak self] level in
                        self?.send(["type": "voice-level", "level": level])
                    }
                    respond(id)
                case .stop:
                    respond(id, try voice.stop())
                case .discard:
                    voice.discard()
                    respond(id)
                }
            } catch {
                fail(id, error.localizedDescription)
            }
        case .openApplication(let url):
            if await UIApplication.shared.open(url) {
                respond(id)
            } else {
                fail(id, "No app on this device opens that link.")
            }
        case .share(let title, let text, let url):
            var items: [Any] = []
            if let text, !text.isEmpty { items.append(text) }
            if let url { items.append(url) }
            let shared = await share(items, title: title)
            respond(id, ["shared": shared])
        case .renewSession:
            guard profile.mode == .connect else {
                respond(id, ["renewed": false])
                return
            }
            await session.prepare(force: true)
            if session.state == .needsPairing { phase = .needsPairing }
            respond(id, ["renewed": session.state == .ready])
        case .unsupported(let kind):
            fail(id, "This app doesn't support \(kind).")
        }
    }

    // MARK: - Presenting

    /// `frame` is what a popover points at in the window; nil for the page.
    func present(_ controller: UIViewController, from frame: CGRect? = nil) -> Bool {
        guard var presenter = webView.window?.rootViewController else { return false }
        while let next = presenter.presentedViewController, !next.isBeingDismissed { presenter = next }
        controller.popoverPresentationController?.sourceView = webView
        controller.popoverPresentationController?.sourceRect =
            frame.map { webView.convert($0, from: nil) }
            ?? CGRect(x: webView.bounds.midX, y: webView.bounds.midY, width: 1, height: 1)
        presenter.present(controller, animated: true)
        return true
    }

    func shareLink(from frame: CGRect) {
        guard let link else { return }
        _ = present(
            UIActivityViewController(activityItems: [link], applicationActivities: nil),
            from: frame)
    }

    private func share(_ items: [Any], title: String?) async -> Bool {
        guard !items.isEmpty else { return false }
        return await withCheckedContinuation { continuation in
            let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
            sheet.title = title
            sheet.completionWithItemsHandler = { _, completed, _, _ in
                continuation.resume(returning: completed)
            }
            if !present(sheet) {
                sheet.completionWithItemsHandler = nil
                continuation.resume(returning: false)
            }
        }
    }

    /// Passes a page's messages on without keeping its shell alive, which
    /// WebKit's strong reference to a handler would.
    private final class MessageRelay: NSObject, WKScriptMessageHandler {
        weak var shell: WebShell?
        init(shell: WebShell) { self.shell = shell }
        func userContentController(
            _ controller: WKUserContentController, didReceive message: WKScriptMessage
        ) {
            shell?.receive(message)
        }
    }
}

// MARK: - Navigation

extension WebShell: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        if action.shouldPerformDownload { return .download }
        // Frames inside the page hold plugin views and previews of their own.
        if let target = action.targetFrame, !target.isMainFrame {
            return ["http", "https", "about", "blob", "data"].contains(url.scheme ?? "")
                ? .allow : .cancel
        }
        if action.targetFrame == nil { return .allow }
        if ServerAddress.isPage(url, of: profile.serverURL) { return .allow }
        openOutside(url)
        return .cancel
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor response: WKNavigationResponse
    ) async -> WKNavigationResponsePolicy {
        guard response.isForMainFrame else { return .allow }
        if let http = response.response as? HTTPURLResponse {
            if http.statusCode >= 500 {
                phase = .failed("Server error \(http.statusCode).")
                return .cancel
            }
            let disposition = http.value(forHTTPHeaderField: "content-disposition") ?? ""
            if disposition.lowercased().hasPrefix("attachment") { return .download }
        }
        return response.canShowMIMEType ? .allow : .download
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // A server too old to report itself ready still shows its page.
        if phase == .loading {
            phase = .ready
            awaitPlugins()
            applyBar()
            box.introduce()
            conversation.introduce()
            Task { await readLargeTargets() }
        }
    }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: any Error
    ) {
        report(error)
    }

    func webView(
        _ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error
    ) {
        report(error)
    }

    private func report(_ error: any Error) {
        let error = error as NSError
        let isInterruption = error.domain == "WebKitErrorDomain" && error.code == 102
        if isInterruption || (error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled) {
            return
        }
        phase = .failed(error.localizedDescription)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        voice.discard()
        Task { await start() }
    }

    func webView(
        _ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload
    ) {
        download.delegate = self
    }

    func webView(
        _ webView: WKWebView, navigationResponse: WKNavigationResponse,
        didBecome download: WKDownload
    ) {
        download.delegate = self
    }

    private func openOutside(_ url: URL) {
        guard ["http", "https", "mailto"].contains(url.scheme ?? "") else { return }
        UIApplication.shared.open(url)
    }
}

// MARK: - Downloads

extension WebShell: WKDownloadDelegate {
    func download(
        _ download: WKDownload, decideDestinationUsing response: URLResponse,
        suggestedFilename: String
    ) async -> URL? {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "download-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = (suggestedFilename as NSString).lastPathComponent
        let file = folder.appending(path: name.isEmpty || name == ".." ? "download" : name)
        downloads[ObjectIdentifier(download)] = file
        return file
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let file = downloads.removeValue(forKey: ObjectIdentifier(download)) else { return }
        Task {
            _ = await share([file], title: file.lastPathComponent)
            try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
        }
    }

    func download(_ download: WKDownload, didFailWithError error: any Error, resumeData: Data?) {
        if let file = downloads.removeValue(forKey: ObjectIdentifier(download)) {
            try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
        }
        let alert = UIAlertController(
            title: "Couldn't save the file", message: error.localizedDescription,
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        _ = present(alert)
    }
}

// MARK: - Windows, dialogs and capture

extension WebShell: WKUIDelegate {
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard let url = action.request.url else { return nil }
        guard let path = ServerAddress.pagePath(url, of: profile.serverURL) else {
            openOutside(url)
            return nil
        }
        if let thread = ThreadReference(profileID: profile.id, path: path), let onOpenThread {
            onOpenThread(thread)
        } else if path.hasPrefix("/api/") {
            Task { await webView.startDownload(using: action.request).delegate = self }
        } else {
            open(path)
        }
        return nil
    }

    func webView(
        _ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
        initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType
    ) async -> WKPermissionDecision {
        guard frame.isMainFrame, origin.host == profile.serverURL.host() else { return .deny }
        return .grant
    }

    func webView(
        _ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo
    ) async {
        await withCheckedContinuation { continuation in
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(
                UIAlertAction(title: "OK", style: .default) { _ in continuation.resume() })
            if !present(alert) { continuation.resume() }
        }
    }

    func webView(
        _ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo
    ) async -> Bool {
        await withCheckedContinuation { continuation in
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(
                UIAlertAction(title: "Cancel", style: .cancel) { _ in
                    continuation.resume(returning: false)
                })
            alert.addAction(
                UIAlertAction(title: "OK", style: .default) { _ in
                    continuation.resume(returning: true)
                })
            if !present(alert) { continuation.resume(returning: false) }
        }
    }
}
