import AppKit
import AstroCore
import AstroKit

/// Gate for "is it safe to close this tab?" — checks the PTY for running
/// child processes (vim, ssh, scripts, etc.) and asks the user before
/// closing if there are any. Production uses NSAlert; tests inject a stub.
///
/// All three close paths (⌘W menu, tab-bar close button, `/tab close`)
/// route through here so the policy stays consistent.
@MainActor
public struct TabCloseGate: TabCloseGating, Sendable {

    /// Closure invoked when a child process is running. Returns true to
    /// proceed with close, false to cancel.
    public let askUser: @MainActor () async -> Bool

    public init(askUser: @escaping @MainActor () async -> Bool) {
        self.askUser = askUser
    }

    /// Production gate — shows an NSAlert with Close / Cancel buttons.
    public static func standard() -> TabCloseGate {
        TabCloseGate(askUser: askViaAlert)
    }

    /// True if the caller should proceed with closing `tabId`. False if the
    /// user cancelled. Unknown ids → true (defensive; nothing to protect).
    public func canClose(tabId: UUID, in tabManager: TabManager) async -> Bool {
        guard let pty = tabManager.session(for: tabId) else { return true }
        guard await pty.hasRunningChildren() else { return true }
        return await askUser()
    }

    /// Convenience overload for the app target which holds an `AppEnvironment`
    /// rather than a raw `TabManager`. Delegates to the `TabManager` overload.
    public func canClose(tabId: UUID, in environment: AppEnvironment) async -> Bool {
        await canClose(tabId: tabId, in: environment.tabManager)
    }

    /// Production prompt: a modal NSAlert. Returns true if user clicked the
    /// destructive "Close" button, false if they clicked Cancel (or hit Esc).
    @MainActor
    private static func askViaAlert() async -> Bool {
        let alert = NSAlert()
        alert.messageText = "A process is still running in this tab."
        alert.informativeText = "Closing the tab will terminate the running process. Do you want to continue?"
        alert.alertStyle = .warning
        // First button = default = focused on Enter; we put the destructive
        // action SECOND so accidental Enter doesn't close the tab.
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Close Anyway")
        let response = alert.runModal()
        // .alertSecondButtonReturn == "Close Anyway"
        return response == .alertSecondButtonReturn
    }
}
