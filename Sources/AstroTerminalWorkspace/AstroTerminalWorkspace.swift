// AstroTerminalWorkspace — root-level aggregation target.
//
// This module exists only so `swift build` at the repo root resolves and
// compiles all three sub-packages transitively. It is NOT consumed by the
// macOS app target (which imports AstroCore / AstroKit / AstroTerminalUI
// directly). Do not add product code here.

public enum AstroTerminalWorkspace {
    public static let version = "0.0.0"
}
