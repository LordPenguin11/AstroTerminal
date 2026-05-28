import XCTest
import AstroCore
import AstroKit
@testable import AstroCore
@testable import AstroTerminalUI

@MainActor
final class TabCloseGateTests: XCTestCase {

    // Cycle 3a-C2 — `canClose` returns true immediately when the PTY has no
    // running children. The user-prompt closure must NOT be invoked (no
    // pointless dialog on idle tabs).
    func test_canClose_returns_true_without_prompting_when_no_children() async throws {
        let bus = EventBus()
        let tm = TabManager(eventBus: bus, sessionFactory: { _ in StubPTYSession() })
        let session = try await tm.createTab(cwd: nil)

        var promptCalls = 0
        let gate = TabCloseGate(askUser: {
            promptCalls += 1
            return false // shouldn't matter; should not be called
        })

        let canClose = await gate.canClose(tabId: session.id, in: tm)
        XCTAssertTrue(canClose, "Idle tab must close without prompting")
        XCTAssertEqual(promptCalls, 0, "User must NOT be prompted when there are no children")
    }

    // Cycle 3a-C2 — when children are running, askUser is consulted and its
    // return value decides. True → canClose returns true; user said "yes,
    // close anyway."
    func test_canClose_prompts_and_returns_user_yes_when_children_running() async throws {
        let bus = EventBus()
        let tm = TabManager(eventBus: bus, sessionFactory: { _ in StubPTYSession() })
        let session = try await tm.createTab(cwd: nil)
        // Mark the underlying stub as having a child process (e.g. vim).
        let pty = tm.session(for: session.id) as? StubPTYSession
        await pty?.setHasRunningChildren(true)

        var promptCalls = 0
        let gate = TabCloseGate(askUser: {
            promptCalls += 1
            return true // "yes, close anyway"
        })

        let canClose = await gate.canClose(tabId: session.id, in: tm)
        XCTAssertTrue(canClose, "Should respect user's 'close anyway' answer")
        XCTAssertEqual(promptCalls, 1, "User must be prompted exactly once")
    }

    // Cycle 3a-C2 — user can cancel; canClose returns false → caller leaves
    // the tab open. This is the user-protection path that prevents
    // accidentally killing vim with unsaved work.
    func test_canClose_returns_false_when_user_cancels_with_children_running() async throws {
        let bus = EventBus()
        let tm = TabManager(eventBus: bus, sessionFactory: { _ in StubPTYSession() })
        let session = try await tm.createTab(cwd: nil)
        let pty = tm.session(for: session.id) as? StubPTYSession
        await pty?.setHasRunningChildren(true)

        let gate = TabCloseGate(askUser: { false })

        let canClose = await gate.canClose(tabId: session.id, in: tm)
        XCTAssertFalse(canClose, "User said 'cancel' — tab must NOT close")
    }

    // Cycle 3a-C2 — unknown tab id is treated as "can close" (no work to
    // protect). Defensive: callers may race with TabClosed events.
    func test_canClose_returns_true_for_unknown_tab_id() async throws {
        let bus = EventBus()
        let tm = TabManager(eventBus: bus, sessionFactory: { _ in StubPTYSession() })

        let gate = TabCloseGate(askUser: { false })

        let canClose = await gate.canClose(tabId: UUID(), in: tm)
        XCTAssertTrue(canClose, "Unknown tab id (already closed?) must not block the caller")
    }

    // Cycle cr-17 — production `TabCloseGate` must be usable as `any TabCloseGating`.
    //
    // This is a compile-time + runtime contract test verifying that the layering
    // seam introduced by cr-17 is satisfied: `TabCloseGate.standard()` must be
    // assignable to the `any TabCloseGating` existential defined in AstroKit.
    func test_standard_conforms_to_TabCloseGating_protocol() {
        let gate: any TabCloseGating = TabCloseGate.standard()
        XCTAssertNotNil(gate, "TabCloseGate.standard() must be assignable to any TabCloseGating")
    }
}
