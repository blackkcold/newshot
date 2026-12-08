import Foundation
import Testing

@testable import CaptureCore

/// Pins when the card row may appear while the tongue grows into the panel.
///
/// The window snaps to its final size before the glass animates, so a card row that is already
/// visible at p=0 stands at full panel coordinates while the glass is still small: the cards then
/// stick out on both sides and below the glass. The row therefore stays hidden until the glass
/// has nearly finished, hides at once when the shelf folds, and a quick hover in and out must
/// always end in a consistent state rather than a row stranded invisible.
struct ScreenshotShelfCardRevealTests {
    private let start = Date(timeIntervalSinceReferenceDate: 9_000)

    @Test func expansionKeepsTheRowHiddenUntilTheRevealDelayElapses() {
        var reveal = ScreenshotShelfCardReveal()
        reveal.scheduleReveal(now: start)

        // The row is hidden the moment the glass starts growing, not after the sleep begins.
        #expect(!reveal.isVisible)
        #expect(reveal.isPendingReveal)

        // 0.25s is still before the 0.26s deadline: the glass is at ~85%, not settled.
        let revealedTooEarly = reveal.revealIfDue(now: start.addingTimeInterval(0.25))
        #expect(!revealedTooEarly)
        #expect(!reveal.isVisible)

        let revealed = reveal.revealIfDue(now: start.addingTimeInterval(0.26))
        #expect(revealed)
        #expect(reveal.isVisible)
        #expect(!reveal.isPendingReveal)
    }

    @Test func collapseHidesImmediatelyAndCancelsAPendingReveal() {
        var reveal = ScreenshotShelfCardReveal()
        reveal.scheduleReveal(now: start)
        #expect(!reveal.isVisible)

        reveal.hide()

        #expect(!reveal.isVisible)
        #expect(!reveal.isPendingReveal)
        // A cancelled reveal never fires later and never strands the row visible mid-collapse.
        let revealedAfterCancel = reveal.revealIfDue(now: start.addingTimeInterval(1))
        #expect(!revealedAfterCancel)
        #expect(!reveal.isVisible)
    }

    @Test func aQuickReopenStartsAFreshRevealAfterACancel() {
        var reveal = ScreenshotShelfCardReveal()

        // First expansion, then a collapse before the reveal could fire.
        reveal.scheduleReveal(now: start)
        reveal.hide()

        // Reopen 0.1s later: the new deadline is measured from the new expansion, so the old
        // deadline cannot reveal the row early.
        let reopenedAt = start.addingTimeInterval(0.1)
        reveal.scheduleReveal(now: reopenedAt)
        #expect(!reveal.isVisible)
        let revealedOnOldDeadline = reveal.revealIfDue(now: start.addingTimeInterval(0.3))
        #expect(!revealedOnOldDeadline)
        let revealedOnNewDeadline = reveal.revealIfDue(now: reopenedAt.addingTimeInterval(0.26))
        #expect(revealedOnNewDeadline)
        #expect(reveal.isVisible)
    }

    @Test func showingImmediatelyRevealsWithoutWaiting() {
        var reveal = ScreenshotShelfCardReveal()
        reveal.scheduleReveal(now: start)

        reveal.show()

        #expect(reveal.isVisible)
        #expect(!reveal.isPendingReveal)
        let revealedAgain = reveal.revealIfDue(now: start)
        #expect(!revealedAgain)
    }

    @Test func theDefaultStateShowsTheRailRow() {
        let reveal = ScreenshotShelfCardReveal()
        #expect(reveal.isVisible)
        #expect(!reveal.isPendingReveal)
    }

    @Test func theRevealDelayMatchesTheGlassSpringCheckpoint() {
        // The glass uses `.spring(response: 0.42, dampingFraction: 0.8)`; 0.26s is roughly 85% of
        // that response, the point where the row can fade in without poking past the outline.
        #expect(ScreenshotShelfCardReveal.revealDelay == 0.26)
        #expect(ScreenshotShelfCardReveal.fadeDuration == 0.12)
    }
}
