import Foundation

/// Accessibility labels for the tab bar. Centralised so a unit test can pin
/// the strings (cr-23) and so a future localisation pass has a single touch
/// point. Reading these labels via VoiceOver:
///
/// - "New tab"
/// - "Select tab <title>"
/// - "Close <title>"
enum TabBarA11y {
    static func select(_ title: String) -> String { "Select tab \(title)" }
    static func close(_ title: String) -> String { "Close \(title)" }
    static let newTab = "New tab"
}
