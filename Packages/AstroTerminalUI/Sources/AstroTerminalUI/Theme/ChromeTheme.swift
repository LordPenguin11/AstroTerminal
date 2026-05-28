import SwiftUI

/// Design tokens for AstroTerminal's SwiftUI chrome (window header, tabs, palette,
/// status pill, background decorations).
///
/// Distinct from `TerminalTheme` (in the same `Theme/` directory), which flows into
/// the SwiftTerm renderer only. `ChromeTheme` is for the SwiftUI layer that frames
/// the terminal — it never touches the terminal buffer itself.
///
/// Token names follow DESIGN.md prose: layers go `background` → `surface*` (lifted)
/// → `outline*` (borders) → `on*` (content on those surfaces) → functional accents
/// (`primary`, `success`, `warning`, `error`).
///
/// **Color anchor:** DESIGN.md "Elevation & Depth" prose section. The YAML
/// frontmatter in DESIGN.md gives different values; the prose values were chosen
/// during Task 19 planning because they match the supplied screenshot/HTML mockup.
public struct ChromeTheme: Sendable, Equatable {

    // Foundational surfaces (DESIGN.md "Elevation & Depth")
    public let background: Color
    public let surface: Color
    public let surfaceContainer: Color
    public let surfaceContainerHigh: Color

    // Borders (DESIGN.md "Elevation & Depth", "Interaction")
    public let outline: Color
    public let outlineVariant: Color

    // Content
    public let onSurface: Color
    public let onSurfaceVariant: Color

    // Functional accents (DESIGN.md "Functional Accents")
    public let primary: Color
    public let success: Color
    public let warning: Color
    public let error: Color

    public init(
        background: Color,
        surface: Color,
        surfaceContainer: Color,
        surfaceContainerHigh: Color,
        outline: Color,
        outlineVariant: Color,
        onSurface: Color,
        onSurfaceVariant: Color,
        primary: Color,
        success: Color,
        warning: Color,
        error: Color
    ) {
        self.background = background
        self.surface = surface
        self.surfaceContainer = surfaceContainer
        self.surfaceContainerHigh = surfaceContainerHigh
        self.outline = outline
        self.outlineVariant = outlineVariant
        self.onSurface = onSurface
        self.onSurfaceVariant = onSurfaceVariant
        self.primary = primary
        self.success = success
        self.warning = warning
        self.error = error
    }
}

public extension ChromeTheme {

    /// The "Terminal Core" theme — DESIGN.md prose values.
    ///
    /// Values reflect DESIGN.md's "Elevation & Depth" + "Functional Accents" prose,
    /// NOT the YAML frontmatter (which contradicts).
    static let terminalCore = ChromeTheme(
        background: Color(hex: 0x0D_0D_0D),           // Layer 0: app canvas
        surface: Color(hex: 0x1A_1A_1A),              // Layer 1: containers
        surfaceContainer: Color(hex: 0x1A_1A_1A),     // Layer 1: tabs, sidebar
        surfaceContainerHigh: Color(hex: 0x26_26_26), // Layer 2: popovers, palette
        outline: Color(hex: 0x40_40_40),              // Layer 2 border, hover
        outlineVariant: Color(hex: 0x26_26_26),       // Layer 1 border, grid
        onSurface: Color(hex: 0xE5_E2_E1),            // high-contrast text
        onSurfaceVariant: Color(hex: 0xC1_C7_D3),     // muted text
        primary: Color(hex: 0x60_A5_FA),              // info/active cursor/branch
        success: Color(hex: 0x4A_DE_80),              // git add, ok command
        warning: Color(hex: 0xFB_BF_24),              // pending changes
        error: Color(hex: 0xF8_71_71)                 // git delete, errors
    )
}

// MARK: - Color hex helper

extension Color {
    /// Construct a `Color` from a 24-bit RGB hex literal (e.g. `0x0D0D0D`).
    /// All chrome tokens are opaque sRGB — no alpha component supported on purpose.
    init(hex: UInt32) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >>  8) & 0xFF) / 255.0
        let b = Double( hex        & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
