import XCTest
import AppKit
@testable import AstroCore
import AstroKit
@testable import AstroTerminalUI

@MainActor
final class TerminalThemeTests: XCTestCase {

    // T1 — TerminalTheme exists with required fields.
    func test_terminalTheme_constructs_with_required_fields() {
        let palette = Array(repeating: NSColor.black, count: 16)
        let theme = TerminalTheme(
            name: "test",
            ansiPalette: palette,
            foreground: .white,
            background: .black,
            cursor: .red,
            fontFamily: "JetBrains Mono",
            fontSize: 13
        )
        XCTAssertEqual(theme.name, "test")
        XCTAssertEqual(theme.ansiPalette.count, 16)
        XCTAssertEqual(theme.fontFamily, "JetBrains Mono")
        XCTAssertEqual(theme.fontSize, 13)
    }

    // T2 — three built-in themes exist with correct names.
    func test_builtInThemes_has_default_catppuccinMocha_oneDark() {
        XCTAssertEqual(BuiltInThemes.defaultTheme.name, "default")
        XCTAssertEqual(BuiltInThemes.catppuccinMocha.name, "catppuccin-mocha")
        XCTAssertEqual(BuiltInThemes.oneDark.name, "one-dark")
    }

    // T3 — lookup(name:) returns the right theme for each known name.
    func test_builtInThemes_lookup_returns_correct_theme_for_known_names() {
        XCTAssertEqual(BuiltInThemes.lookup(name: "default")?.name, "default")
        XCTAssertEqual(BuiltInThemes.lookup(name: "catppuccin-mocha")?.name, "catppuccin-mocha")
        XCTAssertEqual(BuiltInThemes.lookup(name: "one-dark")?.name, "one-dark")
    }

    // T4 — lookup(name:) returns nil for unknown names (so /theme can reject them).
    func test_builtInThemes_lookup_returns_nil_for_unknown_name() {
        XCTAssertNil(BuiltInThemes.lookup(name: "no-such-theme"))
        XCTAssertNil(BuiltInThemes.lookup(name: ""))
    }

    // T5 — ThemeApplicator subscribes to ThemeChanged and calls the apply
    // closure with the resolved TerminalTheme.
    func test_themeApplicator_applies_on_themeChanged() async throws {
        let bus = EventBus()
        let applicator = ThemeApplicator(eventBus: bus)
        let received = ApplyCapture()
        await applicator.start { theme in
            await received.set(theme)
        }
        // Race workaround pattern (per Task 05b/13a): flush the subscribe.
        _ = await bus.subscriberCount(for: ThemeChanged.self)

        await bus.publish(ThemeChanged(name: "catppuccin-mocha"))

        try await waitFor(received: received, name: "catppuccin-mocha", timeout: 1.0)
    }

    // T6 — ThemeApplicator also applies when the user runs
    // `/config set terminal.theme <name>` — which publishes ConfigChanged.
    func test_themeApplicator_applies_on_configChanged_terminal_theme() async throws {
        let bus = EventBus()
        // Seed config with a known theme so the applicator can read it.
        let configURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("theme-test-\(UUID().uuidString).toml")
        let config = ConfigService(configURL: configURL)
        var seeded = AstroConfig.defaults
        seeded.terminal.theme = "one-dark"
        try await config.save(seeded)
        _ = try await config.load()

        let applicator = ThemeApplicator(eventBus: bus, config: config)
        let received = ApplyCapture()
        await applicator.start { theme in
            await received.set(theme)
        }
        _ = await bus.subscriberCount(for: ConfigChanged.self)

        await bus.publish(ConfigChanged(key: "terminal.theme"))

        try await waitFor(received: received, name: "one-dark", timeout: 1.0)
    }

    // T8 — `/theme <unknown-name>` returns .failure and does NOT mutate config
    // or publish ThemeChanged.
    func test_themeCommand_returns_failure_for_unknown_theme_name() async throws {
        let env = makeMinimalEnv()
        // Locate the /theme descriptor via the registry.
        let registry = DefaultFeatureRegistry()
        TerminalFeature().register(into: registry)
        guard let themeDesc = registry.commands.first(where: { $0.id == "theme" }) else {
            XCTFail("Expected /theme descriptor in registry"); return
        }

        let result = try await themeDesc.handler(env.makeCommandContext(), ["no-such-theme"])

        switch result {
        case .failure(let msg):
            XCTAssertTrue(msg.lowercased().contains("unknown") || msg.lowercased().contains("no such") || msg.lowercased().contains("not found") || msg.lowercased().contains("no-such-theme"),
                          "Expected failure message to mention the unknown theme name; got: \(msg)")
        default:
            XCTFail("Expected .failure for unknown theme; got \(result)")
        }

        // Config must NOT have been mutated.
        let current = await env.config.get(keyPath: "terminal.theme")
        XCTAssertNotEqual(current, "no-such-theme",
                          "Unknown theme name must not be written to config.")
    }

    // T7 — ConfigChanged for unrelated keys (e.g. terminal.font_size) does NOT
    // trigger a theme apply.
    func test_themeApplicator_ignores_configChanged_for_other_keys() async throws {
        let bus = EventBus()
        let configURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("theme-test-\(UUID().uuidString).toml")
        let config = ConfigService(configURL: configURL)
        _ = try await config.load()

        let applicator = ThemeApplicator(eventBus: bus, config: config)
        let received = ApplyCapture()
        await applicator.start { theme in
            await received.set(theme)
        }
        _ = await bus.subscriberCount(for: ConfigChanged.self)

        await bus.publish(ConfigChanged(key: "terminal.font_size"))

        // Wait one short window — if the applicator INCORRECTLY fires, it
        // would store a theme. The assertion below catches that.
        try await Task.sleep(nanoseconds: 100_000_000) // 100ms
        let stored = await received.value
        XCTAssertNil(stored, "ConfigChanged for non-theme keys must not trigger theme apply.")
    }
}

// MARK: - Helpers

/// Captures the most recent applied theme for assertion. Actor-isolated so the
/// `@Sendable` apply closure can mutate it race-free.
private actor ApplyCapture {
    var value: TerminalTheme?
    func set(_ theme: TerminalTheme) { value = theme }
}

private func waitFor(received: ApplyCapture, name: String, timeout: TimeInterval) async throws {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if let value = await received.value, value.name == name { return }
        try await Task.sleep(nanoseconds: 10_000_000) // 10ms
    }
    let actual = await received.value?.name ?? "<nil>"
    XCTFail("Did not receive ThemeApplicator apply with name=\(name) within \(timeout)s; last value was \(actual)")
}

/// Builds a minimal `AppEnvironment` for command-handler tests. Uses a
/// stub PTY factory that traps if called — these tests must NOT spawn
/// PTYs. Each call gets a unique temp config URL so tests don't share state.
@MainActor
private func makeMinimalEnv() -> AppEnvironment {
    let configURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("astro-theme-test-\(UUID().uuidString).toml")
    let config = ConfigService(configURL: configURL)
    let events = EventBus()
    let registry = DefaultFeatureRegistry()
    let engine = QuickCommandEngine()
    let tabs = TabManager(eventBus: events) { _ in
        fatalError("ThemeTests should not spawn PTY sessions.")
    }
    return AppEnvironment(
        config: config,
        events: events,
        tabManager: tabs,
        registry: registry,
        engine: engine
    )
}
