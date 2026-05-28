import AppKit

/// The Phase 0 built-in themes. Lookup by name backs the `/theme <name>`
/// command and the `terminal.theme` config key.
///
/// To add a theme: add a `static let` here, then add it to `allKnown`.
/// Naming convention: lowercase, hyphen-separated (`catppuccin-mocha`, not
/// `Catppuccin Mocha`). The string is what users type.
public enum BuiltInThemes {

    // MARK: - Built-in palettes

    /// `default` — a balanced dark theme with macOS-system-aligned text colors.
    /// Used at first launch and when no config theme is set.
    public static let defaultTheme: TerminalTheme = TerminalTheme(
        name: "default",
        ansiPalette: [
            // 0-7 normal
            .black, .systemRed, .systemGreen, .systemYellow,
            .systemBlue, .systemPurple, .systemTeal, NSColor(white: 0.85, alpha: 1.0),
            // 8-15 bright
            NSColor(white: 0.5, alpha: 1.0), .systemPink, NSColor(red: 0.5, green: 0.95, blue: 0.5, alpha: 1.0),
            NSColor(red: 1.0, green: 0.95, blue: 0.5, alpha: 1.0),
            NSColor(red: 0.5, green: 0.7, blue: 1.0, alpha: 1.0),
            NSColor(red: 0.9, green: 0.6, blue: 1.0, alpha: 1.0),
            NSColor(red: 0.5, green: 1.0, blue: 1.0, alpha: 1.0),
            .white
        ],
        foreground: NSColor(white: 0.95, alpha: 1.0),
        background: NSColor(white: 0.10, alpha: 1.0),
        cursor: NSColor.systemTeal,
        fontFamily: "Menlo",
        fontSize: 13
    )

    /// `catppuccin-mocha` — community-popular dark theme.
    /// Palette source: catppuccin/catppuccin (the Mocha flavor).
    public static let catppuccinMocha: TerminalTheme = TerminalTheme(
        name: "catppuccin-mocha",
        ansiPalette: [
            // 0-7 normal: Surface1, Red, Green, Yellow, Blue, Pink, Teal, Subtext1
            color("#45475a"), color("#f38ba8"), color("#a6e3a1"), color("#f9e2af"),
            color("#89b4fa"), color("#f5c2e7"), color("#94e2d5"), color("#bac2de"),
            // 8-15 bright: Surface2, Red, Green, Yellow, Blue, Pink, Teal, Subtext0
            color("#585b70"), color("#f38ba8"), color("#a6e3a1"), color("#f9e2af"),
            color("#89b4fa"), color("#f5c2e7"), color("#94e2d5"), color("#a6adc8"),
        ],
        foreground: color("#cdd6f4"),       // Text
        background: color("#1e1e2e"),       // Base
        cursor: color("#f5e0dc"),           // Rosewater
        fontFamily: "JetBrains Mono",
        fontSize: 13
    )

    /// `one-dark` — Atom-inspired dark theme.
    public static let oneDark: TerminalTheme = TerminalTheme(
        name: "one-dark",
        ansiPalette: [
            // 0-7 normal
            color("#282c34"), color("#e06c75"), color("#98c379"), color("#e5c07b"),
            color("#61afef"), color("#c678dd"), color("#56b6c2"), color("#abb2bf"),
            // 8-15 bright
            color("#5c6370"), color("#e06c75"), color("#98c379"), color("#e5c07b"),
            color("#61afef"), color("#c678dd"), color("#56b6c2"), color("#ffffff"),
        ],
        foreground: color("#abb2bf"),
        background: color("#282c34"),
        cursor: color("#528bff"),
        fontFamily: "JetBrains Mono",
        fontSize: 13
    )

    // MARK: - Lookup

    /// Returns the built-in theme for `name`, or `nil` if no such theme exists.
    /// Used by `/theme <name>` to reject unknown names with `.failure`.
    public static func lookup(name: String) -> TerminalTheme? {
        switch name {
        case "default":          return defaultTheme
        case "catppuccin-mocha": return catppuccinMocha
        case "one-dark":         return oneDark
        default:                 return nil
        }
    }

    /// All built-in theme names. Used by `/theme` (with no args, future) and
    /// by tests / docs that enumerate the set.
    public static let allKnown: [String] = ["default", "catppuccin-mocha", "one-dark"]

    // MARK: - Private helpers

    /// `"#RRGGBB"` → `NSColor`. Crashes on malformed input intentionally (the
    /// inputs above are hand-written hex literals; a malformed one is a bug
    /// in this file, not user input).
    private static func color(_ hex: String) -> NSColor {
        var trimmed = hex
        if trimmed.hasPrefix("#") { trimmed.removeFirst() }
        precondition(trimmed.count == 6, "color hex must be #RRGGBB, got \(hex)")
        func byte(_ s: Substring) -> CGFloat {
            guard let v = Int(s, radix: 16) else {
                preconditionFailure("BuiltInThemes.color: invalid hex literal '\(hex)'")
            }
            return CGFloat(v) / 255.0
        }
        let r = byte(trimmed.prefix(2))
        let g = byte(trimmed.dropFirst(2).prefix(2))
        let b = byte(trimmed.dropFirst(4).prefix(2))
        return NSColor(red: r, green: g, blue: b, alpha: 1.0)
    }
}
