import Foundation
import OrderedJSON
import ScriptEngine
import os

/// A function an agent wrote, with what it's called with.
struct SurfaceCall: Hashable, Sendable {
    let code: String
    /// As JSON.
    let input: String

    /// Nil for one that's wrong already.
    init?(_ arguments: [String: CoreValue]) {
        guard Set(arguments.keys).isSubset(of: ["code", "input"]), let code = arguments["code"]?.string,
            code.utf16.count <= SurfaceText.Limit.code,
            let input = try? (arguments["input"] ?? .null).serialized()
        else { return nil }
        (self.code, self.input) = (code, input)
    }
}

enum SurfaceAnswer: Equatable, Sendable {
    case value(CoreValue)
    case failed
    /// Nobody wanted it any more.
    case stopped
}

/// Runs one call, in an engine and a thread of its own. The code comes from an agent: what it
/// may take up is limited, and nothing of it is left afterwards. See `Engine/script.c`.
final class SurfaceScript: Sendable {
    /// Both are only touched through functions that any thread may call.
    nonisolated(unsafe) private let script = BBScriptCreate()
    private let isStopped = OSAllocatedUnfairLock(initialState: false)

    /// Every client evaluates this very text. It's the plugin's, from its `spec` folder.
    private static let program = Bundle.main.url(forResource: "run.js", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }.map { "(\($0)\n)" } ?? ""

    /// A thousand calls within one another.
    private static let stack = 1 << 20
    /// The engine asks many times a second whether its time is up, except in the middle of
    /// something large.
    private static let grace = Duration.seconds(1)

    deinit { BBScriptFree(script) }

    func run(_ call: SurfaceCall, seconds: Double = SurfaceText.Limit.callSeconds) async -> SurfaceAnswer {
        let ending = Task.detached { [self] in
            try? await Task.sleep(for: .seconds(seconds) + Self.grace)
            while !Task.isCancelled {
                BBScriptEndNow(script)
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        defer { ending.cancel() }
        return await withCheckedContinuation { continuation in
            let thread = Thread { [self] in continuation.resume(returning: answer(call, seconds)) }
            thread.stackSize = 2 * Self.stack
            thread.qualityOfService = .userInitiated
            thread.name = "Surface"
            thread.start()
        }
    }

    /// Ends it soon, wherever it is.
    func stop(within seconds: Double) {
        isStopped.withLock { $0 = true }
        BBScriptStopIn(script, seconds)
        Task.detached { [self] in
            try? await Task.sleep(for: .seconds(seconds) + Self.grace)
            BBScriptEndNow(script)
        }
    }

    private func answer(_ call: SurfaceCall, _ seconds: Double) -> SurfaceAnswer {
        BBScriptStopIn(script, seconds)
        let limits = BBScriptLimits(
            memoryBytes: SurfaceText.Limit.callMemory, stackBytes: Self.stack, resultUnits: SurfaceText.Limit.result)
        let (code, input) = (Array(call.code.utf8CString), Array(call.input.utf8CString))
        let end = BBScriptRun(script, Self.program, code, code.count - 1, input, input.count - 1, limits)
        var units = 0
        if end == BBScriptReturned, let text = BBScriptResult(script, &units),
            // It also refuses what's too deep for the app to take apart.
            let value = try? CoreValue.parse(String(decoding: UnsafeBufferPointer(start: text, count: units), as: UTF16.self))
        {
            return .value(value)
        }
        return isStopped.withLock(\.self) ? .stopped : .failed
    }
}
