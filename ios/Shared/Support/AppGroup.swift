import Foundation

/// Storage shared by an app and its widget extensions through the App Group.
///
/// On iOS the app and its widget extension share one container; on watchOS the
/// watch app and its widget extension share a separate container. Phone and
/// watch do not sync through this group, so watch widgets fall back to their
/// own local entity cache for suggestions.
public enum AppGroup {
    /// Declared in every target's entitlements (`project.yml`).
    public static let identifier = "group.com.islandsanctuary.NextDepart"

    /// True when the current process can actually reach the group container.
    /// `UserDefaults(suiteName:)` alone is not a reliable check: it can return
    /// a non-shared suite when the entitlement is missing.
    private static let containerURL = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: identifier
    )

    /// Defaults backed by the App Group container. Falls back to standard
    /// defaults when the container is unavailable (unit tests, or a build
    /// without the entitlement) so the app still works, just without sharing.
    public static func sharedDefaults() -> UserDefaults {
        guard containerURL != nil,
              let defaults = UserDefaults(suiteName: identifier) else {
            return .standard
        }
        return defaults
    }
}
