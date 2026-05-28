import Foundation
import AstroCore

/// The seam that allows feature packages (Phase 1+) to depend on the
/// close-gating contract without importing `AstroTerminalUI`.
///
/// Production conformer: `TabCloseGate` in `AstroTerminalUI`.
/// Test conformers: inline stubs per test file.
///
/// The `AppEnvironment` overload of `canClose` deliberately lives only in
/// `AstroTerminalUI`, since `AppEnvironment` is defined there. This protocol
/// exposes the minimal surface that cross-package callers require.
@MainActor
public protocol TabCloseGating {
    /// Returns `true` if the caller should proceed with closing `tabId`.
    /// Returns `false` if the operation should be cancelled (e.g. the user
    /// declined a confirmation prompt).
    ///
    /// Unknown `tabId` values are treated as "safe to close" — callers may
    /// race with `TabClosed` events.
    func canClose(tabId: UUID, in manager: TabManager) async -> Bool
}
