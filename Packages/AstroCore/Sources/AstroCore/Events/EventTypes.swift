import Foundation

// MARK: - Phase 0 events
// These are emitted during normal app operation in Phase 0.

/// Emitted when a new terminal tab is created.
public struct TabCreated: AstroEvent {
    public let id: UUID
    public init(id: UUID) { self.id = id }
}

/// Emitted when a terminal tab is closed.
public struct TabClosed: AstroEvent {
    public let id: UUID
    public init(id: UUID) { self.id = id }
}

/// Emitted when the active tab changes.
public struct ActiveTabChanged: AstroEvent {
    public let id: UUID
    public init(id: UUID) { self.id = id }
}

/// Emitted when a tab's title changes (via OSC 0/2 set-title sequences from
/// programs like vim, tmux, ssh, or via explicit `TabManager.setTitle`).
public struct TabTitleChanged: AstroEvent {
    public let id: UUID
    public let title: String
    public init(id: UUID, title: String) {
        self.id = id
        self.title = title
    }
}

/// Emitted when a PTY write or resize operation fails inside `TerminalViewModel`.
/// Subscribers can surface the error in a status bar or notification area.
public struct TerminalIOFailed: AstroEvent, Equatable {
    public enum Kind: Sendable, Equatable { case write, resize }
    public let tabId: UUID
    public let kind: Kind
    public let error: String
    public init(tabId: UUID, kind: Kind, error: String) {
        self.tabId = tabId
        self.kind = kind
        self.error = error
    }
}

/// Emitted when a configuration key is changed via /config set.
public struct ConfigChanged: AstroEvent {
    public let key: String
    public init(key: String) { self.key = key }
}

/// Emitted when the active theme changes.
public struct ThemeChanged: AstroEvent {
    public let name: String
    public init(name: String) { self.name = name }
}

// MARK: - Phase 1+ stub events
// Defined here so downstream packages can subscribe, but NOT emitted in Phase 0.
// Producers for these events ship with their respective feature packages in later phases.

/// (Phase 1) Emitted when a project directory is opened.
public struct ProjectOpened: AstroEvent {
    public let root: URL
    public init(root: URL) { self.root = root }
}

/// (Phase 1) Emitted when a file is selected in the explorer.
public struct FileSelected: AstroEvent {
    public let path: URL
    public init(path: URL) { self.path = path }
}

/// (Phase 3) Emitted when a focus/Pomodoro session starts.
public struct FocusSessionStarted: AstroEvent {
    public let durationMinutes: Int
    public init(durationMinutes: Int) { self.durationMinutes = durationMinutes }
}

/// (Phase 3) Emitted when a focus/Pomodoro session ends.
public struct FocusSessionEnded: AstroEvent {
    public init() {}
}
