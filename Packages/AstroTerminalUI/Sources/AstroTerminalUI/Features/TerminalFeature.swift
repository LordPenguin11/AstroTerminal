import AstroCore
import AstroKit

/// The reference feature module for Phase 0.
///
/// Registers `/help` and `/config` commands (Task 13a).
/// `/tab` and `/theme` added in Task 13b.
///
/// Lives in `AstroTerminalUI` for Phase 0. Per development.md §2, this module
/// will be split into its own package (`Packages/AstroTerminal/`) when Phase 1
/// introduces `AstroProject`.
public struct TerminalFeature: FeatureModule {
    public let id = "terminal"

    public init() {}

    @MainActor
    public func register(into registry: FeatureRegistry) {
        registry.register(command: helpDescriptor)
        registry.register(command: configGetDescriptor)
        registry.register(command: configSetDescriptor)
        registry.register(command: configListDescriptor)
        registry.register(command: tabNewDescriptor)
        registry.register(command: tabCloseDescriptor)
        registry.register(command: tabListDescriptor)
        registry.register(command: themeDescriptor)
    }
}

// MARK: — Known config keys (Phase 0 closed schema)

private let knownConfigKeys = [
    "terminal.font_family",
    "terminal.font_size",
    "terminal.theme",
    "quick_command.palette_trigger",
]

// MARK: — /help

private let helpDescriptor = SlashCommandDescriptor(
    path: ["help"],
    aliases: [],
    summary: "List all available commands, with optional filter",
    argumentSchema: nil,
    handler: { ctx, args in
        let filter = args.first?.lowercased()
        let allMatches = await ctx.engine.search(query: "", limit: 100)
        let descriptors: [SlashCommandDescriptor]
        if let f = filter, !f.isEmpty {
            descriptors = allMatches
                .map(\.descriptor)
                .filter { $0.id.lowercased().contains(f) }
        } else {
            descriptors = allMatches.map(\.descriptor)
        }
        if descriptors.isEmpty {
            return .ok("No commands match '\(filter ?? "")'.")
        }
        let lines = descriptors.map { "/\($0.id) — \($0.summary)" }
        return .ok(lines.joined(separator: "\n"))
    }
)

// MARK: — /config get

private let configGetDescriptor = SlashCommandDescriptor(
    path: ["config", "get"],
    aliases: [],
    summary: "Get a config value by key (e.g. terminal.theme)",
    argumentSchema: nil,
    handler: { ctx, args in
        guard let key = args.first else {
            return .failure("Usage: /config get <key>")
        }
        // Ensure config is loaded before get (get returns nil if not loaded).
        _ = try await ctx.config.load()
        if let value = await ctx.config.get(keyPath: key) {
            return .ok("\(key) = \(value)")
        } else {
            return .failure("Unknown key '\(key)'. Run /config list to see all keys.")
        }
    }
)

// MARK: — /config set

private let configSetDescriptor = SlashCommandDescriptor(
    path: ["config", "set"],
    aliases: [],
    summary: "Set a config value (e.g. /config set terminal.theme nord)",
    argumentSchema: nil,
    handler: { ctx, args in
        guard args.count >= 2 else {
            return .failure("Usage: /config set <key> <value>")
        }
        let key = args[0]
        let value = args[1]
        try await ctx.config.set(keyPath: key, value: value)
        await ctx.events.publish(ConfigChanged(key: key))
        return .ok("Set \(key) = \(value)")
    }
)

// MARK: — /config list

private let configListDescriptor = SlashCommandDescriptor(
    path: ["config", "list"],
    aliases: [],
    summary: "List all known configuration keys",
    argumentSchema: nil,
    handler: { _, _ in
        return .ok(knownConfigKeys.joined(separator: "\n"))
    }
)

// MARK: — /tab new

private let tabNewDescriptor = SlashCommandDescriptor(
    path: ["tab", "new"],
    aliases: [],
    summary: "Create a new terminal tab",
    argumentSchema: nil,
    handler: { ctx, _ in
        let session = try await ctx.tabs.createTab(cwd: nil)
        // Activate the new tab. Without this, /tab new appears to do nothing
        // from the user's perspective — focus + bytes stay in the prior tab.
        // TabManager is @MainActor; selectTab is synchronous, hop on.
        await MainActor.run { ctx.tabs.selectTab(id: session.id) }
        let shortId = String(session.id.uuidString.prefix(8))
        return .ok("Created tab \(shortId)")
    }
)

// MARK: — /tab close

private let tabCloseDescriptor = SlashCommandDescriptor(
    path: ["tab", "close"],
    aliases: [],
    summary: "Close the active terminal tab",
    argumentSchema: nil,
    handler: { ctx, _ in
        // TabManager is @MainActor; read its state on the main actor.
        let activeId = await MainActor.run { ctx.tabs.activeTabId }
        guard let activeId else {
            return .failure("No active tab to close")
        }
        // Confirm before killing a running child process (vim, ssh, etc.).
        // Same gate as ⌘W and the tab-bar close button, so the policy is
        // consistent regardless of which path the user takes.
        let canClose = await MainActor.run { TabCloseGate.standard() }
        guard await canClose.canClose(tabId: activeId, in: ctx.tabs) else {
            return .info("Close cancelled")
        }
        try await ctx.tabs.closeTab(id: activeId)
        return .ok("Tab closed")
    }
)

// MARK: — /tab list

private let tabListDescriptor = SlashCommandDescriptor(
    path: ["tab", "list"],
    aliases: [],
    summary: "List all open terminal tabs",
    argumentSchema: nil,
    handler: { ctx, _ in
        // TabManager is @MainActor; read its state on the main actor.
        let tabs = await MainActor.run { ctx.tabs.tabs }
        if tabs.isEmpty {
            return .info("No tabs open")
        }
        let lines = tabs.enumerated().map { (index, tab) -> String in
            let shortId = String(tab.id.uuidString.prefix(8))
            let cwdStr = tab.workingDirectory?.path ?? "no cwd"
            return "\(index + 1). tab-\(shortId) (cwd: \(cwdStr))"
        }
        return .ok(lines.joined(separator: "\n"))
    }
)

// MARK: — /theme

private let themeDescriptor = SlashCommandDescriptor(
    path: ["theme"],
    aliases: [],
    summary: "Set the terminal theme (e.g. /theme nord)",
    argumentSchema: nil,
    handler: { ctx, args in
        guard let name = args.first else {
            return .failure("Usage: /theme <name>")
        }
        guard BuiltInThemes.lookup(name: name) != nil else {
            return .failure("Unknown theme '\(name)'. Known themes: \(BuiltInThemes.allKnown.joined(separator: ", "))")
        }
        try await ctx.config.set(keyPath: "terminal.theme", value: name)
        await ctx.events.publish(ThemeChanged(name: name))
        return .ok("Theme set to \(name)")
    }
)
