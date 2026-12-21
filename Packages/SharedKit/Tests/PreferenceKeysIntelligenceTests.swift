import Testing

@testable import SharedKit

/// 锁定智能能力（Intelligence）偏好键与默认值的两个不变量。
///
/// 每个 `FlowFeature` 都必须有自己的键：共用键会让「只开摘取」意外打开云上传，
/// 而键名一旦漂移，用户已有的选择就会在读不到时静默回到默认。默认值全为
/// `false` 是同一件事的另一半——任何一项都不能因为升级而自动开启。
struct PreferenceKeysIntelligenceTests {
    /// `FlowFeature` 的 12 个 case（rawValue）与它对应的偏好键。
    ///
    /// 这里照抄 App 目标的 `FlowFeature.preferenceKey` 映射，因为 `SharedKit`
    /// 不能依赖 App 目标；键名本身就是两个目标之间的契约。
    private static let flowFeatureKeys: [(feature: String, key: String)] = [
        ("lift", PreferenceKeys.flowLift),
        ("reuse", PreferenceKeys.flowReuse),
        ("parts", PreferenceKeys.flowParts),
        ("batch", PreferenceKeys.flowBatch),
        ("suggestions", PreferenceKeys.flowSuggestions),
        ("autoTitle", PreferenceKeys.flowAutoTitle),
        ("localIndex", PreferenceKeys.flowLocalIndex),
        ("speech", PreferenceKeys.flowSpeech),
        ("searchableText", PreferenceKeys.flowSearchableText),
        ("visualIndex", PreferenceKeys.flowVisualIndex),
        ("hostedText", PreferenceKeys.flowHostedText),
        ("hostedImage", PreferenceKeys.flowHostedImage),
    ]

    @Test func everyFlowFeatureOwnsADistinctNamespacedKey() {
        let keys = Self.flowFeatureKeys.map(\.key)

        #expect(Self.flowFeatureKeys.count == 12)
        #expect(Set(keys).count == keys.count)
        #expect(keys.allSatisfy { $0.hasPrefix("intelligence_") })
        // 键名是「intelligence_ + case rawValue」：改名会立刻在这里失败，
        // 而不是等用户的旧选择读不到时才暴露。
        #expect(
            Self.flowFeatureKeys.allSatisfy {
                $0.key == "intelligence_\($0.feature)"
            }
        )
        // 一次性引导标记不属于任何能力开关，不能和 12 个键撞车。
        #expect(!keys.contains(PreferenceKeys.flowSuggestionsIntroSeen))
        #expect(PreferenceKeys.flowSuggestionsIntroSeen.hasPrefix("intelligence_"))
    }

    @Test func tableEnginePreferenceHasStableKeyAndAutomaticDefault() {
        #expect(PreferenceKeys.tableRecognitionEngine == "intelligence_tableEngine")
        #expect(PreferenceDefaults.tableRecognitionEngine == "automatic")
    }

    @Test func everyIntelligenceDefaultStaysOff() {
        let defaults: [(name: String, value: Bool)] = [
            ("flowLift", PreferenceDefaults.flowLift),
            ("flowReuse", PreferenceDefaults.flowReuse),
            ("flowParts", PreferenceDefaults.flowParts),
            ("flowBatch", PreferenceDefaults.flowBatch),
            ("flowSuggestions", PreferenceDefaults.flowSuggestions),
            ("flowAutoTitle", PreferenceDefaults.flowAutoTitle),
            ("flowLocalIndex", PreferenceDefaults.flowLocalIndex),
            ("flowSpeech", PreferenceDefaults.flowSpeech),
            ("flowSearchableText", PreferenceDefaults.flowSearchableText),
            ("flowVisualIndex", PreferenceDefaults.flowVisualIndex),
            ("flowHostedText", PreferenceDefaults.flowHostedText),
            ("flowHostedImage", PreferenceDefaults.flowHostedImage),
            ("flowSuggestionsIntroSeen", PreferenceDefaults.flowSuggestionsIntroSeen),
        ]

        // 12 个能力开关 + 1 个引导标记；漏一个就会让某项默认开启却无人发现。
        #expect(defaults.count == 13)
        #expect(Set(defaults.map(\.name)).count == defaults.count)
        for item in defaults {
            #expect(item.value == false, "\(item.name) must default to off")
        }
    }
}
