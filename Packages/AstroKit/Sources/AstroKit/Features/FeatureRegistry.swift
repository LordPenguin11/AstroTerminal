// FeatureRegistry — public extension surface for all feature registrations.
//
// This is the protocol every feature calls into during register(into:).
// The concrete default implementation is DefaultFeatureRegistry.
// See development.md §5 and spec §6.4 for the full provider surface.

/// The registry that features call to declare their commands, keybindings,
/// and UI slot providers.
///
/// Implementations must be `@MainActor`-isolated and class-typed (`AnyObject`)
/// because `DefaultFeatureRegistry` accumulates mutable state that is
/// observed from the main thread.
@MainActor
public protocol FeatureRegistry: AnyObject {
    /// All slash commands registered so far, in insertion order.
    /// Used by `QuickCommandEngine.consume(_:)` to snapshot registry state.
    var commands: [SlashCommandDescriptor] { get }

    /// Registers a slash command. Duplicate `commandId`s are allowed at this
    /// layer; the engine deduplicates or maps aliases in Task 07.
    func register(command: SlashCommandDescriptor)

    /// Registers a default keybinding. Users can override in config (Task 16+).
    func register(keybinding: KeybindingDescriptor)

    /// Registers a sidebar content provider (Phase 1+).
    func register(sidebar: any SidebarProvider)

    /// Registers an auxiliary pane provider for diff/preview (Phase 1–2).
    func register(auxiliary: any AuxiliaryProvider)

    /// Registers a settings pane provider.
    func register(settingsPane: any SettingsPaneProvider)

    /// Registers a Quick Command palette section provider.
    func register(quickProvider: any QuickCommandProvider)
}
