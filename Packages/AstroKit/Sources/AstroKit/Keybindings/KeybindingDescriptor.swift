// KeybindingDescriptor — declares a feature's default shortcut → commandId mapping.
//
// Users override bindings in config (Task 16+). Features MUST NOT hardcode
// shortcuts in handlers; declare them here instead (spec §4, development.md §5).

/// Modifier keys used in a keyboard shortcut.
public struct Modifiers: OptionSet, Sendable, Hashable {
    public let rawValue: UInt

    public init(rawValue: UInt) {
        self.rawValue = rawValue
    }

    public static let command  = Modifiers(rawValue: 1 << 0)
    public static let shift    = Modifiers(rawValue: 1 << 1)
    public static let option   = Modifiers(rawValue: 1 << 2)
    public static let control  = Modifiers(rawValue: 1 << 3)
}

/// A keyboard shortcut value.
public struct Shortcut: Sendable, Hashable {
    /// The key character, e.g. `"T"`, `"K"`, `"/"`.
    public let key: String

    /// The required modifier combination.
    public let modifiers: Modifiers

    public init(key: String, modifiers: Modifiers) {
        self.key = key
        self.modifiers = modifiers
    }
}

/// Maps a default keyboard shortcut to a registered command identifier.
///
/// The `commandId` matches `SlashCommandDescriptor.path.joined(separator: ".")`.
public struct KeybindingDescriptor: Sendable {
    /// The command this shortcut triggers, e.g. `"tab.new"`.
    public let commandId: String

    /// The default shortcut before user overrides are applied.
    public let defaultShortcut: Shortcut

    public init(commandId: String, defaultShortcut: Shortcut) {
        self.commandId = commandId
        self.defaultShortcut = defaultShortcut
    }
}
