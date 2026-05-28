import XCTest
import AstroCore
import AstroKit
@testable import AstroTerminalUI

// All tests run on the main actor because QuickPaletteViewModel is @MainActor.
@MainActor
final class QuickPaletteViewModelTests: XCTestCase {

    // MARK: - Cycle 1: ViewModel exists and starts closed.

    func test_viewModel_starts_closed() {
        let vm = QuickPaletteViewModel(engine: makeEngine())
        XCTAssertFalse(vm.isOpen, "Palette must start in the closed state.")
    }

    // MARK: - Cycle 2: open() / close() toggle isOpen.

    func test_open_sets_isOpen_true() {
        let vm = QuickPaletteViewModel(engine: makeEngine())
        vm.open()
        XCTAssertTrue(vm.isOpen, "open() must set isOpen to true.")
    }

    func test_close_sets_isOpen_false() {
        let vm = QuickPaletteViewModel(engine: makeEngine())
        vm.open()
        vm.close()
        XCTAssertFalse(vm.isOpen, "close() must set isOpen to false.")
    }

    // MARK: - Cycle 3: updateQuery(_:) triggers search and populates matches.

    func test_updateQuery_populates_matches_from_engine() {
        let engine = makeEngine()
        let vm = QuickPaletteViewModel(engine: engine)
        vm.updateQuery("config")
        XCTAssertFalse(vm.matches.isEmpty,
                       "updateQuery('config') must produce at least one match from an engine with /config commands.")
    }

    // MARK: - Cycle 4: empty query returns all registered commands (not zero).

    func test_empty_query_returns_all_registered_commands() {
        let engine = makeEngine()
        let vm = QuickPaletteViewModel(engine: engine)
        vm.updateQuery("")
        XCTAssertFalse(vm.matches.isEmpty,
                       "Empty query must return all registered commands, not zero.")
    }

    // MARK: - Cycle 5: moveSelection(by:) clamps to [0, matches.count - 1].

    func test_moveSelection_down_clamps_to_last_index() {
        let engine = makeEngine()
        let vm = QuickPaletteViewModel(engine: engine)
        vm.updateQuery("")
        let count = vm.matches.count
        // Move far past the end.
        vm.moveSelection(by: count + 100)
        XCTAssertEqual(vm.selectedIndex, count - 1,
                       "selectedIndex must clamp at matches.count - 1.")
    }

    func test_moveSelection_up_clamps_to_zero() {
        let engine = makeEngine()
        let vm = QuickPaletteViewModel(engine: engine)
        vm.updateQuery("")
        // selectedIndex starts at 0; move up should not go below 0.
        vm.moveSelection(by: -100)
        XCTAssertEqual(vm.selectedIndex, 0,
                       "selectedIndex must clamp at 0.")
    }

    // MARK: - Cycle 6: executeSelected() stores lastResult.

    func test_executeSelected_stores_lastResult() async throws {
        let engine = makeEngine()
        let vm = QuickPaletteViewModel(engine: engine)
        vm.updateQuery("help")
        XCTAssertFalse(vm.matches.isEmpty, "Need at least one match to execute.")
        vm.selectedIndex = 0
        await vm.executeSelected(context: makeContext(engine: engine))
        XCTAssertNotNil(vm.lastResult, "executeSelected() must store a CommandResult in lastResult.")
    }

    // MARK: - Cycle 7: after execute, palette closes.

    func test_executeSelected_closes_palette() async throws {
        let engine = makeEngine()
        let vm = QuickPaletteViewModel(engine: engine)
        vm.open()
        vm.updateQuery("help")
        vm.selectedIndex = 0
        await vm.executeSelected(context: makeContext(engine: engine))
        XCTAssertFalse(vm.isOpen, "executeSelected() must close the palette after execution.")
    }

    // MARK: - Cycle 8: executeSelected with no matches returns .failure (and stays no-op).

    func test_executeSelected_with_no_matches_stores_failure() async throws {
        let vm = QuickPaletteViewModel(engine: makeEngine())
        // Don't call updateQuery — matches is empty.
        XCTAssertTrue(vm.matches.isEmpty, "Precondition: no matches.")
        await vm.executeSelected(context: makeContext(engine: makeEngine()))
        if let result = vm.lastResult {
            switch result {
            case .failure: break // correct
            default: XCTFail("Expected .failure when no matches, got \(result)")
            }
        } else {
            XCTFail("Expected lastResult to be set (to .failure) even with no matches.")
        }
    }

    // MARK: - Focus target (Cycles F1–F5)
    //
    // The palette unifies focus intent on the view-model via a `PaletteFocusTarget`
    // enum. The SwiftUI / AppKit translation layer (in QuickPaletteView + the
    // TerminalSurfaceView Coordinator) is a UI carve-out per spec §10. See the
    // plan at `~/.claude/plans/memoized-puzzling-lightning.md`.

    // F1 — initial state is `.terminal` (the resting state: SwiftTerm owns focus).
    func test_focusTarget_starts_as_terminal() {
        let vm = QuickPaletteViewModel(engine: makeEngine())
        XCTAssertEqual(vm.focusTarget, .terminal,
                       "Initial focusTarget must be .terminal (SwiftTerm holds focus at rest).")
    }

    // F2 — open() sets focusTarget to .palette.
    func test_open_sets_focusTarget_to_palette() {
        let vm = QuickPaletteViewModel(engine: makeEngine())
        vm.open()
        XCTAssertEqual(vm.focusTarget, .palette,
                       "open() must move focusTarget to .palette.")
    }

    // F3 — close() returns focusTarget to .terminal.
    func test_close_sets_focusTarget_to_terminal() {
        let vm = QuickPaletteViewModel(engine: makeEngine())
        vm.open()                                        // .palette
        XCTAssertEqual(vm.focusTarget, .palette,
                       "Precondition: open() should have moved focusTarget to .palette.")
        vm.close()
        XCTAssertEqual(vm.focusTarget, .terminal,
                       "close() must return focusTarget to .terminal.")
    }

    // F4 — executeSelected() success path returns focusTarget to .terminal.
    //
    // The success path calls `close()` at the end of executeSelected, so this
    // test inherits its mutation. The regress-to-stub validation (commenting
    // out that `close()` call) is performed once after F4 lands; both this
    // test and `test_executeSelected_closes_palette` are expected to RED.
    func test_executeSelected_success_returns_focusTarget_to_terminal() async throws {
        let engine = makeEngine()
        let vm = QuickPaletteViewModel(engine: engine)
        vm.open()
        XCTAssertEqual(vm.focusTarget, .palette, "Precondition: palette is open.")
        vm.updateQuery("help")
        vm.selectedIndex = 0
        XCTAssertFalse(vm.matches.isEmpty, "Need at least one match to execute.")
        await vm.executeSelected(context: makeContext(engine: engine))
        XCTAssertEqual(vm.focusTarget, .terminal,
                       "After executeSelected success, focus must return to .terminal.")
    }

    // F5 — executeSelected() no-match early-return also returns focusTarget to .terminal.
    //
    // This branch does NOT call `close()` (the palette intentionally stays open
    // so the user can adjust the query). But focus should still go back to the
    // terminal — the keyboard belongs to the shell while the user thinks.
    func test_executeSelected_no_matches_returns_focusTarget_to_terminal() async throws {
        let engine = makeEngine()
        let vm = QuickPaletteViewModel(engine: engine)
        vm.open()                                        // focusTarget = .palette, matches populated
        vm.updateQuery("zzz-no-such-command-zzz")        // drains matches
        XCTAssertTrue(vm.matches.isEmpty, "Precondition: no matches after non-matching query.")
        XCTAssertEqual(vm.focusTarget, .palette, "Precondition: palette still owns focus.")
        await vm.executeSelected(context: makeContext(engine: engine))
        XCTAssertEqual(vm.focusTarget, .terminal,
                       "After executeSelected with no matches, focus must return to .terminal.")
    }

    // MARK: - Task 18 fix: args-aware palette dispatch (Cycles A1–A3)
    //
    // Plan: docs/superpowers/tasks/task-18-fix-palette-args.md
    // Discovered during MVP signoff item 8: typing `/theme catppuccin-mocha` showed
    // "No command selected." because the search query string included the args.

    // A1 — `updateQuery` must keep finding the command name even when args follow.
    //
    // RED: current impl strips `/` then passes the full string to engine.search.
    // The engine scores against descriptor `id`; `"theme catppuccin-mocha"` is longer
    // than `"theme"`, so all three scoring rules return false and matches is empty.
    func test_updateQuery_with_args_still_matches_command_name() {
        let engine = makeEngine()
        let vm = QuickPaletteViewModel(engine: engine)
        vm.updateQuery("theme catppuccin-mocha")
        XCTAssertTrue(
            vm.matches.contains(where: { $0.descriptor.id == "theme" }),
            "Typing the command name + a space + an arg must still match the descriptor."
        )
    }

    // A2 — `executeSelected` must preserve the typed args, not rebuild from descriptor.id.
    //
    // RED: current impl reconstructs `"/" + descriptor.id`, dropping args.
    // The `/theme` handler then returns `.failure("Usage: /theme <name>")`.
    // After the fix the typed query goes verbatim to the engine, so `catppuccin-mocha`
    // (a known theme) yields `.ok`.
    func test_executeSelected_preserves_typed_args_for_theme() async throws {
        let engine = makeEngine()
        let vm = QuickPaletteViewModel(engine: engine)
        vm.updateQuery("/theme catppuccin-mocha")
        XCTAssertTrue(
            vm.matches.contains(where: { $0.descriptor.id == "theme" }),
            "Precondition: search must find the /theme descriptor for this test to be meaningful."
        )
        vm.selectedIndex = vm.matches.firstIndex(where: { $0.descriptor.id == "theme" }) ?? 0
        await vm.executeSelected(context: makeContext(engine: engine))
        switch vm.lastResult {
        case .ok:
            break // correct: handler received args and accepted the known theme name
        case .info(let msg), .failure(let msg):
            XCTFail("Expected .ok from /theme catppuccin-mocha; palette dropped args: \(msg)")
        case .none:
            XCTFail("lastResult must be set after executeSelected.")
        }
    }

    // A3 — `executeSelected` must dispatch multi-token command paths correctly.
    //
    // RED: current impl reconstructs `"/" + "tab.list"`; the parser splits on whitespace
    // so the engine sees `["tab.list"]`, which has no matching descriptor (real path is
    // `["tab","list"]`). Result is `.failure("Unknown command: tab.list")`.
    // After the fix the typed `"tab list"` goes through verbatim and dispatches to the
    // tab.list descriptor, which returns `.info("No tabs open")` in this test context.
    func test_executeSelected_dispatches_multi_token_command_paths() async throws {
        let engine = makeEngine()
        let vm = QuickPaletteViewModel(engine: engine)
        vm.updateQuery("tab list")
        XCTAssertTrue(
            vm.matches.contains(where: { $0.descriptor.id == "tab.list" }),
            "Precondition: search must find the /tab list descriptor."
        )
        vm.selectedIndex = vm.matches.firstIndex(where: { $0.descriptor.id == "tab.list" }) ?? 0
        await vm.executeSelected(context: makeContext(engine: engine))
        switch vm.lastResult {
        case .ok, .info:
            break // correct: multi-token path dispatched, handler ran
        case .failure(let msg):
            XCTFail("Expected .ok or .info from /tab list; got .failure(\(msg)). " +
                    "Multi-token paths must dispatch through the palette.")
        case .none:
            XCTFail("lastResult must be set after executeSelected.")
        }
    }

    // MARK: - Helpers

    /// Builds a QuickCommandEngine with TerminalFeature's 4 commands registered.
    private func makeEngine() -> QuickCommandEngine {
        let engine = QuickCommandEngine()
        let registry = DefaultFeatureRegistry()
        let feature = TerminalFeature()
        feature.register(into: registry)
        engine.consume(registry)
        return engine
    }

    private func makeContext(engine: QuickCommandEngine) -> CommandContext {
        // Minimal context: only engine is exercised by the palette itself.
        // PTY factory fatalErrors — palette tests must not spawn shell sessions.
        let config = ConfigService(configURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("palette-test-\(UUID().uuidString).toml"))
        let events = EventBus()
        let tabs = TabManager(eventBus: events) { _ in
            fatalError("QuickPaletteViewModelTests must not spawn PTY sessions.")
        }
        return CommandContext(config: config, tabs: tabs, events: events, engine: engine)
    }
}
