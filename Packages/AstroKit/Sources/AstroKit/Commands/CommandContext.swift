import AstroCore

/// Services and surrounding state passed to every command handler.
///
/// **Sealed in Task 07** — adding fields here after Task 07 lands requires
/// a spec amendment and an explicit task-file change. Casual edits are
/// disallowed because every command handler captures this type.
///
/// Phase 0 shape:
/// - `config`: typed access to `~/.config/astro/config.toml`
/// - `tabs`: tab list, active tab, and per-tab input/output (added in Task 05b)
/// - `events`: typed publish/subscribe bus
/// - `engine`: re-issue commands from non-text surfaces (Phase 1+: sidebar
///   click → `/file open …` via `engine.execute(...)`)
public struct CommandContext: Sendable {
    public let config: ConfigService
    public let tabs: TabManager
    public let events: EventBus
    public let engine: QuickCommandEngine

    public init(config: ConfigService, tabs: TabManager, events: EventBus, engine: QuickCommandEngine) {
        self.config = config
        self.tabs = tabs
        self.events = events
        self.engine = engine
    }
}
