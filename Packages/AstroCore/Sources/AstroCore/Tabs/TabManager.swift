import Foundation

/// Factory closure that produces a fresh PTY session for a new tab.
/// Tests inject a stub factory; production injects one that builds `LocalPTYSession`.
public typealias PTYSessionFactory = @Sendable @MainActor (PTYSpawnOptions) async throws -> any PTYSessionService

/// Owns the list of tabs, their PTY sessions, and the currently active tab.
///
/// `@MainActor` because the UI observes its state directly. Publishes typed
/// events via `EventBus` so feature modules can react without importing
/// `AstroTerminalUI`.
@MainActor
public final class TabManager {

    private let eventBus: EventBus
    private let sessionFactory: PTYSessionFactory
    private let defaultCommand: String
    private var sessionsById: [UUID: any PTYSessionService] = [:]
    private var tabsById: [UUID: TabSession] = [:]
    private var orderedIds: [UUID] = []

    public private(set) var activeTabId: UUID?

    public init(
        eventBus: EventBus,
        defaultCommand: String = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh",
        sessionFactory: @escaping PTYSessionFactory
    ) {
        self.eventBus = eventBus
        self.defaultCommand = defaultCommand
        self.sessionFactory = sessionFactory
    }

    // MARK: - Public API

    public var tabs: [TabSession] { orderedIds.compactMap { tabsById[$0] } }
    public var activeTab: TabSession? { activeTabId.flatMap { tabsById[$0] } }

    /// Watcher tasks for each PTY's exit (one per active tab). Cancelled on
    /// closeTab so we don't double-close. Keyed by tab id.
    private var exitWatchers: [UUID: Task<Void, Never>] = [:]

    @discardableResult
    public func createTab(cwd: URL? = nil) async throws -> TabSession {
        // Defaults that match a real interactive terminal (Terminal.app / iTerm2):
        // - Launch the shell as a LOGIN shell ("-l") so .zprofile / .profile
        //   are sourced. Without this, many .zshrc files fail at line 1
        //   (e.g. `[[ -o login ]] || exec ~/.zshrc` triggers "permission
        //   denied" because .zshrc isn't chmod +x).
        // - Default cwd to the user's home directory. nil would inherit
        //   from the parent process (typically `/` when launched from Xcode),
        //   which is the wrong starting point for an interactive session.
        // - Inherit parent env but override TERM so programs detect
        //   256-color support. SwiftTerm impersonates xterm.
        let effectiveCwd = cwd ?? FileManager.default.homeDirectoryForCurrentUser
        // Inherit the full parent process environment. This is intentional and
        // matches Terminal.app / iTerm2 / Ghostty / Warp: interactive shells
        // must see the user's PATH, EDITOR, LANG, GIT_* and similar variables,
        // or .zshrc / .bashrc breaks immediately on line 1.
        //
        // Security note: the parent env may include secrets the user has
        // deliberately exported (AWS_SECRET_ACCESS_KEY, GITHUB_TOKEN, ...).
        // Those are visible to any child process the shell spawns. This is the
        // same contract every macOS terminal follows; do not "sanitize" here
        // without an ADR and an opt-in config knob. See cr-20.
        var env = ProcessInfo.processInfo.environment
        env["TERM"] = "xterm-256color"
        let options = PTYSpawnOptions(
            command: defaultCommand,
            arguments: ["-l"],
            workingDirectory: effectiveCwd,
            environment: env
        )
        let pty = try await sessionFactory(options)
        let session = TabSession(workingDirectory: effectiveCwd)
        sessionsById[session.id] = pty
        tabsById[session.id] = session
        orderedIds.append(session.id)
        await eventBus.publish(TabCreated(id: session.id))

        // Watch for natural PTY exit (user types `exit`). On exit, auto-close
        // the tab; if it was the last tab, spawn a replacement so the window
        // doesn't go empty. Cancelled in `closeTab` to avoid double-handling.
        let tabId = session.id
        exitWatchers[tabId] = Task { @MainActor [weak self] in
            await pty.waitForExit()
            await self?.handleAutoCloseAfterExit(tabId: tabId)
        }
        return session
    }

    /// Called by the per-tab exit-watcher when its PTY's process has died.
    /// Closes the dead tab and ensures at least one tab still exists.
    private func handleAutoCloseAfterExit(tabId: UUID) async {
        // The tab may have been closed already (user pressed ⌘W). The
        // watcher Task is cancelled at that point, but a race can leave us
        // entering here with `tabsById[tabId] == nil`. Guard.
        guard tabsById[tabId] != nil else { return }
        try? await closeTab(id: tabId)

        // If no tabs remain, spawn a replacement so the window isn't empty.
        // Failure to spawn is silent — the user sees an empty window and
        // can ⌘T manually.
        if tabsById.isEmpty {
            if let session = try? await createTab(cwd: nil) {
                selectTab(id: session.id)
            }
        }
    }

    public func selectTab(id: UUID) {
        guard tabsById[id] != nil else { return }
        activeTabId = id
        Task { await eventBus.publish(ActiveTabChanged(id: id)) }
    }

    /// Advances `activeTabId` to the next tab in order, wrapping from the last
    /// tab back to the first. No-op when `tabs.count <= 1` or `activeTabId == nil`.
    public func selectNextTab() {
        guard orderedIds.count > 1,
              let active = activeTabId,
              let idx = orderedIds.firstIndex(of: active) else { return }
        selectTab(id: orderedIds[(idx + 1) % orderedIds.count])
    }

    /// Moves `activeTabId` to the previous tab in order, wrapping from the first
    /// tab back to the last. No-op when `tabs.count <= 1` or `activeTabId == nil`.
    public func selectPreviousTab() {
        guard orderedIds.count > 1,
              let active = activeTabId,
              let idx = orderedIds.firstIndex(of: active) else { return }
        selectTab(id: orderedIds[(idx - 1 + orderedIds.count) % orderedIds.count])
    }

    /// Update the tab's title (typically from OSC 0/2 set-title escape
    /// sequences emitted by the running shell program — e.g. vim sets title
    /// to the filename, tmux sets it to the window name).
    /// Silently ignores unknown ids — matches the `selectTab(id:)` guard pattern.
    public func setTitle(for id: UUID, _ title: String) {
        guard var session = tabsById[id] else { return }
        session.title = title
        tabsById[id] = session
        Task { await eventBus.publish(TabTitleChanged(id: id, title: title)) }
    }

    /// Update the tab's working directory (typically from OSC 7 sequences
    /// emitted by the shell when `cd` changes the directory). Pass nil to
    /// clear. Does NOT publish an event — callers that want the tab bar to
    /// refresh should also publish `TabTitleChanged` with an appropriate
    /// fallback string (e.g. cwd basename) if no explicit title is set.
    /// Silently ignores unknown ids.
    public func setWorkingDirectory(for id: UUID, _ url: URL?) {
        guard var session = tabsById[id] else { return }
        session.workingDirectory = url
        tabsById[id] = session
    }

    public func closeTab(id: UUID) async throws {
        guard let pty = sessionsById[id] else {
            throw TabManagerError.unknownTab(id: id)
        }
        // Cancel the auto-close watcher BEFORE we terminate the PTY, so the
        // watcher's `waitForExit()` resumes after we've already cleared the
        // tab from state and `handleAutoCloseAfterExit`'s guard returns.
        exitWatchers[id]?.cancel()
        exitWatchers[id] = nil
        await pty.terminate()
        sessionsById[id] = nil
        tabsById[id] = nil
        orderedIds.removeAll { $0 == id }
        if activeTabId == id { activeTabId = orderedIds.first }
        await eventBus.publish(TabClosed(id: id))
    }

    public func writeInput(tabId: UUID, data: Data) async throws {
        guard let pty = sessionsById[tabId] else {
            throw TabManagerError.unknownTab(id: tabId)
        }
        try await pty.write(data)
    }

    /// Public accessor for the PTY session associated with a tab.
    /// Used by `AstroTerminalUI` to subscribe to the session's output stream.
    /// Returns `nil` if the tab id is unknown.
    public func session(for id: UUID) -> (any PTYSessionService)? {
        sessionsById[id]
    }

    /// Internal accessor used by tests via `@testable import` to inspect the
    /// PTY session associated with a tab id.
    func pty(for id: UUID) -> (any PTYSessionService)? {
        sessionsById[id]
    }
}

public enum TabManagerError: Error, Sendable, Equatable {
    case unknownTab(id: UUID)
}
