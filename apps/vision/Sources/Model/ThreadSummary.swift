import Foundation

/// One thread as the lists show it.
struct ThreadSummary: Identifiable, Hashable, Sendable {
    enum State: Int, Hashable, Sendable, Comparable, CaseIterable {
        /// The agent asked something and waits for an answer.
        case needsYou
        case failed
        case running
        /// Finished since the person last looked.
        case unread
        case idle

        static func < (a: State, b: State) -> Bool { a.rawValue < b.rawValue }

        var label: String {
            switch self {
            case .needsYou: "Needs you"
            case .failed: "Failed"
            case .running: Word.working
            case .unread: Word.unread
            case .idle: "Idle"
            }
        }

        /// Whether a sign alone is too little, as the person has something to do.
        var wantsWord: Bool { self == .needsYou || self == .failed }
    }

    let id: String
    let projectID: String
    let projectName: String
    let title: String
    var state: State
    var isUnread: Bool
    var isPinned: Bool
    let updatedAt: Date
    /// The thread that started this one.
    var parentID: String?
    /// A fork goes its own way, whatever it was made from.
    var isFork = false
    var environmentIDs: [String] = []
    /// The plugin that started it.
    var originPlugin: String?
    var createdAt = Date.distantPast
    /// When it last finished or asked something.
    var attentionAt = Date.distantPast
    /// When it began to work or came to rest; nil from a server that doesn't say.
    var statusChangedAt: Date?
    var archivedAt: Date?
    /// Up to when the person has read it.
    var readAt: Date?
    /// Its place among the pinned threads.
    var pinOrder: String?
    /// Whether messages wait to be sent to it.
    var hasQueue = false
    /// The commands and workflows it has running in the background.
    var jobCount = 0
    /// The agents that work inside of it.
    var agentCount = 0

    /// The thread it's listed under.
    var familyID: String? { isFork ? nil : parentID }

    /// The person was there.
    mutating func read(at date: Date) {
        readAt = date
        guard attentionAt <= date else { return }
        isUnread = false
        if state == .unread || state == .failed { state = .idle }
    }

    /// Worth showing among the live agents. A thread another one started
    /// reports to that one, so it counts only when it needs the person.
    var isLive: Bool { state != .idle && (familyID == nil || state == .needsYou) }
}

struct ProjectSummary: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    var isPersonal = false
    /// "owner/name", where it has a repository somewhere.
    var repository: String?
    /// That repository's page.
    var page: URL?
    /// Where it is on its machine.
    var folder: String?
    var createdAt = Date.distantPast
    var threads: [ThreadSummary]

    /// When something was last done in it.
    var usedAt: Date { threads.map(\.updatedAt).max() ?? createdAt }
}

extension [ProjectSummary] {
    mutating func read(_ id: String, at date: Date) {
        for project in indices {
            for index in self[project].threads.indices where self[project].threads[index].id == id {
                self[project].threads[index].read(at: date)
            }
        }
    }

    /// Those with something in them, the one used last first.
    var recent: [ProjectSummary] {
        filter { !$0.isPersonal }
            .compactMap { project in
                let own = project.threads.filter { $0.familyID == nil }
                return own.map(\.updatedAt).max().map { (project, $0) }
            }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }
}

/// The server's answer to `GET /api/v1/sidebar-bootstrap`, reading only the
/// fields used here so a newer server's extra ones don't matter.
struct SidebarBootstrap: Decodable, Sendable {
    struct Project: Decodable, Sendable {
        struct Source: Decodable, Sendable {
            let path: String?
            let isDefault: Bool?
        }
        let id: String
        let name: String
        let gitRemoteUrl: String?
        let sources: [Source]?
        let createdAt: Double?
        let threads: [Thread]

        /// The end of its repository's address, which is one of many kinds.
        var repository: String? {
            let parts = (gitRemoteUrl ?? "").split { "/:".contains($0) }
            guard parts.count > 2 else { return nil }
            let name = parts[parts.count - 1]
            return "\(parts[parts.count - 2])/\(name.hasSuffix(".git") ? name.dropLast(4) : name)"
        }

        var page: URL? {
            let parts = (gitRemoteUrl ?? "").split { "/:".contains($0) }
            guard parts.count > 2, let repository,
                let host = parts[parts.count - 3].split(separator: "@").last, host.contains(".")
            else { return nil }
            return URL(string: "https://\(host)/\(repository)")
        }

        var folder: String? {
            let sources = sources ?? []
            return (sources.first { $0.isDefault == true } ?? sources.first)?.path
        }
    }

    struct Thread: Decodable, Sendable {
        struct Runtime: Decodable, Sendable {
            let displayStatus: String
        }
        struct Activity: Decodable, Sendable {
            let activeWorkflowCount: Int?
            let activeBackgroundAgentCount: Int?
            let activeBackgroundCommandCount: Int?
            let activePlanModeCount: Int?
        }
        let id: String
        let projectId: String
        let title: String?
        let titleFallback: String?
        let parentThreadId: String?
        let originKind: String?
        let originPluginId: String?
        let environmentId: String?
        let workEnvironmentIds: [String]?
        let runtime: Runtime
        let activity: Activity?
        let queuedWork: String?
        let hasPendingInteraction: Bool?
        let pinnedAt: Double?
        let pinSortKey: String?
        let lastReadAt: Double?
        let latestAttentionAt: Double
        let statusChangedAt: Double?
        let createdAt: Double?
        let archivedAt: Double?
        let updatedAt: Double

        /// A thread never opened isn't news by itself; the web app's own list
        /// treats it as unread, so this one does too.
        var isUnread: Bool { latestAttentionAt > (lastReadAt ?? 0) }

        func state(at time: Date) -> ThreadSummary.State {
            if hasPendingInteraction == true { return .needsYou }
            switch runtime.displayStatus {
            // One that was looked at is old news.
            case "error" where isUnread: return .failed
            case "active", "starting", "stopping", "provisioning": return .running
            default: break
            }
            if isBusyInBackground(at: time) { return .running }
            return isUnread ? .unread : .idle
        }

        /// How long nothing but a command counts as work. A test run is over by
        /// then, and what goes on for longer is a server or a watcher.
        private static let commandTime: TimeInterval = 30 * 60

        private func isBusyInBackground(at time: Date) -> Bool {
            guard let activity else { return false }
            let work = [
                activity.activeWorkflowCount, activity.activeBackgroundAgentCount,
                activity.activePlanModeCount,
            ]
            if work.contains(where: { ($0 ?? 0) > 0 }) { return true }
            guard (activity.activeBackgroundCommandCount ?? 0) > 0 else { return false }
            // It began before the thread came to rest.
            return statusChangedAt.map { time < Date(milliseconds: $0) + Self.commandTime } ?? true
        }

        func summary(projectName: String, at time: Date) -> ThreadSummary {
            ThreadSummary(
                id: id, projectID: projectId, projectName: projectName,
                title: [title, titleFallback]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .first { !$0.isEmpty } ?? "Untitled thread",
                state: state(at: time), isUnread: isUnread, isPinned: pinnedAt != nil,
                updatedAt: Date(milliseconds: updatedAt), parentID: parentThreadId,
                isFork: originKind == "fork",
                environmentIDs: environmentId.map { [$0] } ?? workEnvironmentIds ?? [],
                originPlugin: originPluginId, createdAt: Date(milliseconds: createdAt ?? 0),
                attentionAt: Date(milliseconds: latestAttentionAt),
                statusChangedAt: statusChangedAt.map(Date.init(milliseconds:)),
                archivedAt: archivedAt.map(Date.init(milliseconds:)),
                readAt: lastReadAt.flatMap { $0 > 0 ? Date(milliseconds: $0) : nil },
                pinOrder: pinnedAt == nil ? nil : pinSortKey,
                hasQueue: (queuedWork ?? "none") != "none",
                jobCount: (activity?.activeWorkflowCount ?? 0)
                    + (activity?.activeBackgroundCommandCount ?? 0),
                agentCount: activity?.activeBackgroundAgentCount ?? 0)
        }
    }

    let projects: [Project]
    let personalProject: Project

    /// Every project in the order the server keeps, the personal one first.
    func summaries(at time: Date) -> [ProjectSummary] {
        ([personalProject] + projects).map { project in
            ProjectSummary(
                id: project.id, name: project.name, isPersonal: project.id == personalProject.id,
                repository: project.repository, page: project.page, folder: project.folder,
                createdAt: Date(milliseconds: project.createdAt ?? 0),
                threads: project.threads.map { $0.summary(projectName: project.name, at: time) })
        }
    }
}

extension Date {
    /// As the server counts time.
    init(milliseconds: Double) { self.init(timeIntervalSince1970: milliseconds / 1000) }

    var milliseconds: Int { Int((timeIntervalSince1970 * 1000).rounded()) }

    /// When a snoozed thread is back, in words: "tomorrow, 09:00".
    func wakeTime(from now: Date, calendar: Calendar = .current) -> String {
        let time = formatted(date: .omitted, time: .shortened)
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: self)
        ).day ?? 0
        return switch days {
        case 0: time
        case 1: "tomorrow, \(time)"
        case 2...6: "\(formatted(.dateTime.weekday(.wide))), \(time)"
        default: "\(formatted(.dateTime.day().month(.wide))), \(time)"
        }
    }

    /// How long ago this was, as short as it gets: "5m", "3h", "2d".
    func age(at now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(self) / 60)
        return switch minutes {
        case ..<1: "now"
        case ..<60: "\(minutes)m"
        case ..<(24 * 60): "\(minutes / 60)h"
        case ..<(7 * 24 * 60): "\(minutes / 60 / 24)d"
        default: "\(minutes / 60 / 24 / 7)w"
        }
    }

    /// How long until this, the same way. Hours go up to two days, so that
    /// tomorrow morning isn't two days off.
    func countdown(from now: Date) -> String {
        let minutes = Int((timeIntervalSince(now) / 60).rounded(.up))
        return switch minutes {
        case ..<1: "now"
        case ..<60: "\(minutes)m"
        case ..<(48 * 60): "\((minutes + 59) / 60)h"
        default: "\(minutes / 60 / 24)d"
        }
    }
}
