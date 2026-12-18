import Foundation

/// Generic app lifecycle events published by the public core.
///
/// The free build only emits notifications; an optionally linked extension may
/// observe them to refresh its own state without importing or modifying the app
/// delegate. The public release contains no private identifiers or handlers.
public enum PlusAppEvents {
    /// Posted after the application finishes launching.
    public static let didFinishLaunching = Notification.Name(
        "com.snapglass.plus.didFinishLaunching"
    )
    /// Posted when the application becomes active (foreground/return from other apps).
    public static let didBecomeActive = Notification.Name(
        "com.snapglass.plus.didBecomeActive"
    )
    /// Posted when macOS hands an opened URL to the app.
    public static let didOpenURL = Notification.Name(
        "com.snapglass.plus.didOpenURL"
    )
    /// User-info key carrying the opened `URL` on ``didOpenURL``.
    public static let urlKey = "url"
}
