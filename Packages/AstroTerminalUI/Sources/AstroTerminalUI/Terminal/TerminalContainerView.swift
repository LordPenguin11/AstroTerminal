import SwiftUI
import AstroCore

/// SwiftUI wrapper around a single tab's `TerminalSurfaceView`.
///
/// Provides 16pt padding on all sides (DESIGN.md "Layout & Spacing": "Use md
/// (16px) for standard padding within cards and terminal views"). Paired with
/// `TerminalSurfaceView.hideEmbeddedScroller(in:)` so the padding doesn't
/// read as offset asymmetry vs. SwiftTerm's built-in scroll bar.
///
/// The padding band has **no** background of its own — `MainHost` owns the
/// current terminal-theme background and the container lets it show through.
/// This ensures `/theme one-dark` shifts everything together with no visible
/// seam between the terminal buffer and the chrome margin.
///
/// Future UI seam: when a side panel, status strip, or mini-map is added
/// later, it lives in this container as a sibling of the terminal surface.
struct TerminalContainerView: View {
    let environment: AppEnvironment
    let tabId: UUID

    var body: some View {
        TerminalSurfaceView(environment: environment, tabId: tabId)
            .padding(16)
    }
}
