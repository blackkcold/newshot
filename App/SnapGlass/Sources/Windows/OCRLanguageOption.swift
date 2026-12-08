import SwiftUI

/// A selectable OCR recognition language. `code` is the compact identifier
/// stored in `ocrEnabledLanguages`; Vision resolves it to its full identifier.
enum OCRLanguageOption: String, CaseIterable, Identifiable {
    case english
    case simplifiedChinese
    case traditionalChinese
    case japanese
    case korean

    var id: String { code }

    var code: String {
        switch self {
        case .english: return "en"
        case .simplifiedChinese: return "zh-Hans"
        case .traditionalChinese: return "zh-Hant"
        case .japanese: return "ja"
        case .korean: return "ko"
        }
    }

    var displayName: LocalizedStringKey {
        switch self {
        case .english: "English"
        case .simplifiedChinese: "简体中文"
        case .traditionalChinese: "繁體中文"
        case .japanese: "日本語"
        case .korean: "한국어"
        }
    }
}
