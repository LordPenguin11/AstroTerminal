import Foundation
@testable import AstroCore

/// In-test stub conforming to `PTYSessionService`. Lets tests drive the
/// output stream directly via `emit(_:)`.
actor StubPTYSession: PTYSessionService {
    private var continuation: AsyncStream<Data>.Continuation!
    nonisolated private let stream: AsyncStream<Data>

    /// Bytes the session-under-test received via `write(_:)`, in call order.
    private(set) var writtenData: [Data] = []

    /// Last resize seen, or `nil` if `resize` was never called.
    private(set) var lastSize: (cols: UInt16, rows: UInt16)?

    /// `true` after `terminate()` has been called at least once.
    private(set) var hasTerminated: Bool = false

    init() {
        var capturedContinuation: AsyncStream<Data>.Continuation!
        self.stream = AsyncStream<Data> { continuation in
            capturedContinuation = continuation
        }
        self.continuation = capturedContinuation
    }

    nonisolated var output: AsyncStream<Data> { stream }

    /// Push a payload to subscribers (test fixture API).
    func emit(_ data: Data) {
        continuation.yield(data)
    }

    func write(_ data: Data) async throws {
        writtenData.append(data)
    }

    func resize(cols: UInt16, rows: UInt16) async throws {
        lastSize = (cols, rows)
    }

    func terminate() async {
        hasTerminated = true
        continuation.finish()
        // Wake any waitForExit() callers.
        for waiter in exitWaiters { waiter.resume() }
        exitWaiters.removeAll()
    }

    /// Stubs default to "no children" so close-confirmation tests don't
    /// accidentally trigger the alert path. Tests that need the alert path
    /// set this via `setHasRunningChildren(_:)` below.
    private var _hasRunningChildren = false
    func hasRunningChildren() async -> Bool { _hasRunningChildren }
    /// Test-only setter so a stub can simulate "vim is running."
    func setHasRunningChildren(_ v: Bool) { _hasRunningChildren = v }

    /// Suspended callers waiting for the session to exit.
    private var exitWaiters: [CheckedContinuation<Void, Never>] = []
    func waitForExit() async {
        if hasTerminated { return }
        await withCheckedContinuation { c in
            exitWaiters.append(c)
        }
    }
}
