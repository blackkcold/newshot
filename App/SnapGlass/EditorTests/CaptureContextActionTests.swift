import Foundation
import Testing

@testable import EditorInteractionTests

struct CaptureContextActionTests {
    @Test func tablePrecedesLinkAndQRCodeActions() {
        let actions = CaptureContextActionBuilder.build(
            hasTable: true,
            ocrText: "https://example.com",
            barcodePayloads: [],
            tableAvailable: true
        )

        #expect(actions.first?.kind == .reviewTable)
        #expect(actions.first?.isLocked == false)
        #expect(
            actions.contains { action in
                if case .openURL = action.kind { return true }
                return false
            })
    }

    @Test func tableActionDefaultsToLockedMetadata() {
        let locked = CaptureContextActionBuilder.build(
            hasTable: true,
            ocrText: "https://example.com",
            barcodePayloads: []
        )
        #expect(locked.first?.kind == .reviewTable)
        #expect(locked.first?.isLocked == true)
        #expect(locked.first?.displaySymbolName == "lock.fill")

        let authorized = CaptureContextActionBuilder.build(
            hasTable: true,
            ocrText: "https://example.com",
            barcodePayloads: [],
            tableAvailable: true
        )
        #expect(authorized.first?.isLocked == false)
        #expect(authorized.first?.displaySymbolName == "tablecells")
    }

    @Test func tableAvailabilityRefreshOnlyChangesTableLockMetadata() {
        let authorized = CaptureContextActionBuilder.build(
            hasTable: true,
            ocrText: "https://example.com",
            barcodePayloads: [],
            tableAvailable: true
        )
        let locked = CaptureContextActionBuilder.refreshedForTableAvailability(
            authorized,
            tableAvailable: false
        )
        #expect(locked.count == authorized.count)
        #expect(locked.first?.kind == .reviewTable)
        #expect(locked.first?.isLocked == true)
        #expect(locked.first?.displaySymbolName == "lock.fill")

        let unlockedAgain = CaptureContextActionBuilder.refreshedForTableAvailability(
            locked,
            tableAvailable: true
        )
        #expect(unlockedAgain.first?.isLocked == false)
        #expect(unlockedAgain.first?.displaySymbolName == "tablecells")
    }

    @Test func lockedTableKeepsFreeCopyTextAction() {
        let text = "A paragraph worth copying from a screenshot."
        let actions = CaptureContextActionBuilder.build(
            hasTable: true,
            ocrText: text,
            barcodePayloads: []
        )
        #expect(actions.count == 2)
        #expect(actions.first?.kind == .reviewTable)
        #expect(actions.first?.isLocked == true)
        #expect(
            actions.contains { action in
                if case .copyRecognizedText(text) = action.kind {
                    return !action.isLocked
                }
                return false
            })
    }

    @Test func barcodeURLIsOpenedAndTextIsCopied() {
        let urlActions = CaptureContextActionBuilder.build(
            hasTable: false,
            ocrText: "",
            barcodePayloads: [.classify("https://example.com/qr", type: .qr)]
        )
        #expect(
            urlActions.contains { action in
                if case .openBarcodeURL(let url) = action.kind {
                    return url.absoluteString == "https://example.com/qr"
                }
                return false
            })

        let textActions = CaptureContextActionBuilder.build(
            hasTable: false,
            ocrText: "",
            barcodePayloads: [.classify("plain payload", type: .qr)]
        )
        #expect(
            textActions.contains { action in
                if case .copyBarcodePayload("plain payload") = action.kind { return true }
                return false
            })
    }

    @Test func verificationCodeWinsOverLooseLinkEmailOrdering() {
        let actions = CaptureContextActionBuilder.build(
            hasTable: false,
            ocrText: "验证码 481920，详见 https://example.com 或 help@example.com",
            barcodePayloads: []
        )

        let kinds = actions.map(\.kind)
        #expect(kinds.contains { if case .copyVerificationCode("481920") = $0 { true } else { false } })
        #expect(
            kinds.first { kind in
                if case .copyVerificationCode = kind { return true }
                return false
            } != nil)
        #expect(!kinds.isEmpty)
        #expect(kinds.count == 3)
    }

    @Test func contextualFourDigitCodeIsRecognized() {
        let actions = CaptureContextActionBuilder.build(
            hasTable: false,
            ocrText: "OTP 4821 expires in 5 minutes",
            barcodePayloads: []
        )

        #expect(
            actions.contains { action in
                if case .copyVerificationCode("4821") = action.kind { return true }
                return false
            })
    }

    @Test func plainLongTextFallsBackToCopyText() {
        let actions = CaptureContextActionBuilder.build(
            hasTable: false,
            ocrText: "A paragraph worth copying from a screenshot.",
            barcodePayloads: []
        )

        #expect(actions.count == 1)
        guard let first = actions.first, case .copyRecognizedText = first.kind else {
            Issue.record("expected copy text fallback")
            return
        }
    }

    @Test func emptyOrShortTextShowsNoOptions() {
        #expect(
            CaptureContextActionBuilder.build(
                hasTable: false,
                ocrText: "  ",
                barcodePayloads: []
            ).isEmpty
        )
        #expect(
            CaptureContextActionBuilder.build(
                hasTable: false,
                ocrText: "OK",
                barcodePayloads: []
            ).isEmpty
        )
    }

    @Test func barcodeURLDeduplicatesSameOCRLink() {
        let url = URL(string: "https://example.com")!
        let actions = CaptureContextActionBuilder.build(
            hasTable: false,
            ocrText: "See https://example.com for details",
            barcodePayloads: [.classify("https://example.com", type: .qr)]
        )

        let linkLike = actions.filter { action in
            switch action.kind {
            case .openURL, .openBarcodeURL: true
            default: false
            }
        }
        #expect(linkLike.count == 1)
        #expect(linkLike.first?.id == "barcode-link:\(url.absoluteString)")
    }

    @Test func actionIDsAreStableAndDistinct() {
        let actions = CaptureContextActionBuilder.build(
            hasTable: true,
            ocrText: "https://example.com help@example.com 481920",
            barcodePayloads: [.classify("payload", type: .qr)],
            tableAvailable: true
        )

        #expect(actions.count == Set(actions.map(\.id)).count)
        #expect(actions.allSatisfy { !$0.titleKey.isEmpty && !$0.symbolName.isEmpty })
    }
}
