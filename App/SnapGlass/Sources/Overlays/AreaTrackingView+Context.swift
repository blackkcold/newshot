import AppKit
import BarcodeCore
import CaptureCore
import OCRCore
import SharedKit

// MARK: - Capture-time context actions

extension AreaTrackingView {
    func currentNormalizedSelectionPath() -> [CGPoint]? {
        guard style == .freeform, !selectionRect.isEmpty else { return nil }
        return freeformPoints.map {
            CGPoint(
                x: ($0.x - selectionRect.minX) / selectionRect.width,
                y: ($0.y - selectionRect.minY) / selectionRect.height
            )
        }
    }

    /// Starts local recognition for the current frozen selection so the action
    /// bar can reveal result-driven actions without blocking the base controls.
    /// When nothing is recognized no extra option is added.
    func startContextDetection() {
        cancelContextDetection()
        guard purpose == .capture,
            phase == .selected,
            selectionRect.width > 5,
            selectionRect.height > 5,
            FlowPreferences.shared.isActive(.suggestions)
        else { return }

        contextGeneration &+= 1
        let generation = contextGeneration
        let revision = contentRevision
        let quartzRect = selectionRects().quartz
        let normalizedPath = currentNormalizedSelectionPath()
        let recapture = onRecaptureRegion

        contextTask = Task { [weak self] in
            guard let self else { return }
            var source = self.precapturedSelectionImage(quartzRect: quartzRect)
            if source == nil, let recapture {
                source = await recapture(quartzRect)
            }
            guard !Task.isCancelled, let source else { return }

            let payloadImage: CGImage
            if let normalizedPath,
                let masked = try? SelectionMaskProcessor.apply(
                    to: source,
                    normalizedPath: normalizedPath
                )
            {
                payloadImage = masked
            } else {
                payloadImage = source
            }

            let actions = await Self.detectContextActions(from: payloadImage)
            guard !Task.isCancelled,
                generation == self.contextGeneration,
                revision == self.contentRevision,
                self.phase == .selected
            else { return }

            self.contextActions = actions
            self.actionBar.setContextActions(actions)
            self.positionActionBar(keepingSide: true)
            self.needsDisplay = true
        }
    }

    func cancelContextDetection() {
        contextTask?.cancel()
        contextTask = nil
        contextGeneration &+= 1
        contextActions = []
        actionBar.setContextActions([])
    }

    /// Refreshes table-action lock metadata live while the action bar is visible.
    func refreshContextTableAvailability() {
        guard !contextActions.isEmpty else { return }
        let refreshed = CaptureContextActionBuilder.refreshedForTableAvailability(
            contextActions,
            tableAvailable: TableAutomationGate().isAuthorized
        )
        guard refreshed != contextActions else { return }
        contextActions = refreshed
        actionBar.setContextActions(refreshed)
    }

    /// Runs OCR once and reuses it for table detection and text actions, while
    /// barcode detection runs against the same local image. Errors are silent:
    /// capture-time suggestions must never interrupt the screenshot flow.
    @MainActor
    private static func detectContextActions(from image: CGImage) async -> [CaptureContextAction] {
        let barcodeEngine = VisionBarcodeEngine()
        async let ocrTask = try? await OCRPipeline(options: OCRSettings.current()).recognize(image)
        async let barcodeTask = try? await barcodeEngine.detect(in: image, types: [])

        let ocrResult = await ocrTask
        let barcodeResults = await barcodeTask ?? []

        var hasTable = TableStructureDetection.hasRuledTable(in: image)
        if !hasTable, let ocrResult, !ocrResult.text.isEmpty {
            let rows = TableLayout.rows(from: TableLayout.lines(from: ocrResult))
            if rows.count >= 2, TableLayout.hasTableLayout(from: rows) {
                hasTable = true
            }
        }

        return CaptureContextActionBuilder.build(
            hasTable: hasTable,
            ocrText: ocrResult?.text ?? "",
            barcodePayloads: BarcodePayloadFormatter.payloads(from: barcodeResults),
            tableAvailable: TableAutomationGate().isAuthorized
        )
    }

    func completeContextAction(_ action: CaptureContextAction) {
        guard purpose == .capture,
            phase == .selected,
            selectionRect.width > 5,
            selectionRect.height > 5
        else { return }

        let result = makeSelectionResult(
            action: .context,
            contextAction: action,
            contextActions: contextActions
        )
        dismissBarcodePanel()
        cancelContextDetection()
        onSelectionComplete?(result)
    }
}
