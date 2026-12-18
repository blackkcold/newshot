import CoreGraphics
import Foundation

enum CaptureOverlayPointerZone: String, Equatable {
    case chrome
    case selectionHandle
    case selection
    case outside
}

enum CapturePointerCursorHint: String, Equatable {
    case arrow
    case crosshair
    case openHand
    case resize
}

struct CaptureOverlayPointerDecision: Equatable {
    let zone: CaptureOverlayPointerZone
    let cursor: CapturePointerCursorHint
    let drawsCrosshair: Bool
    let drawsColorLabel: Bool
    let highlightsHandle: Bool
    let allowsNewSelection: Bool
}

/// Pure hit-testing policy for the capture overlay. Every visible chrome
/// surface (dock, barcode panel, inline text field) wins over the selection:
/// pointer feedback must not draw a crosshair, color sampler or handle cue on
/// top of panel controls.
struct CaptureOverlayPointerPolicy: Equatable {
    let bounds: CGRect
    let selection: CGRect
    let chromeFrames: [CGRect]
    let isMarkupTool: Bool

    func isChrome(at point: CGPoint) -> Bool {
        chromeFrames.contains { !$0.isEmpty && $0.contains(point) }
    }

    func decision(at point: CGPoint, handleHit: Bool = false) -> CaptureOverlayPointerDecision {
        if isChrome(at: point) {
            return CaptureOverlayPointerDecision(
                zone: .chrome,
                cursor: .arrow,
                drawsCrosshair: false,
                drawsColorLabel: false,
                highlightsHandle: false,
                allowsNewSelection: false
            )
        }
        guard bounds.contains(point) else {
            return CaptureOverlayPointerDecision(
                zone: .outside,
                cursor: .crosshair,
                drawsCrosshair: true,
                drawsColorLabel: true,
                highlightsHandle: false,
                allowsNewSelection: false
            )
        }
        if handleHit {
            return CaptureOverlayPointerDecision(
                zone: .selectionHandle,
                cursor: .resize,
                drawsCrosshair: false,
                drawsColorLabel: true,
                highlightsHandle: true,
                allowsNewSelection: false
            )
        }
        if selection.contains(point) {
            return CaptureOverlayPointerDecision(
                zone: .selection,
                cursor: isMarkupTool ? .crosshair : .openHand,
                drawsCrosshair: true,
                drawsColorLabel: true,
                highlightsHandle: false,
                allowsNewSelection: true
            )
        }
        return CaptureOverlayPointerDecision(
            zone: .outside,
            cursor: .crosshair,
            drawsCrosshair: true,
            drawsColorLabel: true,
            highlightsHandle: false,
            allowsNewSelection: true
        )
    }
}
