import Foundation
import os
import AstroCore

/// Manages a `TerminalBridge` for ONE specific tab's PTY.
///
/// `TerminalViewModel` is `@MainActor`-isolated. Each instance is bound to a
/// fixed `tabId` for its lifetime — the per-tab `TerminalSurfaceView` in
/// `MainHost`'s `ForEach` creates one VM per tab and never moves it. No
/// `ActiveTabChanged` subscription; if the user switches tabs, a *different*
/// VM becomes visible (its NSView gains opacity), but no rebinding happens.
///
/// This mirrors how every native terminal works (iTerm2 `PTYSession`,
/// Ghostty "surface"): N independent emulator instances, the UI framework
/// swaps which is on top.
@MainActor
final class TerminalViewModel {

    private let tabManager: TabManager
    private let tabId: UUID
    private let events: EventBus?
    var bridge: TerminalBridge?

    private let ioLogger = Logger(subsystem: "com.astroterminal.ui", category: "TerminalIO")

    init(tabManager: TabManager, tabId: UUID, events: EventBus? = nil) {
        self.tabManager = tabManager
        self.tabId = tabId
        self.events = events
    }

    /// Start the bridge for THIS VM's bound tab. Returns silently if the tab
    /// no longer exists (e.g. it was closed before `activate` ran).
    func activate(byteReceiver: @escaping (Data) -> Void) async {
        await deactivate()
        guard let pty = tabManager.session(for: tabId) else { return }
        bridge = TerminalBridge(session: pty, byteReceiver: byteReceiver)
        await bridge?.start()
    }

    func deactivate() async {
        await bridge?.stop()
        bridge = nil
    }

    func write(_ data: Data) {
        guard let bridge else { return }
        let tabId = self.tabId
        let events = self.events
        let ioLogger = self.ioLogger
        Task {
            do {
                try await bridge.write(data)
            } catch {
                ioLogger.error("PTY write failed: \(String(describing: error))")
                await events?.publish(TerminalIOFailed(tabId: tabId, kind: .write, error: String(describing: error)))
            }
        }
    }

    func resize(cols: UInt16, rows: UInt16) {
        guard let bridge else { return }
        let tabId = self.tabId
        let events = self.events
        let ioLogger = self.ioLogger
        Task {
            do {
                try await bridge.resize(cols: cols, rows: rows)
            } catch {
                ioLogger.error("PTY resize failed: \(String(describing: error))")
                await events?.publish(TerminalIOFailed(tabId: tabId, kind: .resize, error: String(describing: error)))
            }
        }
    }
}
