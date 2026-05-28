import XCTest
@testable import AstroCore

final class AstroConfigCodingTests: XCTestCase {

    // Cycle 1 — RED 1
    // AstroConfig round-trips through TOML encode → decode → equal value.
    func test_astroConfig_roundTrips_through_toml() throws {
        let original = AstroConfig.defaults
        let encoded = try AstroConfig.tomlEncode(original)
        let decoded = try AstroConfig.tomlDecode(encoded)
        XCTAssertEqual(decoded, original)
    }
}
