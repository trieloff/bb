import SwiftUI

/// A server on one of bb's machines that bb connect makes reachable from elsewhere.
struct SharedServer: Equatable, Identifiable, Sendable {
    let hostId: String
    let port: Int
    let url: URL

    var id: URL { url }
    var address: String { url.host() ?? url.absoluteString }

    /// Those in the plugin's answer that have an address at the moment.
    static func listed(in answer: Data) throws -> [Self] {
        struct Share: Decodable {
            let hostId: String
            let port: Int
            let url: String
        }
        return try PluginAnswer.result([Share].self, answer).compactMap { share in
            guard let url = URL(string: share.url), url.host() != nil else { return nil }
            return Self(hostId: share.hostId, port: share.port, url: url)
        }
    }
}

/// What a thread's messages say of servers. bb connect doesn't keep which thread shared
/// one, so this tells.
struct ServerTraces: Equatable {
    /// The hosts of the pages its answers lead to.
    private(set) var hosts: Set<String> = []
    /// The ports it had bb connect share, on its own machine.
    private(set) var ports: Set<Int> = []

    var isEmpty: Bool { hosts.isEmpty && ports.isEmpty }

    init() {}

    init(_ row: TimelineRow) {
        switch row {
        // The address in one still being written may not be all there.
        case .answer(let answer) where !answer.isLive:
            hosts = Set(answer.text.links.compactMap { $0.url.host()?.lowercased() })
        case .run(let run):
            for call in run.calls where call.isCommand { ports.formUnion(Self.ports(in: call.title)) }
        default: break
        }
    }

    mutating func add(_ other: Self) {
        hosts.formUnion(other.hosts)
        ports.formUnion(other.ports)
    }

    static func ports(in command: String) -> [Int] {
        guard command.contains("expose") else { return [] }
        return command.matches(of: /\bconnect\s+expose\s+(\d{1,5})\b/).compactMap { Int($0.output.1) }
    }

    /// Those of them that are the thread's, which works on the machine `hostID`.
    func servers(among all: [SharedServer], on hostID: String?) -> [SharedServer] {
        all.filter { server in
            hosts.contains(server.address.lowercased())
                || (server.hostId == hostID && ports.contains(server.port))
        }
        .sorted { ($0.port, $0.address) < ($1.port, $1.address) }
    }
}

/// The servers of a thread, each with its port and address.
struct DetailsServers: View {
    @Environment(\.openURL) private var openURL
    let servers: [SharedServer]
    @State private var isOpen = false

    private static let most = 3

    var body: some View {
        DetailsGroup(title: "Servers", count: servers.count > 1 ? servers.count : nil) {
            ForEach(isOpen ? servers : Array(servers.prefix(Self.most))) { server in
                DetailsRow(
                    symbol: "network", title: "Port \(String(server.port))", detail: server.address
                ) { openURL(server.url) }
                .contextMenu {
                    Button("Open in Safari", systemImage: "safari") { openURL(server.url) }
                    Button("Copy link", systemImage: "link") { UIPasteboard.general.url = server.url }
                    ShareLink(item: server.url)
                }
            }
            if servers.count > Self.most {
                DetailsMore(count: servers.count - Self.most, isOpen: $isOpen)
            }
        }
    }
}
