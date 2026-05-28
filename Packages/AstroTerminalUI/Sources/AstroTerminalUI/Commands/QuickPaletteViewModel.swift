import Foundation
import AstroKit

/// Where keyboard focus should currently live.
///
/// The view-model expresses **intent**; the SwiftUI / AppKit translation lives
/// in `QuickPaletteView` (for `.palette`) and `TerminalSurfaceView.Coordinator`
/// (for `.terminal`). Two cases — no `.none` — because the app's resting state
/// is "terminal owns the keyboard" (SwiftTerm holds first responder at launch).
public enum PaletteFocusTarget: Sendable, Equatable {
    case palette    // search field should receive keyboard focus
    case terminal   // terminal NSView should receive first responder
}

/// View-model for the ⌘K quick command palette.
///
/// `@MainActor` because it is observed by SwiftUI views and accesses the
/// `@MainActor`-isolated `QuickCommandEngine`.
@MainActor
public final class QuickPaletteViewModel: ObservableObject {

    // MARK: - Published state

    @Published public private(set) var isOpen: Bool = false
    @Published public private(set) var query: String = ""
    @Published public private(set) var matches: [CommandMatch] = []
    @Published public var selectedIndex: Int = 0
    @Published public private(set) var lastResult: CommandResult?
    /// Where keyboard focus should be. `.terminal` at launch; flipped to
    /// `.palette` by `open()`, back to `.terminal` by `close()` or
    /// `executeSelected()` (success or no-match paths).
    @Published public private(set) var focusTarget: PaletteFocusTarget = .terminal

    // MARK: - Private

    private let engine: QuickCommandEngine

    // MARK: - Init

    public init(engine: QuickCommandEngine) {
        self.engine = engine
    }

    // MARK: - Actions

    /// Opens the palette and populates matches for the current (empty) query.
    public func open() {
        isOpen = true
        focusTarget = .palette
        updateQuery(query)
    }

    /// Closes the palette and resets state.
    public func close() {
        isOpen = false
        focusTarget = .terminal
        query = ""
        matches = []
        selectedIndex = 0
    }

    /// Updates the search query and refreshes matches from the engine.
    public func updateQuery(_ newQuery: String) {
        query = newQuery
        // Strip optional leading `/` so both `config` and `/config` find the same commands.
        let normalised = newQuery.hasPrefix("/") ? String(newQuery.dropFirst()) : newQuery
        // Search by the first whitespace-delimited token only — args don't
        // participate in command-name matching. Without this split, typing
        // `/theme catppuccin-mocha` would search for the entire string and
        // fail to match the `theme` descriptor's id. (task-18-fix-palette-args)
        let nameToken = normalised
            .split(separator: " ", omittingEmptySubsequences: true)
            .first
            .map(String.init) ?? ""
        matches = engine.search(query: nameToken, limit: 50)
        // Clamp selectedIndex in case the list shrank.
        if !matches.isEmpty {
            selectedIndex = min(selectedIndex, matches.count - 1)
        } else {
            selectedIndex = 0
        }
    }

    /// Adjusts `selectedIndex` by `delta`, clamped to `[0, matches.count - 1]`.
    public func moveSelection(by delta: Int) {
        guard !matches.isEmpty else { return }
        selectedIndex = max(0, min(selectedIndex + delta, matches.count - 1))
    }

    /// Executes the currently selected command (or the top match if none selected).
    /// Stores the result in `lastResult`; closes the palette on completion.
    public func executeSelected(context: CommandContext) async {
        guard !matches.isEmpty else {
            lastResult = .failure("No command selected.")
            focusTarget = .terminal
            return
        }
        // Dispatch the user's typed query verbatim. The engine's parser handles
        // tokenisation, longest-prefix path matching, and arg extraction — so
        // multi-token paths (`/tab list`) and args (`/theme catppuccin-mocha`)
        // both work without the view-model rebuilding the input. Falls back to
        // the descriptor's path if the user hasn't typed anything (e.g. opened
        // the palette and immediately pressed Enter on the top match).
        // (task-18-fix-palette-args)
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let input: String
        if trimmed.isEmpty {
            let descriptor = matches[selectedIndex].descriptor
            input = "/" + descriptor.path.joined(separator: " ")
        } else if trimmed.hasPrefix("/") {
            input = trimmed
        } else {
            input = "/" + trimmed
        }
        do {
            lastResult = try await engine.execute(input, context: context)
        } catch {
            lastResult = .failure(String(describing: error))
        }
        close()
    }
}
