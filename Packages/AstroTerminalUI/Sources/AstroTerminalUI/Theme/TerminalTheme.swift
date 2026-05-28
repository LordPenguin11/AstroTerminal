import AppKit

/// Visual theme for the terminal surface — 16-color ANSI palette + the three
/// special colors (foreground/background/cursor) + font.
///
/// `NSColor` values are used directly because we apply them via
/// `SwiftTerm.TerminalView.installColors(_:)` (palette), `nativeForegroundColor`
/// / `nativeBackgroundColor`, and `font` (an `NSFont`). The wrapper that
/// translates `NSColor` → `SwiftTerm.Color` lives in `ThemeApplicator`.
///
/// Pure value type. No tests beyond construction — the interesting behavior is
/// in `BuiltInThemes` (lookup) and `ThemeApplicator` (subscribe + apply).
public struct TerminalTheme: Sendable, Equatable {
    /// Stable identifier used in `/theme <name>` and `terminal.theme` config.
    public let name: String

    /// 16-entry ANSI palette: indexes 0–7 are the standard colors, 8–15 the
    /// bright variants. Order matches ANSI conventions
    /// (black, red, green, yellow, blue, magenta, cyan, white).
    public let ansiPalette: [NSColor]

    public let foreground: NSColor
    public let background: NSColor
    public let cursor: NSColor

    public let fontFamily: String
    public let fontSize: CGFloat

    public init(
        name: String,
        ansiPalette: [NSColor],
        foreground: NSColor,
        background: NSColor,
        cursor: NSColor,
        fontFamily: String,
        fontSize: CGFloat
    ) {
        precondition(ansiPalette.count == 16, "ansiPalette must contain exactly 16 colors")
        self.name = name
        self.ansiPalette = ansiPalette
        self.foreground = foreground
        self.background = background
        self.cursor = cursor
        self.fontFamily = fontFamily
        self.fontSize = fontSize
    }
}
