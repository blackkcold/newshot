import AnnotationCore
import AppKit
import BarcodeCore
import CaptureCore
import HistoryCore
import OCRCore
import SharedKit
import SwiftUI

// MARK: - Capture Processing

extension CaptureViewModel {
    // swiftlint:disable:next function_body_length
    func processCapturedImage(
        _ image: CGImage,
        originalImage: CGImage? = nil,
        mockupStyle: MockupStyle? = nil,
        captureMode: CaptureCore.CaptureMode,
        sourceAppName: String? = nil,
        sourceWindowTitle: String? = nil,
        historyModeOverride: String? = nil,
        destination: CaptureDestination = .configured,
        pinRect: CGRect? = nil,
        sourceDisplayID: CGDirectDisplayID? = nil,
        displayScale: CGFloat? = nil,
        contextAction: CaptureContextAction? = nil,
        contextActions: [CaptureContextAction] = [],
        quickAnnotations: [AnnotationNode] = [],
        recognitionImage: CGImage? = nil
    ) async {
        let rawImage = originalImage ?? image
        let recognition = recognitionImage ?? rawImage
        let storedImage = quickAnnotations.isEmpty ? rawImage : image
        // 每次普通发布开一个新代次：事件顺序与耗时只记种类，不记像素或文字。
        CaptureEffectRecorder.shared.beginGeneration()
        let shelfCaptureID = screenshotShelfManager.captureCompleted(
            rawImage,
            presentedImage: image,
            mockupStyle: mockupStyle,
            sourceDisplayID: sourceDisplayID,
            displayScale: displayScale
        )
        CaptureEffectRecorder.shared.record(.shelf)
        let modeDescription = historyModeOverride ?? Self.historyModeDescription(for: captureMode)
        let (shouldOpenEditor, shouldCopyImage) = resolveDestination(destination)
        // Report before the editor opens: the tutorial's next step is the editor
        // banner, and it has to be allowed to appear on the very frame the editor
        // shows, not one evaluation later.
        CaptureEffectRecorder.shared.record(.publish)
        onCapturePublished?(shouldOpenEditor)
        let mockupStyleJSON = mockupStyle.flatMap { style in
            try? JSONEncoder().encode(style)
        }.flatMap { data in
            String(data: data, encoding: .utf8)
        }
        let historyContext = HistorySaveContext(
            modeDescription: modeDescription,
            appName: sourceAppName,
            windowTitle: sourceWindowTitle,
            mockupStyle: mockupStyle,
            mockupStyleJSON: mockupStyleJSON
        )

        if destination == .contextActionOnly {
            let historyID = await saveIfNeeded(
                image: storedImage,
                ocrResult: nil,
                destination: destination,
                imageCopySucceeded: true,
                context: historyContext
            )
            if let shelfCaptureID, let historyID {
                screenshotShelfManager.linkHistory(captureID: shelfCaptureID, historyID: historyID)
            }
            if let contextAction {
                executeContextAction(contextAction, image: recognition, anchorRect: pinRect)
            }
            return
        }

        scheduleContextFollowUp(
            image: recognition,
            initialActions: contextActions,
            destination: destination,
            anchorRect: pinRect
        )

        if destination == .pinOnly, let pinRect {
            CaptureEffectRecorder.shared.record(.pin)
            presentPinnedImage(quickAnnotations.isEmpty ? rawImage : image, pinRect: pinRect)
        }

        let imageCopySucceeded: Bool
        if shouldCopyImage {
            CaptureEffectRecorder.shared.record(.clipboard)
            imageCopySucceeded = await writeImageToClipboard(image)
        } else {
            imageCopySucceeded = true
        }
        presentCopyFeedback(
            imageCopySucceeded: imageCopySucceeded,
            shouldOpenEditor: shouldOpenEditor,
            destination: destination
        )

        if shouldOpenEditor {
            CaptureEffectRecorder.shared.record(.editor)
            openEditorAndFinish(
                image: rawImage,
                annotations: quickAnnotations,
                destination: destination,
                historyContext: historyContext,
                imageCopySucceeded: imageCopySucceeded,
                shelfCaptureID: shelfCaptureID
            )
            return
        }

        CaptureEffectRecorder.shared.record(.ocr)
        let ocrResult = await runOCRAndSuggestions(
            on: recognition,
            shouldOpenEditor: false,
            destination: destination
        )

        // Save before finishing for non-editor destinations: the caller has no
        // window to show while this runs, and pinned captures need the record.
        CaptureEffectRecorder.shared.record(.history)
        let historyID = await saveIfNeeded(
            image: storedImage,
            ocrResult: ocrResult,
            destination: destination,
            imageCopySucceeded: imageCopySucceeded,
            context: historyContext
        )
        if let shelfCaptureID, let historyID {
            screenshotShelfManager.linkHistory(captureID: shelfCaptureID, historyID: historyID)
        }
    }

    /// Links a history record that finished writing after the editor opened.
    private func attachHistoryEntry(_ entryID: UUID, to tabID: UUID) {
        editorWorkspace.attachSourceEntry(entryID, to: tabID)
    }

    /// Opens the editor immediately, then runs OCR/barcode detection and the
    /// history write in the background. The record id is linked afterwards so
    /// "overwrite original" still works.
    private func openEditorAndFinish(  // swiftlint:disable:this function_parameter_count
        image: CGImage,
        annotations: [AnnotationNode],
        destination: CaptureDestination,
        historyContext: HistorySaveContext,
        imageCopySucceeded: Bool,
        shelfCaptureID: UUID?
    ) {
        let tabID = openEditor(
            with: image,
            captureMode: historyContext.modeDescription,
            sourceEntryID: nil,
            mockupStyle: historyContext.mockupStyle,
            annotations: annotations
        )
        Task { [weak self] in
            guard let self else { return }
            CaptureEffectRecorder.shared.record(.ocr)
            let ocrResult = await self.runOCRAndSuggestions(
                on: image,
                shouldOpenEditor: true,
                destination: destination
            )
            CaptureEffectRecorder.shared.record(.history)
            let historyEntryID = await self.saveIfNeeded(
                image: image,
                ocrResult: ocrResult,
                destination: destination,
                imageCopySucceeded: imageCopySucceeded,
                context: historyContext
            )
            if let shelfCaptureID, let historyEntryID {
                self.screenshotShelfManager.linkHistory(
                    captureID: shelfCaptureID,
                    historyID: historyEntryID
                )
            }
            if let historyEntryID, let tabID {
                self.attachHistoryEntry(historyEntryID, to: tabID)
            }
        }
    }

    /// 按真实缩放倍率创建置顶面板（同步，先于历史写入）。
    private func presentPinnedImage(_ image: CGImage, pinRect: CGRect) {
        let displayScale = PinnedImageGeometry.displayScale(
            imagePixelWidth: CGFloat(image.width),
            pointWidth: pinRect.width
        )
        PinnedWindowManager.shared.pin(
            image: image,
            displayScale: displayScale,
            pinRect: pinRect
        )
    }

    private func saveIfNeeded(
        image: CGImage,
        ocrResult: OCRResult?,
        destination: CaptureDestination,
        imageCopySucceeded: Bool,
        context: HistorySaveContext
    ) async -> UUID? {
        let autoSave = Self.boolPreference(
            forKey: PreferenceKeys.historyAutoSave,
            defaultValue: PreferenceDefaults.historyAutoSave
        )
        let saveFullText = Self.boolPreference(
            forKey: PreferenceKeys.historySaveFullText,
            defaultValue: PreferenceDefaults.historySaveFullText
        )
        // Automatic capture paths all honour the switch as read at save time,
        // including captures that waited on async OCR or editor setup.
        // Clipboard-only captures additionally require a successful copy.
        let shouldSaveToHistory = HistoryAutomaticSaveDecision.shouldPersist(
            autoSaveEnabled: autoSave,
            requiresCopySuccess: destination == .clipboardOnly,
            copySucceeded: imageCopySucceeded
        )
        guard shouldSaveToHistory else { return nil }
        return await saveToHistoryAndWait(
            image: image,
            ocrResult: ocrResult,
            saveFullText: saveFullText,
            captureMode: context.modeDescription,
            source: CaptureSourceInfo(
                appName: context.appName,
                windowTitle: context.windowTitle
            ),
            isProtected: destination == .pinOnly,
            mockupStyleJSON: context.mockupStyleJSON
        )
    }

    /// 运行 OCR 并展示条码复制建议，返回 OCR 结果。
    private func runOCRAndSuggestions(
        on image: CGImage,
        shouldOpenEditor: Bool,
        destination: CaptureDestination
    ) async -> OCRResult? {
        guard destination != .pinOnly else { return nil }
        let barcodeResults = shouldOpenEditor ? await detectBarcodesForSuggestion(in: image) : []

        let shouldRunOCR = Self.boolPreference(
            forKey: PreferenceKeys.captureAutoOCR,
            defaultValue: PreferenceDefaults.captureAutoOCR
        )
        let shouldCopyOCRText =
            destination != .clipboardOnly
            && Self.boolPreference(
                forKey: PreferenceKeys.captureCopyOCRText,
                defaultValue: PreferenceDefaults.captureCopyOCRText
            )
        let ocrResult =
            shouldRunOCR
            ? await performOCR(on: image, copyToClipboard: shouldCopyOCRText)
            : nil

        if let payload = BarcodeCopyCandidate.singlePayload(from: barcodeResults) {
            showBarcodeCopySuggestion(payload: payload)
        }
        return ocrResult
    }

    /// Schedules result-driven actions after a confirmed capture. Base capture
    /// flow never waits on this; when no action is recognized, nothing appears.
    private func scheduleContextFollowUp(
        image: CGImage,
        initialActions: [CaptureContextAction],
        destination: CaptureDestination,
        anchorRect: CGRect? = nil
    ) {
        guard FlowPreferences.shared.isActive(.suggestions),
            destination != .pinOnly,
            destination != .contextActionOnly
        else { return }
        let show: ([CaptureContextAction]) -> Void = { [weak self] actions in
            let resolved = CaptureContextActionBuilder.refreshedForTableAvailability(
                actions,
                tableAvailable: TableAutomationGate().isAuthorized
            )
            guard !resolved.isEmpty else { return }
            CaptureContextPresenter.shared.showFollowUp(
                actions: resolved,
                anchorRect: anchorRect
            ) { [weak self] action in
                self?.executeContextAction(action, image: image, anchorRect: anchorRect)
            }
        }
        if !initialActions.isEmpty {
            show(initialActions)
            return
        }
        Task { [weak self] in
            guard let self else { return }
            let actions = await self.detectContextActions(in: image)
            guard !Task.isCancelled else { return }
            show(actions)
        }
    }

    /// 根据目标解析是否打开编辑器与是否复制图片。
    private func resolveDestination(_ destination: CaptureDestination) -> (openEditor: Bool, copyImage: Bool) {
        switch destination {
        case .configured:
            return (
                Self.boolPreference(
                    forKey: PreferenceKeys.captureOpenEditor,
                    defaultValue: PreferenceDefaults.captureOpenEditor
                ),
                Self.boolPreference(
                    forKey: PreferenceKeys.captureCopyToClipboard,
                    defaultValue: PreferenceDefaults.captureCopyToClipboard
                )
            )
        case .clipboardOnly:
            return (false, true)
        case .editorOnly:
            return (true, false)
        case .pinOnly:
            return (false, false)
        case .contextActionOnly:
            return (false, false)
        }
    }

    /// Presents the copy/editor success or failure toast after a capture.
    private func presentCopyFeedback(
        imageCopySucceeded: Bool,
        shouldOpenEditor: Bool,
        destination: CaptureDestination
    ) {
        guard destination != .pinOnly, destination != .contextActionOnly else { return }
        // Opening the editor is itself the success feedback, so suppress the
        // success toast to avoid it overlapping the editor UI. Failure to copy
        // (when copying was requested) is still surfaced as an error toast.
        if !imageCopySucceeded {
            showToast(
                message: AppLocalization.string("Unable to copy image"),
                type: .error
            )
        } else if !shouldOpenEditor {
            let completionMessage: String
            if destination == .clipboardOnly {
                completionMessage = AppLocalization.string("Screenshot copied to clipboard")
            } else {
                completionMessage = AppLocalization.string("Capture successful")
            }
            showToast(
                message: completionMessage,
                type: .success
            )
        }
    }

}
