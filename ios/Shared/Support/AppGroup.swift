import Foundation

/// Storage shared by the iOS app, its widget extension, and the watch app and
/// widget. The saved station list and the per-station departure cache live in
/// the App Group container so a station added in the app is immediately
/// available to the widgets that suggest it.
public enum AppGroup {
    /// Declared in every target's entitlements (`project.yml`).
    public static let identifier = "group.com.islandsanctuary.NextDepart"

    /// Defaults backed by the App Group container. Falls back to standard
    /// defaults when the container is unavailable (unit tests, or a build
    /// without the entitlement) so the app still works, just without sharing.
    public static func sharedDefaults() -> UserDefaults {
        UserDefaults(suiteName: identifier) ?? .standard
    }
}
