import Foundation

/// The way to a bb server for what has no web page to sign in with: the widgets,
/// the Live Activity's buttons and the watch.
actor ServerLink {
    enum Failure: Error, Equatable, LocalizedError {
        /// The app has no server yet, or this device has lost its pairing.
        case needsApp
        case status(Int)

        var errorDescription: String? {
            switch self {
            case .needsApp: "Open \(Word.app) first."
            case .status(let status): "Server error \(status)."
            }
        }
    }

    private static let decisions = "plugins/decisions/rpc"
    private static let renewalLead: TimeInterval = 60

    let profile: ServerProfile
    private let credential: String?
    private let client: ConnectClient
    private var cookie: ConnectClient.SessionCookie?

    init(profile: ServerProfile, credential: String?, client: ConnectClient = ConnectClient()) {
        self.profile = profile
        self.credential = credential
        self.client = client
    }

    /// To the server the app is at.
    static func current() throws -> ServerLink {
        guard let profile = AppGroup.server else { throw Failure.needsApp }
        return ServerLink(profile: profile, credential: CredentialStore().read(profile.id))
    }

    // MARK: - What waits

    func attention() async throws -> Attention {
        try PluginAnswer.result(Attention.self, try await call("listQueue", [String: String]()))
    }

    /// The server holds it for a few seconds, in which it can be taken back.
    func answer(_ answer: AttentionAnswer) async throws -> AttentionReceipt {
        try PluginAnswer.result(AttentionReceipt.self, try await call("answerQueue", answer))
    }

    func takeBack(_ answerID: String) async throws -> AttentionReceipt {
        try PluginAnswer.result(
            AttentionReceipt.self, try await call("undoAnswer", ["answerId": answerID]))
    }

    /// A coordinator with what it says it's about.
    struct Coordinator: Equatable, Sendable, Identifiable, Decodable {
        /// Its thread's.
        let id: String
        /// Nil from a server that doesn't say it yet, as is `isWorking`.
        var title: String?
        var headline: String?
        /// Its last 14 days, for `Attention.paces`.
        var hours: [Double?] = []
        /// Whether it or one of its threads is at work.
        var isWorking: Bool?
        /// Its projects' pull requests and issues; nil until GitHub was read.
        var numbers: Numbers?
        /// Nil from a server that doesn't say.
        var look: ThreadLook?
    }

    struct Numbers: Equatable, Sendable, Decodable {
        let prDraft, prFailing, issuesOpen: Int
        /// Nil from a server that doesn't count them yet.
        var prPassing, prDraftFailing, prMergedLastDay: Int?
    }

    func coordinators() async throws -> [Coordinator] {
        try Self.coordinators(in: try await call("listCoordinators", [String: String]()))
    }

    static func coordinators(in answer: Data) throws -> [Coordinator] {
        struct Rows: Decodable { let coordinators: KnownElements<Coordinator> }
        return try PluginAnswer.result(Rows.self, answer).coordinators.elements
    }

    /// Nil if the plugin hasn't read GitHub yet.
    static func water(in answer: Data) throws -> Water? {
        struct Answer: Decodable { let work: Water.Work? }
        return try PluginAnswer.result(Answer.self, answer).work.map { Water($0) }
    }

    /// One of the Decisions plugin's methods, with its answer still wrapped.
    func call(_ method: String, _ input: some Encodable & Sendable) async throws -> Data {
        try await send(
            "POST", "\(Self.decisions)/\(method)", try JSONEncoder().encode(input), canRepeat: true)
    }

    // MARK: - Requests

    /// - Parameter canRepeat: whether it does no harm if the server gets it twice.
    func send(
        _ method: String, _ path: String, _ body: Data? = nil, type: String = "application/json",
        query: [URLQueryItem] = [], patience: TimeInterval = 15, canRepeat: Bool = false
    ) async throws -> Data {
        let url = profile.serverURL.appending(path: "api/v1/\(path)")
        var request = URLRequest(url: query.isEmpty ? url : url.appending(queryItems: query))
        request.httpMethod = method
        request.httpBody = body
        request.httpShouldHandleCookies = false
        request.timeoutInterval = patience
        if body != nil { request.setValue(type, forHTTPHeaderField: "content-type") }
        try await authorize(&request)
        return try checked(try await load(request, canRepeat: canRepeat))
    }

    /// Sends a file as it is, without having all of it in memory.
    func upload(_ file: URL, to path: String, type: String) async throws -> Data {
        var request = URLRequest(url: profile.serverURL.appending(path: "api/v1/\(path)"))
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.timeoutInterval = 120
        request.setValue(type, forHTTPHeaderField: "content-type")
        try await authorize(&request)
        return try checked(try await client.session.upload(for: request, fromFile: file))
    }

    private func checked(_ answer: (data: Data, response: URLResponse)) throws -> Data {
        let status = (answer.response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            if status == 401 { cookie = nil }
            throw Failure.status(status)
        }
        return answer.data
    }

    /// A connection that was kept may turn out to be gone once it's needed, above all on a
    /// watch, which goes from one network to another. The next one is new.
    private func load(_ request: URLRequest, canRepeat: Bool) async throws -> (Data, URLResponse) {
        do {
            return try await client.session.data(for: request)
        } catch let error as URLError where canRepeat && error.code == .networkConnectionLost {
            return try await client.session.data(for: request)
        }
    }

    /// A socket to the server, signed in as everything else is.
    func socket(_ path: String) async throws -> URLRequest {
        var address = URLComponents(
            url: profile.serverURL.appending(path: "api/v1/\(path)"), resolvingAgainstBaseURL: false)
        address?.scheme = profile.serverURL.scheme == "http" ? "ws" : "wss"
        guard let url = address?.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.httpShouldHandleCookies = false
        try await authorize(&request)
        return request
    }

    private func authorize(_ request: inout URLRequest) async throws {
        guard profile.mode == .connect else { return }
        let cookie = try await signIn()
        request.setValue("\(cookie.name)=\(cookie.value)", forHTTPHeaderField: "cookie")
    }

    private func signIn() async throws -> ConnectClient.SessionCookie {
        if let cookie, cookie.expiresAt.timeIntervalSinceNow > Self.renewalLead { return cookie }
        guard let credential else { throw Failure.needsApp }
        do {
            let cookie = try await client.desktopSession(
                server: profile.serverURL, credential: credential)
            self.cookie = cookie
            return cookie
        } catch ConnectClient.Failure.unauthorized {
            throw Failure.needsApp
        }
    }
}

extension ServerLink.Coordinator {
    private enum Key: CodingKey { case threadId, title, headline, isWorking, metrics, threadStats, cover }
    private struct Work: Decodable { let mttr: [Double?]? }
    private struct Cover: Decodable {
        struct Picture: Decodable { let hash, from: String }
        let hue: Int
        let pictures: [Picture]
        let createdAt: Double?
        let languages: Languages?
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        id = try values.decode(String.self, forKey: .threadId)
        title = try values.decodeIfPresent(String.self, forKey: .title)
        headline = try values.decodeIfPresent(String.self, forKey: .headline)
        isWorking = try values.decodeIfPresent(Bool.self, forKey: .isWorking)
        numbers = try? values.decodeIfPresent(ServerLink.Numbers.self, forKey: .metrics)
        look = try values.decodeIfPresent(Cover.self, forKey: .cover).map {
            // Its project's would be the same for all threads there.
            let own = $0.pictures.first { $0.from != "readme" && $0.from != "repo" }
            return ThreadLook(
                threadID: id, hue: $0.hue, picture: own?.hash, createdAt: $0.createdAt, languages: $0.languages)
        }
        hours = try values.decodeIfPresent(Work.self, forKey: .metrics)?.mttr
            ?? values.decodeIfPresent(Work.self, forKey: .threadStats)?.mttr ?? []
    }
}
