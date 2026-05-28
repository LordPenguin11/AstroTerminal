import XCTest
import Foundation
@testable import AstroCore
import AstroKit
@testable import AstroTerminalUI

@MainActor
final class TerminalFeatureTests: XCTestCase {

    // RED 1 — TerminalFeature exists and conforms to FeatureModule.
    func test_terminal_feature_conforms_to_feature_module() {
        let feature: any FeatureModule = TerminalFeature()
        XCTAssertEqual(feature.id, "terminal")
    }

    // Updated in Task 13b: now 8 commands total.
    func test_register_adds_eight_commands_to_registry() {
        let registry = DefaultFeatureRegistry()
        let feature = TerminalFeature()
        feature.register(into: registry)
        XCTAssertEqual(registry.commands.count, 8,
                       "TerminalFeature must register 8 commands: /help, /config get/set/list, /tab new/close/list, /theme.")
    }

    // RED 3 — /help returns .ok with text listing all registered commands.
    // Updated in Task 13b to include the 4 new commands.
    func test_help_returns_ok_listing_all_eight_commands() async throws {
        let env = makeEnv()
        let result = try await env.engine.execute("/help", context: env.makeCommandContext())
        switch result {
        case .ok(let text):
            XCTAssertTrue(text.contains("help"), "Output should include help command; got: \(text)")
            XCTAssertTrue(text.contains("config.get"), "Output should include config.get; got: \(text)")
            XCTAssertTrue(text.contains("config.set"), "Output should include config.set; got: \(text)")
            XCTAssertTrue(text.contains("config.list"), "Output should include config.list; got: \(text)")
            XCTAssertTrue(text.contains("tab.new"), "Output should include tab.new; got: \(text)")
            XCTAssertTrue(text.contains("tab.close"), "Output should include tab.close; got: \(text)")
            XCTAssertTrue(text.contains("tab.list"), "Output should include tab.list; got: \(text)")
            XCTAssertTrue(text.contains("theme"), "Output should include theme; got: \(text)")
        default:
            XCTFail("Expected .ok, got \(result)")
        }
    }

    // RED 8 — /config list returns all 4 known keys.
    func test_config_list_returns_four_known_keys() async throws {
        let env = makeEnv()
        let result = try await env.engine.execute("/config list", context: env.makeCommandContext())
        switch result {
        case .ok(let text):
            XCTAssertTrue(text.contains("terminal.font_family"), "Should list terminal.font_family; got: \(text)")
            XCTAssertTrue(text.contains("terminal.font_size"), "Should list terminal.font_size; got: \(text)")
            XCTAssertTrue(text.contains("terminal.theme"), "Should list terminal.theme; got: \(text)")
            XCTAssertTrue(text.contains("quick_command.palette_trigger"), "Should list quick_command.palette_trigger; got: \(text)")
        default:
            XCTFail("Expected .ok, got \(result)")
        }
    }

    // RED 7 — /config set publishes ConfigChanged on the EventBus.
    func test_config_set_publishes_config_changed_event() async throws {
        let env = makeEnv()
        _ = try await env.config.load()

        let stream = await env.events.stream(of: ConfigChanged.self)
        // Flush the registration through the bus actor's mailbox before any publish.
        // Per Task 05b agent note: race condition if publish arrives before registration.
        _ = await env.events.subscriberCount(for: ConfigChanged.self)

        // Fire /config set, then collect the first event with a timeout.
        _ = try await env.engine.execute(
            "/config set terminal.theme nord",
            context: env.makeCommandContext()
        )

        // Collect the event with a 2-second timeout to avoid test hangs on regression.
        let receivedKey = try await withThrowingTaskGroup(of: String?.self) { group in
            group.addTask {
                await stream.first(where: { _ in true }).map(\.key)
            }
            group.addTask {
                try await Task.sleep(nanoseconds: 2_000_000_000)
                return nil  // timeout: no event received
            }
            // Take whichever resolves first.
            var result: String? = nil
            for try await value in group {
                result = value
                group.cancelAll()
                break
            }
            return result
        }

        XCTAssertEqual(receivedKey, "terminal.theme",
                       "ConfigChanged event key should be 'terminal.theme'; nil means event was not published")
    }

    // RED 6 — /config set persists: a subsequent /config get returns the new value.
    func test_config_set_persists_value_readable_via_get() async throws {
        let env = makeEnv()
        _ = try await env.config.load()
        _ = try await env.engine.execute("/config set terminal.theme nord", context: env.makeCommandContext())
        let result = try await env.engine.execute("/config get terminal.theme", context: env.makeCommandContext())
        switch result {
        case .ok(let text):
            XCTAssertTrue(text.contains("nord"),
                          "After /config set terminal.theme nord, get should return 'nord'; got: \(text)")
        default:
            XCTFail("Expected .ok, got \(result)")
        }
    }

    // RED 5 — /config get terminal.theme returns the default theme value.
    func test_config_get_returns_default_theme() async throws {
        let env = makeEnv()
        // Load defaults so the cache is populated.
        _ = try await env.config.load()
        let result = try await env.engine.execute("/config get terminal.theme", context: env.makeCommandContext())
        switch result {
        case .ok(let text):
            XCTAssertTrue(text.contains("catppuccin-mocha"),
                          "Should return default theme 'catppuccin-mocha'; got: \(text)")
        default:
            XCTFail("Expected .ok, got \(result)")
        }
    }

    // RED 4 — /help <filter> returns only matching commands.
    func test_help_with_filter_returns_only_matching_commands() async throws {
        let env = makeEnv()
        let result = try await env.engine.execute("/help config", context: env.makeCommandContext())
        switch result {
        case .ok(let text):
            XCTAssertFalse(text.contains("help —"), "Filtered output should NOT include /help when filter is 'config'; got: \(text)")
            XCTAssertTrue(text.contains("config"), "Filtered output should include config commands; got: \(text)")
        default:
            XCTFail("Expected .ok, got \(result)")
        }
    }

    // MARK: - Cycle 13b-6 — /theme sets config AND publishes ThemeChanged

    func test_theme_sets_config_value_via_config_get() async throws {
        let env = makeEnv()
        _ = try await env.config.load()
        _ = try await env.engine.execute("/theme one-dark", context: env.makeCommandContext())
        let value = await env.config.get(keyPath: "terminal.theme")
        XCTAssertEqual(value, "one-dark",
                       "/theme one-dark must persist 'one-dark' as terminal.theme; got \(String(describing: value))")
    }

    func test_theme_publishes_theme_changed_event() async throws {
        let env = makeEnv()
        _ = try await env.config.load()

        let stream = await env.events.stream(of: ThemeChanged.self)
        // Flush registration through the bus actor's mailbox (Task 05b race-condition workaround).
        _ = await env.events.subscriberCount(for: ThemeChanged.self)

        _ = try await env.engine.execute("/theme catppuccin-mocha", context: env.makeCommandContext())

        // Collect the event with a 2-second timeout to avoid hangs on regression.
        let receivedName = try await withThrowingTaskGroup(of: String?.self) { group in
            group.addTask {
                await stream.first(where: { _ in true }).map(\.name)
            }
            group.addTask {
                try await Task.sleep(nanoseconds: 2_000_000_000)
                return nil  // timeout: no event received
            }
            var result: String? = nil
            for try await value in group {
                result = value
                group.cancelAll()
                break
            }
            return result
        }

        XCTAssertEqual(receivedName, "catppuccin-mocha",
                       "ThemeChanged event name should be 'catppuccin-mocha'; nil means event was not published")
    }

    func test_theme_no_args_returns_failure() async throws {
        let env = makeEnv()
        let result = try await env.engine.execute("/theme", context: env.makeCommandContext())
        switch result {
        case .failure(let msg):
            XCTAssertTrue(msg.contains("Usage"), "Failure message should contain 'Usage'; got: \(msg)")
        default:
            XCTFail("Expected .failure for /theme with no args; got \(result)")
        }
    }

    // MARK: - Cycle 13b-5 — /tab list returns ok listing two tabs

    func test_tab_list_returns_ok_listing_two_tabs() async throws {
        let env = makeEnvWithStubFactory()
        // Create two tabs.
        _ = try await env.engine.execute("/tab new", context: env.makeCommandContext())
        _ = try await env.engine.execute("/tab new", context: env.makeCommandContext())
        XCTAssertEqual(env.tabManager.tabs.count, 2, "Precondition: two tabs exist")

        let result = try await env.engine.execute("/tab list", context: env.makeCommandContext())
        switch result {
        case .ok(let text):
            XCTAssertTrue(text.contains("1."), "Listing should number tabs starting at 1; got: \(text)")
            XCTAssertTrue(text.contains("2."), "Listing should include tab 2; got: \(text)")
            XCTAssertTrue(text.contains("tab-"), "Listing should contain tab- prefix; got: \(text)")
        default:
            XCTFail("Expected .ok with tab listing; got \(result)")
        }
    }

    // MARK: - Cycle 13b-4 — /tab list returns info when empty

    func test_tab_list_returns_info_when_no_tabs_open() async throws {
        let env = makeEnv()
        let result = try await env.engine.execute("/tab list", context: env.makeCommandContext())
        switch result {
        case .info(let msg):
            XCTAssertTrue(msg.contains("No tabs"), "Info message should mention 'No tabs'; got: \(msg)")
        default:
            XCTFail("Expected .info when no tabs open; got \(result)")
        }
    }

    // MARK: - Cycle 13b-3 — /tab close on one tab reduces count to zero

    func test_tab_close_active_tab_decreases_count_to_zero() async throws {
        let env = makeEnvWithStubFactory()
        // Create a tab so there is something to close.
        _ = try await env.engine.execute("/tab new", context: env.makeCommandContext())
        XCTAssertEqual(env.tabManager.tabs.count, 1, "Precondition: one tab exists")
        // Select it so activeTabId is non-nil.
        let tabId = env.tabManager.tabs[0].id
        env.tabManager.selectTab(id: tabId)
        XCTAssertEqual(env.tabManager.activeTabId, tabId, "Precondition: tab is active")

        _ = try await env.engine.execute("/tab close", context: env.makeCommandContext())
        XCTAssertEqual(env.tabManager.tabs.count, 0,
                       "/tab close must remove the active tab")
    }

    // MARK: - Cycle 13b-2 — /tab close on empty returns failure

    func test_tab_close_with_no_active_tab_returns_failure() async throws {
        let env = makeEnv()
        XCTAssertNil(env.tabManager.activeTabId, "Precondition: no active tab")
        let result = try await env.engine.execute("/tab close", context: env.makeCommandContext())
        switch result {
        case .failure(let msg):
            XCTAssertTrue(msg.contains("No active tab"), "Failure message should say 'No active tab'; got: \(msg)")
        default:
            XCTFail("Expected .failure when no active tab; got \(result)")
        }
    }

    // MARK: - Cycle 13b-1 — /tab new creates a tab

    func test_tab_new_increases_tab_count_by_one() async throws {
        let env = makeEnvWithStubFactory()
        XCTAssertEqual(env.tabManager.tabs.count, 0, "No tabs before /tab new")
        _ = try await env.engine.execute("/tab new", context: env.makeCommandContext())
        XCTAssertEqual(env.tabManager.tabs.count, 1,
                       "/tab new must create one tab via TabManager")
    }

    // Cycle A2 — /tab new must also make the new tab the active tab. Carryover
    // bug surfaced by user smoke (first /tab new left activeTabId nil; second
    // /tab new left activeTabId pointing at the first tab).
    func test_tab_new_activates_the_new_tab() async throws {
        let env = makeEnvWithStubFactory()
        XCTAssertNil(env.tabManager.activeTabId, "Precondition: no active tab")

        _ = try await env.engine.execute("/tab new", context: env.makeCommandContext())
        let firstActive = env.tabManager.activeTabId
        XCTAssertNotNil(firstActive, "First /tab new must set activeTabId")

        _ = try await env.engine.execute("/tab new", context: env.makeCommandContext())
        XCTAssertNotEqual(env.tabManager.activeTabId, firstActive,
                          "Second /tab new must move activeTabId onto the new tab")
        XCTAssertEqual(env.tabManager.activeTabId, env.tabManager.tabs.last?.id,
                       "Active tab after /tab new should be the most-recently created tab")
    }

    // MARK: - Helpers

    /// Builds a fresh AppEnvironment with TerminalFeature registered and all commands in the engine.
    /// Uses `fatalError` PTY factory — do NOT call commands that create tabs.
    private func makeEnv() -> AppEnvironment {
        let config = ConfigService(configURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("astro-test-\(UUID().uuidString).toml"))
        let events = EventBus()
        let registry = DefaultFeatureRegistry()
        let engine = QuickCommandEngine()
        let tabs = TabManager(eventBus: events) { _ in
            fatalError("TerminalFeatureTests should not spawn PTY sessions.")
        }

        let feature = TerminalFeature()
        feature.register(into: registry)
        engine.consume(registry)

        return AppEnvironment(
            config: config,
            events: events,
            tabManager: tabs,
            registry: registry,
            engine: engine
        )
    }

    /// Builds a fresh AppEnvironment with a stub PTY factory so tab-creation commands work.
    private func makeEnvWithStubFactory() -> AppEnvironment {
        let config = ConfigService(configURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("astro-test-\(UUID().uuidString).toml"))
        let events = EventBus()
        let registry = DefaultFeatureRegistry()
        let engine = QuickCommandEngine()
        let tabs = TabManager(eventBus: events) { _ in LocalStubPTYSession() }

        let feature = TerminalFeature()
        feature.register(into: registry)
        engine.consume(registry)

        return AppEnvironment(
            config: config,
            events: events,
            tabManager: tabs,
            registry: registry,
            engine: engine
        )
    }
}

// MARK: - Local stub PTY session for Task 13b tests

/// Minimal stub `PTYSessionService` for tests that need to create real tabs
/// without spawning actual shell processes.
/// Defined locally because `StubPTYSession` in AstroCoreTests is `internal`
/// and not accessible from AstroTerminalUITests.
private actor LocalStubPTYSession: PTYSessionService {
    nonisolated var output: AsyncStream<Data> { AsyncStream { _ in } }

    func write(_ data: Data) async throws {}
    func resize(cols: UInt16, rows: UInt16) async throws {}
    func terminate() async {}
    func hasRunningChildren() async -> Bool { false }
    /// Never exits (test infinite-lifetime stub).
    func waitForExit() async { try? await Task.sleep(nanoseconds: UInt64.max) }
}
