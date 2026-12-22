import Foundation

/// One thread as the native list and the agents volume show it.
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
            case .running: "Running"
            case .unread: "Finished"
            case .idle: "Idle"
            }
        }
    }

    let id: String
    let projectID: String
    let projectName: String
    let title: String
    let state: State
    let isUnread: Bool
    let isPinned: Bool
    let updatedAt: Date

    /// Worth showing among the live agents.
    var isLive: Bool { state != .idle }
}

struct ProjectSummary: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let threads: [ThreadSummary]
}

/// The server's answer to `GET /api/v1/sidebar-bootstrap`, reading only the
/// fields used here so a newer server's extra ones don't matter.
struct SidebarBootstrap: Decodable, Sendable {
    struct Project: Decodable, Sendable {
        let id: String
        let name: String
        let threads: [Thread]
    }

    struct Thread: Decodable, Sendable {
        struct Runtime: Decodable, Sendable {
            let displayStatus: String
        }
        struct Activity: Decodable, Sendable {
            let activeWorkflowCount: Int?
            let activeBackgroundAgentCount: Int?
        }
        let id: String
        let projectId: String
        let title: String?
        let titleFallback: String?
        let parentThreadId: String?
        let runtime: Runtime
        let activity: Activity?
        let hasPendingInteraction: Bool?
        let pinnedAt: Double?
        let lastReadAt: Double?
        let latestAttentionAt: Double
        let updatedAt: Double

        /// A thread never opened isn't news by itself; the web app's own list
        /// treats it as unread, so this one does too.
        var isUnread: Bool { latestAttentionAt > (lastReadAt ?? 0) }

        var state: ThreadSummary.State {
            if hasPendingInteraction == true { return .needsYou }
            switch runtime.displayStatus {
            case "error": return .failed
            case "active", "starting", "stopping", "provisioning": return .running
            default: break
            }
            let background =
                (activity?.activeWorkflowCount ?? 0) + (activity?.activeBackgroundAgentCount ?? 0)
            if background > 0 { return .running }
            return isUnread ? .unread : .idle
        }
    }

    let projects: [Project]
    let personalProject: Project

    /// Every project with threads, newest thread first. Threads another thread
    /// started report to their parent, so they show only when they need the person.
    var summaries: [ProjectSummary] {
        ([personalProject] + projects).compactMap { project in
            let threads =
                project.threads
                .filter { $0.parentThreadId == nil || $0.state == .needsYou }
                .map { thread in
                    ThreadSummary(
                        id: thread.id, projectID: thread.projectId, projectName: project.name,
                        title: [thread.title, thread.titleFallback]
                            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .first { !$0.isEmpty } ?? "Untitled thread",
                        state: thread.state, isUnread: thread.isUnread,
                        isPinned: thread.pinnedAt != nil,
                        updatedAt: Date(timeIntervalSince1970: thread.updatedAt / 1000))
                }
                .sorted { $0.updatedAt > $1.updatedAt }
            return threads.isEmpty
                ? nil : ProjectSummary(id: project.id, name: project.name, threads: threads)
        }
    }
}
