import CoreGraphics
import Foundation
import Testing

@testable import SharedKit

/// Pins the geometry contract the App-side model and controller rely on.
///
/// These tests describe the *rules* (slot order, dead zone, outer activation
/// radius, nearest angle, clamping), not a second copy of the trigonometry.
struct FogMenuLayoutTests {
    private let style = FogMenuVisualStyle.standard

    private var center: CGPoint {
        CGPoint(x: style.panelDiameter / 2, y: style.panelDiameter / 2)
    }

    /// One slot per visible action, 4 through 8, is the supported range.
    @Test(arguments: 4...8)
    func slotsCoverEveryVisibleCount(_ count: Int) {
        let slots = FogMenuLayout.slots(count: count, style: style)

        #expect(slots.count == count)
        #expect(slots.map(\.index) == Array(0..<count))
        #expect(Set(slots.map(\.index)).count == count)

        for slot in slots {
            // The slot sits on the ring, and its hit frame is centered on it.
            let deltaX = Double(slot.center.x - center.x)
            let deltaY = Double(slot.center.y - center.y)
            let distance = (deltaX * deltaX + deltaY * deltaY).squareRoot()
            #expect(abs(distance - Double(style.ringRadius)) < 0.000_001)
            #expect(abs(slot.frame.midX - slot.center.x) < 0.000_001)
            #expect(abs(slot.frame.midY - slot.center.y) < 0.000_001)
            #expect(slot.frame.width == style.hitSize)
            #expect(slot.frame.height == style.hitSize)
        }

        // Slot 0 is at the top (panel-local y grows downwards) and indices
        // increase clockwise, so slot `i` has a larger angle than slot `i - 1`.
        #expect(abs(slots[0].center.x - center.x) < 0.000_001)
        #expect(slots[0].center.y < center.y)
        for index in 1..<slots.count {
            #expect(slots[index].angle > slots[index - 1].angle)
        }
    }

    /// Aiming at the exact center of a slot must highlight that same slot.
    @Test(arguments: 4...8)
    func slotCenterHighlightsItsOwnSlot(_ count: Int) {
        let slots = FogMenuLayout.slots(count: count, style: style)

        for slot in slots {
            let highlighted = FogMenuLayout.highlightedIndex(
                at: slot.center,
                center: center,
                count: count,
                style: style
            )
            #expect(highlighted == slot.index)
        }
    }

    /// Inside the dead zone nothing is selected, including the exact center.
    @Test func deadZoneSelectsNothing() {
        let pointingUp = CGPoint(x: center.x, y: center.y - style.deadZoneRadius * 0.5)

        #expect(
            FogMenuLayout.highlightedIndex(
                at: center, center: center, count: 8, style: style) == nil)
        #expect(
            FogMenuLayout.highlightedIndex(
                at: pointingUp, center: center, count: 8, style: style) == nil)

        // The documented boundary is inclusive: `distance >= deadZoneRadius`.
        let onBoundary = CGPoint(x: center.x, y: center.y - style.deadZoneRadius)
        #expect(
            FogMenuLayout.highlightedIndex(
                at: onBoundary, center: center, count: 8, style: style) == 0)
    }

    /// Beyond the outer activation radius nothing is selected.
    @Test func outerRadiusIsTheOuterBoundary() {
        func highlighted(radius: CGFloat) -> Int? {
            FogMenuLayout.highlightedIndex(
                at: CGPoint(x: center.x, y: center.y - radius),
                center: center,
                count: 8,
                style: style
            )
        }

        #expect(highlighted(radius: style.outerActivationRadius - 0.5) == 0)
        #expect(highlighted(radius: style.outerActivationRadius) == 0)
        #expect(highlighted(radius: style.outerActivationRadius + 0.5) == nil)
    }

    /// Cardinal directions map exactly to the four- and eight-slot rings.
    @Test func cardinalDirectionsMapExactlyForFourAndEightSlots() {
        let expectedFour: [FogMenuDirection: Int] = [
            .upward: 0, .right: 1, .down: 2, .left: 3,
        ]
        let expectedEight: [FogMenuDirection: Int] = [
            .upward: 0, .right: 2, .down: 4, .left: 6,
        ]

        for direction in FogMenuDirection.allCases {
            #expect(FogMenuLayout.directionIndex(for: direction, count: 4) == expectedFour[direction])
            #expect(FogMenuLayout.directionIndex(for: direction, count: 8) == expectedEight[direction])
        }
    }

    /// With an odd/even count that does not divide the circle, a direction still
    /// lands on the nearest slot rather than an arbitrary one.
    @Test(arguments: 5...7)
    func directionPicksTheNearestSlotWhenTheCountDoesNotDivideTheCircle(_ count: Int) {
        let slots = FogMenuLayout.slots(count: count, style: style)

        for direction in FogMenuDirection.allCases {
            let target = targetAngle(for: direction)
            let index = FogMenuLayout.directionIndex(for: direction, count: count)
            #expect(slots.indices.contains(index))

            let chosen = angularDistance(slots[index].angle, target)
            let best = slots.map { angularDistance($0.angle, target) }.min() ?? .infinity
            let step = 2 * CGFloat.pi / CGFloat(count)
            #expect(chosen <= best + 0.000_001)
            #expect(chosen <= step / 2 + 0.000_001)
        }
    }

    /// A point between two slots highlights one of the two nearest slots — the
    /// menu has no sector boundaries.
    @Test func halfWayPointStaysWithOneOfTheTwoNearestSlots() {
        let radius = (style.deadZoneRadius + style.outerActivationRadius) / 2
        let angle = Double.pi / 4  // exactly between "up" and "right" on a 4-ring
        let offsetX = CGFloat(cos(angle)) * radius
        let offsetY = CGFloat(sin(angle)) * radius
        let point = CGPoint(x: center.x + offsetX, y: center.y + offsetY)

        let highlighted = FogMenuLayout.highlightedIndex(
            at: point,
            center: center,
            count: 4,
            style: style
        )
        #expect(highlighted == 1 || highlighted == 2)
    }

    /// Tab/arrow stepping wraps in both directions.
    @Test func nextIndexWrapsBothWays() {
        #expect(FogMenuLayout.nextIndex(from: nil, delta: 1, count: 8) == 0)
        #expect(FogMenuLayout.nextIndex(from: nil, delta: -1, count: 8) == 7)
        #expect(FogMenuLayout.nextIndex(from: 7, delta: 1, count: 8) == 0)
        #expect(FogMenuLayout.nextIndex(from: 0, delta: -1, count: 8) == 7)
        #expect(FogMenuLayout.nextIndex(from: 3, delta: -19, count: 8) == 0)
        #expect(FogMenuLayout.nextIndex(from: 0, delta: 19, count: 8) == 3)
        #expect(FogMenuLayout.nextIndex(from: 2, delta: 1, count: 0) == 0)
    }

    /// Invalid input never produces a highlight or crashes.
    @Test func invalidGeometryReturnsNoHighlight() {
        #expect(
            FogMenuLayout.highlightedIndex(
                at: CGPoint(x: CGFloat.nan, y: 0),
                center: center,
                count: 8,
                style: style
            ) == nil)
        #expect(
            FogMenuLayout.highlightedIndex(
                at: CGPoint(x: 0, y: CGFloat.infinity),
                center: center,
                count: 8,
                style: style
            ) == nil)
        #expect(
            FogMenuLayout.highlightedIndex(
                at: center, center: center, count: 0, style: style) == nil)
        #expect(FogMenuLayout.slots(count: 0, style: style).isEmpty)
        #expect(FogMenuLayout.angles(count: 0).isEmpty)
    }

    /// A roomy display keeps the requested center untouched.
    @Test func clampedOriginKeepsAPanelThatAlreadyFits() {
        let origin = FogMenuLayout.clampedOrigin(
            preferredCenter: CGPoint(x: 960, y: 540),
            panelSize: CGSize(width: 460, height: 460),
            visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            margin: 12
        )

        #expect(origin == CGPoint(x: 730, y: 310))
    }

    /// Near an edge the panel keeps the margin on both sides of that axis.
    @Test func clampedOriginKeepsTheMarginAtEveryEdge() {
        let frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let size = CGSize(width: 460, height: 460)

        let bottomLeft = FogMenuLayout.clampedOrigin(
            preferredCenter: CGPoint(x: 5, y: 5),
            panelSize: size,
            visibleFrame: frame,
            margin: 12
        )
        #expect(bottomLeft == CGPoint(x: 12, y: 12))

        let topRight = FogMenuLayout.clampedOrigin(
            preferredCenter: CGPoint(x: 1919, y: 1079),
            panelSize: size,
            visibleFrame: frame,
            margin: 12
        )
        #expect(topRight == CGPoint(x: 1448, y: 608))
    }

    /// A panel larger than the display is centered, allowing equal overflow.
    @Test func clampedOriginCentersAPanelThatCannotFit() {
        let frame = CGRect(x: 0, y: 0, width: 300, height: 300)
        let size = CGSize(width: 460, height: 460)

        let origin = FogMenuLayout.clampedOrigin(
            preferredCenter: CGPoint(x: 0, y: 0),
            panelSize: size,
            visibleFrame: frame,
            margin: 12
        )

        #expect(abs(origin.x + size.width / 2 - frame.midX) < 0.000_001)
        #expect(abs(origin.y + size.height / 2 - frame.midY) < 0.000_001)
    }

    /// A display to the left of the main one uses negative screen coordinates;
    /// clamping must work in that space instead of assuming an origin at zero.
    @Test func clampedOriginHandlesNegativeCoordinatesAndTheSeam() {
        let leftDisplay = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let size = CGSize(width: 460, height: 460)

        let inside = FogMenuLayout.clampedOrigin(
            preferredCenter: CGPoint(x: -1000, y: 500),
            panelSize: size,
            visibleFrame: leftDisplay,
            margin: 12
        )
        #expect(inside == CGPoint(x: -1230, y: 270))

        // Pointer on the seam (x == 0) while the menu is placed on the left
        // display: the panel must stay fully on that display.
        let atSeam = FogMenuLayout.clampedOrigin(
            preferredCenter: CGPoint(x: 0, y: 500),
            panelSize: size,
            visibleFrame: leftDisplay,
            margin: 12
        )
        #expect(atSeam.x >= leftDisplay.minX + 12)
        #expect(atSeam.x + size.width <= leftDisplay.maxX - 12)
    }

    /// Invalid numbers fall back to `.zero` instead of producing NaN windows.
    @Test func clampedOriginRejectsInvalidInput() {
        let frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        #expect(
            FogMenuLayout.clampedOrigin(
                preferredCenter: CGPoint(x: CGFloat.nan, y: 0),
                panelSize: CGSize(width: 460, height: 460),
                visibleFrame: frame,
                margin: 12
            ) == .zero)
        #expect(
            FogMenuLayout.clampedOrigin(
                preferredCenter: .zero,
                panelSize: CGSize(width: 0, height: 460),
                visibleFrame: frame,
                margin: 12
            ) == .zero)
        #expect(
            FogMenuLayout.clampedOrigin(
                preferredCenter: .zero,
                panelSize: CGSize(width: 460, height: 460),
                visibleFrame: .zero,
                margin: 12
            ) == .zero)
        #expect(
            FogMenuLayout.clampedOrigin(
                preferredCenter: .zero,
                panelSize: CGSize(width: 460, height: 460),
                visibleFrame: frame,
                margin: CGFloat.infinity
            ) == .zero)
    }

    // MARK: - Helpers

    private func targetAngle(for direction: FogMenuDirection) -> CGFloat {
        switch direction {
        case .upward: -CGFloat.pi / 2
        case .right: 0
        case .down: CGFloat.pi / 2
        case .left: CGFloat.pi
        }
    }

    private func angularDistance(_ lhs: CGFloat, _ rhs: CGFloat) -> CGFloat {
        let full = 2 * CGFloat.pi
        var difference = (lhs - rhs).truncatingRemainder(dividingBy: full)
        if difference < 0 { difference += full }
        return min(difference, full - difference)
    }
}
