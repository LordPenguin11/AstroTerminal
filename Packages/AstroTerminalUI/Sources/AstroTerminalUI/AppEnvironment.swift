import Foundation
import AstroCore
import AstroKit

/// Composed services + registry passed down the SwiftUI environment to every
/// view in the app shell. Mutates only through its members (each of which has
/// its own actor or @MainActor isolation).
@MainActor
public final class AppEnvironment {
    public let config: ConfigService
    public let events: EventBus
    public let tabManager: TabManager
    public let registry: DefaultFeatureRegistry
    public let engine: QuickCommandEngine

    public init(
        config: ConfigService,
        events: EventBus,
        tabManager: TabManager,
        registry: DefaultFeatureRegistry,
        engine: QuickCommandEngine
    ) {
        self.config = config
        self.events = events
        self.tabManager = tabManager
        self.registry = registry
        self.engine = engine
    }

    /// Convenience builder used by command handlers and tests that need a
    /// `CommandContext` matching this environment.
    public func makeCommandContext() -> CommandContext {
        CommandContext(config: config, tabs: tabManager, events: events, engine: engine)
    }

    // MARK: - App-target seam (app never imports AstroCore directly)

    /// Number of open tabs. Use to guard "don't close the last tab" logic.
    public var tabCount: Int { tabManager.tabs.count }

    /// The id of the currently active tab, or nil when no tabs exist.
    public var activeTabId: UUID? { tabManager.activeTabId }

    /// Creates a new tab in the user's home directory.
    public func createTab() async throws {
        try await tabManager.createTab(cwd: nil)
    }

    /// Closes the currently active tab. No-op when there is no active tab.
    public func closeActiveTab() async throws {
        guard let id = tabManager.activeTabId else { return }
        try await tabManager.closeTab(id: id)
    }

    /// Advances focus to the next tab (wraps around).
    public func selectNextTab() {
        tabManager.selectNextTab()
    }

    /// Moves focus to the previous tab (wraps around).
    public func selectPreviousTab() {
        tabManager.selectPreviousTab()
    }
}
