import CoreGraphics
import Foundation
import Testing

@testable import SharedKit

/// Pins the small-screen floors and the accessibility effect policy added in P2.
///
/// The visual result itself (fog, contrast, material) needs a human, but the
/// numeric contract is testable: floors hold, durations scale with motion
/// settings only, and the capture-safety settle delay survives every switch.
struct FogMenuVisualStyleTests {
    private let style = FogMenuVisualStyle.standard

    // MARK: - Product tokens

    /// The product style satisfies the invariants the layout depends on.
    @Test func standardStyleIsCoherent() {
        let validated = style.validated()

        #expect(validated == style)
        #expect(style.surfaceFadeStart < style.surfaceFadeEnd)
        #expect(style.surfaceFadeEnd <= 1)
        #expect(style.hitSize > style.itemSize)
        #expect(style.ringRadius > style.deadZoneRadius)
        #expect(style.outerActivationRadius > style.ringRadius + style.itemSize / 2)
        #expect(style.unavailableOpacity < style.dimOpacity)
        #expect(style.dimOpacity < style.restOpacity)
        #expect(style.restOpacity < 1)
        #expect(style.labelMaxWidth > 0)
        #expect(style.settleDelay > 0)
    }

    // MARK: - Fitted geometry

    /// A roomy display leaves the style untouched.
    @Test func fittedLeavesARoomyDisplayAlone() {
        let fitted = style.fitted(
            in: CGRect(x: 0, y: 0, width: 1440, height: 900),
            margin: 12
        )

        #expect(fitted == style)
    }

    /// Adjacent hit areas never overlap, and the center label never reaches
    /// under the icons, at every supported action count.
    @Test func ringKeepsHitAreasAndLabelApart() {
        for count in 4...8 {
            let chord = 2 * Double(style.ringRadius) * sin(Double.pi / Double(count))
            #expect(chord > Double(style.hitSize))
        }
        #expect(Double(style.labelMaxWidth) / 2 < Double(style.ringRadius - style.itemSize / 2))
    }

    /// Every size preset keeps the same layout invariants as the standard one.
    @Test func sizePresetsKeepTheLayoutInvariants() {
        for size in FogMenuSize.allCases {
            let scaled = style.scaled(by: size.scale)

            // A missed token would be repaired by `validated()`, so compare
            // before validating; this is the assertion that catches it.
            #expect(scaled == scaled.validated())
            #expect(scaled.hitSize > scaled.itemSize)
            #expect(scaled.ringRadius > scaled.deadZoneRadius)
            #expect(scaled.outerActivationRadius > scaled.ringRadius + scaled.itemSize / 2)
            #expect(scaled.labelMaxWidth / 2 < scaled.ringRadius - scaled.itemSize / 2)
            for count in 4...8 {
                let chord = 2 * Double(scaled.ringRadius) * sin(Double.pi / Double(count))
                #expect(chord > Double(scaled.hitSize))
            }
        }
    }

    /// The presets map to the documented panel diameters and only scale
    /// geometry; the center label keeps its product font size.
    @Test func sizePresetsScaleGeometryOnly() {
        #expect(approximatelyEqual(style.scaled(by: FogMenuSize.compact.scale).panelDiameter, 315))
        #expect(approximatelyEqual(style.scaled(by: FogMenuSize.standard.scale).panelDiameter, 420))
        #expect(approximatelyEqual(style.scaled(by: FogMenuSize.large.scale).panelDiameter, 436.8))

        let scaled = style.scaled(by: FogMenuSize.large.scale)
        #expect(scaled.labelFontSize == style.labelFontSize)
        #expect(scaled.surfaceFadeStart == style.surfaceFadeStart)
        #expect(scaled.surfaceFadeEnd == style.surfaceFadeEnd)
        #expect(scaled.highlightScale == style.highlightScale)
        #expect(scaled.restOpacity == style.restOpacity)
        #expect(scaled.dimOpacity == style.dimOpacity)
        #expect(scaled.unavailableOpacity == style.unavailableOpacity)
        #expect(scaled.openDuration == style.openDuration)
        #expect(scaled.closeDuration == style.closeDuration)
        #expect(scaled.hoverDuration == style.hoverDuration)
        #expect(scaled.settleDelay == style.settleDelay)
    }

    /// A damaged scale is ignored instead of producing NaN geometry.
    @Test func scaledRejectsInvalidInput() {
        #expect(style.scaled(by: 0) == style)
        #expect(style.scaled(by: -1) == style)
        #expect(style.scaled(by: CGFloat.nan) == style)
        #expect(style.scaled(by: .infinity) == style)
    }

    /// The largest preset still honours the small-screen floors when fitted.
    @Test func fittedAfterALargePresetHonoursTheFloors() {
        let scaled = style.scaled(by: FogMenuSize.large.scale)
        let fitted = scaled.fitted(in: CGRect(x: 0, y: 0, width: 500, height: 360), margin: 12)

        #expect(fitted.panelDiameter < scaled.panelDiameter)
        #expect(fitted.hitSize >= FogMenuVisualStyle.minimumHitSize)
        #expect(fitted.iconPointSize >= FogMenuVisualStyle.minimumIconPointSize)
        #expect(fitted.labelFontSize >= FogMenuVisualStyle.minimumLabelFontSize)
    }

    /// A mid-sized display scales the ring but never below the per-dimension
    /// floors; perceptual values (durations, fade, opacities) never scale.
    @Test func fittedAppliesTheDocumentedFloorsOnASmallDisplay() {
        let frame = CGRect(x: 0, y: 0, width: 500, height: 360)
        let margin: CGFloat = 12
        let fitted = style.fitted(in: frame, margin: margin)

        let usable = min(frame.width, frame.height) - 2 * margin
        let scale = usable / style.panelDiameter

        #expect(scale < 1)
        #expect(approximatelyEqual(fitted.panelDiameter, style.panelDiameter * scale))
        #expect(approximatelyEqual(fitted.ringRadius, style.ringRadius * scale))
        #expect(fitted.hitSize >= FogMenuVisualStyle.minimumHitSize)
        #expect(fitted.iconPointSize >= FogMenuVisualStyle.minimumIconPointSize)
        #expect(fitted.labelFontSize >= FogMenuVisualStyle.minimumLabelFontSize)

        // In this size the label floor is the one that actually engages.
        #expect(approximatelyEqual(fitted.labelFontSize, FogMenuVisualStyle.minimumLabelFontSize))

        // Perceptual values are unchanged.
        #expect(fitted.surfaceFadeStart == style.surfaceFadeStart)
        #expect(fitted.surfaceFadeEnd == style.surfaceFadeEnd)
        #expect(fitted.highlightScale == style.highlightScale)
        #expect(fitted.restOpacity == style.restOpacity)
        #expect(fitted.dimOpacity == style.dimOpacity)
        #expect(fitted.unavailableOpacity == style.unavailableOpacity)
        #expect(fitted.openDuration == style.openDuration)
        #expect(fitted.closeDuration == style.closeDuration)
        #expect(fitted.hoverDuration == style.hoverDuration)
        #expect(fitted.settleDelay == style.settleDelay)
    }

    /// Even on a display smaller than the minimum scale, the three hard floors
    /// hold and the panel just overflows (placement then centers it).
    @Test func fittedHonoursTheFloorsBelowTheMinimumScale() {
        let fitted = style.fitted(
            in: CGRect(x: 0, y: 0, width: 200, height: 200),
            margin: 12
        )

        #expect(approximatelyEqual(fitted.panelDiameter, style.panelDiameter * 0.72))
        #expect(fitted.hitSize >= FogMenuVisualStyle.minimumHitSize)
        #expect(fitted.iconPointSize >= FogMenuVisualStyle.minimumIconPointSize)
        #expect(approximatelyEqual(fitted.labelFontSize, FogMenuVisualStyle.minimumLabelFontSize))
        #expect(fitted.settleDelay == style.settleDelay)
    }

    /// Invalid frames or margins return the receiver instead of NaN geometry.
    @Test func fittedRejectsInvalidInput() {
        #expect(style.fitted(in: .zero, margin: 12) == style)
        #expect(style.fitted(in: CGRect(x: 0, y: 0, width: 100, height: 100), margin: -1) == style)
        #expect(style.fitted(in: CGRect(x: 0, y: 0, width: CGFloat.nan, height: 100), margin: 12) == style)
        #expect(
            FogMenuVisualStyle(panelDiameter: 0).fitted(
                in: CGRect(x: 0, y: 0, width: 500, height: 500), margin: 12)
                == FogMenuVisualStyle(panelDiameter: 0))
    }

    // MARK: - Validation

    /// Out-of-range and non-finite values are repaired, not propagated.
    @Test func validatedClampsOpacitiesAndFadeWindow() {
        var custom = style
        custom.restOpacity = 2
        custom.dimOpacity = -1
        custom.unavailableOpacity = Double.nan
        custom.surfaceFadeStart = 0.9
        custom.surfaceFadeEnd = 0.5
        custom.highlightScale = 0
        custom.outerActivationRadius = 1

        let validated = custom.validated()

        #expect(validated.restOpacity == 1)
        #expect(validated.dimOpacity == 0)
        #expect(validated.unavailableOpacity == FogMenuVisualStyle.standard.unavailableOpacity)
        #expect(validated.surfaceFadeStart < validated.surfaceFadeEnd)
        #expect(validated.surfaceFadeEnd <= 1)
        #expect(validated.highlightScale == FogMenuVisualStyle.standard.highlightScale)
        #expect(validated.outerActivationRadius > validated.ringRadius + validated.itemSize / 2)
    }

    /// A non-finite opacity falls back to the product value rather than a NaN.
    @Test func validatedFallsBackForNonFiniteOpacity() {
        var custom = style
        custom.dimOpacity = Double.infinity

        #expect(
            custom.validated().dimOpacity
                == FogMenuVisualStyle.standard.dimOpacity)
    }

    // MARK: - Effect policy

    /// The baseline keeps the style's timings and the translucent surface.
    @Test func resolveBaselineMatchesTheStyle() {
        let effects = FogMenuEffectPolicy.resolve(
            style: style,
            reduceMotion: false,
            reduceTransparency: false
        )

        #expect(effects.openDuration == style.openDuration)
        #expect(effects.closeDuration == style.closeDuration)
        #expect(effects.hoverDuration == style.hoverDuration)
        #expect(effects.highlightScale == style.highlightScale)
        #expect(effects.usesTranslucentSurface)
        #expect(!effects.isHighContrast)
        #expect(effects.settleDelay == style.settleDelay)
    }

    /// Reduced motion removes every animation but never the settle delay.
    @Test func reduceMotionZeroesAnimationAndKeepsSettle() {
        let effects = FogMenuEffectPolicy.resolve(
            style: style,
            reduceMotion: true,
            reduceTransparency: false
        )

        #expect(effects.openDuration == 0)
        #expect(effects.closeDuration == 0)
        #expect(effects.hoverDuration == 0)
        #expect(effects.highlightScale == 1)
        #expect(effects.usesTranslucentSurface)
        #expect(!effects.isHighContrast)
        #expect(effects.settleDelay == style.settleDelay)
    }

    /// Reduced transparency only swaps the material; timings are untouched.
    @Test func reduceTransparencyOnlyDisablesTheMaterial() {
        let effects = FogMenuEffectPolicy.resolve(
            style: style,
            reduceMotion: false,
            reduceTransparency: true
        )

        #expect(!effects.usesTranslucentSurface)
        #expect(effects.openDuration == style.openDuration)
        #expect(effects.highlightScale == style.highlightScale)
        #expect(effects.settleDelay == style.settleDelay)
    }

    /// Increased contrast is a marker for the views; it changes no timing.
    @Test func increaseContrastOnlyMarksThePresentation() {
        let effects = FogMenuEffectPolicy.resolve(
            style: style,
            reduceMotion: false,
            reduceTransparency: false,
            increaseContrast: true
        )

        #expect(effects.isHighContrast)
        #expect(effects.usesTranslucentSurface)
        #expect(effects.openDuration == style.openDuration)
        #expect(effects.closeDuration == style.closeDuration)
        #expect(effects.hoverDuration == style.hoverDuration)
        #expect(effects.highlightScale == style.highlightScale)
        #expect(effects.settleDelay == style.settleDelay)
    }

    /// Every switch at once still leaves the capture-safety delay intact.
    @Test func everySwitchCombinesWithoutDroppingSettle() {
        let custom = FogMenuVisualStyle(settleDelay: 0.07)
        let effects = FogMenuEffectPolicy.resolve(
            style: custom,
            reduceMotion: true,
            reduceTransparency: true,
            increaseContrast: true
        )

        #expect(effects.openDuration == 0)
        #expect(effects.closeDuration == 0)
        #expect(effects.hoverDuration == 0)
        #expect(effects.highlightScale == 1)
        #expect(!effects.usesTranslucentSurface)
        #expect(effects.isHighContrast)
        #expect(effects.settleDelay == 0.07)
    }

    // MARK: - Helpers

    private func approximatelyEqual(
        _ lhs: CGFloat,
        _ rhs: CGFloat,
        tolerance: CGFloat = 0.000_001
    ) -> Bool {
        abs(lhs - rhs) <= tolerance
    }
}
