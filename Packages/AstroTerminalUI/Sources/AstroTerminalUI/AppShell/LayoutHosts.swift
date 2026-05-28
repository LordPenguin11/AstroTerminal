import SwiftUI
import AstroCore

// NOTE: the originally-planned "astro line" command surface was dropped
// during Task 08 — see spec changelog 2026-05-27. Commands are issued
// exclusively through the ⌘K palette (Task 15). The PTY still must not
// intercept `/` (spec §4).

/// Tab bar — wired to real TabManager in Task 12.
///
/// Receives the single `TabBarViewModel` owned by `AppShellView` (cr-15).
/// This view no longer constructs its own instance — doing so would create a
/// second EventBus subscription set on the same `TabManager`.
struct TabBarPlaceholder: View {
    @ObservedObject var viewModel: TabBarViewModel

    init(viewModel: TabBarViewModel) {
        self.viewModel = viewModel
    }

    var body: some View {
        TabBarView(viewModel: viewModel)
    }
}

/// Hosts the primary terminal surface — one `TerminalSurfaceView` per tab,
/// all mounted in a `ZStack`, only the active tab visible via `.opacity`.
///
/// Why all views stay mounted: each tab has its own `SwiftTerm.TerminalView`
/// (its own emulator, parser, scrollback). Unmounting on tab switch would
/// destroy the buffer; the user expects `tail -f` in a background tab to
/// keep scrolling. This matches iTerm2, Terminal.app, Ghostty.
///
/// Receives the single `TabBarViewModel` owned by `AppShellView` (cr-15).
/// This view no longer constructs its own instance — doing so would create a
/// second EventBus subscription set on the same `TabManager`.
struct MainHost: View {
    let environment: AppEnvironment
    @ObservedObject private var tabBar: TabBarViewModel

    /// Background of the entire main area. Tracks the active terminal theme's
    /// `background` so the chrome margin (TerminalContainerView's 16pt
    /// padding band) shares the same color as the terminal buffer — no
    /// visible seam between them. Updated on every `ThemeChanged`. Color-
    /// match correction 2026-05-28.
    @State private var terminalBackground: Color = Color(nsColor: BuiltInThemes.defaultTheme.background)

    init(environment: AppEnvironment, tabBarViewModel: TabBarViewModel) {
        self.environment = environment
        self.tabBar = tabBarViewModel
    }

    var body: some View {
        ZStack {
            // Layer 0: the terminal background, extended out to cover the
            // 16pt padding band added by TerminalContainerView. Identical to
            // SwiftTerm's nativeBackgroundColor by construction; switching
            // /theme updates both in lock-step.
            terminalBackground

            // Terminal surfaces — one container per tab, all mounted.
            // TerminalContainerView wraps the SwiftTerm NSView with 16pt
            // padding for breathing room (DESIGN.md md spacing); the
            // SwiftTerm scroll bar is hidden inside makeNSView so the padding
            // doesn't read as offset asymmetry. Continuation correction
            // 2026-05-28.
            ForEach(tabBar.tabs) { tab in
                TerminalContainerView(environment: environment, tabId: tab.id)
                    .opacity(tab.id == tabBar.activeTabId ? 1 : 0)
                    .allowsHitTesting(tab.id == tabBar.activeTabId)
            }
        }
        .task {
            // Initial sync: read the configured terminal theme name and apply.
            let initialName = await environment.config.get(keyPath: "terminal.theme") ?? "default"
            if let theme = BuiltInThemes.lookup(name: initialName) {
                terminalBackground = Color(nsColor: theme.background)
            }
            // Live updates: every `/theme <name>` invocation publishes
            // ThemeChanged. Stream survives until this view is torn down.
            let stream = await environment.events.stream(of: ThemeChanged.self)
            for await event in stream {
                if let theme = BuiltInThemes.lookup(name: event.name) {
                    terminalBackground = Color(nsColor: theme.background)
                }
            }
        }
    }
}

/// Sidebar slot. Hidden in Phase 0; explorer lives here in Phase 1.
struct SidebarHost: View {
    var body: some View { EmptyView() }
}

/// Auxiliary slot (diff / preview). Hidden in Phase 0; Phase 1-2.
struct AuxiliaryHost: View {
    var body: some View { EmptyView() }
}

/// Overlay layer for the ⌘K palette (Task 15) and any future floating UI.
///
/// `QuickPaletteViewModel` is owned here as a `@StateObject` via the
/// `wrappedValue:` initialiser, which accepts a `@autoclosure` of the value —
/// this lets us pass `environment.engine` at struct init time while still
/// getting correct `@StateObject` lifecycle (created once, retained across
/// re-renders).
struct OverlayHost: View {
    let environment: AppEnvironment
    @StateObject private var paletteViewModel: QuickPaletteViewModel

    init(environment: AppEnvironment) {
        self.environment = environment
        // @StateObject(wrappedValue:) takes an @autoclosure — safe to evaluate
        // the environment here because AppEnvironment is @MainActor and View
        // bodies execute on MainActor.
        _paletteViewModel = StateObject(wrappedValue: QuickPaletteViewModel(engine: environment.engine))
    }

    var body: some View {
        QuickPaletteView(
            viewModel: paletteViewModel,
            context: environment.makeCommandContext()
        )
    }
}

// TerminalPlaceholder removed in Task 09a — replaced by TerminalSurfaceView in MainHost.
