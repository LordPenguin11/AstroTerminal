// FeatureModule — the one protocol every feature implements.
//
// A feature is anything that wants to add commands or UI without modifying
// the app target. See development.md §5 for the full extension surface.

/// A discrete feature that registers its capabilities with the app.
///
/// `id` must be stable and kebab-cased (e.g. `"terminal"`, `"astro-project"`).
/// Features MUST NOT reach into other features directly — use `EventBus` or
/// issue commands through `CommandContext.engine.execute(…)`.
public protocol FeatureModule: Sendable {
    /// Stable, kebab-case identifier (e.g. `"terminal"`).
    var id: String { get }

    /// Called by the app composition root to let the module declare its
    /// commands, keybindings, and UI provider registrations.
    @MainActor func register(into registry: FeatureRegistry)
}
