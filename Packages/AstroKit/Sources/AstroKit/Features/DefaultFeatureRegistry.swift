// DefaultFeatureRegistry — @MainActor final class; the concrete registry.
//
// Stores all registrations in insertion-ordered arrays. The command engine
// (Task 07) reads `commands` to build its lookup table.
// The app composition root calls `modules.forEach { $0.register(into: self) }`.

/// The default concrete implementation of ``FeatureRegistry``.
///
/// All storage is append-only at this layer. Deduplication of duplicate
/// command paths is the responsibility of the command engine (Task 07).
@MainActor
public final class DefaultFeatureRegistry: FeatureRegistry {

    /// All registered slash commands, in registration order.
    public private(set) var commands: [SlashCommandDescriptor] = []

    /// All registered default keybindings, in registration order.
    public private(set) var keybindings: [KeybindingDescriptor] = []

    /// All registered sidebar providers, in registration order.
    public private(set) var sidebarProviders: [any SidebarProvider] = []

    /// All registered auxiliary providers, in registration order.
    public private(set) var auxiliaryProviders: [any AuxiliaryProvider] = []

    /// All registered settings pane providers, in registration order.
    public private(set) var settingsPaneProviders: [any SettingsPaneProvider] = []

    /// All registered Quick Command palette section providers, in registration order.
    public private(set) var quickCommandProviders: [any QuickCommandProvider] = []

    public init() {}

    // MARK: — FeatureRegistry

    public func register(command: SlashCommandDescriptor) {
        commands.append(command)
    }

    public func register(keybinding: KeybindingDescriptor) {
        keybindings.append(keybinding)
    }

    public func register(sidebar: any SidebarProvider) {
        sidebarProviders.append(sidebar)
    }

    public func register(auxiliary: any AuxiliaryProvider) {
        auxiliaryProviders.append(auxiliary)
    }

    public func register(settingsPane: any SettingsPaneProvider) {
        settingsPaneProviders.append(settingsPane)
    }

    public func register(quickProvider: any QuickCommandProvider) {
        quickCommandProviders.append(quickProvider)
    }
}
