import Foundation

extension WebShell {
    /// Has the page show a file of a thread's workspace beside the thread, as
    /// when an agent opens one for the person. Only this page is told: the
    /// server would tell every window of bb there is. A narrow page adds the file
    /// to its panel but leaves that closed, so the script opens it. Answers
    /// whether the panel shows.
    func openFile(_ path: String, in thread: ThreadReference) async -> Bool {
        // The page may still be loading, or on its way to the thread.
        for _ in 0..<50 where self.thread?.threadID != thread.threadID || phase != .ready {
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return false }
        }
        guard self.thread?.threadID == thread.threadID, let projectID = thread.projectID else {
            return false
        }
        return await call("__bbVisionSignals", "openFile", [projectID, thread.threadID, path])
            as? Bool ?? false
    }
}
