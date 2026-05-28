import SwiftUI
import AstroTerminalUI

@main
struct AstroTerminalApp: App {
    @State private var environment = AppComposition.bootstrap()

    var body: some Scene {
        // Single-window terminal — `Window` rather than `WindowGroup` so File >
        // New Window is unavailable and system window-restoration does not
        // spawn duplicate PTYs at relaunch (cr-19).
        Window("AstroTerminal", id: "main") {
            AppShellView(environment: environment)
                .task {
                    // Spawn the initial PTY tab so MainHost has something to
                    // render. Async (PTY fork+exec), so it can't run inside
                    // the sync bootstrap(). Idempotent on re-fire.
                    await AppComposition.ensureInitialTab(environment)
                }
        }
        // NOTE: These menu bar commands are for discoverability / menu-bar only.
        // When the AppKit TerminalView holds first responder (i.e. shell is focused),
        // SwiftUI .keyboardShortcut on a Button is silently swallowed because it
        // routes through the SwiftUI focus system — not the AppKit responder chain.
        // The NSEvent local monitor installed by TabBarView handles the actual
        // keyboard capture in that case (same strategy as ⌘K in QuickPaletteView).
        .commands {
            CommandGroup(after: .newItem) {
                Button("New Tab") {
                    Task { @MainActor in
                        await MenuActions.createTab(in: environment)
                    }
                }
                .keyboardShortcut("t", modifiers: .command)

                Button("Close Tab") {
                    Task { @MainActor in
                        guard let id = environment.activeTabId,
                              environment.tabCount > 1 else { return }
                        // Confirm if a child process (vim, ssh, etc.) is running.
                        let gate = TabCloseGate.standard()
                        guard await gate.canClose(tabId: id, in: environment) else { return }
                        await MenuActions.closeActiveTab(in: environment)
                    }
                }
                .keyboardShortcut("w", modifiers: .command)

                Divider()

                Button("Select Next Tab") {
                    Task { @MainActor in environment.selectNextTab() }
                }
                .keyboardShortcut("]", modifiers: [.command, .shift])

                Button("Select Previous Tab") {
                    Task { @MainActor in environment.selectPreviousTab() }
                }
                .keyboardShortcut("[", modifiers: [.command, .shift])
            }
        }
    }
}
