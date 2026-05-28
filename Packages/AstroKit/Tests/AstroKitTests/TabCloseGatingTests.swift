import XCTest
import AstroCore
@testable import AstroKit

// Cycle cr-17 — `TabCloseGating` protocol contract tests.
//
// These tests are pure compile-time + runtime contracts on the protocol itself.
// They do NOT test the production `TabCloseGate` (that lives in AstroTerminalUI,
// which AstroKit cannot import). Instead, they use a local stub conformer to
// verify:
//   1. The protocol exists, has the correct signature, and is usable as an
//      existential (`any TabCloseGating`).
//   2. A conformer's return value flows through the existential call correctly
//      (true vs false).

// MARK: — Stub gate conformer

@MainActor
private final class StubGate: TabCloseGating {
    private let result: Bool

    init(result: Bool) {
        self.result = result
    }

    func canClose(tabId: UUID, in manager: TabManager) async -> Bool {
        result
    }
}

// MARK: — Minimal PTYSessionService stub (AstroCore protocol, local to this file)

/// A trivial PTYSessionService stub used only to satisfy TabManager's factory.
/// The gate tests pass unknown UUIDs so `session(for:)` returns nil and the
/// real gate logic (hasRunningChildren) is never exercised here. This stub
/// never needs to perform real PTY work.
private actor StubPTYSessionForGatingTest: PTYSessionService {
    nonisolated var output: AsyncStream<Data> { AsyncStream { _ in } }

    func write(_ data: Data) async throws {}
    func resize(cols: UInt16, rows: UInt16) async throws {}
    func terminate() async {}
    func hasRunningChildren() async -> Bool { false }
    func waitForExit() async {}
}

// MARK: — Tests

@MainActor
final class TabCloseGatingTests: XCTestCase {

    // RED 1 — Verify the protocol existential can be resolved and called.
    //
    // This is primarily a compile-time assertion: if `TabCloseGating` does not
    // exist, this file won't compile → RED. At runtime it also asserts that the
    // stub's configured value (false) propagates through the existential call.
    func test_protocol_existential_can_resolve() async {
        let bus = EventBus()
        let tm = TabManager(eventBus: bus, sessionFactory: { _ in
            StubPTYSessionForGatingTest()
        })

        let gate: any TabCloseGating = StubGate(result: false)
        let result = await gate.canClose(tabId: UUID(), in: tm)
        XCTAssertFalse(result, "StubGate(result: false) must return false through the existential")
    }

    // RED 2 — Verify true propagates correctly, confirming the value is not
    // hard-coded or accidentally negated anywhere in the dispatch path.
    func test_protocol_existential_propagates_true() async {
        let bus = EventBus()
        let tm = TabManager(eventBus: bus, sessionFactory: { _ in
            StubPTYSessionForGatingTest()
        })

        let gate: any TabCloseGating = StubGate(result: true)
        let result = await gate.canClose(tabId: UUID(), in: tm)
        XCTAssertTrue(result, "StubGate(result: true) must return true through the existential")
    }
}
