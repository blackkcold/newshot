import AppKit
import BarcodeCore
import CaptureCore
import Foundation
import OCRCore
import SharedKit

// MARK: - CaptureViewModel Context Actions

extension CaptureViewModel {
    /// Runs local recognition on a confirmed capture image and returns the ranked
    /// capture-time actions. It never reads other screens, the clipboard or the
    /// library, and returns an empty array silently when the feature is off or
    /// nothing is recognized.
    func detectContextActions(in image: CGImage) async -> [CaptureContextAction] {
        guard FlowPreferences.shared.isActive(.suggestions) else { return [] }

        let ocrResult = try? await ocrPipeline.recognize(
            image,
            options: Self.currentOCROptions()
        )
        let barcodeResults = (try? await barcodeEngine.detect(in: image, types: [])) ?? []

        var hasTable = false
        if let ocrResult, !ocrResult.text.isEmpty {
            let lines = TableLayout.lines(from: ocrResult)
            let rows = TableLayout.rows(from: lines)
            let size = CGSize(width: image.width, height: image.height)
            if rows.count >= 2,
                let template = TableLayout.makeTemplate(from: rows, imageSize: size),
                template.columns.count >= 2
            {
                hasTable = true
            }
        }

        return CaptureContextActionBuilder.build(
            hasTable: hasTable,
            ocrText: ocrResult?.text ?? "",
            barcodePayloads: BarcodePayloadFormatter.payloads(from: barcodeResults)
        )
    }

    /// Detects actions on a region while the selection overlay is still active.
    /// The region is cropped from the already-precaptured frozen screen when
    /// possible, otherwise a live region recapture is used.
    func detectContextActions(
        for quartzRect: CGRect,
        normalizedPath: [CGPoint]?,
        fallbackCapture: @escaping @MainActor (CGRect) async -> CGImage?
    ) async -> [CaptureContextAction] {
        guard FlowPreferences.shared.isActive(.suggestions) else { return [] }
        var image: CGImage?
        if let fallbackCaptureImage = await fallbackCapture(quartzRect) {
            image = fallbackCaptureImage
        }
        guard let image else { return [] }
        let payloadImage: CGImage
        if let normalizedPath,
            let masked = try? SelectionMaskProcessor.apply(to: image, normalizedPath: normalizedPath)
        {
            payloadImage = masked
        } else {
            payloadImage = image
        }
        return await detectContextActions(in: payloadImage)
    }

    /// Executes one user-chosen context action. Every action is explicit; no
    /// clipboard or browser action runs automatically. Network is never used by
    /// this helper itself; browser/mail clients only open when clicked.
    func executeContextAction(
        _ action: CaptureContextAction,
        image: CGImage?,
        anchorRect: CGRect? = nil
    ) {
        switch action.kind {
        case .reviewTable:
            guard let image else { return }
            CaptureContextPresenter.shared.showInlineTable(
                image: image,
                anchorRect: anchorRect
            )
        case .openURL(let url), .openBarcodeURL(let url):
            guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
                let host = url.host, !host.isEmpty
            else { return }
            if NSWorkspace.shared.urlForApplication(toOpen: url) != nil {
                NSWorkspace.shared.open(url)
            } else {
                copyContextText(url.absoluteString)
            }
        case .composeEmail(let address):
            guard let encoded = address.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                let url = URL(string: "mailto:\(encoded)")
            else { return }
            NSWorkspace.shared.open(url)
        case .copyVerificationCode(let code), .copyBarcodePayload(let code):
            copyContextText(code)
        case .copyRecognizedText(let text):
            copyContextText(text)
        }
    }

    private func copyContextText(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        showToast(message: AppLocalization.string("Text copied to clipboard"), type: .success)
    }
}
