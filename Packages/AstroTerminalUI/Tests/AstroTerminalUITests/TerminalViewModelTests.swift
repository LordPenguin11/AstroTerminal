import XCTest
import AstroCore
@testable import AstroCore
@testable import AstroTerminalUI

@MainActor
final class TerminalViewModelTests: XCTestCase {

    /// Cycle B1 — `TerminalViewModel` is bound to a specific `tabId` for its
    /// lifetime. Bytes from THAT tab's PTY reach the byte receiver, regardless
    /// of which tab is "active" in the TabManager. This is the per-tab
    /// rendering contract: one VM per tab, one PTY per VM, no cross-talk.
    ///
    /// Replaces the earlier A3 cycle (which had the VM dynamically rebind on
    /// `ActiveTabChanged`). That dynamic behavior is removed in B2 because
    /// per-tab `TerminalSurfaceView`s in `MainHost` now hold one VM each;
    /// nothing needs to rebind.
    /// Cycle B2 — `TerminalViewModel` does NOT dynamically rebind when the
    /// user changes the active tab. The earlier A3 cycle had the VM listen to
    /// `ActiveTabChanged` and switch its bridge; that behavior is removed
    /// because per-tab `TerminalSurfaceView`s in `MainHost`'s `ForEach` now
    /// each own their own VM. Switching tabs just changes which view is
    /// visible; no rebinding inside any VM.
    func test_viewModel_does_not_rebind_when_active_tab_changes() async throws {
        let bus = EventBus()
        let queue = StubQueue(stubs: [StubPTYSession(), StubPTYSession()])
        let tm = TabManager(eventBus: bus) { _ in
            await queue.next()
        }
        let tab1 = try await tm.createTab(cwd: nil)
        let tab2 = try await tm.createTab(cwd: nil)
        let stub1 = await queue.dispensed(0)
        let stub2 = await queue.dispensed(1)
        tm.selectTab(id: tab1.id)

        // VM is bound to tab1. We will switch active to tab2 and confirm the
        // VM stays bound to tab1.
        let vm = TerminalViewModel(tabManager: tm, tabId: tab1.id)
        let collector = ByteCollector()
        await vm.activate { data in
            Task { await collector.append(data) }
        }

        // Switch the active tab. VM must NOT rebind.
        tm.selectTab(id: tab2.id)
        _ = await bus.subscriberCount(for: ActiveTabChanged.self)
        try await Task.sleep(nanoseconds: 100_000_000)

        // Bytes from tab2's PTY must NOT reach tab1's VM.
        await stub2.emit(Data([0x42])) // 'B' — must be dropped
        try await Task.sleep(nanoseconds: 100_000_000)
        let snapshot = await collector.snapshot
        XCTAssertEqual(snapshot, Data(),
                       "VM bound to tab1 must NOT receive tab2's bytes after activeTab switch. Got: \(snapshot as NSData)")

        // Bytes from tab1's PTY still reach the VM.
        await stub1.emit(Data([0x41])) // 'A'
        try await waitForBytes(collector, equal: Data([0x41]))
    }

    func test_viewModel_activates_against_the_pty_for_its_tabId() async throws {
        let bus = EventBus()
        let queue = StubQueue(stubs: [StubPTYSession(), StubPTYSession()])
        let tm = TabManager(eventBus: bus) { _ in
            await queue.next()
        }
        let tab1 = try await tm.createTab(cwd: nil)
        let tab2 = try await tm.createTab(cwd: nil)
        let stub1 = await queue.dispensed(0)
        let stub2 = await queue.dispensed(1)

        // tab1 is the "active" tab in TabManager, but the VM under test is
        // bound to tab2. The VM must follow its tabId, not activeTabId.
        tm.selectTab(id: tab1.id)

        let vm = TerminalViewModel(tabManager: tm, tabId: tab2.id)
        let collector = ByteCollector()
        await vm.activate { data in
            Task { await collector.append(data) }
        }

        // Bytes from tab2's PTY (the VM's bound tab) reach the receiver.
        await stub2.emit(Data([0x42])) // 'B'
        try await waitForBytes(collector, equal: Data([0x42]))

        // Bytes from tab1's PTY (the *active* tab, but NOT this VM's tab)
        // must NOT reach the receiver.
        await stub1.emit(Data([0x41])) // 'A' — should be dropped
        try await Task.sleep(nanoseconds: 100_000_000)
        let final = await collector.snapshot
        XCTAssertEqual(final, Data([0x42]),
                       "VM bound to tab2 must only receive bytes for tab2, not for the active tab (tab1). Got: \(final as NSData)")
    }

    // MARK: - Cycle C1 — write failure publishes TerminalIOFailed

    func test_write_failure_publishes_terminal_io_failed() async throws {
        let bus = EventBus()
        let failingStub = ThrowingPTYSession(throwOnWrite: true, throwOnResize: false)
        let tm = TabManager(eventBus: bus) { _ in failingStub }
        let tab = try await tm.createTab(cwd: nil)
        let vm = TerminalViewModel(tabManager: tm, tabId: tab.id, events: bus)
        await vm.activate { _ in }

        // Subscribe BEFORE triggering the error.
        let stream = await bus.stream(of: TerminalIOFailed.self)

        vm.write(Data([0x41]))

        // Collect the first event with a bounded timeout.
        var event: TerminalIOFailed?
        let collectTask = Task<TerminalIOFailed?, Never> {
            for await e in stream { return e }
            return nil
        }
        // Give the async chain up to 500ms.
        try await Task.sleep(nanoseconds: 500_000_000)
        event = await collectTask.value
        collectTask.cancel()

        XCTAssertNotNil(event, "write failure must publish TerminalIOFailed on the event bus")
        XCTAssertEqual(event?.kind, .write, "event kind must be .write")
        XCTAssertEqual(event?.tabId, tab.id, "event tabId must match the VM's bound tab")
    }

    // MARK: - Cycle C2 — resize failure publishes TerminalIOFailed

    func test_resize_failure_publishes_terminal_io_failed() async throws {
        let bus = EventBus()
        let failingStub = ThrowingPTYSession(throwOnWrite: false, throwOnResize: true)
        let tm = TabManager(eventBus: bus) { _ in failingStub }
        let tab = try await tm.createTab(cwd: nil)
        let vm = TerminalViewModel(tabManager: tm, tabId: tab.id, events: bus)
        await vm.activate { _ in }

        let stream = await bus.stream(of: TerminalIOFailed.self)

        vm.resize(cols: 80, rows: 24)

        var event: TerminalIOFailed?
        let collectTask = Task<TerminalIOFailed?, Never> {
            for await e in stream { return e }
            return nil
        }
        try await Task.sleep(nanoseconds: 500_000_000)
        event = await collectTask.value
        collectTask.cancel()

        XCTAssertNotNil(event, "resize failure must publish TerminalIOFailed on the event bus")
        XCTAssertEqual(event?.kind, .resize, "event kind must be .resize")
        XCTAssertEqual(event?.tabId, tab.id, "event tabId must match the VM's bound tab")
    }
}

// MARK: - Helpers

private actor ByteCollector {
    private(set) var bytes = Data()
    func append(_ d: Data) { bytes.append(d) }
    var snapshot: Data { bytes }
}

/// Actor-isolated FIFO so a `@Sendable` `PTYSessionFactory` can dispense
/// pre-built stubs without `@unchecked Sendable`.
private actor StubQueue {
    private var pending: [StubPTYSession]
    private(set) var dispensedStubs: [StubPTYSession] = []
    init(stubs: [StubPTYSession]) { pending = stubs }
    func next() -> StubPTYSession {
        let s = pending.removeFirst()
        dispensedStubs.append(s)
        return s
    }
    func dispensed(_ idx: Int) -> StubPTYSession { dispensedStubs[idx] }
}

/// PTY stub that throws on write and/or resize on demand.
private actor ThrowingPTYSession: PTYSessionService {
    private let throwOnWrite: Bool
    private let throwOnResize: Bool
    private var continuation: AsyncStream<Data>.Continuation?
    nonisolated private let _stream: AsyncStream<Data>

    init(throwOnWrite: Bool, throwOnResize: Bool) {
        self.throwOnWrite = throwOnWrite
        self.throwOnResize = throwOnResize
        var cap: AsyncStream<Data>.Continuation!
        _stream = AsyncStream<Data> { cap = $0 }
        continuation = cap
    }

    nonisolated var output: AsyncStream<Data> { _stream }

    func write(_ data: Data) async throws {
        if throwOnWrite { throw PTYIOError.writeFailed }
    }

    func resize(cols: UInt16, rows: UInt16) async throws {
        if throwOnResize { throw PTYIOError.resizeFailed }
    }

    func terminate() async { continuation?.finish() }
    func hasRunningChildren() async -> Bool { false }
    func waitForExit() async {}
}

private enum PTYIOError: Error {
    case writeFailed
    case resizeFailed
}

private func waitForBytes(
    _ collector: ByteCollector,
    equal expected: Data,
    timeout: TimeInterval = 1.0
) async throws {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if await collector.snapshot == expected { return }
        try await Task.sleep(nanoseconds: 10_000_000)
    }
    let actual = await collector.snapshot
    XCTFail("Did not receive expected bytes within \(timeout)s. Expected \(expected as NSData), got \(actual as NSData).")
}
