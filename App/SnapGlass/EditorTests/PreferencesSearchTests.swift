import Testing

@testable import EditorInteractionTests

/// 设置页搜索的纯逻辑测试：索引覆盖、匹配、排序与去重。
///
/// 搜索是「找不到」这个问题的唯一出口，所以它必须能证明自己真的覆盖了八页的
/// 主要卡片，而不是只在英文标题上碰巧命中。
struct PreferencesSearchTests {
    @Test func emptyQueryReturnsNothing() {
        #expect(PreferencesSearch.results(for: "").isEmpty)
        #expect(PreferencesSearch.results(for: "   ").isEmpty)
        #expect(PreferencesSearch.results(for: "\n\t ").isEmpty)
    }

    @Test func shelfQueryFindsTheScreenshotShelfEntries() {
        let results = PreferencesSearch.results(for: "shelf")

        #expect(!results.isEmpty)
        #expect(results.contains { $0.title == "Enable screenshot shelf" })
        #expect(results.contains { $0.title == "Shelf material" })
        #expect(results.contains { $0.title == "Shelf shadow" })
        #expect(results.contains { $0.title == "Collapse to rail when idle" })
        #expect(
            results.allSatisfy { entry in
                entry.title.lowercased().contains("shelf")
                    || entry.cardTitle.lowercased().contains("shelf")
                    || entry.keywords.contains { $0.lowercased().contains("shelf") }
            }
        )
    }

    /// 中文查询必须命中与英文同一批截图架设置，否则只有英文用户能找到它们。
    @Test func chineseShelfQueryFindsTheSameEntries() {
        let english = Set(
            PreferencesSearch.results(for: "shelf")
                .filter { $0.section == .shelf }
                .map(\.id)
        )
        let chinese = Set(
            PreferencesSearch.results(for: "截图架")
                .filter { $0.section == .shelf }
                .map(\.id)
        )

        #expect(!chinese.isEmpty)
        #expect(chinese == english)
    }

    @Test func liftEntriesAreRemovedFromSearch() {
        for query in ["lift", "temporary lift", "临时提取", "摘取"] {
            let results = PreferencesSearch.results(for: query)
            #expect(!results.contains { $0.id == "intelligence.lift" })
        }
    }

    /// 智能页的中文入口：「摘取」与「智能」是这一页自己的说法，必须命中
    /// Intelligence 条目，而不是只在英文关键词上碰巧可用。
    @Test func chineseIntelligenceQueriesFindTheIntelligenceEntries() {
        let quickActions = PreferencesSearch.results(for: "智能截图增强")
        #expect(quickActions.contains { $0.section == .intelligence })
        let table = PreferencesSearch.results(for: "表格")
        #expect(table.contains { $0.id == "intelligence.quickActions" })
        #expect(table.contains { $0.id == "intelligence.table" })

        let allIntelligence = PreferencesSearch.results(for: "智能")
        #expect(allIntelligence.allSatisfy { $0.section == .intelligence })
    }

    @Test func tableRecognitionEntryStaysNeutralAndSearchable() {
        let table = PreferencesSearch.results(for: "table automation")
        #expect(table.contains { $0.id == "intelligence.table" })
        let locked = PreferencesSearch.results(for: "锁定")
        #expect(locked.contains { $0.id == "intelligence.table" })

        guard let entry = PreferencesSearch.index.first(where: { $0.id == "intelligence.table" }) else {
            Issue.record("missing intelligence.table entry")
            return
        }
        #expect(entry.cardTitle == "Table Recognition")
        #expect(entry.title == "Table recognition engine")
        let keywords = entry.keywords.map { $0.lowercased() }
        #expect(keywords.contains("table automation"))
        #expect(!keywords.contains("free"))
        #expect(!keywords.contains("no subscription"))
    }

    @Test func materialQueryFindsTheShelfMaterialSetting() {
        let results = PreferencesSearch.results(for: "material")

        #expect(!results.isEmpty)
        #expect(results.contains { $0.title == "Shelf material" })
        #expect(results.contains { $0.section == .shelf })
    }

    @Test func menuBarQueryFindsTheSurfaceSetting() {
        let english = PreferencesSearch.results(for: "menu bar")
        #expect(english.contains { $0.id == "capture.shelf.surface" })

        let chinese = PreferencesSearch.results(for: "菜单栏")
        #expect(chinese.contains { $0.id == "capture.shelf.surface" })
    }

    @Test func caseAndWhitespaceAreIgnored() {
        let plain = PreferencesSearch.results(for: "idle appearance").map(\.id)
        let padded = PreferencesSearch.results(for: "  IDLE APPEARANCE  ").map(\.id)

        #expect(!plain.isEmpty)
        #expect(padded == plain)
    }

    @Test func resultsNeverRepeatAnEntry() {
        for query in ["shelf", "截图架", "ocr", "shortcut", "history"] {
            let ids = PreferencesSearch.results(for: query).map(\.id)
            #expect(ids.count == Set(ids).count, "duplicate results for \(query)")
        }
    }

    @Test func titlePrefixRanksBeforeContainedMatch() {
        let titles = PreferencesSearch.results(for: "shelf").map(\.title)
        guard
            let firstNonPrefix = titles.firstIndex(where: {
                !$0.lowercased().hasPrefix("shelf")
            })
        else { return }

        #expect(firstNonPrefix > 0)
        #expect(titles[..<firstNonPrefix].allSatisfy { $0.lowercased().hasPrefix("shelf") })
    }

    @Test func indexCoversEveryNavigableSection() {
        let entries = PreferencesSearch.index

        #expect(entries.count >= 50)
        // A range, not an exact total: the index grows with the Settings pages and
        // pinning the number would fail every time a row is added.
        #expect(entries.count <= 80)
        #expect(Set(entries.map(\.id)).count == entries.count)
        // The Developer page has no sidebar entry unless Developer Mode is on, so
        // the index stays on the pages every user can reach.
        #expect(
            Set(entries.map(\.section))
                == Set(PreferencesSection.allCases.filter { $0 != .developer })
        )
    }

    /// 需求里点名的设置必须都能搜到，无论它出现在第几张卡片上。
    @Test(
        arguments: [
            "Screenshot Shelf", "Idle appearance", "Shelf material", "Surface", "Position",
            "Card height", "Image opacity", "Shelf shadow", "Frost", "Shadow strength",
            "Collapse to rail",
            "After Capture", "Copy image", "Run OCR", "Saved image format",
            "JPEG quality", "Share-ready look", "All displays",
            "Screen recording audio", "Codec", "Frame rate", "Average video bitrate",
            "Panel opacity", "Hide the floating panel",
            "OCR Engine", "Language Priority", "Enabled Languages", "Confidence threshold",
            "Global Shortcuts", "Quick Menu", "Ring Size", "Blur amount",
            "History storage", "Retention", "Color history", "Auto-save",
            "Launch at login", "Dock icon", "App language", "Theme", "Developer Mode",
        ]
    )
    func indexCoversRequiredSetting(_ term: String) {
        #expect(!PreferencesSearch.results(for: term).isEmpty, "no result for \(term)")
    }
}
