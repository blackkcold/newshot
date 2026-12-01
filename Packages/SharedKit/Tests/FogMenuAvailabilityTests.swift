import Foundation
import Testing

@testable import SharedKit

/// Pins the rules that decide which actions can run and whether the menu may
/// open at all. Availability never removes a slot, because the ring geometry
/// must stay stable while the user is aiming.
struct FogMenuAvailabilityTests {
    private func input(
        isCapturing: Bool = false,
        isScrollCaptureActive: Bool = false,
        canStartRecording: Bool = true,
        isScreenshotShelfEnabled: Bool = true,
        canToggleScreenshotShelf: Bool = true,
        isScreenshotShelfBlockedByEditor: Bool = false
    ) -> FogMenuAvailabilityInput {
        FogMenuAvailabilityInput(
            isCapturing: isCapturing,
            isScrollCaptureActive: isScrollCaptureActive,
            canStartRecording: canStartRecording,
            isScreenshotShelfEnabled: isScreenshotShelfEnabled,
            canToggleScreenshotShelf: canToggleScreenshotShelf,
            isScreenshotShelfBlockedByEditor: isScreenshotShelfBlockedByEditor
        )
    }

    /// An idle app offers every action.
    @Test func idleAppOffersEveryAction() {
        let items = FogMenuAvailabilityPolicy.items(
            for: FogMenuConfiguration.default,
            input: .available
        )

        #expect(items.count == FogMenuActionID.allCases.count)
        #expect(items.map(\.action) == FogMenuActionID.defaultOrder)
        #expect(items.allSatisfy { $0.isAvailable })
        #expect(items.allSatisfy { $0.unavailableReason == nil })
    }

    /// Each action has a rule: a fully blocked snapshot still resolves all
    /// eight items without dropping or duplicating any, and the two actions
    /// that always open are the only ones left available.
    @Test func everyActionHasAResolvedRule() {
        let blocked = input(
            isCapturing: true,
            isScrollCaptureActive: true,
            canStartRecording: false,
            isScreenshotShelfEnabled: false,
            canToggleScreenshotShelf: false,
            isScreenshotShelfBlockedByEditor: true
        )
        let items = FogMenuAvailabilityPolicy.items(
            for: FogMenuConfiguration.default,
            input: blocked
        )

        #expect(items.count == 8)
        #expect(Set(items.map(\.action)).count == 8)
        for item in items {
            #expect(item.isAvailable == (item.unavailableReason == nil))
        }

        let alwaysOpen = items.filter { $0.action == .clipboardOCR || $0.action == .history }
        #expect(alwaysOpen.count == 2)
        #expect(alwaysOpen.allSatisfy { $0.isAvailable })
        #expect(
            items.filter { $0.action != .clipboardOCR && $0.action != .history }
                .allSatisfy { !$0.isAvailable })
    }

    /// A capture blocks only the three capture actions.
    @Test func captureInProgressBlocksCaptureActions() {
        let state = input(isCapturing: true)

        for action in [FogMenuActionID.area, .window, .fullscreen] {
            let item = FogMenuAvailabilityPolicy.item(for: action, input: state)
            #expect(!item.isAvailable)
            #expect(item.unavailableReason == .captureInProgress)
        }
        for action in [FogMenuActionID.clipboardOCR, .history] {
            #expect(FogMenuAvailabilityPolicy.item(for: action, input: state).isAvailable)
        }
        #expect(FogMenuAvailabilityPolicy.item(for: .screenRecording, input: state).isAvailable)
    }

    /// A scrolling capture owns the same screen state and is reported with its
    /// own reason.
    @Test func scrollCaptureBlocksCaptureActionsWithItsOwnReason() {
        let state = input(isScrollCaptureActive: true)

        for action in [FogMenuActionID.area, .window, .fullscreen] {
            let item = FogMenuAvailabilityPolicy.item(for: action, input: state)
            #expect(item.unavailableReason == .scrollCaptureActive)
        }
    }

    /// A plain capture is the more specific reason when both are true.
    @Test func captureReasonWinsOverScrollCaptureReason() {
        let state = input(isCapturing: true, isScrollCaptureActive: true)

        #expect(
            FogMenuAvailabilityPolicy.item(for: .area, input: state).unavailableReason
                == .captureInProgress)
    }

    /// Recording availability is a single switch for both recording actions.
    @Test func recordingBusyBlocksBothRecordingActions() {
        let state = input(canStartRecording: false)

        for action in [FogMenuActionID.screenRecording, .audioRecording] {
            let item = FogMenuAvailabilityPolicy.item(for: action, input: state)
            #expect(!item.isAvailable)
            #expect(item.unavailableReason == .recordingBusy)
        }
        #expect(FogMenuAvailabilityPolicy.item(for: .area, input: state).isAvailable)
    }

    /// Clipboard OCR and history always open; their own flows report failures.
    @Test func clipboardAndHistoryStayAvailableInEveryState() {
        let states = [
            input(),
            input(isCapturing: true),
            input(isScrollCaptureActive: true),
            input(canStartRecording: false),
            input(isScreenshotShelfEnabled: false, canToggleScreenshotShelf: false),
        ]

        for state in states {
            #expect(FogMenuAvailabilityPolicy.item(for: .clipboardOCR, input: state).isAvailable)
            #expect(FogMenuAvailabilityPolicy.item(for: .history, input: state).isAvailable)
        }
    }

    /// Shelf reasons use the documented precedence: disabled, then editor,
    /// then "nothing to toggle".
    @Test func screenshotShelfReasonsUseTheMostSpecificCause() {
        let allThree = input(
            isScreenshotShelfEnabled: false,
            canToggleScreenshotShelf: false,
            isScreenshotShelfBlockedByEditor: true
        )
        #expect(
            FogMenuAvailabilityPolicy.item(for: .screenshotShelf, input: allThree)
                .unavailableReason == .shelfDisabled)

        let editorAndEmpty = input(
            canToggleScreenshotShelf: false,
            isScreenshotShelfBlockedByEditor: true
        )
        #expect(
            FogMenuAvailabilityPolicy.item(for: .screenshotShelf, input: editorAndEmpty)
                .unavailableReason == .editorOpen)

        let nothingToToggle = input(canToggleScreenshotShelf: false)
        #expect(
            FogMenuAvailabilityPolicy.item(for: .screenshotShelf, input: nothingToToggle)
                .unavailableReason == .shelfUnavailable)

        #expect(FogMenuAvailabilityPolicy.item(for: .screenshotShelf, input: input()).isAvailable)
    }

    /// Unavailable items keep their slot and order; nothing is filtered out.
    @Test func unavailableItemsKeepTheirSlot() {
        let configuration = FogMenuConfiguration(
            isEnabled: true,
            itemCount: 4,
            order: [.area, .window, .history, .screenshotShelf]
                + FogMenuActionID.allCases.filter {
                    $0 != .area && $0 != .window && $0 != .history && $0 != .screenshotShelf
                }
        ).sanitized()

        let items = FogMenuAvailabilityPolicy.items(
            for: configuration,
            input: input(isCapturing: true, canToggleScreenshotShelf: false)
        )

        #expect(items.count == configuration.visibleActions.count)
        #expect(items.map(\.action) == configuration.visibleActions)
        #expect(items[0].action == .area)
        #expect(items[0].unavailableReason == .captureInProgress)
        #expect(items[2].action == .history)
        #expect(items[2].isAvailable)
    }

    /// The shortcut opens only when enabled, idle, and the ring can hold 4–8.
    @Test func presentationPolicyGuardsTheShortcut() {
        let idle = FogMenuAvailabilityInput.available

        #expect(
            FogMenuPresentationPolicy.canOpen(
                configuration: FogMenuConfiguration.default, input: idle))
        #expect(
            !FogMenuPresentationPolicy.canOpen(
                configuration: FogMenuConfiguration(isEnabled: false, itemCount: 8, order: []),
                input: idle
            ))
        #expect(
            !FogMenuPresentationPolicy.canOpen(
                configuration: FogMenuConfiguration.default,
                input: input(isCapturing: true)
            ))
        #expect(
            !FogMenuPresentationPolicy.canOpen(
                configuration: FogMenuConfiguration.default,
                input: input(isScrollCaptureActive: true)
            ))
    }

    /// An out-of-range stored count is repaired before the guard counts it, so
    /// the guard always sees 4–8 visible actions.
    @Test func presentationPolicyUsesTheSanitizedVisibleCount() {
        for requested in [-10, 0, 1, 3, 4, 8, 9, 100] {
            let configuration = FogMenuConfiguration(
                isEnabled: true,
                itemCount: requested,
                order: FogMenuActionID.defaultOrder
            )
            #expect(
                FogMenuPresentationPolicy.canOpen(
                    configuration: configuration,
                    input: .available
                ))
        }
    }

    /// Reason keys and action keys stay distinct, so the center label and
    /// VoiceOver can never read the wrong sentence.
    @Test func availabilityReasonKeysAreStable() {
        let reasons: [FogMenuUnavailableReason] = [
            .captureInProgress, .scrollCaptureActive, .recordingBusy,
            .shelfDisabled, .shelfUnavailable, .editorOpen,
        ]

        #expect(Set(reasons.map(\.localizationKey)).count == reasons.count)
        #expect(reasons.allSatisfy { !$0.localizationKey.isEmpty })
    }
}
