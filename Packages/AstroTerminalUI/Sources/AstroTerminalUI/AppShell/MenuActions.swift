import Foundation
import os
import AstroCore

private let menuLogger = Logger(subsystem: "com.astroterminal.ui", category: "MenuActions")

/// Static @MainActor wrappers for the app menu's `.commands {}` block.
///
/// The app target must not reference AstroCore directly; these methods provide
/// the logging + TerminalIOFailed publication seam so the app target stays free
/// of `import AstroCore`.
@MainActor
public enum MenuActions {

    /// Creates a new tab. On failure, logs the error and publishes
    /// `TerminalIOFailed` on the environment's event bus.
    public static func createTab(in env: AppEnvironment) async {
        do {
            try await env.createTab()
        } catch {
            menuLogger.error("createTab failed: \(String(describing: error))")
            await env.events.publish(TerminalIOFailed(
                tabId: env.activeTabId ?? UUID(),
                kind: .write,
                error: String(describing: error)
            ))
        }
    }

    /// Closes the currently active tab. On failure, logs the error and
    /// publishes `TerminalIOFailed` on the environment's event bus.
    ///
    /// - Note: Tab-close gating (TabCloseGate, tabCount > 1 guard) remains the
    ///   caller's responsibility. This method only wraps the `closeActiveTab()`
    ///   call itself, matching the approach described in cr-18.
    public static func closeActiveTab(in env: AppEnvironment) async {
        guard let id = env.activeTabId else { return }
        do {
            try await env.closeActiveTab()
        } catch {
            menuLogger.error("closeActiveTab failed: \(String(describing: error))")
            await env.events.publish(TerminalIOFailed(
                tabId: id,
                kind: .write,
                error: String(describing: error)
            ))
        }
    }
}
