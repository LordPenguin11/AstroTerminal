// AstroConfig — typed configuration model for AstroTerminal.
//
// Persisted at ~/.config/astro/config.toml (see design spec §7).
// ConfigService is the only reader/writer; nothing else touches the file directly.
//
// NOTE: ConfigChanged is published by the /config set command handler in Task 13a, not here.

import TOMLKit

// MARK: - AstroConfig

public struct AstroConfig: Codable, Equatable, Sendable {
    public var terminal: TerminalConfig
    public var quickCommand: QuickCommandConfig

    public struct TerminalConfig: Codable, Equatable, Sendable {
        /// Font family name used in the terminal view.
        public var fontFamily: String
        /// Base font size in points.
        public var fontSize: Double
        /// Active theme identifier (e.g. "catppuccin-mocha").
        public var theme: String

        enum CodingKeys: String, CodingKey {
            case fontFamily = "font_family"
            case fontSize = "font_size"
            case theme
        }
    }

    public struct QuickCommandConfig: Codable, Equatable, Sendable {
        /// Default keyboard shortcut to open the ⌘K palette (e.g. "cmd+k").
        public var paletteTrigger: String

        enum CodingKeys: String, CodingKey {
            case paletteTrigger = "palette_trigger"
        }
    }

    enum CodingKeys: String, CodingKey {
        case terminal
        case quickCommand = "quick_command"
    }

    /// Spec-defined defaults (design spec §7).
    public static var defaults: AstroConfig {
        AstroConfig(
            terminal: TerminalConfig(
                fontFamily: "JetBrains Mono",
                fontSize: 13,
                theme: "catppuccin-mocha"
            ),
            quickCommand: QuickCommandConfig(
                paletteTrigger: "cmd+k"
            )
        )
    }
}

// MARK: - TOML codec helpers

extension AstroConfig {
    /// Encodes the config to a TOML string.
    public static func tomlEncode(_ config: AstroConfig) throws -> String {
        try TOMLEncoder().encode(config)
    }

    /// Decodes a config from a TOML string.
    public static func tomlDecode(_ toml: String) throws -> AstroConfig {
        try TOMLDecoder().decode(AstroConfig.self, from: toml)
    }
}
