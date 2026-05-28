import SwiftUI

/// Bottom-right status pill rendered as an overlay on `MainHost`. Phase 0:
/// static "SYSTEM READY" indicator with a green dot. Future iterations can
/// hook this into PTY health probes / theme apply status.
struct StatusPillView: View {
    @Environment(\.chromeTheme) private var theme

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(theme.success)
                .frame(width: 8, height: 8)
            Text("SYSTEM READY")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .tracking(0.6) // ~0.05em letter-spacing per DESIGN.md label-sm
                .foregroundStyle(theme.onSurfaceVariant)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(theme.surfaceContainer)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(theme.outlineVariant, lineWidth: 1)
        )
    }
}
