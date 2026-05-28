import XCTest
@testable import AstroKit

// Real in-test FeatureModule conformers — no mocking library.
@MainActor
private struct SingleCommandModule: FeatureModule {
    let id = "single-command-module"
    let descriptor: SlashCommandDescriptor

    func register(into registry: FeatureRegistry) {
        registry.register(command: descriptor)
    }
}

@MainActor
private struct NoOpModule: FeatureModule {
    let id = "no-op-module"
    func register(into registry: FeatureRegistry) {
        // intentionally registers nothing
    }
}

@MainActor
private struct KeybindingModule: FeatureModule {
    let id = "keybinding-module"
    let descriptor: KeybindingDescriptor

    func register(into registry: FeatureRegistry) {
        registry.register(keybinding: descriptor)
    }
}

@MainActor
final class FeatureRegistryTests: XCTestCase {

    // MARK: — Cycle 1: registering a command exposes it on commands array

    func test_registering_a_command_exposes_it_on_commands_array() {
        let registry = DefaultFeatureRegistry()
        let descriptor = SlashCommandDescriptor(
            path: ["tab", "new"],
            aliases: [],
            summary: "Open a new tab",
            argumentSchema: nil,
            handler: { _, _ in CommandResult.ok("opened") }
        )
        let module = SingleCommandModule(descriptor: descriptor)
        module.register(into: registry)

        XCTAssertEqual(registry.commands.count, 1)
        XCTAssertEqual(registry.commands.first?.path, ["tab", "new"])
    }

    // MARK: — Cycle 2: two modules registering one command each preserve insertion order

    func test_two_modules_commands_appear_in_insertion_order() {
        let registry = DefaultFeatureRegistry()
        let first = SlashCommandDescriptor(
            path: ["tab", "new"],
            aliases: [],
            summary: "First",
            argumentSchema: nil,
            handler: { _, _ in CommandResult.ok("") }
        )
        let second = SlashCommandDescriptor(
            path: ["tab", "close"],
            aliases: [],
            summary: "Second",
            argumentSchema: nil,
            handler: { _, _ in CommandResult.ok("") }
        )
        SingleCommandModule(descriptor: first).register(into: registry)
        SingleCommandModule(descriptor: second).register(into: registry)

        XCTAssertEqual(registry.commands.count, 2)
        XCTAssertEqual(registry.commands[0].path, ["tab", "new"])
        XCTAssertEqual(registry.commands[1].path, ["tab", "close"])
    }

    // MARK: — Cycle 3: registering a keybinding exposes it on keybindings with matching commandId

    func test_registering_a_keybinding_exposes_it_with_matching_commandId() {
        let registry = DefaultFeatureRegistry()
        let keybinding = KeybindingDescriptor(
            commandId: "tab.new",
            defaultShortcut: Shortcut(key: "T", modifiers: .command)
        )
        KeybindingModule(descriptor: keybinding).register(into: registry)

        XCTAssertEqual(registry.keybindings.count, 1)
        XCTAssertEqual(registry.keybindings.first?.commandId, "tab.new")
    }

    // MARK: — Cycle 4: registering the same commandId twice is allowed (engine handles dedup)

    func test_registering_duplicate_commandId_is_allowed_and_both_entries_present() {
        let registry = DefaultFeatureRegistry()
        let dup1 = SlashCommandDescriptor(
            path: ["tab", "new"],
            aliases: [],
            summary: "First registration",
            argumentSchema: nil,
            handler: { _, _ in CommandResult.ok("") }
        )
        let dup2 = SlashCommandDescriptor(
            path: ["tab", "new"],
            aliases: [],
            summary: "Second registration",
            argumentSchema: nil,
            handler: { _, _ in CommandResult.ok("") }
        )
        SingleCommandModule(descriptor: dup1).register(into: registry)
        SingleCommandModule(descriptor: dup2).register(into: registry)

        XCTAssertEqual(registry.commands.count, 2)
    }

    // MARK: — Cycle 5: a module that registers nothing produces no entries

    func test_module_that_registers_nothing_produces_no_entries() {
        let registry = DefaultFeatureRegistry()
        NoOpModule().register(into: registry)

        XCTAssertTrue(registry.commands.isEmpty)
        XCTAssertTrue(registry.keybindings.isEmpty)
    }
}
