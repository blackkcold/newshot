import CoreGraphics
import SharedKit
import Testing

@testable import CaptureCore

/// The plan is the single place that decides which renderer can honor the current look. These
/// tests pin the two ways that decision can go wrong: offering the system material when it would
/// silently ignore Frost, and losing the custom engine's shadow on the way.
struct ScreenshotShelfSurfacePlanTests {
    @Test func menuBarUsesItsOwnEngineAndNeverCastsAShadow() {
        let plan = ScreenshotShelfSurfacePlan.make(
            style: .menuBar,
            material: .auto,
            blurRadius: 16,
            shadow: .expanded,
            requestedEngine: .auto,
            systemGlassAvailable: true
        )
        #expect(plan.engine == .menuBar)
        #expect(plan.shadow == .none)
    }

    @Test func automaticGlassUsesSystemOnlyWhenItCanHonorTheLook() {
        #expect(
            plan(style: .glass, material: .auto, blur: 16, available: true).engine == .system
        )
        #expect(
            plan(style: .glass, material: .clear, blur: 16, available: true).engine == .system
        )
        #expect(
            plan(style: .glass, material: .solid, blur: 16, available: true).engine == .custom
        )
        #expect(
            plan(style: .glass, material: .auto, blur: 20, available: true).engine == .custom
        )
        #expect(
            plan(style: .glass, material: .auto, blur: 16, available: false).engine == .custom
        )
    }

    @Test func legacyLiquidGlassFollowsTheSameEngineRuleAsGlass() {
        #expect(
            plan(style: .liquidGlass, material: .auto, blur: 16, available: true).engine == .system
        )
        #expect(
            plan(style: .liquidGlass, material: .auto, blur: 20, available: true).engine == .custom
        )
        #expect(
            plan(style: .liquidGlass, material: .auto, blur: 16, available: false).engine == .custom
        )
    }

    @Test func customEngineKeepsTheShadowAndTheBlur() {
        let plan = ScreenshotShelfSurfacePlan.make(
            style: .glass,
            material: .auto,
            blurRadius: 24,
            shadow: .collapsed,
            requestedEngine: .custom,
            systemGlassAvailable: true
        )
        #expect(plan.engine == .custom)
        #expect(plan.blurRadius == 24)
        #expect(plan.shadow == .collapsed)
    }

    private func plan(
        style: ScreenshotShelfSurfaceStyle,
        material: ScreenshotShelfMaterial,
        blur: CGFloat,
        available: Bool
    ) -> ScreenshotShelfSurfacePlan {
        ScreenshotShelfSurfacePlan.make(
            style: style,
            material: material,
            blurRadius: blur,
            shadow: .expanded,
            requestedEngine: .auto,
            systemGlassAvailable: available
        )
    }
}
