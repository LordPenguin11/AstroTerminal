import SwiftUI
import AppKit
import AstroKit

/// Posted whenever the `⌘K` palette closes (via ⌘K toggle, Esc, or successful
/// command execution). `TerminalSurfaceView.Coordinator` observes this and
/// returns first responder to the SwiftTerm view, so the user can immediately
/// keep typing in the shell.
extension Notification.Name {
    static let astroPaletteDidClose = Notification.Name("astro.palette.didClose")
}

/// Raycast-style ⌘K quick command palette overlay.
///
/// Design: ~560pt wide centered panel, `.regularMaterial` background, fuzzy
/// command list derived from the registered `QuickCommandEngine`. Opens via
/// `⌘K`; closes on Esc or after successful command execution.
///
/// # ⌘K capture strategy — Option B (NSEvent local monitor)
///
/// We use `NSEvent.addLocalMonitorForEvents(matching: .keyDown)` rather than a
/// hidden `Button.keyboardShortcut` (Option A) because:
/// 1. The terminal surface in Task 09a is an AppKit `NSViewRepresentable`
///    (`SwiftTerm.TerminalView`) that aggressively holds first responder.
///    SwiftUI `.keyboardShortcut` is dispatched through the SwiftUI focus
///    system, which does **not** intercept events when an `NSView` holds
///    first responder. The shortcut would simply be swallowed.
/// 2. `NSEvent.addLocalMonitorForEvents` fires *before* the responder chain,
///    so it reliably captures ⌘K regardless of which subview is focused —
///    including vim insert mode inside the PTY.
/// 3. The monitor is added on `.onAppear` and removed on `.onDisappear` to
///    prevent leaks.
///
/// No `@unchecked Sendable` is used anywhere; the monitor callback runs on
/// the main thread (AppKit guarantee for local monitors).
public struct QuickPaletteView: View {
    @ObservedObject private var viewModel: QuickPaletteViewModel
    private let context: CommandContext
    @Environment(\.chromeTheme) private var theme

    /// Drives keyboard focus on the search field. Toggled whenever `viewModel.isOpen`
    /// changes so the field grabs focus on open and releases it on close.
    @FocusState private var isSearchFocused: Bool

    public init(viewModel: QuickPaletteViewModel, context: CommandContext) {
        self.viewModel = viewModel
        self.context = context
    }

    public var body: some View {
        // ZStack with an always-rendered click-through anchor so SwiftUI has a
        // real view to attach `.onAppear`/`.onDisappear` to. A bare `Group` with
        // an `if`-conditional that starts empty (isOpen = false) does NOT fire
        // lifecycle modifiers reliably — the NSEvent monitor for ⌘K would
        // never be installed.
        ZStack {
            Color.clear
                .allowsHitTesting(false)
            if viewModel.isOpen {
                palettePanel
            }
        }
        // FIXME(focus): animation deliberately removed.
        //
        // The earlier `.animation(.easeInOut(duration: 0.12), value: isOpen)`
        // created a multi-tick teardown window during which SwiftUI's
        // `NSHostingView` would reset `window.firstResponder` to `AppKitWindow`
        // AFTER our `makeFirstResponder(tv)` succeeded — keystrokes then went
        // to the window (no handler) and were dropped. Removing the animation
        // collapses that window so our claim sticks.
        //
        // This is a timing-bet band-aid. The durable answer is to move the
        // palette out of the main `WindowGroup` into a separate `NSPanel`
        // (Spotlight/Raycast pattern) so the responder chains never cross.
        // See `~/.claude/plans/memoized-puzzling-lightning.md` Stage 3 plan
        // and the research summary in that file's history.
        .onAppear { installKeyMonitor() }
        .onDisappear { removeKeyMonitor() }
        // Focus side-effects react to `focusTarget` (the unified intent),
        // not `isOpen` (which only drives visibility). The view-model is the
        // single source of truth for "where should focus go" — see
        // QuickPaletteViewModelTests focus cycles F1–F5.
        //
        // Both branches dispatch via `DispatchQueue.main.async` so the AppKit /
        // `@FocusState` mutations land on the **next** runloop tick, after
        // SwiftUI's current view-update pass has drained. Doing them
        // synchronously inside `.onChange` violates SwiftUI's "no @Published
        // mutations during view updates" invariant — visible as the
        // "Publishing changes from within view updates" warning. Stage-2 plan.
        .onChange(of: viewModel.focusTarget) { _, target in
            switch target {
            case .palette:
                DispatchQueue.main.async {
                    // The terminal (AppKit NSView) holds first responder aggressively.
                    // SwiftUI's @FocusState alone won't override that, so we explicitly
                    // resign the AppKit firstResponder before claiming SwiftUI focus.
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    // FIXME(focus-in): 20ms wall-clock delay is tech debt — exists
                    // because SwiftUI hasn't yet rendered the TextField when we set
                    // @FocusState. Migrate to a second `DispatchQueue.main.async`
                    // (next runloop tick, no wall clock) as a follow-up once the
                    // focus-OUT pattern is empirically stable.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
                        isSearchFocused = true
                    }
                }
            case .terminal:
                // FIXME(focus): two-tick deferral is part of the timing
                // band-aid documented above (see ZStack FIXME).
                //
                // Tick N: release SwiftUI's @FocusState (`isSearchFocused = false`).
                // Tick N+1: post `.astroPaletteDidClose`. The Coordinator's
                // observer is queued on `.main` so its `makeFirstResponder(tv)`
                // lands on tick N+2, by which time SwiftUI's focus teardown
                // has fully completed and our AppKit claim sticks.
                //
                // When the palette moves to NSPanel (Stage 3), this entire
                // notification dance is deleted — the panel never touches the
                // main window's responder chain.
                DispatchQueue.main.async {
                    isSearchFocused = false
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(name: .astroPaletteDidClose, object: nil)
                    }
                }
            }
        }
    }

    // MARK: - Panel layout

    private var palettePanel: some View {
        VStack(spacing: 0) {
            // Search field
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(theme.onSurfaceVariant)
                TextField("Search commands…", text: Binding(
                    get: { viewModel.query },
                    set: { viewModel.updateQuery($0) }
                ))
                .textFieldStyle(.plain)
                .font(.system(size: 15, design: .monospaced))
                .foregroundStyle(theme.onSurface)
                .focused($isSearchFocused)
                .onSubmit { executeSelected() }
                .onKeyPress(.escape) {
                    viewModel.close()
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    viewModel.moveSelection(by: -1)
                    return .handled
                }
                .onKeyPress(.downArrow) {
                    viewModel.moveSelection(by: 1)
                    return .handled
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .overlay(alignment: .bottom) {
                // Focus underline per DESIGN.md "Input Fields".
                Rectangle()
                    .fill(isSearchFocused ? theme.primary : theme.outlineVariant)
                    .frame(height: 1)
            }

            if !viewModel.matches.isEmpty {
                matchList
            }

            if let result = viewModel.lastResult {
                Rectangle()
                    .fill(theme.outlineVariant)
                    .frame(height: 1)
                resultRow(result)
            }
        }
        .frame(width: 560)
        .background(theme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 4))
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(theme.outline, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.top, 80)
    }

    // MARK: - Match list

    private var matchList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                // cr-22: identity keyed on the descriptor id, not the array offset,
                // so SwiftUI diff-renders rows stably as queries change.
                ForEach(Array(viewModel.matches.enumerated()), id: \.element.descriptor.id) { idx, match in
                    matchRow(match: match, isSelected: idx == viewModel.selectedIndex)
                        .onTapGesture {
                            viewModel.selectedIndex = idx
                            executeSelected()
                        }
                }
            }
        }
        .frame(maxHeight: 320)
    }

    private func matchRow(match: CommandMatch, isSelected: Bool) -> some View {
        HStack {
            Text("/" + match.descriptor.id)
                .font(.system(size: 14, weight: .medium, design: .monospaced))
                .foregroundStyle(isSelected ? theme.primary : theme.onSurface)
            Spacer()
            Text(match.descriptor.summary)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(theme.onSurfaceVariant)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(isSelected ? theme.surface : Color.clear)
    }

    // MARK: - Result display

    private func resultRow(_ result: CommandResult) -> some View {
        HStack {
            Image(systemName: resultIcon(result))
                .foregroundStyle(resultColor(result))
            Text(resultText(result))
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(.primary)
                .lineLimit(3)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func resultIcon(_ result: CommandResult) -> String {
        switch result {
        case .ok: return "checkmark.circle.fill"
        case .info: return "info.circle.fill"
        case .failure: return "xmark.circle.fill"
        }
    }

    private func resultColor(_ result: CommandResult) -> Color {
        switch result {
        case .ok: return theme.success
        case .info: return theme.primary
        case .failure: return theme.error
        }
    }

    private func resultText(_ result: CommandResult) -> String {
        switch result {
        case .ok(let msg), .info(let msg), .failure(let msg): return msg
        }
    }

    // MARK: - Key monitor (Option B: NSEvent local monitor)

    /// Retained reference to the installed event monitor so we can remove it.
    // Stored in a class wrapper to work around the fact that View is a value type.
    @MainActor private static var eventMonitorStore: [ObjectIdentifier: Any] = [:]

    private func installKeyMonitor() {
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // ⌘K → toggle open; Esc when open → close.
            // Both checks happen on the main thread (AppKit guarantee for local monitors).
            if event.modifierFlags.contains(.command),
               event.charactersIgnoringModifiers == "k" {
                Task { @MainActor in
                    if viewModel.isOpen {
                        viewModel.close()
                    } else {
                        viewModel.open()
                    }
                }
                return nil // consume the event
            }
            if event.keyCode == 53 /* Esc */ && viewModel.isOpen {
                Task { @MainActor in viewModel.close() }
                return nil
            }
            return event
        }
        // Store using the viewModel's identity so we can remove it on disappear.
        if let monitor {
            QuickPaletteView.eventMonitorStore[ObjectIdentifier(viewModel)] = monitor
        }
    }

    private func removeKeyMonitor() {
        let key = ObjectIdentifier(viewModel)
        if let monitor = QuickPaletteView.eventMonitorStore.removeValue(forKey: key) {
            NSEvent.removeMonitor(monitor)
        }
    }

    // MARK: - Execute helper

    private func executeSelected() {
        let ctx = context
        let vm = viewModel
        Task { @MainActor in
            await vm.executeSelected(context: ctx)
        }
    }
}
