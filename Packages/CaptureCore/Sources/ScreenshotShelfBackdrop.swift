import SharedKit

/// Where a tongue surface takes its backdrop pixels from.
public enum ScreenshotShelfBackdrop: Equatable, Sendable {
    /// The window server samples the desktop behind the shelf; app windows can show through.
    case desktop
    /// The material samples content inside the shelf window. The Menu Bar surface puts only the
    /// wallpaper slice there, so app windows can never enter the material.
    case window
}

extension ScreenshotShelfBackdrop {
    /// Resolves the backdrop for a surface style.
    ///
    /// `menuBar` is legacy/reserved: the Menu Bar surface is rendered by SurfaceKit's Core Image
    /// backend and never reaches this resolver. The case remains only so the function is total
    /// over the style enum. The clear glass keeps the window-server backdrop so it remains real
    /// vibrancy; Liquid Glass does not use an effect view at all.
    ///
    /// - Parameters:
    ///   - surfaceStyle: The configured tongue surface treatment.
    ///   - isShowcase: Whether an offscreen showcase host is rendering the shelf. Showcase hosts
    ///     have no desktop behind them, so every effect view samples the in-window stand-in.
    /// - Returns: The backdrop the effect view must use.
    public static func resolve(
        surfaceStyle: ScreenshotShelfSurfaceStyle,
        isShowcase: Bool
    ) -> Self {
        if isShowcase { return .window }
        // Unreachable for `.menuBar`; kept total for the enum and for the glass adapter.
        return surfaceStyle == .menuBar ? .window : .desktop
    }
}
