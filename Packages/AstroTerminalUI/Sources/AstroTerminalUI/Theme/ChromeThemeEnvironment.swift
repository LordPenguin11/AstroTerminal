import SwiftUI

/// SwiftUI environment key for `ChromeTheme`.
///
/// Views consume the active theme via `@Environment(\.chromeTheme)`. The default
/// is `.terminalCore`, so any subview rendered without an explicit injection still
/// renders against the design system.
private struct ChromeThemeKey: EnvironmentKey {
    static let defaultValue: ChromeTheme = .terminalCore
}

public extension EnvironmentValues {
    var chromeTheme: ChromeTheme {
        get { self[ChromeThemeKey.self] }
        set { self[ChromeThemeKey.self] = newValue }
    }
}
