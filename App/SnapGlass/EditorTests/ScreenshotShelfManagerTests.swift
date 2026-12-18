// swiftlint:disable file_length type_body_length
import AppKit
import CaptureCore
import Testing

@MainActor
struct ScreenshotShelfManagerTests {
    @Test func windowFrameParsesQuartzBoundsAndRejectsInvalidValues() {
        let bounds: [String: CGFloat] = ["X": 12, "Y": 24, "Width": 320, "Height": 180]

        #expect(
            ScreenshotShelfScreenResolver.windowFrame(from: bounds)
                == CGRect(x: 12, y: 24, width: 320, height: 180)
        )
        #expect(ScreenshotShelfScreenResolver.windowFrame(from: ["Width": "not a number"]) == nil)
    }

    @Test func captureCompletionIsSynchronousAndHistoryLinkDoesNotReorder() throws {
        let manager = try makeManager()
        let image = try makeImage()

        let firstID = try #require(manager.captureCompleted(image))
        let secondID = try #require(manager.captureCompleted(image))
        let historyID = UUID()
        manager.linkHistory(captureID: firstID, historyID: historyID)

        #expect(manager.orderedCaptureIDs == [secondID, firstID])
        #expect(manager.historyID(for: firstID) == historyID)

        manager.remove(captureID: firstID)
        manager.linkHistory(captureID: firstID, historyID: UUID())

        #expect(manager.orderedCaptureIDs == [secondID])
        #expect(manager.historyID(for: firstID) == nil)
    }

    @Test func captureCompletionStoresMeasuredScaleWithItsSourcePixelWidth() throws {
        let manager = try makeManager()
        let image = try makeImage()
        let captureID = try #require(manager.captureCompleted(image, displayScale: 2))
        let card = try #require(manager.card(for: captureID))

        #expect(card.displayScale == 2)
        #expect(card.scaleSourcePixelWidth == CGFloat(image.width))
    }

    @Test func captureCompletionWithoutMeasuredScaleUsesScaleOneWithoutSourceWidth() throws {
        let manager = try makeManager()
        let image = try makeImage()
        let captureID = try #require(manager.captureCompleted(image))
        let card = try #require(manager.card(for: captureID))

        #expect(card.displayScale == 1)
        #expect(card.scaleSourcePixelWidth == nil)
    }

    @Test func staleCaptureScaleFallsBackToOneWhenImageWidthChanges() {
        #expect(
            ScreenshotShelfManager.displayScaleForPinning(
                displayScale: 2,
                scaleSourcePixelWidth: 800,
                imagePixelWidth: 800
            ) == 2)
        #expect(
            ScreenshotShelfManager.displayScaleForPinning(
                displayScale: 2,
                scaleSourcePixelWidth: 800,
                imagePixelWidth: 640
            ) == 1)
        #expect(
            ScreenshotShelfManager.displayScaleForPinning(
                displayScale: 2,
                scaleSourcePixelWidth: nil,
                imagePixelWidth: 800
            ) == 1)
    }

    @Test func captureCompletedCarriesMockupStyleForReEditAndBadge() throws {
        let manager = try makeManager()
        let image = try makeImage()
        let style = MockupPreset.ocean.style

        let captureID = try #require(
            manager.captureCompleted(
                image,
                presentedImage: image,
                mockupStyle: style
            )
        )
        let card = try #require(manager.card(for: captureID))

        #expect(card.isMockup)
        #expect(card.mockupStyle == style)
    }

    @Test func captureSuppressionRestoresShownIntentButManualHidePersists() throws {
        let manager = try makeManager()
        let image = try makeImage()
        _ = try #require(manager.captureCompleted(image))
        manager.show()

        let first = manager.beginCaptureSuppression()
        #expect(first.didSuppressShelf)
        #expect(!manager.shouldPresentPanel)
        manager.endCaptureSuppression(first)
        #expect(manager.shouldPresentPanel)

        manager.hide()
        let second = manager.beginCaptureSuppression()
        #expect(second.didSuppressShelf)
        manager.endCaptureSuppression(second)
        #expect(!manager.shouldPresentPanel)
    }

    @Test func overlappingCaptureSuppressionsWaitForEveryCaptureToFinish() throws {
        let manager = try makeManager()
        let image = try makeImage()
        _ = try #require(manager.captureCompleted(image))
        manager.show()

        let first = manager.beginCaptureSuppression()
        let second = manager.beginCaptureSuppression()
        #expect(first.didSuppressShelf)
        #expect(second.didSuppressShelf)
        manager.endCaptureSuppression(first)

        #expect(!manager.shouldPresentPanel)

        manager.endCaptureSuppression(second)
        #expect(manager.shouldPresentPanel)
    }

    @Test func unavailablePresentationHidesShelfDuringDisappearingPhase() throws {
        let manager = try makeManager()
        manager.phase = .disappearing

        manager.hideForUnavailablePresentation(immediate: true)

        #expect(manager.phase == .hidden)
    }

    @Test func unavailablePresentationOrdersOutRealPanelDuringDisappearingPhase() throws {
        _ = NSApplication.shared
        let manager = try makeManager()
        let panel = ScreenshotShelfPanel(
            contentRect: CGRect(x: -4000, y: -4000, width: 240, height: 120),
            model: manager.viewModel
        )
        panel.isReleasedWhenClosed = false
        manager.panel = panel
        manager.phase = .disappearing
        let generation = manager.presentationGeneration
        panel.orderFrontRegardless()
        #expect(panel.isVisible)

        manager.hideForUnavailablePresentation(immediate: true)

        #expect(!panel.isVisible)
        #expect(manager.phase == .hidden)
        #expect(manager.presentationGeneration == generation + 1)
        panel.orderOut(nil)
    }

    @Test func editingSuppressionRestoresShownIntentAfterEditorCloses() throws {
        let manager = try makeManager()
        let image = try makeImage()
        _ = try #require(manager.captureCompleted(image))
        manager.show()

        manager.beginEditingSuppression()
        #expect(!manager.shouldPresentPanel)

        manager.endEditingSuppression()
        #expect(manager.shouldPresentPanel)
    }

    @Test func editingSuppressionKeepsManualHideSticky() throws {
        let manager = try makeManager()
        let image = try makeImage()
        _ = try #require(manager.captureCompleted(image))
        manager.hide()

        manager.beginEditingSuppression()
        manager.endEditingSuppression()

        #expect(!manager.shouldPresentPanel)
    }

    @Test func cacheFailureKeepsTheCompletedCaptureOnTheShelf() throws {
        let manager = try makeManager()
        let image = try makeImage()
        var reportedFailure: String?
        manager.onCacheFailure = { reportedFailure = $0 }

        let captureID = try #require(manager.captureCompleted(image))

        #expect(manager.orderedCaptureIDs == [captureID])
        #expect(manager.cards.first?.errorMessage != nil)
        #expect(reportedFailure != nil)
    }

    @Test func shelfFeedbackResolvesForCurrentLocaleAndPreservesVerbatimErrors() throws {
        let manager = try makeManager()
        let image = try makeImage()
        let captureID = try #require(manager.captureCompleted(image))
        let key = "Screenshot copied to clipboard"

        manager.reportFeedback(captureID: captureID, message: .localizedKey(key))

        let localizedCard = try #require(manager.card(for: captureID))
        #expect(localizedCard.feedbackMessage?.resolved(using: { _ in "Copied (English)" }) == "Copied (English)")
        #expect(localizedCard.feedbackMessage?.resolved(using: { _ in "已复制" }) == "已复制")

        let dynamicError = "The image provider returned an unexpected error."
        manager.reportFeedback(captureID: captureID, message: .verbatim(dynamicError), isError: true)

        let errorCard = try #require(manager.card(for: captureID))
        #expect(errorCard.errorMessage?.resolved(using: { _ in "must not replace dynamic text" }) == dynamicError)
        #expect(errorCard.feedbackMessage?.resolved(using: { _ in "must not replace dynamic text" }) == dynamicError)
    }

    @Test func fullScreenSuppressionReevaluatesWhenShelfGainsItsFirstCard() throws {
        let manager = try makeManager()
        var covered = true
        manager.frontmostAppCoversDisplay = { _ in covered }

        // 0 → 1 card must re-align suppression before the panel can appear.
        _ = try #require(manager.captureCompleted(try makeImage()))
        #expect(manager.isFullScreenSuppressed)
        #expect(!manager.shouldPresentPanel)

        covered = false
        manager.refreshFullScreenSuppression()
        #expect(!manager.isFullScreenSuppressed)
        #expect(manager.shouldPresentPanel)

        covered = true
        manager.refreshFullScreenSuppression()
        #expect(manager.isFullScreenSuppressed)

        manager.clear()
        covered = false
        _ = try #require(manager.captureCompleted(try makeImage()))
        #expect(!manager.isFullScreenSuppressed)
        #expect(manager.shouldPresentPanel)
    }

    @Test func countBadgePreferenceIsReadAndRefreshedLive() throws {
        let manager = try makeManager()
        #expect(manager.showsCountBadge)

        manager.defaults.set(false, forKey: "screenshotShelf_showsCountBadge")
        manager.refreshPreferences()
        #expect(!manager.showsCountBadge)
        if let screen = NSScreen.screens.first {
            #expect(!manager.makeLayout(for: screen).showsCountBadge)
        }

        manager.defaults.set(true, forKey: "screenshotShelf_showsCountBadge")
        manager.refreshPreferences()
        #expect(manager.showsCountBadge)
        if let screen = NSScreen.screens.first {
            #expect(manager.makeLayout(for: screen).showsCountBadge)
        }
    }

    @Test func fullScreenSuppressionDefersWhileACardDragIsActive() throws {
        let manager = try makeManager()
        _ = try #require(manager.captureCompleted(try makeImage()))

        var calls = 0
        manager.frontmostAppCoversDisplay = { _ in
            calls += 1
            return false
        }

        let cardID = UUID()
        manager.viewModel.beginDrag(
            cardID: cardID,
            startIndex: 0,
            startX: 0,
            startY: 0,
            width: 80
        )
        #expect(manager.viewModel.isCardDragActive)
        #expect(manager.viewModel.dragPreview?.cardID == cardID)
        manager.refreshFullScreenSuppression()
        #expect(calls == 0)

        manager.viewModel.endDrag()
        #expect(calls == 1)
    }

    // MARK: - Menu bar matcher

    @Test func menuBarMatcherPrefersTheOnScreenWindowForTheSameSpan() {
        let screen = CGRect(x: 0, y: 0, width: 1_920, height: 1_080)
        let onScreen = MenuBarGeometry.Window(
            bounds: CGRect(x: 0, y: 0, width: 1_920, height: 30),
            layer: 24,
            isOnScreen: true
        )
        let hidden = MenuBarGeometry.Window(
            bounds: CGRect(x: 0, y: -30, width: 1_920, height: 30),
            layer: 24,
            isOnScreen: false
        )
        let sample = MenuBarGeometry.match(
            windows: [hidden, onScreen],
            screenFrame: screen,
            mainScreenMaxY: 1_080
        )
        #expect(sample?.isOnScreen == true)
        #expect(sample?.height == 30)
        #expect(sample?.bottom == 1_050)
    }

    @Test func menuBarMatcherReadsTheHiddenBarHeightAboveTheScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1_440, height: 900)
        let hidden = MenuBarGeometry.Window(
            bounds: CGRect(x: 0, y: -33, width: 1_440, height: 33),
            layer: 24,
            isOnScreen: false
        )
        let sample = MenuBarGeometry.match(
            windows: [hidden],
            screenFrame: screen,
            mainScreenMaxY: 900
        )
        #expect(sample?.isOnScreen == false)
        #expect(sample?.height == 33)
        // A hidden bar's converted bottom is the screen top; the height is the usable value.
        #expect(sample?.bottom == 900)
    }

    @Test func menuBarMatcherUsesTheVerticalPositionForStackedEqualWidths() {
        let lower = CGRect(x: 0, y: -1_080, width: 1_920, height: 1_080)
        let windows = [
            MenuBarGeometry.Window(
                bounds: CGRect(x: 0, y: 0, width: 1_920, height: 30),
                layer: 24,
                isOnScreen: true
            ),
            MenuBarGeometry.Window(
                bounds: CGRect(x: 0, y: 1_080, width: 1_920, height: 30),
                layer: 24,
                isOnScreen: true
            ),
        ]
        let sample = MenuBarGeometry.match(
            windows: windows,
            screenFrame: lower,
            mainScreenMaxY: 1_080
        )
        #expect(sample?.isOnScreen == true)
        #expect(sample?.bottom == -30)
    }

    @Test func menuBarMatcherKeepsTheTallerDuplicate() {
        let screen = CGRect(x: 0, y: 0, width: 1_920, height: 1_080)
        let short = MenuBarGeometry.Window(
            bounds: CGRect(x: 0, y: 0, width: 1_920, height: 1),
            layer: 24,
            isOnScreen: true
        )
        let real = MenuBarGeometry.Window(
            bounds: CGRect(x: 0, y: 0, width: 1_920, height: 30),
            layer: 24,
            isOnScreen: true
        )
        let sample = MenuBarGeometry.match(
            windows: [short, real],
            screenFrame: screen,
            mainScreenMaxY: 1_080
        )
        #expect(sample?.height == 30)
        #expect(sample?.isOnScreen == true)
    }

    @Test func menuBarMatcherReturnsNilForADisplayWithoutABar() {
        let lower = CGRect(x: 0, y: -1_080, width: 1_920, height: 1_080)
        let mainBar = MenuBarGeometry.Window(
            bounds: CGRect(x: 0, y: 0, width: 1_920, height: 30),
            layer: 24,
            isOnScreen: true
        )
        #expect(
            MenuBarGeometry.match(
                windows: [mainBar],
                screenFrame: lower,
                mainScreenMaxY: 1_080
            ) == nil
        )
    }

    @Test func menuBarMatcherRejectsInvalidBounds() {
        let screen = CGRect(x: 0, y: 0, width: 1_920, height: 1_080)
        let invalid = [
            MenuBarGeometry.Window(
                bounds: CGRect(x: 0, y: 0, width: 1_920, height: 0),
                layer: 24,
                isOnScreen: true
            ),
            MenuBarGeometry.Window(
                bounds: CGRect(x: 0, y: 0, width: 1_920, height: 65),
                layer: 24,
                isOnScreen: true
            ),
            MenuBarGeometry.Window(
                bounds: CGRect(x: CGFloat.nan, y: 0, width: 1_920, height: 30),
                layer: 24,
                isOnScreen: true
            ),
            MenuBarGeometry.Window(
                bounds: CGRect(x: 0, y: 0, width: 1_000, height: 30),
                layer: 24,
                isOnScreen: true
            ),
        ]
        #expect(
            MenuBarGeometry.match(
                windows: invalid,
                screenFrame: screen,
                mainScreenMaxY: 1_080
            ) == nil
        )
    }

    @Test func menuBarMatcherRejectsAWrongLayerAndAHiddenTopEdgeDuplicate() {
        let screen = CGRect(x: 0, y: 0, width: 1_920, height: 1_080)
        let wrongLayer = MenuBarGeometry.Window(
            bounds: CGRect(x: 0, y: 0, width: 1_920, height: 30),
            layer: 23,
            isOnScreen: true
        )
        // A hidden copy parked at the top edge has the on-screen position but not the flag; it
        // must not shadow the real bar.
        let hiddenAtTop = MenuBarGeometry.Window(
            bounds: CGRect(x: 0, y: 0, width: 1_920, height: 30),
            layer: 24,
            isOnScreen: false
        )
        #expect(
            MenuBarGeometry.match(
                windows: [wrongLayer, hiddenAtTop],
                screenFrame: screen,
                mainScreenMaxY: 1_080
            ) == nil
        )
    }

    // MARK: - Injected menu bar sample

    @Test func makeLayoutMovesTheRailTopToTheInjectedSample() throws {
        let manager = try makeManager()
        _ = try #require(manager.captureCompleted(try makeImage()))
        guard let screen = NSScreen.screens.first else { return }
        let visibleMaxY = screen.visibleFrame.maxY
        manager.menuBarSample = { _ in
            ScreenshotShelfMenuBarSample(
                bottom: visibleMaxY - 12,
                height: 30,
                isOnScreen: true
            )
        }
        let layout = manager.makeLayout(for: screen)
        #expect(layout.anchor.edge == .top)
        #expect(layout.panelFrame.maxY == visibleMaxY - 20)
    }

    @Test func makeLayoutMovesTheTongueGlassToTheInjectedSample() throws {
        let manager = try makeManager()
        _ = try #require(manager.captureCompleted(try makeImage()))
        manager.idleAppearance = .tongue
        guard let screen = NSScreen.screens.first else { return }
        let visibleMaxY = screen.visibleFrame.maxY
        manager.menuBarSample = { _ in
            ScreenshotShelfMenuBarSample(
                bottom: visibleMaxY - 12,
                height: 30,
                isOnScreen: true
            )
        }
        let layout = manager.makeLayout(for: screen)
        #expect(layout.usesTongueSurface)
        #expect(layout.panelFrame.maxY - layout.glassRect.minY == visibleMaxY - 12)
    }

    @Test func makeLayoutKeepsTheFullFrameForSideAnchors() throws {
        let manager = try makeManager()
        _ = try #require(manager.captureCompleted(try makeImage()))
        manager.anchor = .leading
        guard let screen = NSScreen.screens.first else { return }
        manager.menuBarSample = { _ in
            ScreenshotShelfMenuBarSample(
                bottom: screen.visibleFrame.maxY - 12,
                height: 30,
                isOnScreen: true
            )
        }
        let layout = manager.makeLayout(for: screen)
        #expect(layout.anchor.edge == .leading)
        #expect(layout.panelFrame.midY == screen.visibleFrame.midY)
    }

    @Test func mutableMenuBarSampleChangesTheNextLayout() throws {
        let manager = try makeManager()
        _ = try #require(manager.captureCompleted(try makeImage()))
        guard let screen = NSScreen.screens.first else { return }
        var bottom = screen.visibleFrame.maxY
        manager.menuBarSample = { _ in
            ScreenshotShelfMenuBarSample(bottom: bottom, height: 30, isOnScreen: true)
        }
        let first = manager.makeLayout(for: screen)
        bottom -= 20
        let second = manager.makeLayout(for: screen)
        #expect(second.panelFrame.maxY == first.panelFrame.maxY - 20)
    }

    @Test func geometryRecheckDefersDuringATransitionAndReplays() async throws {
        let manager = try makeManager()
        manager.phase = .visible
        manager.isPresentationTransitioning = true
        manager.scheduleGeometryRecheck(delay: 0)
        #expect(manager.pendingGeometryRecheck)
        #expect(manager.geometryRecheckTask == nil)

        manager.isPresentationTransitioning = false
        manager.replayPendingGeometryRecheck()
        #expect(!manager.pendingGeometryRecheck)

        // The replayed task runs without a panel: it invalidates the sample and finds no frame
        // to move, then clears its handle. Waiting proves the pending flag was not dropped.
        try? await Task.sleep(nanoseconds: 100_000_000)
        #expect(manager.geometryRecheckTask == nil)
    }

    private func makeManager() throws -> ScreenshotShelfManager {
        let suiteName = "ScreenshotShelfManagerTests-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            throw ScreenshotShelfManagerTestError.defaultsUnavailable
        }
        defaults.set(true, forKey: "screenshotShelf_enabled")
        defaults.set(3, forKey: "screenshotShelf_count")
        let manager = ScreenshotShelfManager(
            defaults: defaults,
            sessionStore: nil,
            observesSystemEvents: false,
            createsPanel: false,
            dragExportStore: ScreenshotShelfDragExportStore(
                rootDirectory: FileManager.default.temporaryDirectory
                    .appendingPathComponent(
                        "ScreenshotShelfManagerTests-\(UUID().uuidString)",
                        isDirectory: true
                    )
            )
        )
        let excluded = OverlayCapturePolicy.Configuration(
            developerMode: false,
            captureShowsOwnOverlays: false,
            showcaseEnabled: false
        )
        manager.captureOverlayPolicy = { excluded }
        // Real window enumeration depends on whichever app is frontmost in the
        // test process; pin it so suppression assertions are repeatable.
        manager.frontmostAppCoversDisplay = { _ in false }
        return manager
    }

    private func makeImage() throws -> CGImage {
        guard
            let context = CGContext(
                data: nil,
                width: 2,
                height: 2,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ), let image = context.makeImage()
        else {
            throw ScreenshotShelfManagerTestError.imageUnavailable
        }
        return image
    }
}

@MainActor
extension ScreenshotShelfManagerTests {
    static func makeSamplingAdmissionManager() throws -> ScreenshotShelfManager {
        try ScreenshotShelfManagerTests().makeManager()
    }

    static func makeSamplingAdmissionImage() throws -> CGImage {
        try ScreenshotShelfManagerTests().makeImage()
    }
}

@MainActor
struct ScreenshotShelfSamplingAdmissionTests {
    @Test func normalPolicySuppressesVisibleShelfBeforeAndAfterFirstCardAcrossRepeatedSamples() throws {
        let manager = try ScreenshotShelfManagerTests.makeSamplingAdmissionManager()

        #expect(!manager.hasItems)
        let before = manager.beginCaptureSuppression()
        #expect(before.didSuppressShelf)
        #expect(manager.captureSuppressionCount == 1)
        #expect(manager.samplingSurfaceRejection(privateSurfacesHidden: true) == nil)
        manager.endCaptureSuppression(before)
        #expect(manager.captureSuppressionCount == 0)

        _ = try #require(
            manager.captureCompleted(try ScreenshotShelfManagerTests.makeSamplingAdmissionImage())
        )
        let panel = makeVisiblePanel(for: manager, phase: .visible)
        defer { panel.orderOut(nil) }
        #expect(manager.hasItems)
        #expect(manager.isVisible)
        #expect(panel.isVisible)

        let first = manager.beginCaptureSuppression()
        #expect(first.didSuppressShelf)
        #expect(manager.captureSuppressionCount == 1)
        #expect(manager.phase == .hidden)
        #expect(!panel.isVisible)
        #expect(manager.samplingSurfaceRejection(privateSurfacesHidden: true) == nil)
        manager.endCaptureSuppression(first)
        #expect(manager.captureSuppressionCount == 0)
        #expect(manager.shouldPresentPanel)

        showForNextSample(panel, phase: .visible, on: manager)
        let second = manager.beginCaptureSuppression()
        #expect(second.didSuppressShelf)
        #expect(manager.captureSuppressionCount == 1)
        #expect(!panel.isVisible)
        #expect(manager.samplingSurfaceRejection(privateSurfacesHidden: true) == nil)
        manager.endCaptureSuppression(second)
        #expect(manager.captureSuppressionCount == 0)
    }

    @Test func singleSwitchOrShowcaseStillSuppressesVisibleShelf() throws {
        let configurations = [
            OverlayCapturePolicy.Configuration(
                developerMode: true,
                captureShowsOwnOverlays: false,
                showcaseEnabled: false
            ),
            OverlayCapturePolicy.Configuration(
                developerMode: false,
                captureShowsOwnOverlays: true,
                showcaseEnabled: false
            ),
            OverlayCapturePolicy.Configuration(
                developerMode: false,
                captureShowsOwnOverlays: false,
                showcaseEnabled: true
            ),
        ]

        for configuration in configurations {
            let manager = try ScreenshotShelfManagerTests.makeSamplingAdmissionManager()
            manager.captureOverlayPolicy = { configuration }
            _ = try #require(
                manager.captureCompleted(try ScreenshotShelfManagerTests.makeSamplingAdmissionImage())
            )
            let panel = makeVisiblePanel(for: manager, phase: .visible)
            defer { panel.orderOut(nil) }

            let token = manager.beginCaptureSuppression()
            #expect(token.didSuppressShelf)
            #expect(manager.captureSuppressionCount == 1)
            #expect(!panel.isVisible)
            #expect(manager.samplingSurfaceRejection(privateSurfacesHidden: true) == nil)
            manager.endCaptureSuppression(token)
            #expect(manager.captureSuppressionCount == 0)
        }
    }

    @Test func developerDiagnosticAllowsVisibleShelfButRejectsRevokedAuthorizationAndPrivateSurfaces() throws {
        let allowed = OverlayCapturePolicy.Configuration(
            developerMode: true,
            captureShowsOwnOverlays: true,
            showcaseEnabled: false
        )
        let revoked = OverlayCapturePolicy.Configuration(
            developerMode: true,
            captureShowsOwnOverlays: false,
            showcaseEnabled: false
        )
        let manager = try ScreenshotShelfManagerTests.makeSamplingAdmissionManager()
        manager.captureOverlayPolicy = { allowed }

        // 首张卡片前：预截准入成功，私密表面仍不可放行。
        let beforeCard = manager.beginCaptureSuppression()
        #expect(!beforeCard.didSuppressShelf)
        #expect(manager.captureSuppressionCount == 0)
        #expect(manager.samplingSurfaceRejection(privateSurfacesHidden: true) == nil)
        #expect(manager.samplingSurfaceRejection(privateSurfacesHidden: false) == .privateSurfacesStillVisible)
        manager.endCaptureSuppression(beforeCard)
        #expect(manager.captureSuppressionCount == 0)

        _ = try #require(
            manager.captureCompleted(try ScreenshotShelfManagerTests.makeSamplingAdmissionImage())
        )
        let panel = makeVisiblePanel(for: manager, phase: .visible)
        defer { panel.orderOut(nil) }

        // 首张后截图架真实可见：连续两次预截准入都成功且不泄漏抑制计数。
        for _ in 0..<2 {
            let token = manager.beginCaptureSuppression()
            #expect(!token.didSuppressShelf)
            #expect(manager.captureSuppressionCount == 0)
            #expect(manager.shouldPresentPanel)
            #expect(manager.isVisible)
            #expect(panel.isVisible)
            #expect(manager.samplingSurfaceRejection(privateSurfacesHidden: true) == nil)
            #expect(
                manager.samplingSurfaceRejection(privateSurfacesHidden: false)
                    == .privateSurfacesStillVisible
            )
            manager.endCaptureSuppression(token)
            #expect(manager.captureSuppressionCount == 0)
            #expect(manager.isVisible)
            #expect(panel.isVisible)
        }

        // 中途撤销授权后，已可见的截图架不能继续通过准入。
        let revokedToken = manager.beginCaptureSuppression()
        #expect(!revokedToken.didSuppressShelf)
        #expect(panel.isVisible)
        manager.captureOverlayPolicy = { revoked }
        #expect(manager.samplingSurfaceRejection(privateSurfacesHidden: true) == .shelfStillLogicallyVisible)
        manager.endCaptureSuppression(revokedToken)
        #expect(manager.captureSuppressionCount == 0)

        let suppressedToken = manager.beginCaptureSuppression()
        #expect(suppressedToken.didSuppressShelf)
        #expect(manager.captureSuppressionCount == 1)
        #expect(!panel.isVisible)
        #expect(manager.samplingSurfaceRejection(privateSurfacesHidden: true) == nil)
        manager.endCaptureSuppression(suppressedToken)
        #expect(manager.captureSuppressionCount == 0)
    }

    @Test func actualVisiblePanelIsRejectedWhileLogicalPhaseIsHiddenOrDisappearing() throws {
        let manager = try ScreenshotShelfManagerTests.makeSamplingAdmissionManager()
        _ = try #require(
            manager.captureCompleted(try ScreenshotShelfManagerTests.makeSamplingAdmissionImage())
        )
        let panel = makeVisiblePanel(for: manager, phase: .hidden)
        defer { panel.orderOut(nil) }

        #expect(panel.isVisible)
        #expect(!manager.isVisible)
        #expect(manager.samplingSurfaceRejection(privateSurfacesHidden: true) == .shelfWindowStillVisible)

        manager.phase = .disappearing
        #expect(!manager.isVisible)
        #expect(panel.isVisible)
        #expect(manager.samplingSurfaceRejection(privateSurfacesHidden: true) == .shelfWindowStillVisible)

        manager.phase = .hidden
        panel.orderOut(nil)
        #expect(manager.samplingSurfaceRejection(privateSurfacesHidden: true) == nil)
    }

    @Test func nestedTokensAndToggleDuringSamplingKeepSuppressionBalanced() throws {
        let allowed = OverlayCapturePolicy.Configuration(
            developerMode: true,
            captureShowsOwnOverlays: true,
            showcaseEnabled: false
        )
        let manager = try ScreenshotShelfManagerTests.makeSamplingAdmissionManager()
        _ = try #require(
            manager.captureCompleted(try ScreenshotShelfManagerTests.makeSamplingAdmissionImage())
        )
        let panel = makeVisiblePanel(for: manager, phase: .visible)
        defer { panel.orderOut(nil) }

        let outer = manager.beginCaptureSuppression()
        let inner = manager.beginCaptureSuppression()
        #expect(outer.didSuppressShelf)
        #expect(inner.didSuppressShelf)
        #expect(manager.captureSuppressionCount == 2)

        manager.endCaptureSuppression(outer)
        #expect(manager.captureSuppressionCount == 1)
        #expect(!manager.shouldPresentPanel)

        // A setting change during the sampling await must not skip undoing the
        // suppression this token actually acquired.
        manager.captureOverlayPolicy = { allowed }
        manager.endCaptureSuppression(inner)
        #expect(manager.captureSuppressionCount == 0)
        #expect(manager.shouldPresentPanel)

        let allowedToken = manager.beginCaptureSuppression()
        #expect(!allowedToken.didSuppressShelf)
        manager.endCaptureSuppression(allowedToken)
        #expect(manager.captureSuppressionCount == 0)
        #expect(manager.shouldPresentPanel)
    }

    private func makeVisiblePanel(
        for manager: ScreenshotShelfManager,
        phase: ScreenshotShelfPhase
    ) -> ScreenshotShelfPanel {
        _ = NSApplication.shared
        let panel = ScreenshotShelfPanel(
            contentRect: CGRect(x: -4000, y: -4000, width: 240, height: 120),
            model: manager.viewModel
        )
        panel.isReleasedWhenClosed = false
        manager.panel = panel
        panel.orderFrontRegardless()
        manager.phase = phase
        return panel
    }

    private func showForNextSample(
        _ panel: ScreenshotShelfPanel,
        phase: ScreenshotShelfPhase,
        on manager: ScreenshotShelfManager
    ) {
        panel.orderFrontRegardless()
        manager.phase = phase
    }
}

private enum ScreenshotShelfManagerTestError: Error {
    case defaultsUnavailable
    case imageUnavailable
}
// swiftlint:enable file_length type_body_length
