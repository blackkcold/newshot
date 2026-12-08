/// What a surface backend can do without changing its visual contract.
///
/// The flags are deliberately narrow: a backend either supports live hosting, offscreen export,
/// or both; it either needs a real window or a wallpaper snapshot, or neither. The Settings
/// preview and the showcase exporter read these flags instead of guessing whether a style can be
/// reproduced offscreen.
public struct SurfaceCapabilities: OptionSet, Sendable, Hashable {
    /// The raw option bits.
    public let rawValue: Int

    /// Creates a capability set from raw option bits.
    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// The backend can host a live `NSView`.
    public static let live = SurfaceCapabilities(rawValue: 1 << 0)
    /// The backend can render a `CGImage` for the Settings preview or the showcase exporter.
    public static let offscreen = SurfaceCapabilities(rawValue: 1 << 1)
    /// The backend needs a real window to resolve its backdrop.
    public static let requiresWindow = SurfaceCapabilities(rawValue: 1 << 2)
    /// The backend consumes a `ShelfWallpaperSnapshot`.
    public static let requiresWallpaperSnapshot = SurfaceCapabilities(rawValue: 1 << 3)
    /// The backend can honour the system's Reduce Transparency setting.
    public static let supportsReducedTransparency = SurfaceCapabilities(rawValue: 1 << 4)
    /// The backend is the system Liquid Glass on macOS 26 and later.
    public static let supportsLiquidGlass = SurfaceCapabilities(rawValue: 1 << 5)
}
