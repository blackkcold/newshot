import Foundation
import Testing

@testable import CaptureCore

/// Pins the only decision the idle shelf still needs: whether a collapsed shelf may expand again.
///
/// Both idle surfaces now own their own window and receive real tracking-area events, so the
/// policy no longer distinguishes the rail from the tongue: no surface needs a click-through
/// window or a pointer monitor, and both must be re-armed after a collapse. Keeping the surface
/// in the test proves the two cannot drift apart again.
struct ScreenshotShelfInputPolicyTests {
    @Test func bothIdleSurfacesAllowExpansion() {
        for usesTongue in [true, false] {
            let intent = intent(mode: .collapsed, usesTongue: usesTongue)

            #expect(intent.allowsExpansion, "usesTongueSurface \(usesTongue)")
            // The intent carries exactly one decision: whether the shelf may expand.
            #expect(intent == ScreenshotShelfInputIntent(allowsExpansion: true))
        }
    }

    @Test func expandedShelfNeverExpandsAgain() {
        #expect(!intent(mode: .expanded).allowsExpansion)
    }

    @Test func menuTrackingSuspendsExpansion() {
        #expect(!intent(mode: .collapsed, isMenuTracking: true).allowsExpansion)
    }

    @Test func anUnsettledShelfNeverExpands() {
        #expect(!intent(mode: .collapsed, isSettled: false).allowsExpansion)
    }

    private func intent(
        mode: ScreenshotShelfMode,
        usesTongue: Bool = true,
        isSettled: Bool = true,
        isMenuTracking: Bool = false
    ) -> ScreenshotShelfInputIntent {
        ScreenshotShelfInputPolicy.intent(
            mode: mode,
            usesTongueSurface: usesTongue,
            collapseToRail: true,
            isSettled: isSettled,
            isMenuTracking: isMenuTracking
        )
    }
}
