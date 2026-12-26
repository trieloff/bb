import Foundation

/// What listens to the person.
@MainActor
protocol Ear: AnyObject {
    func start(onLevel: @escaping @MainActor (Double) -> Void) async throws
    /// Ends it and returns the recording.
    func finish() throws -> Data
    func discard()
}

extension VoiceRecorder: Ear {
    func finish() throws -> Data { Data(base64Encoded: try stop()) ?? Data() }
}

#if targetEnvironment(simulator)
    /// The Simulator would record the room the Mac stands in. So it only acts as if.
    @MainActor
    final class PretendEar: Ear {
        private var levels: Task<Void, Never>?

        func start(onLevel: @escaping @MainActor (Double) -> Void) async throws {
            levels = Task {
                var time = 0.0
                while !Task.isCancelled {
                    onLevel(0.15 + 0.13 * sin(time * 2.1) * sin(time * 0.7 + 1))
                    time += 0.33
                    try? await Task.sleep(for: .milliseconds(33))
                }
            }
        }

        func finish() throws -> Data {
            discard()
            return Data("a recording".utf8)
        }

        func discard() {
            levels?.cancel()
            levels = nil
        }
    }
#endif
