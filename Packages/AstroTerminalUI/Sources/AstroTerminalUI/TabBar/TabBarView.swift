import SwiftUI
import AppKit
import AstroCore

/// Horizontal tab bar rendered at the top of the terminal window.
///
/// Renders `TabManager.tabs` as pill-shaped buttons. The active tab is
/// highlighted. A `+` button appended on the right creates a new tab.
///
/// # Keyboard shortcuts
///
/// Uses `NSEvent.addLocalMonitorForEvents(matching: .keyDown)` for all four
/// shortcuts (⌘T, ⌘W, ⌘⇧], ⌘⇧[). The same Option B strategy used by
/// `QuickPaletteView` for ⌘K. SwiftUI `.commands` / `Button.keyboardShortcut`
/// are bypassed because the AppKit `TerminalView` (SwiftTerm) holds first
/// responder when the user is typing in the shell — SwiftUI keyboard shortcuts
/// are silently swallowed in that state.
///
/// See `00-index.md` Focus saga and QuickPaletteView source comments for
/// full rationale.
public struct TabBarView: View {

    @ObservedObject private var viewModel: TabBarViewModel

    public init(viewModel: TabBarViewModel) {
        self.viewModel = viewModel
    }

    @Environment(\.chromeTheme) private var theme

    public var body: some View {
        HStack(spacing: 0) {
            // Tab pills
            ForEach(viewModel.tabs) { tab in
                TabPillView(
                    title: viewModel.title(for: tab),
                    isActive: tab.id == viewModel.activeTabId,
                    onSelect: { viewModel.selectTab(id: tab.id) },
                    onClose: { Task { await viewModel.closeTab(id: tab.id) } }
                )
            }

            // New tab button
            Button {
                Task { await viewModel.newTab() }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .frame(width: 36, height: 40)
            }
            .buttonStyle(.plain)
            .help("New Tab (⌘T)")
            .accessibilityLabel(TabBarA11y.newTab)

            Spacer(minLength: 0)
        }
        .frame(height: 40)
        .background(theme.surfaceContainer)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.outlineVariant)
                .frame(height: 1)
        }
        .onAppear { installKeyMonitor() }
        .onDisappear { removeKeyMonitor() }
    }

    // MARK: - Key monitor (Option B: NSEvent local monitor)

    /// Retained reference to the installed event monitor so we can remove it.
    /// Stored in a class wrapper because `View` is a value type.
    @MainActor private static var eventMonitorStore: [ObjectIdentifier: Any] = [:]

    private func installKeyMonitor() {
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let cmd = event.modifierFlags.contains(.command)
            let shift = event.modifierFlags.contains(.shift)
            let ch = event.charactersIgnoringModifiers ?? ""

            // ⌘T — new tab
            if cmd && !shift && ch == "t" {
                Task { @MainActor in await viewModel.newTab() }
                return nil
            }
            // ⌘W — close active tab
            if cmd && !shift && ch == "w" {
                Task { @MainActor in
                    guard let id = viewModel.activeTabId else { return }
                    await viewModel.closeTab(id: id)
                }
                return nil
            }
            // ⌘⇧] — next tab
            if cmd && shift && (ch == "]" || event.keyCode == 30) {
                Task { @MainActor in viewModel.selectNextTab() }
                return nil
            }
            // ⌘⇧[ — previous tab
            if cmd && shift && (ch == "[" || event.keyCode == 33) {
                Task { @MainActor in viewModel.selectPreviousTab() }
                return nil
            }

            return event
        }
        if let monitor {
            TabBarView.eventMonitorStore[ObjectIdentifier(viewModel)] = monitor
        }
    }

    private func removeKeyMonitor() {
        let key = ObjectIdentifier(viewModel)
        if let monitor = TabBarView.eventMonitorStore.removeValue(forKey: key) {
            NSEvent.removeMonitor(monitor)
        }
    }
}

// MARK: - Tab pill

/// A single tab cell. The active tab is indicated by a 2pt bottom underline
/// in the chrome primary tint (per DESIGN.md "Tabbed Navigation"), not by a
/// background fill — sharper, more terminal-feel than the previous pill
/// treatment.
private struct TabPillView: View {
    let title: String
    let isActive: Bool
    let onSelect: () -> Void
    let onClose: () -> Void
    @Environment(\.chromeTheme) private var theme
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "terminal")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isActive ? theme.primary : theme.onSurfaceVariant)

            Button(action: onSelect) {
                Text(title)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .tracking(0.4)
                    .foregroundStyle(isActive ? theme.onSurface : theme.onSurfaceVariant)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(TabBarA11y.select(title))

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .frame(width: 14, height: 14)
                    .opacity(isActive || isHovering ? 1 : 0)
            }
            .buttonStyle(.plain)
            .help("Close Tab (⌘W)")
            .accessibilityLabel(TabBarA11y.close(title))
        }
        .padding(.horizontal, 16)
        .frame(height: 40)
        .background(
            isActive ? theme.background : Color.clear
        )
        .overlay(alignment: .bottom) {
            // 2pt sharp-edged active indicator per DESIGN.md.
            Rectangle()
                .fill(isActive ? theme.primary : Color.clear)
                .frame(height: 2)
        }
        .overlay(alignment: .trailing) {
            // 1pt divider on the right of each tab.
            Rectangle()
                .fill(theme.outlineVariant)
                .frame(width: 1)
        }
        .onHover { isHovering = $0 }
    }
}
