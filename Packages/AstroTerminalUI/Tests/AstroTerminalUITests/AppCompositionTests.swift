import XCTest
import AstroCore
import AstroKit
@testable import AstroTerminalUI

@MainActor
final class AppCompositionTests: XCTestCase {

    // cr-15: Hoisting `TabBarViewModel` to `AppShellView`.
    //
    // SwiftUI `@StateObject` is lazy — the wrapped object is constructed the
    // first time the view *body* renders, not at struct init time.  In an
    // XCTest context without a real window/scene, forcing SwiftUI to drive a
    // full render cycle is unreliable and not worth the complexity.
    //
    // What we CAN test reliably:
    //   (a) The DEBUG init counter increments by exactly 1 when one instance
    //       is manually constructed — validating the instrumentation works.
    //   (b) The structural invariant (single ownership in AppShellView) is
    //       enforced by the compiler: `TabBarPlaceholder` and `MainHost` now
    //       accept `TabBarViewModel` as a parameter (`@ObservedObject`) rather
    //       than constructing one internally (`@StateObject`).  Any regression
    //       that re-introduces a `StateObject(wrappedValue: TabBarViewModel(…))`
    //       inside either child struct will be caught by code review and the
    //       compilation of this file (which exercises the parameter-based API).

    // RED: debugInitCount starts at zero after reset; one construction increments it by 1.
    func test_tabBarViewModel_debugInitCount_increments_on_init() async {
        TabBarViewModel.debugInitCount = 0  // reset — avoid cross-test pollution
        let env = AppComposition.bootstrap()
        _ = TabBarViewModel(tabManager: env.tabManager, eventBus: env.events)
        XCTAssertEqual(TabBarViewModel.debugInitCount, 1,
                       "Constructing one TabBarViewModel must increment debugInitCount to 1.")
    }

    // Structural contract: TabBarPlaceholder accepts a pre-built VM (not @StateObject-owned).
    // This test will not compile if the init signature regresses to (environment:).
    func test_tabBarPlaceholder_accepts_external_viewModel() {
        let env = AppComposition.bootstrap()
        let vm = TabBarViewModel(tabManager: env.tabManager, eventBus: env.events)
        // Compiles iff TabBarPlaceholder.init(viewModel:) exists — the structural
        // invariant introduced by cr-15.
        _ = TabBarPlaceholder(viewModel: vm)
    }

    // Structural contract: MainHost accepts a pre-built VM (not @StateObject-owned).
    // This test will not compile if the init signature regresses to (environment:).
    func test_mainHost_accepts_external_tabBarViewModel() {
        let env = AppComposition.bootstrap()
        let vm = TabBarViewModel(tabManager: env.tabManager, eventBus: env.events)
        _ = MainHost(environment: env, tabBarViewModel: vm)
    }

    // RED 1 — `AppComposition.bootstrap()` produces an AppEnvironment whose
    // TabManager has no tabs yet (Phase 0: tabs are user-created via /tab new).
    func test_bootstrap_returns_environment_with_empty_tabs() async {
        let env = AppComposition.bootstrap()
        XCTAssertTrue(env.tabManager.tabs.isEmpty,
                      "Bootstrap should not auto-create any tabs in Phase 0.")
    }

    // Updated in Task 13a: TerminalFeature is now registered.
    // Updated in Task 13b: 4 new commands added (/tab new, /tab close, /tab list, /theme).
    // Renamed from test_bootstrap_registry_has_no_commands_yet (Task 08 placeholder).
    func test_bootstrap_registers_terminal_feature_eight_commands() {
        let env = AppComposition.bootstrap()
        XCTAssertEqual(env.registry.commands.count, 8,
                       "Bootstrap must register TerminalFeature's 8 commands: /help, /config get, /config set, /config list, /tab new, /tab close, /tab list, /theme.")
    }

    // Integration: engine can execute /help after bootstrap.
    func test_bootstrap_engine_can_execute_help_command() async throws {
        let env = AppComposition.bootstrap()
        let result = try await env.engine.execute("/help", context: env.makeCommandContext())
        switch result {
        case .ok: break
        default: XCTFail("Expected .ok from /help after bootstrap, got \(result)")
        }
    }

    // Cycle B4 — `ensureInitialTab(_:)` creates one tab if none exist, and
    // selects it. Required because `MainHost`'s `ZStack { ForEach(tabs) }` is
    // empty when the app launches with zero tabs — user would see a black
    // window. AstroTerminalApp invokes this via `.task` on AppShellView.
    func test_ensureInitialTab_creates_one_active_tab_when_no_tabs_exist() async throws {
        let env = AppComposition.bootstrap()
        XCTAssertEqual(env.tabManager.tabs.count, 0,
                       "Precondition: bootstrap returns empty tab list")

        await AppComposition.ensureInitialTab(env)

        XCTAssertEqual(env.tabManager.tabs.count, 1,
                       "ensureInitialTab must create exactly one tab")
        XCTAssertNotNil(env.tabManager.activeTabId,
                        "ensureInitialTab must activate the new tab")
        XCTAssertEqual(env.tabManager.activeTabId, env.tabManager.tabs.first?.id,
                       "The active tab id must match the created tab's id")
    }

    // Cycle B4 — `ensureInitialTab(_:)` is a no-op when tabs already exist.
    // Prevents double-tab creation if invoked twice (e.g. SwiftUI .task that
    // re-fires on view re-mount).
    func test_ensureInitialTab_is_noop_when_tabs_already_exist() async throws {
        let env = AppComposition.bootstrap()
        try await env.tabManager.createTab(cwd: nil)
        XCTAssertEqual(env.tabManager.tabs.count, 1)
        let originalId = env.tabManager.tabs[0].id

        await AppComposition.ensureInitialTab(env)

        XCTAssertEqual(env.tabManager.tabs.count, 1,
                       "ensureInitialTab must NOT create a second tab if one already exists")
        XCTAssertEqual(env.tabManager.tabs[0].id, originalId,
                       "The original tab must be preserved unchanged")
    }
}
