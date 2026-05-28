import Foundation
import AstroCore
import AstroKit

/// Composition root for AstroTerminal. The app target (`AstroTerminalApp`)
/// calls `bootstrap()` once at launch to wire all services and the registry.
///
/// Phase 0 Task 08: services are constructed; **no feature modules are
/// registered yet**. Task 13a registers `/help` and `/config`; Task 13b
/// adds `/tab` and `/theme`. The future `TerminalFeature` module that owns
/// those commands will be the only registration in Phase 0.
public enum AppComposition {

    /// Construct a fresh `AppEnvironment` with default services.
    ///
    /// `@MainActor` because it constructs `TabManager` and `QuickCommandEngine`
    /// (both `@MainActor`-isolated). Removing the annotation forces every test
    /// of `bootstrap()` through `await MainActor.run`, which is the wrong
    /// trade-off here — production callers are already `@MainActor` (the
    /// `App` body).
    @MainActor
    public static func bootstrap() -> AppEnvironment {
        let config = ConfigService()
        let events = EventBus()
        let registry = DefaultFeatureRegistry()
        let engine = QuickCommandEngine()

        let tabManager = TabManager(eventBus: events) { options in
            try LocalPTYSession(options: options)
        }

        // Register feature modules (architecture.md "Runtime composition" steps 3–4).
        // Step 3: let the module register commands into the registry.
        // Step 4: snapshot registry commands into the engine via the typed API contract.
        let terminalFeature = TerminalFeature()
        terminalFeature.register(into: registry)
        engine.consume(registry)

        return AppEnvironment(
            config: config,
            events: events,
            tabManager: tabManager,
            registry: registry,
            engine: engine
        )
    }

    /// Create + activate one tab if the TabManager has none. Idempotent.
    ///
    /// `bootstrap()` returns synchronously to allow the SwiftUI App to assign
    /// the env to `@State` without async ceremony. The initial-tab creation
    /// is async (PTY spawn) and lives here. Invoked from `AstroTerminalApp`
    /// via `.task` on `AppShellView` so `MainHost`'s `ForEach(tabs)` always
    /// renders at least one terminal when the user sees the window.
    @MainActor
    public static func ensureInitialTab(_ env: AppEnvironment) async {
        guard env.tabManager.tabs.isEmpty else { return }
        do {
            let session = try await env.tabManager.createTab(cwd: nil)
            env.tabManager.selectTab(id: session.id)
        } catch {
            // PTY spawn failure: leave tabs empty so the user sees a blank
            // window rather than a crashed app. Future work (Gap 3f) could
            // show a "process exited" placeholder here.
        }
    }
}
