import CoreGraphics
import Testing

struct AreaSelectionClickDeferralTests {
    private let actionButton = CGRect(x: 10, y: 10, width: 70, height: 32)
    private let otherActionButton = CGRect(x: 90, y: 10, width: 70, height: 32)
    private let reuseButton = CGRect(x: 310, y: 10, width: 90, height: 32)
    private let selection = CGRect(x: 100, y: 100, width: 200, height: 150)

    @Test func actionBarClickResolvesOnMouseUpInsideSameButton() {
        var state = AreaSelectionClickDeferral()
        state.deferClick(.actionBar, targetFrame: actionButton)

        let resolved = state.resolve(point: CGPoint(x: 30, y: 20))

        #expect(resolved == .actionBar)
        #expect(state.pending == nil)
    }

    @Test func slightPointerMovementInsideButtonStillResolves() {
        var state = AreaSelectionClickDeferral()
        state.deferClick(.actionBar, targetFrame: actionButton)

        // AppKit emits mouseDragged for small hand jitter. The view no longer
        // cancels blindly; releasing inside the same control must still click.
        #expect(
            state.resolve(point: CGPoint(x: actionButton.midX, y: actionButton.midY))
                == .actionBar
        )
    }

    @Test func releasingOverAnotherButtonDoesNotTriggerIt() {
        var state = AreaSelectionClickDeferral()
        state.deferClick(.actionBar, targetFrame: actionButton)

        #expect(state.resolve(point: CGPoint(x: 120, y: 20)) == nil)
        #expect(otherActionButton.contains(CGPoint(x: 120, y: 20)))
    }

    @Test func clickDraggedOutsideButtonIsCancelled() {
        var state = AreaSelectionClickDeferral()
        state.deferClick(.actionBar, targetFrame: actionButton)

        #expect(state.resolve(point: CGPoint(x: 500, y: 500)) == nil)
        #expect(state.pending == nil)
    }

    @Test func reuseBarClickResolvesOnceInsideSameButton() {
        var state = AreaSelectionClickDeferral()
        state.deferClick(.reuseBar, targetFrame: reuseButton)

        #expect(state.resolve(point: CGPoint(x: 320, y: 20)) == .reuseBar)
        #expect(state.resolve(point: CGPoint(x: 320, y: 20)) == nil)
    }

    @Test func doubleClickCopyResolvesOnlyInsideSelection() {
        var state = AreaSelectionClickDeferral()
        state.deferClick(.doubleClickCopy, targetFrame: selection)
        #expect(state.resolve(point: CGPoint(x: 150, y: 150)) == .doubleClickCopy)

        state.deferClick(.doubleClickCopy, targetFrame: selection)
        #expect(state.resolve(point: CGPoint(x: 20, y: 20)) == nil)
    }

    @Test func barcodeFallbackClickResolvesOnlyInsideSameControl() {
        var state = AreaSelectionClickDeferral()
        let copyButton = CGRect(x: 20, y: 20, width: 80, height: 24)
        state.deferClick(.barcodePanel, targetFrame: copyButton)

        #expect(state.resolve(point: CGPoint(x: 40, y: 30)) == .barcodePanel)
        state.deferClick(.barcodePanel, targetFrame: copyButton)
        #expect(state.resolve(point: CGPoint(x: 200, y: 30)) == nil)
    }

    @Test func dragCancelsAnyPendingClick() {
        var state = AreaSelectionClickDeferral()
        state.deferClick(.doubleClickCopy, targetFrame: selection)
        state.cancel()

        #expect(state.resolve(point: CGPoint(x: 150, y: 150)) == nil)
    }
}
