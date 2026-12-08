import AppKit
import CaptureCore
import Foundation
import SharedKit

/// Pure shelf-layout scenario: builds the frames the production shelf would use and asserts them.
///
/// Nothing is shown and nothing is captured. The run reads only the scenario's screen frame, so it
/// is deterministic, needs no capture permission, and can never disturb the user's desktop. It uses
/// the shipping composer and the shipping `containsShelfPoint` hit test, so a regression in either
/// is visible here without a window.
extension AgentRunner {
    /// Builds the shelf layout described by `scenario` and finishes with a geometry report.
    ///
    /// - Parameter scenario: The loaded scenario; its `shelf` spec drives the whole run.
    func runShelfLayout(scenario: AgentScenario) async {
        guard let spec = scenario.shelf,
            let anchor = spec.resolvedAnchor,
            let mode = spec.resolvedMode
        else {
            // Validation already rejected unusable specs, so this is a harness bug, not user input.
            errors.append("shelf: scenario has no usable shelf spec")
            await finish(sessionResult: nil, artifacts: [])
            return
        }

        record("shelfLayoutStart")
        let composition = AgentShelfProbe.composition(spec: spec, anchor: anchor, mode: mode)
        record("shelfLayoutBuilt")
        var report = AgentShelfProbe.report(
            spec: spec,
            anchor: anchor,
            mode: mode,
            composition: composition
        )
        record("shelfLayoutMeasured")
        if let reopen = spec.reopen {
            let result = AgentShelfReopenProbe.run(startMode: mode, timings: reopen)
            report.modeHistory = result.history
            report.checks.append(contentsOf: result.checks)
            record("shelfReopenMeasured")
        }
        if let sets = spec.cardRows {
            let measured = AgentShelfProbe.cardRows(
                sets: sets,
                spec: spec,
                anchor: anchor,
                mode: mode
            )
            report.cardRows = measured.rows
            report.checks.append(contentsOf: measured.checks)
            record("shelfCardRowsMeasured")
        }
        await finish(sessionResult: nil, artifacts: [], shelf: report)
    }

    /// Turns the shelf report's failed checks and samples into expectation failures.
    ///
    /// - Parameter report: The report whose `shelf` facts were just measured.
    /// - Returns: One message per failed invariant; empty when the layout is correct.
    static func shelfExpectationFailures(report: AgentReport) -> [String] {
        guard let shelf = report.shelf else {
            return ["expectation: shelf facts are missing"]
        }
        var failures: [String] = []
        for check in shelf.checks where !check.passed {
            failures.append(
                "expectation: shelf \(check.name) expected \(check.expected), got \(check.actual)"
            )
        }
        for sample in shelf.hitSamples where !sample.passed {
            failures.append(
                "expectation: shelf hit \(sample.name) at "
                    + "(\(AgentShelfProbe.text(sample.point.originX)), "
                    + "\(AgentShelfProbe.text(sample.point.originY))) "
                    + "expected \(sample.expected), got \(sample.actual)"
            )
        }
        return failures
    }
}

/// The card rows measured for one shelf scenario, with their invariant checks.
struct AgentShelfCardRowMeasurement {
    /// One row fact per card set that composed.
    var rows: [AgentShelfCardRow] = []
    /// Per-card containment and row-padding checks, in evaluation order.
    var checks: [AgentShelfCheck] = []
}

/// One hit sample before it is evaluated against the layout.
private struct AgentShelfHitSampleSeed {
    var name: String
    var point: CGPoint
    var expected: Bool
}

/// Builds one shelf composition and measures its geometry and hit test.
///
/// Every frame comes from `ScreenshotShelfComposer`, the same chain the app uses, and every hit
/// answer from `ScreenshotShelfLayout.containsShelfPoint`; only the screen frame is synthesized.
enum AgentShelfProbe {
    /// Slack allowed when comparing frames and sizes, in points.
    ///
    /// The top tongue's window sits two points above the real seam (the transparent cap), so
    /// seam checks compare the visible top rather than the window top. The half-point tolerance
    /// still catches a real off-by-one.
    static let frameTolerance: CGFloat = 0.5

    /// Slack allowed for the hit samples: none, so the samples test the drawn edge itself.
    ///
    /// Production hit testing widens the outline by 3 pt so a pointer resting just outside still
    /// counts. A corner sample must not inherit that slack, or the transparent corners this
    /// scenario exists to prove would report as hits.
    /// Production tolerance, not a private value: the corner assertions must prove what the
    /// panel's `hitTest` actually does, not a looser or stricter stand-in.
    static let hitTolerance = ScreenshotShelfLayout.hitTolerance

    /// Slack allowed when testing a card corner against the drawn glass outline.
    ///
    /// Half a point absorbs the Bézier's ≈0.006 pt radial error without forgiving a real overhang:
    /// the shipped bug put every card corner 4 pt outside the edge.
    static let cardShapeTolerance: CGFloat = 0.5

    /// Composes the shelf geometry the app would present for this scenario.
    ///
    /// - Parameters:
    ///   - spec: The scenario's shelf description; `screen` is already the usable frame.
    ///   - anchor: Parsed screen anchor.
    ///   - mode: Parsed expanded/collapsed mode.
    /// - Returns: The composed frames, or `.zero` when the geometry rejects the input.
    static func composition(
        spec: AgentShelfScenario,
        anchor: ScreenshotShelfAnchor,
        mode: ScreenshotShelfMode
    ) -> ScreenshotShelfComposition {
        let cardAspects = spec.cards.map { CGFloat($0.width) / CGFloat($0.height) }
        return ScreenshotShelfComposer.compose(
            cardAspects: cardAspects,
            cardHeight: CGFloat(spec.cardHeight),
            visibleFrame: spec.screen.rect,
            anchor: anchor,
            mode: mode,
            idleAppearance: spec.resolvedAppearance ?? .rail,
            seamBottom: spec.screen.rect.maxY
        ) ?? .zero
    }

    /// Builds the layout value the shelf view would render for this composition.
    ///
    /// - Parameters:
    ///   - composition: Frames produced by ``composition(spec:anchor:mode:)``.
    ///   - spec: The scenario's shelf description.
    ///   - anchor: Parsed screen anchor.
    ///   - mode: Parsed expanded/collapsed mode.
    /// - Returns: The layout the shelf would present, with its frame matching `mode`.
    static func layout(
        composition: ScreenshotShelfComposition,
        spec: AgentShelfScenario,
        anchor: ScreenshotShelfAnchor,
        mode: ScreenshotShelfMode
    ) -> ScreenshotShelfLayout {
        ScreenshotShelfLayout(
            composition: composition,
            cards: [],
            cardHeight: CGFloat(spec.cardHeight),
            imageOpacity: 1,
            locale: .current,
            anchor: anchor,
            mode: mode
        )
    }

    /// Measures the composition and evaluates every shelf invariant.
    ///
    /// - Parameters:
    ///   - spec: The scenario's shelf description.
    ///   - anchor: Parsed screen anchor.
    ///   - mode: Parsed expanded/collapsed mode.
    ///   - composition: Frames produced by ``composition(spec:anchor:mode:)``.
    /// - Returns: The report facts, including each check's outcome.
    static func report(
        spec: AgentShelfScenario,
        anchor: ScreenshotShelfAnchor,
        mode: ScreenshotShelfMode,
        composition: ScreenshotShelfComposition
    ) -> AgentReport.ShelfReport {
        let panel = composition.panelFrame
        let tongue = composition.tongueFrame
        let metrics = composition.metrics
        let appearance = composition.idleAppearance
        var report = AgentReport.ShelfReport(
            panelFrame: frameFacts(panel),
            tongueFrame: frameFacts(tongue),
            panelSize: AgentSize(width: Double(panel.width), height: Double(panel.height)),
            hitTolerance: Double(hitTolerance),
            checks: [],
            hitSamples: []
        )
        let screen = spec.screen.rect
        report.checks = [
            seamCheck(
                panel: panel,
                screen: screen,
                anchor: anchor,
                appearance: appearance,
                metrics: metrics
            ),
            containmentCheck(panel: panel, screen: screen, appearance: appearance, anchor: anchor),
            idleSizeCheck(handle: tongue, anchor: anchor, appearance: appearance),
            tongueCenterCheck(tongue: tongue, panel: panel, anchor: anchor),
        ]
        let layout = layout(
            composition: composition,
            spec: spec,
            anchor: anchor,
            mode: mode
        )
        report.hitSamples = hitSamples(layout: layout, tongue: tongue)
        return report
    }

    /// Renders a point coordinate for report messages.
    ///
    /// - Parameter value: The coordinate in points.
    /// - Returns: The value with one decimal, locale-independent.
    static func text(_ value: Double) -> String {
        String(format: "%.1f", value)
    }

    /// Measures named card rows against the glass they must stay inside.
    ///
    /// Every frame comes from the shipping `ScreenshotShelfLayout`: the glass from
    /// `metrics.glassRect`, the row from `cardOrigin`, so the check fails exactly when the drawn
    /// row and the drawn glass disagree.
    ///
    /// - Parameters:
    ///   - sets: Named card sets to lay out, each as its own row.
    ///   - spec: The scenario's shelf description.
    ///   - anchor: Parsed screen anchor.
    ///   - mode: Parsed expanded/collapsed mode.
    /// - Returns: One row fact per set, plus per-card containment and row-padding checks.
    static func cardRows(
        sets: [AgentShelfScenario.CardSet],
        spec: AgentShelfScenario,
        anchor: ScreenshotShelfAnchor,
        mode: ScreenshotShelfMode
    ) -> AgentShelfCardRowMeasurement {
        var measurement = AgentShelfCardRowMeasurement()
        for set in sets {
            let row = measureCardRow(set: set, spec: spec, anchor: anchor, mode: mode)
            measurement.rows.append(contentsOf: row.rows)
            measurement.checks.append(contentsOf: row.checks)
        }
        return measurement
    }

    /// Measures one named card set against the glass it must stay inside.
    ///
    /// - Parameters:
    ///   - set: The card set to lay out as its own row.
    ///   - spec: The scenario's shelf description.
    ///   - anchor: Parsed screen anchor.
    ///   - mode: Parsed expanded/collapsed mode.
    /// - Returns: The row fact (empty when composition failed) and its checks.
    private static func measureCardRow(
        set: AgentShelfScenario.CardSet,
        spec: AgentShelfScenario,
        anchor: ScreenshotShelfAnchor,
        mode: ScreenshotShelfMode
    ) -> AgentShelfCardRowMeasurement {
        let cardAspects = set.cards.map { CGFloat($0.width) / CGFloat($0.height) }
        guard
            let composition = ScreenshotShelfComposer.compose(
                cardAspects: cardAspects,
                cardHeight: CGFloat(spec.cardHeight),
                visibleFrame: spec.screen.rect,
                anchor: anchor,
                mode: mode,
                idleAppearance: spec.resolvedAppearance ?? .rail
            )
        else {
            let failure = AgentShelfCheck(
                name: "\(set.name).composed",
                expected: "a usable composition",
                actual: "none",
                passed: false
            )
            return AgentShelfCardRowMeasurement(rows: [], checks: [failure])
        }
        let layout = layout(composition: composition, spec: spec, anchor: anchor, mode: mode)
        let glass = layout.glassRect
        let frames = cardFrames(layout: layout)
        let leadingInset = (frames.first?.minX ?? glass.minX) - glass.minX
        let trailingInset = glass.maxX - (frames.last?.maxX ?? glass.maxX)
        let row = AgentShelfCardRow(
            name: set.name,
            glassFrame: frameFacts(glass),
            cards: frames.map(frameFacts),
            leadingInset: Double(leadingInset),
            trailingInset: Double(trailingInset)
        )
        var checks = cardContainmentChecks(name: set.name, layout: layout, frames: frames)
        checks.append(
            AgentShelfCheck(
                name: "\(set.name).rowPadding",
                expected: "leading = trailing (±\(text(Double(frameTolerance))))",
                actual: "leading = \(text(Double(leadingInset))), "
                    + "trailing = \(text(Double(trailingInset)))",
                passed: abs(leadingInset - trailingInset) <= frameTolerance
            )
        )
        return AgentShelfCardRowMeasurement(rows: [row], checks: checks)
    }

    /// Panel-local frames for every card the layout produced, in display order.
    ///
    /// - Parameter layout: The shipping layout to read card geometry from.
    /// - Returns: One rectangle per card, in the layout's display order.
    private static func cardFrames(layout: ScreenshotShelfLayout) -> [CGRect] {
        (0..<layout.cardWidths.count).map { index -> CGRect in
            let origin = layout.cardOrigin(index)
            return CGRect(
                x: origin.x,
                y: origin.y,
                width: layout.cardWidths[index],
                height: layout.cardHeight
            )
        }
    }

    /// Tests every card's four corners against the drawn glass outline.
    ///
    /// A bounding-box test passes while the card corners sit *outside* the drawn outline: the
    /// tongue's side edges run 10 pt inside `glass`, so the shape itself is tested here.
    ///
    /// - Parameters:
    ///   - name: The card set's name, used to build each check's name.
    ///   - layout: The shipping layout whose outline decides containment.
    ///   - frames: The card rectangles to test, in display order.
    /// - Returns: One containment check per card.
    private static func cardContainmentChecks(
        name: String,
        layout: ScreenshotShelfLayout,
        frames: [CGRect]
    ) -> [AgentShelfCheck] {
        frames.enumerated().map { index, frame in
            let corners = [
                CGPoint(x: frame.minX, y: frame.minY),
                CGPoint(x: frame.maxX, y: frame.minY),
                CGPoint(x: frame.minX, y: frame.maxY),
                CGPoint(x: frame.maxX, y: frame.maxY),
            ]
            let outside = corners.filter {
                !layout.containsShelfPoint($0, tolerance: cardShapeTolerance)
            }
            return AgentShelfCheck(
                name: "\(name).card\(index).insideGlass",
                expected: "all four corners inside the drawn glass",
                actual: outside.isEmpty
                    ? "inside \(frameText(frame))"
                    : "\(outside.count) corners outside \(frameText(frame))",
                passed: outside.isEmpty
            )
        }
    }

    /// Renders a rectangle as the report's frame facts.
    ///
    /// - Parameter rect: The rectangle in AppKit screen coordinates.
    /// - Returns: The frame with each edge as a double.
    private static func frameFacts(_ rect: CGRect) -> AgentShelfFrame {
        AgentShelfFrame(
            originX: Double(rect.minX),
            originY: Double(rect.minY),
            width: Double(rect.width),
            height: Double(rect.height)
        )
    }

    /// Asserts the panel's attachment edge sits on the screen edge it hangs from.
    private static func seamCheck(
        panel: CGRect,
        screen: CGRect,
        anchor: ScreenshotShelfAnchor,
        appearance: ScreenshotShelfIdleAppearance,
        metrics: ScreenshotShelfMetrics
    ) -> AgentShelfCheck {
        let passed: Bool
        let expected: String
        let actual: String
        switch anchor.edge {
        case .top:
            let seam: CGFloat
            switch appearance {
            case .rail:
                seam = screen.maxY - metrics.screenMargin + metrics.topInset
            case .tongue:
                // `panel.maxY` is the window top, which sits `tongueSeamCap` above the bar.
                // The visible tongue starts at the bar's bottom edge.
                seam = screen.maxY
            }
            let visibleTop =
                appearance == .tongue
                ? panel.maxY - ScreenshotShelfMetrics.tongueSeamCap
                : panel.maxY
            passed = abs(visibleTop - seam) <= frameTolerance
            expected = "visible top = \(text(Double(seam)))"
            actual = "visible top = \(text(Double(visibleTop)))"
        case .leading:
            passed = abs(panel.minX - screen.minX) <= frameTolerance
            expected = "minX = \(text(Double(screen.minX)))"
            actual = "minX = \(text(Double(panel.minX)))"
        case .trailing:
            passed = abs(panel.maxX - screen.maxX) <= frameTolerance
            expected = "maxX = \(text(Double(screen.maxX)))"
            actual = "maxX = \(text(Double(panel.maxX)))"
        }
        return AgentShelfCheck(
            name: "panelOnSeam",
            expected: expected,
            actual: actual,
            passed: passed
        )
    }

    /// Asserts the panel, including its seam overlap where it has one, stays inside the screen.
    private static func containmentCheck(
        panel: CGRect,
        screen: CGRect,
        appearance: ScreenshotShelfIdleAppearance,
        anchor: ScreenshotShelfAnchor
    ) -> AgentShelfCheck {
        let overlap =
            appearance == .tongue && anchor.edge == .top
            ? ScreenshotShelfMetrics.tongueSeamCap
            : 0
        let inside =
            panel.minX >= screen.minX - frameTolerance
            && panel.maxX <= screen.maxX + frameTolerance
            && panel.minY >= screen.minY - frameTolerance
            && panel.maxY <= screen.maxY + overlap + frameTolerance
        return AgentShelfCheck(
            name: "panelWithinScreen",
            expected: "inside \(frameText(screen))",
            actual: frameText(panel),
            passed: inside
        )
    }

    /// Asserts the idle surface keeps the size its appearance defines for this edge.
    private static func idleSizeCheck(
        handle: CGRect,
        anchor: ScreenshotShelfAnchor,
        appearance: ScreenshotShelfIdleAppearance
    ) -> AgentShelfCheck {
        let design = ScreenshotShelfMetrics.collapsedTongue
        let expectedWidth: CGFloat
        let expectedHeight: CGFloat
        switch appearance {
        case .rail:
            expectedWidth = ScreenshotShelfMetrics.collapsedHandleWidth
            expectedHeight = ScreenshotShelfMetrics.collapsedHandleHeight
        case .tongue:
            // The top idle window is the fixed 24 pt cap + glass + contact band. A side tongue
            // keeps the 19.2 pt slab plus its 2 pt inner band.
            if anchor.isVertical {
                expectedWidth = design.height + 2
                expectedHeight = design.width
            } else {
                expectedWidth = design.width
                expectedHeight = ScreenshotShelfMetrics.tongueCollapsedWindowHeight
            }
        }
        let passed =
            abs(handle.width - expectedWidth) <= frameTolerance
            && abs(handle.height - expectedHeight) <= frameTolerance
        return AgentShelfCheck(
            name: "idleSize",
            expected: "\(text(Double(expectedWidth)))x\(text(Double(expectedHeight)))",
            actual: "\(text(Double(handle.width)))x\(text(Double(handle.height)))",
            passed: passed
        )
    }

    /// Asserts the tongue is centred along the pair of edges it must stay between.
    private static func tongueCenterCheck(
        tongue: CGRect,
        panel: CGRect,
        anchor: ScreenshotShelfAnchor
    ) -> AgentShelfCheck {
        let passed: Bool
        let expected: String
        let actual: String
        switch anchor.edge {
        case .top:
            passed =
                abs(tongue.midX - panel.midX) <= frameTolerance
                && abs(tongue.maxY - panel.maxY) <= frameTolerance
            expected = "midX = \(text(Double(panel.midX))), maxY = \(text(Double(panel.maxY)))"
            actual = "midX = \(text(Double(tongue.midX))), maxY = \(text(Double(tongue.maxY)))"
        case .leading:
            passed =
                abs(tongue.midY - panel.midY) <= frameTolerance
                && abs(tongue.minX - panel.minX) <= frameTolerance
            expected = "midY = \(text(Double(panel.midY))), minX = \(text(Double(panel.minX)))"
            actual = "midY = \(text(Double(tongue.midY))), minX = \(text(Double(tongue.minX)))"
        case .trailing:
            passed =
                abs(tongue.midY - panel.midY) <= frameTolerance
                && abs(tongue.maxX - panel.maxX) <= frameTolerance
            expected = "midY = \(text(Double(panel.midY))), maxX = \(text(Double(panel.maxX)))"
            actual = "midY = \(text(Double(tongue.midY))), maxX = \(text(Double(tongue.maxX)))"
        }
        return AgentShelfCheck(
            name: "tongueCentered",
            expected: expected,
            actual: actual,
            passed: passed
        )
    }

    /// Samples the idle centre (a hit) and the four corners.
    ///
    /// The rail routes pointer events for its whole window, exactly as it did before the tongue
    /// existed, so every sample is a hit there. The tongue is clipped to its outline, so the four
    /// cut corners must miss.
    private static func hitSamples(
        layout: ScreenshotShelfLayout,
        tongue: CGRect
    ) -> [AgentShelfHitSample] {
        let panel = layout.panelFrame
        let width = panel.width
        let height = panel.height
        let cornerExpected = !layout.usesTongueSurface
        // A top tongue now starts at the menu bar bottom; the two points above it are the
        // transparent seam cap, not glass. Sample those cap corners so the scenario still proves
        // the transparent area is click-through without pretending the full-width top edge is not.
        let topCornerY: CGFloat =
            layout.usesTongueSurface && layout.anchor.edge == .top
            ? 0
            : 2
        let samples: [AgentShelfHitSampleSeed] = [
            AgentShelfHitSampleSeed(
                name: "tongueCenter",
                point: CGPoint(x: tongue.midX - panel.minX, y: panel.maxY - tongue.midY),
                expected: true
            ),
            AgentShelfHitSampleSeed(
                name: "topLeadingCorner",
                point: CGPoint(x: 2, y: topCornerY),
                expected: cornerExpected
            ),
            AgentShelfHitSampleSeed(
                name: "topTrailingCorner",
                point: CGPoint(x: width - 2, y: topCornerY),
                expected: cornerExpected
            ),
            AgentShelfHitSampleSeed(
                name: "bottomLeadingCorner",
                point: CGPoint(x: 2, y: height - 2),
                expected: cornerExpected
            ),
            AgentShelfHitSampleSeed(
                name: "bottomTrailingCorner",
                point: CGPoint(x: width - 2, y: height - 2),
                expected: cornerExpected
            ),
        ]
        return samples.map { sample in
            let actual = layout.containsShelfPoint(sample.point, tolerance: hitTolerance)
            return AgentShelfHitSample(
                name: sample.name,
                point: AgentShelfPoint(
                    originX: Double(sample.point.x),
                    originY: Double(sample.point.y)
                ),
                expected: sample.expected,
                actual: actual,
                passed: actual == sample.expected
            )
        }
    }

    /// Renders a screen rectangle for report messages.
    private static func frameText(_ rect: CGRect) -> String {
        "(\(text(Double(rect.minX))), \(text(Double(rect.minY))), "
            + "\(text(Double(rect.width)))x\(text(Double(rect.height))))"
    }
}

extension AgentShelfScreen {
    /// The screen frame as Core Graphics geometry.
    var rect: CGRect {
        CGRect(x: originX, y: originY, width: width, height: height)
    }
}
