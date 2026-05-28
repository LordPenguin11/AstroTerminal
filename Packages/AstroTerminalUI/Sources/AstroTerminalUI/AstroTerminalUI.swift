// AstroTerminalUI — SwiftUI shell, terminal surface, palette.
//
// SwiftTerm is wrapped here behind `@preconcurrency import SwiftTerm` in a
// single file (Task 09a). AstroCore never imports SwiftTerm.
//
// The app target accesses AstroCore behaviour exclusively through
// AppEnvironment accessors — it never imports AstroCore directly.
//
// See ../../../CLAUDE.md and ../../../docs/development.md.

public enum AstroTerminalUI {
    public static let version = "0.0.0"
}
