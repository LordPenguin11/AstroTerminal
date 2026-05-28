import XCTest
import AstroCore
@testable import AstroTerminalUI

// MARK: - Stub PTY session for bridge tests

/// In-test conformer for PTYSessionService. No network/filesystem I/O.
/// Actor-isolated so state mutations are race-free under Swift 6 strict concurrency.
actor StubPTYSession: PTYSessionService {
    // Bytes written via write(_:) accumulate here for assertion.
    private(set) var writtenData: [Data] = []
    // Last resize call recorded here.
    private(set) var lastSize: (cols: UInt16, rows: UInt16)?
    // Control whether terminate has been called.
    private(set) var didTerminate = false

    // Continuation exposed so tests can push bytes into the stream.
    private var continuation: AsyncStream<Data>.Continuation?
    nonisolated private let _stream: AsyncStream<Data>

    init() {
        var cap: AsyncStream<Data>.Continuation!
        _stream = AsyncStream<Data> { cap = $0 }
        continuation = cap
    }

    nonisolated var output: AsyncStream<Data> { _stream }

    func write(_ data: Data) async throws {
        writtenData.append(data)
    }

    func resize(cols: UInt16, rows: UInt16) async throws {
        lastSize = (cols: cols, rows: rows)
    }

    func terminate() async {
        didTerminate = true
        continuation?.finish()
        for waiter in exitWaiters { waiter.resume() }
        exitWaiters.removeAll()
    }

    /// Emit a chunk into the output stream (simulates PTY producing bytes).
    func emit(_ data: Data) {
        continuation?.yield(data)
    }

    /// Finish the stream without terminating the session.
    func finishStream() {
        continuation?.finish()
    }

    private var _hasRunningChildren: Bool = false
    func hasRunningChildren() async -> Bool { _hasRunningChildren }
    /// Test fixture: simulate "vim is running" so close-confirmation paths fire.
    func setHasRunningChildren(_ v: Bool) { _hasRunningChildren = v }

    private var exitWaiters: [CheckedContinuation<Void, Never>] = []
    func waitForExit() async {
        if didTerminate { return }
        await withCheckedContinuation { c in exitWaiters.append(c) }
    }
}

// MARK: - Tests

@MainActor
final class TerminalBridgeTests: XCTestCase {

    // MARK: Cycle 1 — start() consumes output and forwards bytes to the receiver

    func test_start_forwards_output_bytes_to_receiver() async throws {
        let stub = StubPTYSession()
        var received: [Data] = []
        let bridge = TerminalBridge(session: stub) { data in
            received.append(data)
        }

        await bridge.start()

        let chunk = Data([0x68, 0x69]) // "hi"
        await stub.emit(chunk)

        // Give the consuming task a moment to process.
        try await Task.sleep(nanoseconds: 50_000_000) // 50ms

        XCTAssertEqual(received, [chunk],
                       "Bridge must forward session output bytes to the receiver closure.")
    }

    // MARK: Cycle 2 — write(_:) forwards to the session

    func test_write_forwards_data_to_session() async throws {
        let stub = StubPTYSession()
        let bridge = TerminalBridge(session: stub) { _ in }

        await bridge.start()
        let payload = Data("hello".utf8)
        try await bridge.write(payload)

        let written = await stub.writtenData
        XCTAssertEqual(written, [payload],
                       "Bridge.write must proxy the data to the underlying PTY session.")
    }

    // MARK: Cycle 3 — stop() cancels consuming task; subsequent emits don't reach receiver

    func test_stop_cancels_consume_task_so_subsequent_emits_are_not_received() async throws {
        let stub = StubPTYSession()
        var received: [Data] = []
        let bridge = TerminalBridge(session: stub) { data in
            received.append(data)
        }

        await bridge.start()
        // Confirm the bridge is live (pre-stop emit arrives).
        await stub.emit(Data([0x01]))
        try await Task.sleep(nanoseconds: 50_000_000)
        let countBeforeStop = received.count

        await bridge.stop()

        // Post-stop emit must NOT reach the receiver.
        await stub.emit(Data([0x02]))
        try await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(countBeforeStop, 1, "Pre-stop emit must have been received.")
        XCTAssertEqual(received.count, 1, "Post-stop emit must NOT reach the receiver after stop().")
    }

    // MARK: Cycle 4 — resize(cols:rows:) forwards to the session

    func test_resize_forwards_dimensions_to_session() async throws {
        let stub = StubPTYSession()
        let bridge = TerminalBridge(session: stub) { _ in }

        await bridge.start()
        try await bridge.resize(cols: 120, rows: 40)

        let lastSize = await stub.lastSize
        XCTAssertEqual(lastSize?.cols, 120, "resize must forward cols.")
        XCTAssertEqual(lastSize?.rows, 40, "resize must forward rows.")
    }

    // MARK: Cycle 5 — start() is idempotent (does not crash if called twice)

    func test_start_is_idempotent() async throws {
        let stub = StubPTYSession()
        var received: [Data] = []
        let bridge = TerminalBridge(session: stub) { data in
            received.append(data)
        }

        await bridge.start()
        await bridge.start() // second call must not crash or spawn a second consumer

        await stub.emit(Data([0xAA]))
        try await Task.sleep(nanoseconds: 50_000_000)

        // Idempotent: byte is received exactly once (only one consumer task running).
        XCTAssertEqual(received.count, 1, "start() must be idempotent — byte received exactly once.")
    }
}
