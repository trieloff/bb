import Foundation
import Observation

/// Keeps one server's web pages signed in. bb connect servers need a session
/// cookie, which this mints from the paired credential and renews before it
/// expires; a direct server signs in on its own page, if it asks at all.
@MainActor
@Observable
final class ServerSession {
    enum State: Equatable {
        case idle
        case connecting
        case ready
        case needsPairing
        case failed(String)
    }

    private static let renewalLead: TimeInterval = 5 * 60
    private static let minimumRenewalDelay: TimeInterval = 30

    let profile: ServerProfile
    private(set) var state: State = .idle
    /// What its Unfurl plugin says of links.
    let links = LinkPreviews()

    @ObservationIgnored private let credentials: CredentialStore
    @ObservationIgnored private let client: ConnectClient
    @ObservationIgnored private var renewal: Task<Void, Never>?
    @ObservationIgnored private var signIn: Task<Void, Never>?
    @ObservationIgnored private var expiresAt: Date?
    /// How often in a row bb connect couldn't be reached.
    @ObservationIgnored private var losses = 0
    /// The time until the next attempt after the first of those, which doubles with each.
    @ObservationIgnored var patience: TimeInterval = 2

    init(profile: ServerProfile, credentials: CredentialStore, client: ConnectClient) {
        self.profile = profile
        self.credentials = credentials
        self.client = client
    }

    /// Signs in if the session is missing or about to expire. Callers that
    /// arrive while that runs share it.
    func prepare(force: Bool = false) async {
        guard profile.mode == .connect else {
            state = .ready
            return
        }
        if !force, state == .ready, let expiresAt,
            expiresAt.timeIntervalSinceNow > Self.renewalLead
        {
            return
        }
        if let signIn {
            await signIn.value
            return
        }
        let task = Task { await mint() }
        signIn = task
        await task.value
        signIn = nil
    }

    func stop() {
        renewal?.cancel()
        signIn?.cancel()
        state = .idle
    }

    private func mint() async {
        guard let credential = credentials.read(profile.id) else {
            state = .needsPairing
            return
        }
        if state != .ready { state = .connecting }
        do {
            let cookie = try await client.desktopSession(
                server: profile.serverURL, credential: credential)
            await install(cookie)
            expiresAt = cookie.expiresAt
            losses = 0
            state = .ready
            scheduleRenewal(
                after: max(
                    Self.minimumRenewalDelay,
                    cookie.expiresAt.timeIntervalSinceNow - Self.renewalLead))
        } catch ConnectClient.Failure.unauthorized {
            state = .needsPairing
        } catch {
            guard !Task.isCancelled else { return }
            // A session still valid keeps working while bb connect is away.
            if let expiresAt, expiresAt > .now {
                scheduleRenewal(after: Self.minimumRenewalDelay)
            } else {
                state = .failed(error.localizedDescription)
                scheduleRenewal(after: min(Self.minimumRenewalDelay, patience * pow(2, Double(losses))))
                losses += 1
            }
        }
    }

    private func scheduleRenewal(after delay: TimeInterval) {
        renewal?.cancel()
        renewal = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await self?.prepare(force: true)
        }
    }

    private func install(_ cookie: ConnectClient.SessionCookie) async {
        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: cookie.name, .value: cookie.value, .domain: cookie.domain, .path: "/",
            .expires: cookie.expiresAt,
            HTTPCookiePropertyKey("HttpOnly"): "TRUE",
        ]
        if profile.serverURL.scheme == "https" { properties[.secure] = "TRUE" }
        guard let stored = HTTPCookie(properties: properties) else { return }
        await PageCookies.shared.add(stored)
    }

    /// The cookies a page of this server would send, so the native list reads
    /// the server as the signed-in page does.
    func cookieHeader() async -> String? {
        guard let host = profile.serverURL.host()?.lowercased() else { return nil }
        let isSecure = profile.serverURL.scheme == "https"
        let cookies = await PageCookies.shared.current().filter {
            ConnectClient.cookieDomain($0.domain, covers: host) && (isSecure || !$0.isSecure)
        }
        return HTTPCookie.requestHeaderFields(with: cookies)["Cookie"]
    }
}
