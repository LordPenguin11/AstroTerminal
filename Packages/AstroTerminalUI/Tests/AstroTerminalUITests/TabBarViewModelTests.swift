import XCTest
import AstroCore
@testable import AstroCore
@testable import AstroTerminalUI

// MARK: - Stub infrastructure

/// In-test stub PTY session — always succeeds, does nothing.
private final class StubPTY: PTYSessionService, @unchecked Sendable {
    var output: AsyncStream<Data> { AsyncStream { _ in } }
    func write(_ data: Data) async throws {}
    func resize(cols: UInt16, rows: UInt16) async throws {}
    func terminate() async {}
    func hasRunningChildren() async -> Bool { false }
    /// Never exits (test infinite-lifetime stub).
    func waitForExit() async { try? await Task.sleep(nanoseconds: UInt64.max) }
}

// MARK: - Tests

@MainActor
final class TabBarViewModelTests: XCTestCase {

    // Helper: build a TabManager using the stub factory so no real PTY is spawned.
    private func makeTabManager() -> TabManager {
        TabManager(eventBus: EventBus(), sessionFactory: { _ in StubPTY() })
    }

    // RED 1 — ViewModel exposes tabs from TabManager
    func test_viewModel_tabs_reflects_tabManager_tabs() async throws {
        let manager = makeTabManager()
        let bus = EventBus()
        let vm = TabBarViewModel(tabManager: manager, eventBus: bus)
        XCTAssertTrue(vm.tabs.isEmpty, "No tabs yet")

        try await manager.createTab(cwd: nil)
        // Give EventBus tasks a tick to flush
        _ = await bus.subscriberCount(for: TabCreated.self)
        try await Task.sleep(nanoseconds: 10_000_000)

        XCTAssertEqual(vm.tabs.count, 1, "ViewModel must reflect one tab after creation")
    }

    // RED 2 — ViewModel knows the active tab
    func test_viewModel_activeTabId_reflects_tabManager_activeTabId() async throws {
        let manager = makeTabManager()
        let bus = EventBus()
        let vm = TabBarViewModel(tabManager: manager, eventBus: bus)

        let session = try await manager.createTab(cwd: nil)
        manager.selectTab(id: session.id)
        try await Task.sleep(nanoseconds: 10_000_000)

        XCTAssertEqual(vm.activeTabId, session.id, "ViewModel activeTabId must track TabManager selection")
    }

    // RED 3 — selectTab delegates to TabManager
    func test_viewModel_selectTab_calls_tabManager_selectTab() async throws {
        let manager = makeTabManager()
        let bus = EventBus()
        let vm = TabBarViewModel(tabManager: manager, eventBus: bus)

        let s1 = try await manager.createTab(cwd: nil)
        let s2 = try await manager.createTab(cwd: nil)
        manager.selectTab(id: s1.id)

        vm.selectTab(id: s2.id)
        XCTAssertEqual(manager.activeTabId, s2.id, "selectTab must delegate to TabManager.selectTab")
    }

    // RED 4 — newTab delegates to TabManager (creates a tab)
    func test_viewModel_newTab_creates_tab_in_tabManager() async throws {
        let manager = makeTabManager()
        let bus = EventBus()
        let vm = TabBarViewModel(tabManager: manager, eventBus: bus)

        XCTAssertEqual(manager.tabs.count, 0)
        await vm.newTab()
        XCTAssertEqual(manager.tabs.count, 1, "newTab must create a tab via TabManager")
    }

    // RED 5 — closeTab delegates to TabManager (with 2 tabs so min-1 rule doesn't block)
    func test_viewModel_closeTab_removes_tab_from_tabManager() async throws {
        let manager = makeTabManager()
        let bus = EventBus()
        let vm = TabBarViewModel(tabManager: manager, eventBus: bus)

        let session = try await manager.createTab(cwd: nil)
        _ = try await manager.createTab(cwd: nil)
        XCTAssertEqual(manager.tabs.count, 2)

        await vm.closeTab(id: session.id)
        XCTAssertEqual(manager.tabs.count, 1, "closeTab must remove the tab via TabManager")
    }

    // RED 6 — closeTab does NOT close when only 1 tab remains (minimum 1 tab rule)
    func test_viewModel_closeTab_keeps_minimum_one_tab() async throws {
        let manager = makeTabManager()
        let bus = EventBus()
        let vm = TabBarViewModel(tabManager: manager, eventBus: bus)

        let session = try await manager.createTab(cwd: nil)
        manager.selectTab(id: session.id)

        // Attempt to close the only tab; should be a no-op
        await vm.closeTab(id: session.id)
        XCTAssertEqual(manager.tabs.count, 1, "Closing the last tab must be a no-op (minimum 1 tab)")
    }

    // RED 7 — selectNextTab cycles forward
    func test_viewModel_selectNextTab_cycles_to_next() async throws {
        let manager = makeTabManager()
        let bus = EventBus()
        let vm = TabBarViewModel(tabManager: manager, eventBus: bus)

        let s1 = try await manager.createTab(cwd: nil)
        let s2 = try await manager.createTab(cwd: nil)
        manager.selectTab(id: s1.id)

        vm.selectNextTab()
        XCTAssertEqual(manager.activeTabId, s2.id, "selectNextTab must move to the next tab")
    }

    // RED 8 — selectPreviousTab cycles backward
    func test_viewModel_selectPreviousTab_cycles_to_previous() async throws {
        let manager = makeTabManager()
        let bus = EventBus()
        let vm = TabBarViewModel(tabManager: manager, eventBus: bus)

        let s1 = try await manager.createTab(cwd: nil)
        let s2 = try await manager.createTab(cwd: nil)
        manager.selectTab(id: s2.id)

        vm.selectPreviousTab()
        XCTAssertEqual(manager.activeTabId, s1.id, "selectPreviousTab must move to the previous tab")
    }

    // RED 9 — title returns cwd basename or "Tab N" fallback
    func test_viewModel_title_for_tab_with_cwd_returns_basename() async throws {
        let manager = makeTabManager()
        let bus = EventBus()
        let vm = TabBarViewModel(tabManager: manager, eventBus: bus)

        let cwd = URL(fileURLWithPath: "/Users/test/myproject")
        let session = try await manager.createTab(cwd: cwd)

        XCTAssertEqual(vm.title(for: session), "myproject", "Title must be cwd basename when cwd is set")
    }

    // RED 10 — title falls back to "Tab N" when no cwd
    func test_viewModel_title_for_tab_without_cwd_returns_tab_number() async throws {
        let manager = makeTabManager()
        let bus = EventBus()
        let vm = TabBarViewModel(tabManager: manager, eventBus: bus)

        // createTab now defaults workingDirectory to user home (per B-shell
        // login-shell fix). To test the "no cwd at all" fallback path,
        // explicitly clear it via setWorkingDirectory(_, nil).
        let session = try await manager.createTab(cwd: nil)
        manager.setWorkingDirectory(for: session.id, nil)
        let cleared = manager.tabs.first(where: { $0.id == session.id })!

        XCTAssertEqual(vm.title(for: cleared), "Tab 1", "Title must be 'Tab N' when no cwd")
    }

    // RED A1 — newTab() activates the new tab (carryover bug surfaced in user smoke).
    // Before this fix, /tab new and ⌘T created a tab but didn't focus it.
    func test_viewModel_newTab_activates_the_new_tab() async throws {
        let manager = makeTabManager()
        let bus = EventBus()
        let vm = TabBarViewModel(tabManager: manager, eventBus: bus)

        XCTAssertNil(manager.activeTabId, "Precondition: no active tab")
        let session = await vm.newTab()
        XCTAssertNotNil(session, "newTab should return the created session")
        XCTAssertEqual(manager.activeTabId, session?.id,
                       "Newly created tab must become active so the user sees + types into it")
    }

    // Cycle B5b — TabBarViewModel subscribes to TabTitleChanged so the tab
    // bar refreshes whenever a program (vim, tmux, ssh, etc.) updates a tab's
    // title via OSC 0/2. Without this subscription, `setTerminalTitle` would
    // mutate `TabSession.title` but the SwiftUI tab bar wouldn't re-render.
    func test_viewModel_subscribes_to_TabTitleChanged() async throws {
        let bus = EventBus()
        let manager = TabManager(eventBus: bus, sessionFactory: { _ in StubPTY() })
        let preCount = await bus.subscriberCount(for: TabTitleChanged.self)

        let vm = TabBarViewModel(tabManager: manager, eventBus: bus)
        // Allow the subscription Task to register on the bus actor.
        try await Task.sleep(nanoseconds: 50_000_000)

        let postCount = await bus.subscriberCount(for: TabTitleChanged.self)
        XCTAssertEqual(postCount, preCount + 1,
                       "TabBarViewModel must subscribe to TabTitleChanged (was \(preCount), now \(postCount))")

        _ = vm // retain to keep subscription alive until assertion runs
    }
}
