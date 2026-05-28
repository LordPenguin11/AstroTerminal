import XCTest
import SwiftUI
@testable import AstroTerminalUI

/// Tests for `ChromeTheme` — the SwiftUI design-token type for AstroTerminal's app chrome.
///
/// The token values are anchored to DESIGN.md's "Elevation & Depth" prose section
/// (resolved from the YAML/prose contradiction during Task 19 planning — prose wins).
/// See: task-19-ui-chrome-polish.md.
final class ChromeThemeTests: XCTestCase {

    // MARK: - Cycle C1: background token matches DESIGN.md #0D0D0D

    func test_terminalCore_background_is_deep_obsidian_0D0D0D() {
        let theme = ChromeTheme.terminalCore
        XCTAssertEqual(
            theme.background.toHexString(),
            "#0D0D0D",
            "Per DESIGN.md 'Elevation & Depth' Layer 0, the canvas must be #0D0D0D."
        )
    }

    // MARK: - Cycle C2: primary token matches DESIGN.md #60A5FA

    func test_terminalCore_primary_is_60A5FA() {
        let theme = ChromeTheme.terminalCore
        XCTAssertEqual(
            theme.primary.toHexString(),
            "#60A5FA",
            "Per DESIGN.md 'Functional Accents', primary (active cursors, focus, branch) is #60A5FA."
        )
    }
}

// MARK: - Test helper

private extension Color {
    /// Returns an uppercase `#RRGGBB` string from this color's sRGB components.
    /// Test-only — production code reads SwiftUI colors directly, no hex round-trip.
    func toHexString() -> String {
        let resolved = self.resolve(in: EnvironmentValues())
        let r = Int(round(resolved.red * 255))
        let g = Int(round(resolved.green * 255))
        let b = Int(round(resolved.blue * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
