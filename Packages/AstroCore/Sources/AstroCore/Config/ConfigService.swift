// ConfigService — loads and persists ~/.config/astro/config.toml.
//
// This actor is the only entity that opens the config file. Commands that
// want to mutate settings call set(keyPath:value:) — they MUST NOT touch
// the file directly (development.md §8.2).
//
// NOTE: ConfigChanged is published by the /config set command handler in Task 13a, not here.

import Foundation
import TOMLKit

// MARK: - ConfigService

public actor ConfigService {

    // MARK: Public interface

    /// Default config URL: ~/.config/astro/config.toml.
    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/astro/config.toml")
    }

    public init(configURL: URL = ConfigService.defaultURL) {
        self.configURL = configURL
    }

    // MARK: Private state

    private let configURL: URL
    private var cached: AstroConfig?

    // MARK: - load()

    /// Loads config from disk. If the file does not exist, writes defaults and returns them.
    ///
    /// Uses a do/catch on `String(contentsOf:)` rather than a `fileExists` pre-check,
    /// eliminating the TOCTOU race between existence check and read (cr-12).
    /// Only `NSFileReadNoSuchFileError` (260) is treated as "file missing"; all other
    /// I/O errors propagate to the caller.
    @discardableResult
    public func load() async throws -> AstroConfig {
        do {
            let toml = try String(contentsOf: configURL, encoding: .utf8)
            let config = try AstroConfig.tomlDecode(toml)
            cached = config
            return config
        } catch let error as NSError
                where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
            // File does not exist — write and return defaults.
            let defaults = AstroConfig.defaults
            try await save(defaults)
            cached = defaults
            return defaults
        }
        // Any other error (permission denied, malformed TOML, …) propagates.
    }

    // MARK: - save(_:)

    /// Persists a config value to disk.
    public func save(_ config: AstroConfig) async throws {
        let toml = try AstroConfig.tomlEncode(config)
        let dir = configURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try toml.write(to: configURL, atomically: true, encoding: .utf8)
        cached = config
    }

    // MARK: - get(keyPath:)

    /// Returns the string value at a dot-separated key path (e.g. "terminal.theme").
    /// Returns `nil` if the path does not exist or the value is not a string.
    public func get(keyPath: String) async -> String? {
        if cached == nil {
            _ = try? await load()
        }
        guard let config = cached else { return nil }
        return Self.getString(from: config, keyPath: keyPath)
    }

    // MARK: - set(keyPath:value:)

    /// Sets a string value at a dot-separated key path and persists to disk.
    ///
    /// Supported paths (Phase 0):
    ///   terminal.font_family  terminal.font_size  terminal.theme
    ///   quick_command.palette_trigger
    ///
    // NOTE: ConfigChanged is published by the /config set command handler in Task 13a, not here.
    public func set(keyPath: String, value: String) async throws {
        var config = cached ?? AstroConfig.defaults
        config = try Self.set(value: value, keyPath: keyPath, in: config)
        try await save(config)
    }

    // MARK: - Dot-path traversal helpers

    private static func getString(from config: AstroConfig, keyPath: String) -> String? {
        let parts = keyPath.split(separator: ".").map(String.init)
        guard parts.count == 2 else { return nil }
        switch (parts[0], parts[1]) {
        case ("terminal", "font_family"):  return config.terminal.fontFamily
        case ("terminal", "font_size"):    return String(config.terminal.fontSize)
        case ("terminal", "theme"):        return config.terminal.theme
        case ("quick_command", "palette_trigger"):   return config.quickCommand.paletteTrigger
        default: return nil
        }
    }

    private static func set(value: String, keyPath: String, in config: AstroConfig) throws -> AstroConfig {
        var result = config
        let parts = keyPath.split(separator: ".").map(String.init)
        guard parts.count == 2 else {
            throw ConfigServiceError.unknownKeyPath(keyPath)
        }
        switch (parts[0], parts[1]) {
        case ("terminal", "font_family"):
            result.terminal.fontFamily = value
        case ("terminal", "font_size"):
            guard let size = Double(value) else {
                throw ConfigServiceError.invalidValue(keyPath: keyPath, value: value)
            }
            result.terminal.fontSize = size
        case ("terminal", "theme"):
            result.terminal.theme = value
        case ("quick_command", "palette_trigger"):
            result.quickCommand.paletteTrigger = value
        default:
            throw ConfigServiceError.unknownKeyPath(keyPath)
        }
        return result
    }
}

// MARK: - ConfigServiceError

public enum ConfigServiceError: Error, Sendable {
    case unknownKeyPath(String)
    case invalidValue(keyPath: String, value: String)
}
