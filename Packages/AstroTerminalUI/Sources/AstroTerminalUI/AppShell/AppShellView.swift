import SwiftUI

/// Root view inside `WindowGroup`. Composes the slots described in
/// [spec §4 layout](../../../../../docs/superpowers/specs/2026-05-26-astro-terminal-design.md#4-locked-ux-decisions).
///
/// ```
/// ┌─ AppShell ─────────────────────────────────────────────┐
/// │  TabBarView                                             │
/// │  MainHost → TerminalSurfaceView  (PTY / SwiftTerm)      │
/// │     + StatusPillView (bottom-trailing overlay)          │
/// │  SidebarHost (width 0 in Phase 0)                       │
/// │  OverlayHost → QuickPaletteView (⌘K)                    │
/// └────────────────────────────────────────────────────────┘
/// ```
///
/// `ChromeTheme` is injected into the SwiftUI environment here so every chrome
/// subview reads design tokens uniformly (instead of inlining colours per-view).
///
/// **Note (Task 19 correction 2026-05-28):** an initial pass added a `HeaderBandView`
/// above the tab bar, drawn from a misread of DESIGN.md's "Terminal Command Line"
/// component. That section describes the shell *prompt prefix* (e.g. `~/project >`)
/// rendered inside the terminal buffer — owned by the user's shell, not chrome we
/// draw. The band and its supporting view-model were removed.
///
/// **Single TabBarViewModel (cr-15):** `tabBarViewModel` is owned here as a
/// `@StateObject` and passed by reference to both `TabBarPlaceholder` and
/// `MainHost`. This guarantees a single EventBus subscription set for the entire
/// shell, eliminating the duplicated subscriptions that existed when each child
/// constructed its own instance.
public struct AppShellView: View {
    private let environment: AppEnvironment
    @StateObject private var tabBarViewModel: TabBarViewModel

    public init(environment: AppEnvironment) {
        self.environment = environment
        _tabBarViewModel = StateObject(wrappedValue: TabBarViewModel(
            tabManager: environment.tabManager,
            eventBus: environment.events
        ))
    }

    public var body: some View {
        ZStack {
            HStack(spacing: 0) {
                SidebarHost()
                    .frame(width: 0)
                VStack(spacing: 0) {
                    TabBarPlaceholder(viewModel: tabBarViewModel)
                    MainHost(environment: environment, tabBarViewModel: tabBarViewModel)
                        .overlay(alignment: .bottomTrailing) {
                            StatusPillView()
                                .padding(.trailing, 16)
                                .padding(.bottom, 12)
                                .allowsHitTesting(false)
                        }
                }
                AuxiliaryHost()
            }
            OverlayHost(environment: environment)
        }
        .frame(minWidth: 800, minHeight: 500)
        .background(ChromeTheme.terminalCore.background)
        .environment(\.chromeTheme, .terminalCore)
    }
}
