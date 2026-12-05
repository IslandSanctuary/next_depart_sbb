import AppIntents
import Foundation

/// Namespace for the data layer shared by the apps and widget extensions.
public enum SharedKit {
    /// Version of the shared layer, used by the scaffold's smoke test.
    public static let version = "0.1.0"
}

/// Re-exports the App Intents defined in this framework. App Intents metadata
/// is extracted per app or extension target, so every target that needs the
/// widget configuration intent must include this package from its own
/// `AppIntentsPackage` declaration.
public struct SharedKitAppIntentsPackage: AppIntentsPackage {}
