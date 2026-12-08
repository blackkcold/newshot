import CaptureCore
import Testing

@MainActor
struct ScreenshotShelfDragLifecycleTests {
    @Test func tongueDragOverlayDropsTheRailHanger() {
        #expect(!ScreenshotShelfDragOverlayChrome.showsHanger(usesTongueSurface: true))
        #expect(ScreenshotShelfDragOverlayChrome.hangerHeight(usesTongueSurface: true) == 0)
    }

    @Test func railDragOverlayKeepsTheRailHanger() {
        #expect(ScreenshotShelfDragOverlayChrome.showsHanger(usesTongueSurface: false))
        #expect(
            ScreenshotShelfDragOverlayChrome.hangerHeight(usesTongueSurface: false)
                == ScreenshotShelfMetrics.hangerHeight
        )
    }

    @Test func lostMouseUpEndsOnlyALiveLocalDrag() {
        #expect(
            ScreenshotShelfDragWatchdog.shouldEndLocalDrag(
                previewExists: true,
                nativeDragExists: false,
                pressedMouseButtons: 0
            )
        )
        #expect(
            !ScreenshotShelfDragWatchdog.shouldEndLocalDrag(
                previewExists: true,
                nativeDragExists: false,
                pressedMouseButtons: 1
            )
        )
        #expect(
            !ScreenshotShelfDragWatchdog.shouldEndLocalDrag(
                previewExists: true,
                nativeDragExists: true,
                pressedMouseButtons: 0
            )
        )
        #expect(
            !ScreenshotShelfDragWatchdog.shouldEndLocalDrag(
                previewExists: false,
                nativeDragExists: false,
                pressedMouseButtons: 0
            )
        )
    }
}
