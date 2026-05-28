import Foundation
import AstroCore

/// Connects an `AstroCore.PTYSessionService` to a terminal view's byte receiver.
///
/// `TerminalBridge` is `@MainActor`-isolated because it is created and managed
/// from UI code. The consume task runs `@MainActor` so the `byteReceiver` closure
/// does not need to be `@Sendable`.
///
/// The "byte receiver" abstraction keeps the bridge testable without requiring
/// a real `SwiftTerm.TerminalView` — tests pass a closure, production passes
/// one that calls `terminalView.feed(byteArray:)`.
///
/// See: [task-09a-terminal-shell-io.md](../../../../../docs/superpowers/tasks/task-09a-terminal-shell-io.md)
@MainActor
final class TerminalBridge {

    private let session: any PTYSessionService
    // Called on @MainActor (bridge is @MainActor-isolated, consume task is too).
    private let byteReceiver: (Data) -> Void
    private var consumeTask: Task<Void, Never>?

    /// - Parameters:
    ///   - session: The PTY session whose `output` stream will be consumed.
    ///   - byteReceiver: Called on `@MainActor` with each chunk of output data.
    init(session: any PTYSessionService, byteReceiver: @escaping (Data) -> Void) {
        self.session = session
        self.byteReceiver = byteReceiver
    }

    /// Begin consuming the session's output stream. Idempotent — safe to call
    /// multiple times; only the first call spawns the consume task.
    func start() async {
        guard consumeTask == nil else { return }
        let stream = session.output
        consumeTask = Task { @MainActor [weak self] in
            for await chunk in stream {
                guard let self, !(self.consumeTask?.isCancelled ?? true) else { break }
                self.byteReceiver(chunk)
            }
        }
    }

    /// Stop consuming output. The `consumeTask` is cancelled; further bytes
    /// emitted by the session will not reach the receiver.
    func stop() async {
        consumeTask?.cancel()
        consumeTask = nil
    }

    /// Proxy keyboard / paste input to the PTY session.
    func write(_ data: Data) async throws {
        try await session.write(data)
    }

    /// Proxy window resize to the PTY session.
    func resize(cols: UInt16, rows: UInt16) async throws {
        try await session.resize(cols: cols, rows: rows)
    }
}
