// SlashCommandDescriptor — placeholder type for Task 07.
//
// The command engine (parser, execution, CommandContext) lands in Task 07.
// This file exists so FeatureRegistry.register(command:) has a type to accept,
// and so Task 07 can fill in the engine without restructuring imports.
//
// Shape matches spec §6.6 and development.md §3.2.

/// An opaque schema describing the arguments a command accepts.
/// Detailed shape is sealed in Task 07.
public struct ArgumentSchema: Sendable {
    public init() {}
}

/// The result returned by a command handler.
/// Variants sealed in Task 07; stub values used in tests.
public enum CommandResult: Sendable {
    case ok(String)
    case info(String)
    case failure(String)
}

// CommandContext moved to its own file in Task 07 — see CommandContext.swift.

/// Describes a single slash command registered by a ``FeatureModule``.
///
/// `handler` is `@Sendable` — every value it captures must be `Sendable`
/// or actor-isolated (see development.md §3.2).
public struct SlashCommandDescriptor: Sendable {
    /// Hierarchical path, e.g. `["config", "theme"]`.
    public let path: [String]

    /// Optional alternate invocation paths.
    public let aliases: [String]

    /// One-line human-readable description shown in `/help` and the palette.
    public let summary: String

    /// Argument schema; `nil` if the command takes no arguments.
    public let argumentSchema: ArgumentSchema?

    /// Stable identifier derived from path; used as keybinding target.
    public var id: String { path.joined(separator: ".") }

    /// The command's execution body.
    ///
    /// The second parameter is the args slice: tokens after the matched path prefix.
    /// For example, `/config set terminal.theme nord` with path `["config","set"]`
    /// delivers `args = ["terminal.theme", "nord"]`.
    ///
    /// Task 13a amendment (2026-05-27): handler signature extended from
    /// `(CommandContext) throws -> CommandResult`
    /// to `(CommandContext, [String]) throws -> CommandResult`.
    public let handler: @Sendable (CommandContext, [String]) async throws -> CommandResult

    public init(
        path: [String],
        aliases: [String],
        summary: String,
        argumentSchema: ArgumentSchema?,
        handler: @Sendable @escaping (CommandContext, [String]) async throws -> CommandResult
    ) {
        // cr-27: an empty path produces id == "" which silently matches every
        // command invocation in QuickCommandEngine.lookup. Reject at construction
        // so the bug surfaces at the registration site, not at execute time.
        precondition(!path.isEmpty, "SlashCommandDescriptor.path must be non-empty (summary='\(summary)')")
        self.path = path
        self.aliases = aliases
        self.summary = summary
        self.argumentSchema = argumentSchema
        self.handler = handler
    }
}
