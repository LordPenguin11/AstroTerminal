import SwiftUI
import AppKit
import os
@preconcurrency import SwiftTerm
import AstroCore

// Only this file imports SwiftTerm (per development.md §3.3).
// All other AstroTerminalUI files interact with the terminal via TerminalBridge.

/// SwiftUI wrapper for `SwiftTerm.TerminalView`.
///
/// - Wires the PTY output stream → `TerminalView.feed(byteArray:)`.
/// - Wires `TerminalViewDelegate.send(source:data:)` → `PTYSessionService.write`.
/// - Forwards AppKit layout resize → `PTYSessionService.resize(cols:rows:)`.
///
/// Design notes:
/// - Uses `TerminalView` (lower-level emulator + AppKit view), NOT
///   `LocalProcessTerminalView` (which spawns its own subprocess,
///   bypassing `AstroCore.LocalPTYSession` — ADR-001).
/// - `@preconcurrency import SwiftTerm` suppresses Swift 6 warnings from
///   SwiftTerm's unannotated public API (ADR-001, development.md §3.3).
/// - `TerminalViewModel` is created on `@MainActor` in `makeCoordinator()`
///   and passed into `Coordinator` so the delegate class stays `nonisolated`.
@MainActor
struct TerminalSurfaceView: NSViewRepresentable {

    let environment: AppEnvironment
    /// Stable id of the tab this surface renders. Each tab gets one
    /// `TerminalSurfaceView` (with its own `TerminalView` NSView and
    /// `TerminalViewModel` bound here); `MainHost` keeps them all mounted in
    /// a `ZStack` and swaps visibility via `.opacity`.
    let tabId: UUID

    func makeCoordinator() -> Coordinator {
        // makeCoordinator runs on @MainActor. TerminalViewModel init is @MainActor.
        let vm = TerminalViewModel(
            tabManager: environment.tabManager,
            tabId: tabId,
            events: environment.events
        )
        return Coordinator(
            viewModel: vm,
            tabId: tabId,
            tabManager: environment.tabManager,
            eventBus: environment.events,
            config: environment.config
        )
    }

    func makeNSView(context: Context) -> TerminalView {
        let font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        let tv = TerminalView(frame: .zero, font: font)
        tv.terminalDelegate = context.coordinator
        context.coordinator.terminalView = tv

        // Hide SwiftTerm's built-in NSScroller. The scroller is pinned at the
        // TerminalView's trailing edge (Auto Layout, ~16pt, style .legacy);
        // showing it offsets the visual right margin from the window edge.
        // The TerminalContainerView wrapper provides uniform 16pt padding for
        // breathing room; trackpad/mouse-wheel scroll still works. See
        // task-19-ui-chrome-polish.md continuation 2026-05-28.
        Self.hideEmbeddedScroller(in: tv)

        // Activate the bridge: subscribe to the active tab's PTY output and
        // feed bytes into the TerminalView via feed(byteArray:).
        Task { @MainActor in
            await context.coordinator.viewModel.activate { [weak tv] data in
                guard let tv else { return }
                let bytes = [UInt8](data)
                tv.feed(byteArray: bytes[...])
            }
        }

        // Start theme subscription + apply the initial theme. Reads
        // `terminal.theme` from config; falls back to `BuiltInThemes.defaultTheme`
        // when config has no entry or names a theme that's been removed.
        context.coordinator.startThemeWiring()

        return tv
    }

    /// Hide any `NSScroller` subview of the supplied view.
    ///
    /// Walks direct subviews only — SwiftTerm 1.2.0 attaches the scroller as
    /// a direct child of `TerminalView`. If a future release nests it deeper,
    /// this helper becomes a no-op and the scroller reappears; the visual
    /// regression is the early-warning signal.
    static func hideEmbeddedScroller(in view: NSView) {
        for subview in view.subviews where subview is NSScroller {
            subview.isHidden = true
        }
    }

    func updateNSView(_ nsView: TerminalView, context: Context) {
        // No-op for Phase 0. Theme updates land in Task 16.
    }

    static func dismantleNSView(_ nsView: TerminalView, coordinator: Coordinator) {
        Task { @MainActor in
            await coordinator.viewModel.deactivate()
        }
    }

    // MARK: - Coordinator

    /// Owns `TerminalViewModel` and implements `TerminalViewDelegate`.
    ///
    /// `TerminalViewDelegate` is an unannotated protocol (no Swift 6 actor
    /// annotations on its methods). The coordinator is therefore `nonisolated`.
    /// Methods that touch `viewModel` (which is `@MainActor`) dispatch via
    /// `Task { @MainActor in ... }`. No-op stubs are safe from any context.
    final class Coordinator: NSObject, TerminalViewDelegate {

        let viewModel: TerminalViewModel
        weak var terminalView: TerminalView?
        private var paletteCloseObserver: NSObjectProtocol?

        /// Identity for the tab this coordinator owns. Used to decide whether
        /// to take focus on `ActiveTabChanged` or palette-close.
        let tabId: UUID
        /// Tracked from `ActiveTabChanged` events (and seeded at init from
        /// `tabManager?.activeTabId`). Palette-close focus return is gated on
        /// this — otherwise ALL coordinators would race for first responder.
        private var isActive: Bool

        /// Set on init; used by `startThemeWiring()` to subscribe and to read
        /// the initial `terminal.theme` value from config. Optional only because
        /// existing tests construct Coordinator without an env; production
        /// `makeCoordinator()` always provides both.
        private let eventBus: EventBus?
        private let config: ConfigService?
        private let tabManager: TabManager?
        private var themeApplicator: ThemeApplicator?
        private var activeTabChangedTask: Task<Void, Never>?

        /// Logger for focus-return attempts. Visible in Console.app by filtering
        /// `subsystem:com.astroterminal.ui category:TerminalFocus`. Cheap, future
        /// debugging insurance — without it, focus regressions are silent.
        private static let focusLog = Logger(subsystem: "com.astroterminal.ui",
                                             category: "TerminalFocus")

        /// Max focus-return attempts per palette close: 1 immediate + 2 deferred
        /// (each on the next runloop tick via `DispatchQueue.main.async`). Bounded.
        private static let maxFocusReturnAttempts = 3

        @MainActor
        init(
            viewModel: TerminalViewModel,
            tabId: UUID,
            tabManager: TabManager? = nil,
            eventBus: EventBus? = nil,
            config: ConfigService? = nil
        ) {
            self.viewModel = viewModel
            self.tabId = tabId
            self.tabManager = tabManager
            self.eventBus = eventBus
            self.config = config
            // Seed isActive: if the TabManager is provided AND this tab is
            // currently the active one, we start active. Otherwise inactive.
            self.isActive = (tabManager?.activeTabId == tabId)
            super.init()
            // When the palette closes (via ⌘K toggle, Esc, or after executing a
            // command), reclaim first responder so the user can keep typing in
            // the shell without a click. Only the ACTIVE tab takes focus —
            // otherwise every coordinator would race to grab first responder.
            paletteCloseObserver = NotificationCenter.default.addObserver(
                forName: .astroPaletteDidClose,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                MainActor.assumeIsolated {
                    guard self.isActive else { return }
                    self.attemptFocusReturn(retriesRemaining: Self.maxFocusReturnAttempts - 1)
                }
            }
            // Subscribe to ActiveTabChanged. When the event names THIS
            // coordinator's tab, we (a) flip isActive on, (b) try to take
            // first responder so keystrokes land in the now-visible terminal.
            // When the event names a different tab, we flip isActive off.
            if let eventBus {
                activeTabChangedTask = Task { @MainActor [weak self] in
                    let stream = await eventBus.stream(of: ActiveTabChanged.self)
                    for await event in stream {
                        guard let self else { return }
                        let nowActive = (event.id == self.tabId)
                        self.isActive = nowActive
                        if nowActive {
                            self.attemptFocusReturn(retriesRemaining: Self.maxFocusReturnAttempts - 1)
                        }
                    }
                }
            }
            // If we boot up already-active (the first tab at app launch, or a
            // brand-new tab whose ActiveTabChanged event fired BEFORE our
            // subscription was set up), schedule a focus return after the view
            // mounts. The bounded retry inside attemptFocusReturn covers the
            // "view not yet in a window" case.
            if isActive {
                Task { @MainActor [weak self] in
                    self?.attemptFocusReturn(retriesRemaining: Self.maxFocusReturnAttempts - 1)
                }
            }
        }

        deinit {
            if let observer = paletteCloseObserver {
                NotificationCenter.default.removeObserver(observer)
            }
            activeTabChangedTask?.cancel()
        }

        /// Try to return first responder to the terminal view, with bounded retry.
        ///
        /// Failure modes:
        /// - `terminalView` or its `window` is nil (view torn down or detached)
        /// - `makeFirstResponder` returns `false` (window refuses the responder)
        ///
        /// Both fall back to `DispatchQueue.main.async` (next runloop tick — NOT
        /// wall-clock delay), giving SwiftUI's view-update pass time to settle.
        /// After `Self.maxFocusReturnAttempts` total attempts, gives up and logs
        /// at `.error`. Steady-state usage logs one `.debug` per palette close.
        @MainActor
        private func attemptFocusReturn(retriesRemaining: Int) {
            guard let tv = terminalView, let window = tv.window else {
                if retriesRemaining > 0 {
                    Self.focusLog.warning("Focus return: terminal view or window nil; retrying (remaining: \(retriesRemaining))")
                    DispatchQueue.main.async { [weak self] in
                        self?.attemptFocusReturn(retriesRemaining: retriesRemaining - 1)
                    }
                } else {
                    Self.focusLog.error("Focus return abandoned: terminal view or window nil after retries.")
                }
                return
            }
            let success = window.makeFirstResponder(tv)
            if success {
                Self.focusLog.debug("Focus returned to terminal.")
            } else if retriesRemaining > 0 {
                Self.focusLog.warning("makeFirstResponder returned false; retrying (remaining: \(retriesRemaining))")
                DispatchQueue.main.async { [weak self] in
                    self?.attemptFocusReturn(retriesRemaining: retriesRemaining - 1)
                }
            } else {
                Self.focusLog.error("Focus return failed: makeFirstResponder returned false after retries.")
            }
        }

        // MARK: - Theme wiring (Task 16)

        /// Subscribe to ThemeChanged + ConfigChanged via `ThemeApplicator`, and
        /// apply the theme currently named in config (or the default fallback)
        /// once at mount time so the view doesn't flash unthemed.
        @MainActor
        func startThemeWiring() {
            guard let eventBus else { return }
            let applicator = ThemeApplicator(eventBus: eventBus, config: config)
            themeApplicator = applicator
            let configForInit = config
            Task { @MainActor [weak self] in
                await applicator.start { [weak self] theme in
                    self?.applyTheme(theme)
                }
                // Apply initial theme once subscription is ready, so the view
                // doesn't flash with default colors before `/theme` is run.
                let initialName = await configForInit?.get(keyPath: "terminal.theme") ?? "default"
                let theme = BuiltInThemes.lookup(name: initialName) ?? BuiltInThemes.defaultTheme
                self?.applyTheme(theme)
            }
        }

        /// Apply theme colors + font to the live `TerminalView`. Called by the
        /// `ThemeApplicator` apply closure on every ThemeChanged / matching
        /// ConfigChanged, AND once at mount for the initial theme.
        @MainActor
        fileprivate func applyTheme(_ theme: TerminalTheme) {
            guard let tv = terminalView else { return }
            let stColors = theme.ansiPalette.map { Self.makeSwiftTermColor($0) }
            tv.installColors(stColors)
            tv.nativeForegroundColor = theme.foreground
            tv.nativeBackgroundColor = theme.background
            tv.caretColor = theme.cursor
            let font = NSFont(name: theme.fontFamily, size: theme.fontSize)
                ?? NSFont.monospacedSystemFont(ofSize: theme.fontSize, weight: .regular)
            tv.font = font
        }

        /// Convert `NSColor` → `SwiftTerm.Color` (UInt16 0..65535 components).
        /// Coerces dynamic / system colors via `usingColorSpace(.deviceRGB)` so
        /// `.systemRed` etc. resolve to concrete RGB.
        private static func makeSwiftTermColor(_ ns: NSColor) -> SwiftTerm.Color {
            let resolved = ns.usingColorSpace(.deviceRGB) ?? ns
            let r = UInt16((resolved.redComponent * 65535.0).rounded())
            let g = UInt16((resolved.greenComponent * 65535.0).rounded())
            let b = UInt16((resolved.blueComponent * 65535.0).rounded())
            return SwiftTerm.Color(red: r, green: g, blue: b)
        }

        // MARK: TerminalViewDelegate — active methods

        /// Keyboard / paste input: SwiftTerm has translated key events to bytes;
        /// forward them to the PTY session.
        func send(source: TerminalView, data: ArraySlice<UInt8>) {
            let bytes = Data(data)
            let vm = viewModel
            Task { @MainActor in vm.write(bytes) }
        }

        /// TerminalView reports a new size; propagate to the PTY.
        ///
        /// SwiftTerm fires this during the initial `.zero`-frame layout pass where
        /// `newCols` / `newRows` can be 0 or even briefly negative. `UInt16(negative)`
        /// traps with "Negative value is not representable", so we guard against any
        /// non-positive value — a 0×0 terminal isn't useful in either direction.
        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
            guard newCols > 0, newRows > 0 else { return }
            let cols = UInt16(clamping: newCols)
            let rows = UInt16(clamping: newRows)
            let vm = viewModel
            Task { @MainActor in vm.resize(cols: cols, rows: rows) }
        }

        // MARK: TerminalViewDelegate — standard-terminal wires (Gap 2)

        /// Cycle B5c — OSC 0/2 set-title from vim/tmux/ssh updates the tab's
        /// title. Goes through `TabManager.setTitle(for:_:)` which publishes
        /// `TabTitleChanged` so the tab bar refreshes.
        func setTerminalTitle(source: TerminalView, title: String) {
            let tm = self.tabManager
            let id = self.tabId
            Task { @MainActor in
                tm?.setTitle(for: id, title)
            }
        }

        /// Cycle B6 — OSC 7 cwd update from the shell. Stored on the tab's
        /// session so `TabBarViewModel.title(for:)` can fall back to the cwd
        /// basename, and so `/tab new` could inherit it (currently does not —
        /// future cycle). Empty / nil directory clears the field.
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
            let tm = self.tabManager
            let id = self.tabId
            let bus = self.eventBus
            Task { @MainActor in
                let url: URL? = directory.flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
                tm?.setWorkingDirectory(for: id, url)
                // Tab title falls back to cwd basename when no explicit title;
                // publish TabTitleChanged so the tab bar re-renders even
                // though the explicit title field didn't change.
                if let bus, let cwdName = url?.lastPathComponent {
                    await bus.publish(TabTitleChanged(id: id, title: cwdName))
                }
            }
        }

        func scrolled(source: TerminalView, position: Double) {}

        /// Cycle B7 — OSC 8 hyperlinks AND SwiftTerm's auto-detected
        /// plain-text URLs both route here. Open via the system default
        /// browser. Schema is permissive (http, https, file, etc.).
        func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
            // Capture into a @MainActor Task so `NSWorkspace.shared.open` is
            // called on the main thread (and the static helper, which uses
            // `@MainActor` types, can run).
            // Wrap with GatedURLOpener so only http/https URLs are forwarded
            // to the system — hostile OSC 8 sequences cannot launch file://,
            // javascript:, ssh://, etc.
            Task { @MainActor in
                Self.openLink(link, using: GatedURLOpener(base: SystemURLOpener()))
            }
        }

        /// Static testable helper: parse `link` into a `URL` and forward to
        /// `opener`. Empty / malformed strings are silently dropped — see
        /// URLOpenerTests for the contract.
        @MainActor
        static func openLink(_ link: String, using opener: URLOpener) {
            guard !link.isEmpty, let url = URL(string: link) else { return }
            opener.open(url)
        }

        /// Cycle B8 — `\a` from the shell. Visual flash so the user knows
        /// tab-complete failed / `read` got attention / etc. (Silent terminals
        /// feel broken.) Subtle alpha animation: 1.0 → 0.6 → 1.0 over ~150ms.
        func bell(source: TerminalView) {
            // Capture the TerminalView (NSView is implicitly MainActor-bound
            // in modern AppKit). Avoids capturing `self` (Coordinator is not
            // Sendable per CLAUDE.md §2.3 + the focus-saga inline note).
            let tv = source
            Task { @MainActor in
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.07
                    tv.animator().alphaValue = 0.6
                }, completionHandler: {
                    NSAnimationContext.runAnimationGroup { ctx in
                        ctx.duration = 0.07
                        tv.animator().alphaValue = 1.0
                    }
                })
            }
        }
        /// Selection copied (via Edit > Copy / ⌘C / SwiftTerm's internal copy).
        /// Mirror `SwiftTerm.MacLocalTerminalView`'s pattern: write to the system pasteboard.
        func clipboardCopy(source: TerminalView, content: Data) {
            guard let string = String(data: content, encoding: .utf8) else { return }
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.writeObjects([string as NSString])
        }
        func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}
        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    }
}
