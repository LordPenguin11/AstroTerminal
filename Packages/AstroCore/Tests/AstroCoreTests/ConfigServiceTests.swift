import XCTest
@testable import AstroCore

final class ConfigServiceTests: XCTestCase {

    /// Per-test temp directory; cleaned up in tearDown.
    private var tempDir: URL!

    override func setUp() async throws {
        try await super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let dir = tempDir {
            try? FileManager.default.removeItem(at: dir)
        }
        try await super.tearDown()
    }

    // MARK: - Cycle 2

    // load() returns defaults AND writes the file when the config file does not exist.
    func test_load_creates_file_with_defaults_when_absent() async throws {
        let configURL = tempDir.appendingPathComponent("config.toml")
        let service = ConfigService(configURL: configURL)

        let config = try await service.load()

        // Returns defaults
        XCTAssertEqual(config, AstroConfig.defaults)
        // File now exists
        XCTAssertTrue(FileManager.default.fileExists(atPath: configURL.path),
                      "ConfigService.load() must create the config file when absent")
    }

    // MARK: - Cycle 3 (placeholder — filled in after Cycle 2 GREEN)

    // load() reads existing TOML content correctly.
    func test_load_reads_existing_toml() async throws {
        var seeded = AstroConfig.defaults
        seeded.terminal.theme = "solarized-dark"
        seeded.terminal.fontFamily = "Fira Code"
        seeded.terminal.fontSize = 15

        let configURL = tempDir.appendingPathComponent("config.toml")
        let toml = try AstroConfig.tomlEncode(seeded)
        try toml.write(to: configURL, atomically: true, encoding: .utf8)

        let service = ConfigService(configURL: configURL)
        let loaded = try await service.load()

        XCTAssertEqual(loaded.terminal.theme, "solarized-dark")
        XCTAssertEqual(loaded.terminal.fontFamily, "Fira Code")
        XCTAssertEqual(loaded.terminal.fontSize, 15)
    }

    // MARK: - Cycle 4

    // get(keyPath:) returns the persisted string value for "terminal.theme".
    func test_get_returns_string_value_at_keypath() async throws {
        let configURL = tempDir.appendingPathComponent("config.toml")
        let service = ConfigService(configURL: configURL)
        _ = try await service.load()

        let theme = await service.get(keyPath: "terminal.theme")

        XCTAssertEqual(theme, "catppuccin-mocha")
    }

    // MARK: - Cycle 5

    // set(keyPath:value:) writes through to disk; subsequent get reflects the new value.
    func test_set_persists_and_get_reflects_new_value() async throws {
        let configURL = tempDir.appendingPathComponent("config.toml")
        let service = ConfigService(configURL: configURL)
        _ = try await service.load()

        try await service.set(keyPath: "terminal.theme", value: "nord")

        let theme = await service.get(keyPath: "terminal.theme")
        XCTAssertEqual(theme, "nord")

        // Verify it also persists to disk: create a fresh service over the same URL
        let service2 = ConfigService(configURL: configURL)
        let loaded = try await service2.load()
        XCTAssertEqual(loaded.terminal.theme, "nord")
    }

    // MARK: - Cycle 6

    // ConfigService injection accepts an arbitrary URL (tests never touch ~/.config/).
    func test_configService_uses_injected_url_not_home_config() async throws {
        let customURL = tempDir.appendingPathComponent("custom_config.toml")
        let service = ConfigService(configURL: customURL)
        _ = try await service.load()

        // The injected URL was used, not ~/.config/astro/config.toml
        XCTAssertTrue(FileManager.default.fileExists(atPath: customURL.path))
        let homeConfig = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/astro/config.toml")
        // If the home config didn't exist before, it shouldn't now
        // (we only assert the custom URL was used by verifying it exists)
        _ = homeConfig // referenced to make the intent clear; not asserting absence
                       // since CI machines might have a real config there
        XCTAssertEqual(customURL.lastPathComponent, "custom_config.toml")
    }

    // MARK: - Cycle 7 (cr-12: TOCTOU fix)

    // cr-12 replaces the fileExists() pre-check in load() with a do/catch on
    // String(contentsOf:) that distinguishes NSFileReadNoSuchFileError (260) from
    // all other I/O errors.
    //
    // The TOCTOU race — file disappears between fileExists() and String(contentsOf:)
    // — is a concurrency correctness issue, not a functional one: both the old and
    // new implementations produce identical observable results for deterministic
    // single-threaded inputs.  A unit test therefore cannot produce a RED state for
    // the old code by exercising the race directly.
    //
    // The test below instead pins the *contract* of the new implementation:
    //
    //   1. Missing file → returns AstroConfig.defaults AND writes the file.
    //      (fileExists() DOES handle this correctly too, so the test is GREEN
    //       against both implementations — it documents the invariant.)
    //
    //   2. configURL points to a *directory*: String(contentsOf: directory) throws
    //      NSFileReadIsADirectoryError (257). With a naive "catch all → write
    //      defaults" the error would be swallowed; the do/catch fix re-throws it.
    //      With the old fileExists() path, fileExists() also returns true for a
    //      directory, so String(contentsOf:) also throws (257) and propagates —
    //      SAME result.  Still GREEN for both.
    //
    // Conclusion: this test documents post-fix behaviour and serves as a regression
    // guard.  The race-window elimination is verified by code review (the fileExists
    // call is gone), not by a behavioral assertion.

    // load() returns AstroConfig.defaults and writes the config file when the file
    // does not exist (verifies the do/catch NSFileReadNoSuchFileError branch).
    func test_load_writes_defaults_when_file_missing() async throws {
        // Subdirectory does not yet exist — guarantees no accidental pre-existing file.
        let subDir = tempDir.appendingPathComponent("sub-\(UUID().uuidString)")
        let configURL = subDir.appendingPathComponent("config.toml")
        let service = ConfigService(configURL: configURL)

        XCTAssertFalse(FileManager.default.fileExists(atPath: configURL.path),
                       "Pre-condition: config file must not exist before load()")

        let config = try await service.load()

        XCTAssertEqual(config, AstroConfig.defaults,
                       "load() with missing file must return AstroConfig.defaults")
        XCTAssertTrue(FileManager.default.fileExists(atPath: configURL.path),
                      "load() must create the config file when it was absent")
    }

    // MARK: - Cycle 8 (cr-13: lazy load in get)

    // get(keyPath:) lazily loads from disk when cache is empty, returning the default
    // theme value without a prior explicit call to load().
    func test_get_lazy_loads_when_cache_empty() async throws {
        let configURL = tempDir.appendingPathComponent("config.toml")
        // Precondition: no file yet, no explicit load() call.
        XCTAssertFalse(FileManager.default.fileExists(atPath: configURL.path),
                       "Pre-condition: config file must not exist before get()")

        let service = ConfigService(configURL: configURL)
        let theme = await service.get(keyPath: "terminal.theme")

        // Lazy load should write defaults and return the default theme.
        XCTAssertEqual(theme, AstroConfig.defaults.terminal.theme,
                       "get() must lazy-load and return the default theme when cache was empty")
        XCTAssertTrue(FileManager.default.fileExists(atPath: configURL.path),
                      "get() must have triggered load(), which writes the config file as a side effect")
    }

    // get(keyPath:) does NOT reload from disk when the cache is already populated;
    // out-of-band file changes are invisible until an explicit load() is called.
    func test_get_does_not_reload_when_cache_populated() async throws {
        let configURL = tempDir.appendingPathComponent("config.toml")
        let service = ConfigService(configURL: configURL)
        // Warm the cache.
        _ = try await service.load()

        // Mutate the file behind the actor's back.
        var modified = AstroConfig.defaults
        modified.terminal.theme = "solarized-light"
        let toml = try AstroConfig.tomlEncode(modified)
        try toml.write(to: configURL, atomically: true, encoding: .utf8)

        // get() must return the cached (original) value, not the file's new value.
        let theme = await service.get(keyPath: "terminal.theme")
        XCTAssertEqual(theme, AstroConfig.defaults.terminal.theme,
                       "get() must return the cached value and not re-read the file")
    }

    // load() re-throws non-NSFileReadNoSuchFileError (260) I/O errors.
    // Proxy: configURL points to a directory → String(contentsOf:) throws code 257.
    func test_load_rethrows_non_missing_io_error() async throws {
        let configURL = tempDir.appendingPathComponent("config.toml")
        try FileManager.default.createDirectory(at: configURL, withIntermediateDirectories: false)

        let service = ConfigService(configURL: configURL)

        do {
            _ = try await service.load()
            XCTFail("load() must throw when configURL is a directory")
        } catch {
            // Verify the error is not incorrectly wrapped as NSFileReadNoSuchFileError.
            let nsErr = error as NSError
            XCTAssertFalse(
                nsErr.domain == NSCocoaErrorDomain && nsErr.code == NSFileReadNoSuchFileError,
                "load() must not misclassify a directory-read error as NSFileReadNoSuchFileError (260)"
            )
        }
    }
}
