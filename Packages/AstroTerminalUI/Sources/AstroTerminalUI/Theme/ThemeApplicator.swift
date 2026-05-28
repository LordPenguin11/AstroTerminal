import Foundation
import AstroCore

/// Subscribes to the EventBus for theme/config changes and forwards the
/// resolved `TerminalTheme` to a caller-supplied apply closure.
///
/// Why two event types:
/// - `ThemeChanged(name:)` — published by the `/theme <name>` command handler.
///   The applicator looks up the named theme via `BuiltInThemes.lookup` and
///   applies it. Unknown names are silently ignored (the `/theme` command
///   handler rejects them before publishing — see Task 16 cycle T8).
/// - `ConfigChanged(key:)` — published by `/config set <keyPath> <value>`.
///   The applicator only reacts when `key == "terminal.theme"`; for other
///   keys it's a no-op. The current theme name is read from `ConfigService`.
///
/// `@MainActor` because the apply closure ultimately calls into AppKit
/// (`SwiftTerm.TerminalView.installColors`, `nativeForegroundColor`, etc.).
/// The closure itself is `@MainActor async` so callers can safely capture
/// non-Sendable AppKit references (NSView, Coordinator). The applicator
/// already invokes `apply` from a `@MainActor`-isolated Task, so the
/// isolation matches.
@MainActor
public final class ThemeApplicator {

    public typealias Apply = @MainActor (TerminalTheme) async -> Void

    private let eventBus: EventBus
    private let config: ConfigService?
    private var themeChangedTask: Task<Void, Never>?
    private var configChangedTask: Task<Void, Never>?

    public init(eventBus: EventBus, config: ConfigService? = nil) {
        self.eventBus = eventBus
        self.config = config
    }

    /// Begin observing the bus. Subsequent `ThemeChanged` / `ConfigChanged`
    /// events trigger `apply` with the resolved theme.
    /// Calling `start` a second time replaces the previous apply closure
    /// (and cancels the previous subscription tasks).
    public func start(apply: @escaping Apply) async {
        stop()

        let themeStream = await eventBus.stream(of: ThemeChanged.self)
        themeChangedTask = Task { @MainActor [weak self] in
            for await event in themeStream {
                guard self != nil else { return }
                if let theme = BuiltInThemes.lookup(name: event.name) {
                    await apply(theme)
                }
            }
        }

        if let config {
            let configStream = await eventBus.stream(of: ConfigChanged.self)
            configChangedTask = Task { @MainActor [weak self] in
                for await event in configStream {
                    guard self != nil else { return }
                    guard event.key == "terminal.theme" else { continue }
                    let snapshot = await config.get(keyPath: "terminal.theme")
                    if let name = snapshot, let theme = BuiltInThemes.lookup(name: name) {
                        await apply(theme)
                    }
                }
            }
        }
    }

    /// Cancel observation. Tests + lifecycle.
    public func stop() {
        themeChangedTask?.cancel()
        themeChangedTask = nil
        configChangedTask?.cancel()
        configChangedTask = nil
    }

    deinit {
        themeChangedTask?.cancel()
        configChangedTask?.cancel()
    }
}
