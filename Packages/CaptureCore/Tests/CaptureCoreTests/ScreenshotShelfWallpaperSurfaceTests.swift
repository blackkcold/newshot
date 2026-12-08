import CoreGraphics
import Foundation
import SharedKit
import Testing

@testable import CaptureCore

struct ScreenshotShelfBackdropTests {
    @Test func glassKeepsTheDesktopBackdrop() {
        #expect(
            ScreenshotShelfBackdrop.resolve(surfaceStyle: .glass, isShowcase: false)
                == .desktop
        )
        #expect(
            ScreenshotShelfBackdrop.resolve(surfaceStyle: .glass, isShowcase: true)
                == .window
        )
    }

    @Test func liquidGlassIsTotalEvenThoughItHasNoEffectView() {
        #expect(
            ScreenshotShelfBackdrop.resolve(surfaceStyle: .liquidGlass, isShowcase: false)
                == .desktop
        )
        #expect(
            ScreenshotShelfBackdrop.resolve(surfaceStyle: .liquidGlass, isShowcase: true)
                == .window
        )
    }
}

struct ScreenshotShelfBlurFadeTests {
    @Test func defaultsMatchTheDesignRamp() {
        let fade = ScreenshotShelfBlurFade.menuBar
        #expect(fade.seamAlpha == 1)
        #expect(fade.midAlpha == 0.86)
        #expect(fade.innerAlpha == 0.35)
        #expect(fade.midLocation == 0.45)
        #expect(abs(fade.alpha(at: 0) - 1) < 1e-12)
        #expect(abs(fade.alpha(at: 0.45) - 0.86) < 1e-12)
        #expect(abs(fade.alpha(at: 1) - 0.35) < 1e-12)
    }

    @Test func alphaIsMonotonicAndClamped() {
        let fade = ScreenshotShelfBlurFade.menuBar
        var previous = fade.alpha(at: 0)
        for step in 1...100 {
            let value = fade.alpha(at: CGFloat(step) / 100)
            #expect(value <= previous + 1e-12, "alpha increased at \(step)")
            previous = value
        }
        #expect(fade.alpha(at: -1) == 1)
        #expect(fade.alpha(at: 2) == 0.35)
        #expect(fade.alpha(at: .nan) == 1)
    }

    @Test func aCustomMidpointSplitsTheTwoSegments() {
        let fade = ScreenshotShelfBlurFade(
            seamAlpha: 1,
            midAlpha: 0.5,
            innerAlpha: 0,
            midLocation: 0.5
        )
        #expect(abs(fade.alpha(at: 0.25) - 0.75) < 1e-12)
        #expect(abs(fade.alpha(at: 0.5) - 0.5) < 1e-12)
        #expect(abs(fade.alpha(at: 0.75) - 0.25) < 1e-12)
    }
}

struct WallpaperWindowSelectorTests {
    private let display = CGRect(x: 0, y: 0, width: 1_920, height: 1_080)
    private let builtIn = CGRect(x: 1_920, y: 188, width: 1_470, height: 956)

    @Test func exactAndNearWallpaperMatchesWin() throws {
        let exact = window(id: 1, title: "Wallpaper-C1228", frame: display)
        let decoy = window(id: 2, title: "Menubar", frame: display)
        let picked = try #require(
            ScreenshotShelfWallpaperWindowSelector.select(
                from: [decoy, exact],
                for: display
            )
        )
        #expect(picked.windowID == exact.windowID)

        let near = window(
            id: 3,
            title: "Wallpaper-near",
            frame: display.insetBy(dx: 0.2, dy: 0)
        )
        let nearPicked = try #require(
            ScreenshotShelfWallpaperWindowSelector.select(from: [near], for: display)
        )
        #expect(nearPicked.windowID == near.windowID)
    }

    @Test func selectsTheWallpaperForTheRequestedDisplay() throws {
        let main = window(id: 10, title: "Wallpaper-main", frame: display)
        let external = window(id: 11, title: "Wallpaper-built-in", frame: builtIn)

        let mainPicked = try #require(
            ScreenshotShelfWallpaperWindowSelector.select(from: [external, main], for: display)
        )
        #expect(mainPicked.windowID == main.windowID)

        let externalPicked = try #require(
            ScreenshotShelfWallpaperWindowSelector.select(from: [main, external], for: builtIn)
        )
        #expect(externalPicked.windowID == external.windowID)
    }

    @Test func containmentFallbacksHandleSpannedAndSmallerWallpapers() throws {
        let spanned = window(
            id: 20,
            title: "Wallpaper-spanned",
            frame: CGRect(x: 0, y: 0, width: 3_390, height: 1_080)
        )
        let containingPicked = try #require(
            ScreenshotShelfWallpaperWindowSelector.select(from: [spanned], for: display)
        )
        #expect(containingPicked.windowID == spanned.windowID)

        let smaller = window(
            id: 21,
            title: "Wallpaper-smaller",
            frame: CGRect(x: 100, y: 100, width: 800, height: 600)
        )
        let containedPicked = try #require(
            ScreenshotShelfWallpaperWindowSelector.select(from: [smaller], for: display)
        )
        #expect(containedPicked.windowID == smaller.windowID)
    }

    @Test func aPartiallyOverlappingWallpaperIsNotGuessed() {
        let partial = window(
            id: 22,
            title: "Wallpaper-partial",
            frame: CGRect(x: 900, y: 0, width: 1_200, height: 1_080)
        )
        #expect(
            ScreenshotShelfWallpaperWindowSelector.select(from: [partial], for: display) == nil
        )
    }

    @Test func noWallpaperReturnsNil() {
        #expect(
            ScreenshotShelfWallpaperWindowSelector.select(
                from: [window(id: 30, title: "Menubar", frame: display)],
                for: display
            ) == nil
        )
        #expect(
            ScreenshotShelfWallpaperWindowSelector.select(
                from: [],
                for: display
            ) == nil
        )
    }

    private func window(id: CGWindowID, title: String, frame: CGRect) -> ScreenshotShelfWallpaperWindow {
        ScreenshotShelfWallpaperWindow(
            windowID: id,
            title: title,
            ownerName: "Dock",
            layer: -2_147_483_624,
            frame: frame
        )
    }
}

struct WallpaperCapturePolicyTests {
    private let key = ScreenshotShelfWallpaperCacheKey(
        displayID: 2,
        sourceRect: CGRect(x: 10, y: 20, width: 300, height: 160),
        scale: 2
    )
    private let now = Date(timeIntervalSince1970: 10_000)
    private let ttl: TimeInterval = 300

    @Test func onlyTheMenuBarStyleCaptures() {
        #expect(!state(style: .glass, snapshotKey: key, date: now, inFlight: false).isCaptureRequested)
        #expect(!state(style: .liquidGlass, snapshotKey: key, date: now, inFlight: false).isCaptureRequested)
    }

    @Test func missingOrDifferentSnapshotCaptures() {
        #expect(state(style: .menuBar, snapshotKey: nil, date: nil, inFlight: false).isCaptureRequested)
        #expect(
            state(
                style: .menuBar,
                snapshotKey: ScreenshotShelfWallpaperCacheKey(
                    displayID: 2,
                    sourceRect: CGRect(x: 0, y: 0, width: 100, height: 100),
                    scale: 2
                ),
                date: now,
                inFlight: false
            ).isCaptureRequested
        )
    }

    @Test func matchingFreshSnapshotIsReused() {
        let fresh = state(
            style: .menuBar,
            snapshotKey: key,
            date: now.addingTimeInterval(-299),
            inFlight: false
        )
        let stale = state(
            style: .menuBar,
            snapshotKey: key,
            date: now.addingTimeInterval(-300),
            inFlight: false
        )
        #expect(!fresh.isCaptureRequested)
        #expect(stale.isCaptureRequested)
    }

    @Test func anInFlightCaptureCoalescesNewRequests() {
        #expect(!state(style: .menuBar, snapshotKey: nil, date: nil, inFlight: true).isCaptureRequested)
        #expect(!state(style: .menuBar, snapshotKey: key, date: now, inFlight: true).isCaptureRequested)
    }

    private func state(
        style: ScreenshotShelfSurfaceStyle,
        snapshotKey: ScreenshotShelfWallpaperCacheKey?,
        date: Date?,
        inFlight: Bool
    ) -> ScreenshotShelfWallpaperCaptureState {
        ScreenshotShelfWallpaperCaptureState(
            style: style,
            snapshotKey: snapshotKey,
            snapshotDate: date,
            requiredKey: key,
            now: now,
            ttl: ttl,
            isCaptureInFlight: inFlight
        )
    }
}

private extension ScreenshotShelfWallpaperCaptureState {
    var isCaptureRequested: Bool {
        ScreenshotShelfWallpaperCapturePolicy.shouldCapture(self)
    }
}

struct WallpaperCompletionPolicyTests {
    private let key = ScreenshotShelfWallpaperCacheKey(
        displayID: 2,
        sourceRect: CGRect(x: 0, y: 0, width: 100, height: 50),
        scale: 2
    )
    private let other = ScreenshotShelfWallpaperCacheKey(
        displayID: 2,
        sourceRect: CGRect(x: 0, y: 0, width: 200, height: 50),
        scale: 2
    )

    @Test func aMatchingGenerationAndKeyPublishes() {
        #expect(decide() == .publish)
    }

    @Test func staleGenerationOrInactiveStyleDiscards() {
        #expect(decide(generation: false) == .discard)
        #expect(decide(style: false) == .discard)
    }

    @Test func aMissingRequiredKeyDiscards() {
        #expect(
            ScreenshotShelfWallpaperCompletionPolicy.decide(
                WallpaperCompletionRequest(
                    generationMatches: true,
                    styleIsMenuBar: true,
                    capturedKey: key,
                    requiredKey: nil,
                    capturedDisplayID: 2,
                    activeDisplayID: nil,
                    activeDisplayResolvable: true
                )
            ) == .discard
        )
    }

    @Test func aPanelChangeRetries() {
        #expect(decide(required: other) == .retry)
    }

    @Test func aDisplayHandoffRetriesOnlyWhenTheNewDisplayResolves() {
        #expect(decide(active: 7, resolvable: true) == .retry)
        #expect(decide(active: 7, resolvable: false) == .discard)
        #expect(decide(active: nil, resolvable: false) == .publish)
    }

    private func decide(
        generation: Bool = true,
        style: Bool = true,
        required: ScreenshotShelfWallpaperCacheKey? = nil,
        active: CGDirectDisplayID? = nil,
        resolvable: Bool = true
    ) -> WallpaperCompletionDecision {
        ScreenshotShelfWallpaperCompletionPolicy.decide(
            WallpaperCompletionRequest(
                generationMatches: generation,
                styleIsMenuBar: style,
                capturedKey: key,
                requiredKey: required ?? key,
                capturedDisplayID: 2,
                activeDisplayID: active,
                activeDisplayResolvable: resolvable
            )
        )
    }
}
