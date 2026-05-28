import XCTest
import Foundation
import AstroCore
@testable import AstroKit

@MainActor
final class QuickCommandEngineTests: XCTestCase {

    // RED 6 — A registered descriptor is invoked by `execute(_:context:)`
    // and its handler's CommandResult is returned to the caller.
    func test_execute_runs_registered_handler_and_returns_its_result() async throws {
        let engine = QuickCommandEngine()
        let context = await makeContext(engine: engine)

        engine.register(descriptor: SlashCommandDescriptor(
            path: ["hello"],
            aliases: [],
            summary: "Say hello",
            argumentSchema: nil,
            handler: { _, _ in .ok("hi") }
        ))

        let result = try await engine.execute("/hello", context: context)

        switch result {
        case .ok(let message): XCTAssertEqual(message, "hi")
        default: XCTFail("Expected .ok(\"hi\"), got \(result)")
        }
    }

    // RED 7 — Executing an unknown command returns `.failure(...)`, not `.ok`.
    func test_execute_returns_failure_for_unknown_command() async throws {
        let engine = QuickCommandEngine()
        let context = await makeContext(engine: engine)

        let result = try await engine.execute("/nope this command does not exist", context: context)

        switch result {
        case .failure: break
        default: XCTFail("Expected .failure, got \(result)")
        }
    }

    // RED 9 — `search` is case-insensitive: lowercase query finds capitalized command id
    // even when the summary doesn't contain the query.
    func test_search_is_case_insensitive_on_command_id() {
        let engine = QuickCommandEngine()
        // Summary deliberately omits "theme" in any casing so the only viable match
        // path is the id, which forces id-comparison to be case-insensitive.
        engine.register(descriptor: descriptor(path: ["Theme"], summary: "Switch the active palette"))

        let matches = engine.search(query: "theme", limit: 5)

        XCTAssertEqual(matches.first?.descriptor.id, "Theme",
                       "Lowercase query 'theme' must match command id 'Theme' (case-insensitive).")
    }

    // RED 8 — `search` ranks an exact-prefix match above a subsequence-only match.
    // Query "cfg": prefix match "/configure-something" (none registered) vs subsequence "/config".
    // Two real descriptors: "/config" (subsequence of "cfg") and "/cfg-tool" (exact prefix of "cfg").
    // Expectation: "/cfg-tool" appears first because its name starts with the query.
    func test_search_ranks_exact_prefix_above_subsequence() {
        let engine = QuickCommandEngine()
        engine.register(descriptor: descriptor(path: ["config"], summary: "Edit config"))
        engine.register(descriptor: descriptor(path: ["cfg-tool"], summary: "Run cfg-tool"))

        let matches = engine.search(query: "cfg", limit: 5)

        XCTAssertGreaterThanOrEqual(matches.count, 2, "Both registered commands should match the query.")
        XCTAssertEqual(matches.first?.descriptor.id, "cfg-tool",
                       "Exact-prefix match must rank first.")
    }

    // RED 10 — A handler that throws a CommandExecutionError results in `.failure`,
    // not a re-thrown error.  (Migrated from broad-catch test; now uses a
    // CommandExecutionError-conforming type to reflect the narrowed catch.)
    func test_throwing_handler_returns_failure_not_propagated_throw() async {
        struct BangError: CommandExecutionError { var failureDescription: String { "bang!" } }

        let engine = QuickCommandEngine()
        let context = await makeContext(engine: engine)
        engine.register(descriptor: SlashCommandDescriptor(
            path: ["explode"],
            aliases: [],
            summary: "Throws",
            argumentSchema: nil,
            handler: { _, _ in throw BangError() }
        ))

        do {
            let result = try await engine.execute("/explode", context: context)
            switch result {
            case .failure(let message):
                XCTAssertTrue(message.contains("bang"), "Failure message should contain the error description; got: \(message)")
            default:
                XCTFail("Expected .failure, got \(result)")
            }
        } catch {
            XCTFail("CommandExecutionError should be converted to .failure, not re-thrown. Got error: \(error)")
        }
    }

    // RED 11 — Concurrency smoke: a handler capturing the ConfigService actor
    // compiles and runs under Swift 6 strict mode without @unchecked Sendable.
    func test_handler_can_capture_actor_isolated_config_service() async throws {
        let engine = QuickCommandEngine()
        let context = await makeContext(engine: engine)
        let capturedConfig = context.config  // actor; must be Sendable to be captured by @Sendable closure

        engine.register(descriptor: SlashCommandDescriptor(
            path: ["read-theme"],
            aliases: [],
            summary: "Read current theme",
            argumentSchema: nil,
            handler: { _, _ in
                let theme = try await capturedConfig.load().terminal.theme
                return .ok(theme)
            }
        ))

        let result = try await engine.execute("/read-theme", context: context)
        switch result {
        case .ok(let value):
            XCTAssertFalse(value.isEmpty, "Default theme string should not be empty.")
        default:
            XCTFail("Expected .ok, got \(result)")
        }
    }

    // RED cr-04-1 — engine.consume(_:) copies all commands from the registry
    // into the engine so they are executable.
    func test_engine_consume_registry_copies_all_commands() async throws {
        let engine = QuickCommandEngine()
        let context = await makeContext(engine: engine)
        let registry = DefaultFeatureRegistry()
        registry.register(command: SlashCommandDescriptor(
            path: ["yes"],
            aliases: [],
            summary: "Returns yes",
            argumentSchema: nil,
            handler: { _, _ in .ok("yes") }
        ))

        engine.consume(registry)

        let result = try await engine.execute("/yes", context: context)
        switch result {
        case .ok(let message): XCTAssertEqual(message, "yes")
        default: XCTFail("Expected .ok(\"yes\"), got \(result)")
        }
    }

    // RED cr-04-2 — calling engine.consume(_:) twice does not duplicate the
    // handler: executing the command invokes it exactly once.
    func test_engine_consume_is_idempotent() async throws {
        let engine = QuickCommandEngine()
        let context = await makeContext(engine: engine)
        let registry = DefaultFeatureRegistry()

        // Use an actor-isolated counter so the @Sendable handler can mutate it safely.
        actor Counter { var value = 0; func increment() { value += 1 } }
        let counter = Counter()

        registry.register(command: SlashCommandDescriptor(
            path: ["count"],
            aliases: [],
            summary: "Counts invocations",
            argumentSchema: nil,
            handler: { _, _ in
                await counter.increment()
                return .ok("counted")
            }
        ))

        engine.consume(registry)
        engine.consume(registry)

        _ = try await engine.execute("/count", context: context)
        let count = await counter.value
        XCTAssertEqual(count, 1,
            "Handler must be invoked exactly once even though consume was called twice.")
    }

    // RED cr-09-1 — engine.execute matches a descriptor via its alias.
    // Descriptor path: ["theme"], alias: "t".
    // Executing "/t one-dark" must invoke the handler (returning .ok) — not .failure.
    func test_engine_finds_command_by_alias() async throws {
        let engine = QuickCommandEngine()
        let context = await makeContext(engine: engine)

        engine.register(descriptor: SlashCommandDescriptor(
            path: ["theme"],
            aliases: ["t"],
            summary: "Switch theme",
            argumentSchema: nil,
            handler: { _, args in .ok(args.first ?? "no-arg") }
        ))

        let result = try await engine.execute("/t one-dark", context: context)

        switch result {
        case .ok(let value):
            XCTAssertEqual(value, "one-dark",
                           "Handler should receive 'one-dark' as the first arg when matched via alias 't'.")
        case .failure(let msg):
            XCTFail("Expected .ok, but got .failure: \(msg)")
        default:
            XCTFail("Expected .ok, got \(result)")
        }
    }

    // RED cr-09-2 — longest-path wins across path and alias candidates.
    // Descriptor A: path ["tab", "list"], no aliases.
    // Descriptor B: path ["other"], alias "tab".
    // "/tab list" must match A (2-token path beats 1-token alias).
    // "/tab"      must match B via its alias (only 1-token match available).
    func test_engine_picks_longest_alias_when_multiple_match() async throws {
        let engine = QuickCommandEngine()
        let context = await makeContext(engine: engine)

        engine.register(descriptor: SlashCommandDescriptor(
            path: ["tab", "list"],
            aliases: [],
            summary: "List tabs",
            argumentSchema: nil,
            handler: { _, _ in .ok("tab-list") }
        ))
        engine.register(descriptor: SlashCommandDescriptor(
            path: ["other"],
            aliases: ["tab"],
            summary: "Other command",
            argumentSchema: nil,
            handler: { _, _ in .ok("other-via-alias") }
        ))

        let resultTabList = try await engine.execute("/tab list", context: context)
        switch resultTabList {
        case .ok(let value):
            XCTAssertEqual(value, "tab-list",
                           "'/tab list' must match descriptor A (path ['tab','list']) — longer match wins.")
        case .failure(let msg):
            XCTFail("Expected .ok('tab-list') for '/tab list', got .failure: \(msg)")
        default:
            XCTFail("Expected .ok('tab-list'), got \(resultTabList)")
        }

        let resultTab = try await engine.execute("/tab", context: context)
        switch resultTab {
        case .ok(let value):
            XCTAssertEqual(value, "other-via-alias",
                           "'/tab' must match descriptor B via alias 'tab'.")
        case .failure(let msg):
            XCTFail("Expected .ok('other-via-alias') for '/tab', got .failure: \(msg)")
        default:
            XCTFail("Expected .ok('other-via-alias'), got \(resultTab)")
        }
    }

    // RED cr-10-1 — handler throwing a CommandExecutionError-conforming type is
    // caught and converted into a .failure whose message equals failureDescription.
    func test_engine_returns_failure_for_command_execution_error() async throws {
        struct MyDomainError: CommandExecutionError {
            var failureDescription: String { "not implemented" }
        }

        let engine = QuickCommandEngine()
        let context = await makeContext(engine: engine)
        engine.register(descriptor: SlashCommandDescriptor(
            path: ["domain-err"],
            aliases: [],
            summary: "Throws domain error",
            argumentSchema: nil,
            handler: { _, _ in throw MyDomainError() }
        ))

        let result = try await engine.execute("/domain-err", context: context)
        switch result {
        case .failure(let message):
            XCTAssertEqual(message, "not implemented",
                           "CommandExecutionError.failureDescription must be used as the failure message.")
        default:
            XCTFail("Expected .failure(\"not implemented\"), got \(result)")
        }
    }

    // RED cr-10-2 — handler throwing a plain (non-CommandExecutionError) Error
    // must propagate through execute(_:context:) as a thrown error, not be
    // swallowed into .failure.
    func test_engine_propagates_unknown_errors() async {
        struct MyBugError: Error {}

        let engine = QuickCommandEngine()
        let context = await makeContext(engine: engine)
        engine.register(descriptor: SlashCommandDescriptor(
            path: ["bug-err"],
            aliases: [],
            summary: "Throws unknown error",
            argumentSchema: nil,
            handler: { _, _ in throw MyBugError() }
        ))

        var caughtMyBugError = false
        do {
            _ = try await engine.execute("/bug-err", context: context)
            XCTFail("engine.execute should have thrown MyBugError, but it returned a result instead.")
        } catch is MyBugError {
            caughtMyBugError = true
        } catch {
            XCTFail("Expected MyBugError to propagate, but caught a different error: \(error)")
        }
        XCTAssertTrue(caughtMyBugError, "MyBugError must propagate from engine.execute.")
    }

    // MARK: - Helpers

    private func descriptor(path: [String], summary: String) -> SlashCommandDescriptor {
        SlashCommandDescriptor(
            path: path,
            aliases: [],
            summary: summary,
            argumentSchema: nil,
            handler: { _, _ in .ok("") }
        )
    }

    private func makeContext(engine: QuickCommandEngine) async -> CommandContext {
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("astro-test-\(UUID().uuidString).toml")
        let config = ConfigService(configURL: tempURL)
        let events = EventBus()
        // Task 07 cycles do not exercise `tabs`; an empty TabManager with a
        // never-called factory is sufficient.
        let tabs = TabManager(eventBus: events) { _ in
            fatalError("Task 07 tests should not spawn PTY sessions.")
        }
        return CommandContext(config: config, tabs: tabs, events: events, engine: engine)
    }
}
