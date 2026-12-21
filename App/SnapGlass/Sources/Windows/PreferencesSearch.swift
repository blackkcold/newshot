import Foundation

/// One searchable settings row.
///
/// `cardTitle` and `title` are the English base strings the views already use, so a
/// result can name the card it lives in without a second localization table. The
/// sidebar renders both through `LocalizedStringKey`.
struct PreferencesSearchEntry: Identifiable, Equatable {
    let id: String
    let section: PreferencesSection
    let cardTitle: String
    let title: String
    let keywords: [String]
}

/// The Settings search index.
///
/// Settings are spread over eight pages and several collapsed cards each; without a
/// search entry point a user has to remember which page a control lives on. The
/// index is deliberately data-only: no SwiftUI, no view lookups, so the matching and
/// ranking can be tested without a window.
enum PreferencesSearch {
    static let index: [PreferencesSearchEntry] = [
        // MARK: General
        entry(
            "general.language", .general, "Language", "App language",
            [
                "language", "locale", "english", "chinese", "japanese", "korean",
                "语言", "应用语言", "简体中文", "日本語", "한국어",
            ]
        ),
        entry(
            "general.launchAtLogin", .general, "Startup", "Launch at login",
            ["startup", "login", "boot", "auto start", "登录时启动", "开机启动", "自动启动"]
        ),
        entry(
            "general.dockIcon", .general, "Dock", "Show the Dock icon",
            ["dock", "icon", "menu bar", "程序坞", "程序坞图标", "图标", "菜单栏"]
        ),
        entry(
            "general.developerMode", .general, "Developer", "Enable Developer Mode",
            ["developer", "debug", "developer mode", "开发者", "开发者模式", "调试"]
        ),

        // MARK: General — Theme
        entry(
            "general.theme", .general, "Theme", "Theme",
            [
                "appearance", "dark", "light", "system", "theme",
                "主题", "外观", "深色", "浅色", "跟随系统",
            ]
        ),

        // MARK: Capture — After Capture
        entry(
            "capture.after.openEditor", .capture, "After Capture", "Open annotation editor",
            ["editor", "annotate", "annotation", "edit", "标注", "编辑器", "编辑"]
        ),
        entry(
            "capture.after.copyImage", .capture, "After Capture", "Copy image to clipboard",
            ["copy image", "clipboard", "copy", "剪贴板", "复制图片", "复制"]
        ),
        entry(
            "capture.after.autoOCR", .capture, "After Capture", "Run OCR automatically",
            ["ocr", "text recognition", "auto", "文字识别", "自动识别", "识别文字"]
        ),
        entry(
            "capture.after.copyOCRText", .capture, "After Capture",
            "Replace clipboard with recognized text",
            ["ocr", "clipboard", "recognized text", "识别文本", "剪贴板", "替换"]
        ),
        entry(
            "capture.after.enterNewline", .capture, "Text Entry",
            "Enter inserts a newline in text annotations",
            ["enter", "newline", "return", "text", "text entry", "回车", "换行", "文本"]
        ),

        // MARK: Capture — Screenshot Shelf
        entry(
            "capture.shelf.enable", .shelf, "Screenshot Shelf", "Enable screenshot shelf",
            ["shelf", "screenshot shelf", "enable", "截图架", "截图架开关", "开启"]
        ),
        entry(
            "capture.shelf.count", .shelf, "Screenshot Shelf", "Number of screenshots",
            ["shelf", "count", "items", "number", "截图架", "数量", "张数", "截图数量"]
        ),
        entry(
            "capture.shelf.collapse", .shelf, "Screenshot Shelf", "Collapse to rail when idle",
            [
                "shelf", "collapse", "rail", "idle", "hide", "截图架",
                "收起", "停靠条", "空闲", "待机", "折叠",
            ]
        ),
        entry(
            "capture.shelf.position", .shelf, "Position", "Position",
            [
                "shelf", "position", "anchor", "top", "left", "right", "edge", "截图架",
                "位置", "锚点", "顶部", "左侧", "右侧", "截图架位置",
            ]
        ),
        entry(
            "capture.shelf.cardHeight", .shelf, "Appearance", "Card height",
            ["shelf", "height", "card", "size", "截图架", "卡片高度", "高度", "尺寸"]
        ),
        entry(
            "capture.shelf.imageOpacity", .shelf, "Appearance", "Image opacity",
            ["shelf", "opacity", "transparent", "截图架", "透明度", "不透明度", "图片"]
        ),
        entry(
            "capture.shelf.idleAppearance", .shelf, "Appearance", "Idle appearance",
            ["shelf", "idle", "rail", "tongue", "截图架", "待机外观", "待机", "外观", "停靠条", "舌头"]
        ),
        entry(
            "capture.shelf.material", .shelf, "Appearance", "Shelf material",
            [
                "shelf", "material", "glass", "solid", "clear", "截图架",
                "截图架材质", "材质", "玻璃", "实色", "透明",
            ]
        ),
        entry(
            "capture.shelf.surface", .shelf, "Appearance", "Surface",
            [
                "shelf", "surface", "menu bar", "menubar", "wallpaper", "window",
                "liquid glass", "liquidglass", "截图架", "表面", "菜单栏", "壁纸",
                "窗口", "液态玻璃",
            ]
        ),
        entry(
            "capture.shelf.engine", .shelf, "Appearance", "Glass engine",
            [
                "shelf", "glass", "engine", "system", "custom", "liquid glass",
                "截图架", "玻璃", "引擎", "系统", "自定义", "液态玻璃",
            ]
        ),
        entry(
            "capture.shelf.shadow", .shelf, "Appearance", "Shelf shadow",
            ["shelf", "shadow", "elevation", "截图架", "截图架投影", "投影", "阴影"]
        ),
        entry(
            "capture.shelf.frost", .shelf, "Appearance", "Frost",
            [
                "shelf", "frost", "blur", "blur radius", "radius", "glass", "截图架",
                "磨砂", "磨砂度", "模糊", "模糊度", "模糊半径", "玻璃",
            ]
        ),
        entry(
            "capture.shelf.shadowStrength", .shelf, "Appearance", "Shadow strength",
            [
                "shelf", "shadow", "strength", "opacity", "截图架",
                "阴影", "阴影强度", "投影", "强度",
            ]
        ),

        // MARK: Capture — Image
        entry(
            "capture.image.pointer", .capture, "Selection", "Include pointer",
            [
                "pointer", "cursor", "mouse", "include pointer", "selection preview",
                "鼠标", "指针", "光标", "包含指针",
            ]
        ),
        entry(
            "capture.image.retina", .capture, "Image", "Native Retina resolution",
            ["retina", "resolution", "high resolution", "分辨率", "高清", "视网膜"]
        ),
        entry(
            "capture.image.windowStyling", .capture, "Image", "Add rounded corners and shadow",
            ["window", "rounded", "corner", "shadow", "圆角", "阴影", "窗口"]
        ),
        entry(
            "capture.image.selectionStyle", .capture, "Image", "Selection style",
            ["selection", "rectangle", "freeform", "lasso", "选区", "矩形", "自由选择"]
        ),
        entry(
            "capture.image.overlayPreview", .capture, "Selection", "Overlay preview",
            [
                "overlay", "snapshot", "live screen", "selection preview", "preview",
                "预览", "快照", "实时", "选区预览",
            ]
        ),

        // MARK: Capture — Saved file
        entry(
            "capture.saved.format", .capture, "Saved file", "Saved image format",
            ["format", "png", "jpeg", "jpg", "图片格式", "保存格式", "格式"]
        ),
        entry(
            "capture.saved.dominantColors", .capture, "Quality", "Number of dominant colors",
            ["colors", "color picker", "palette", "颜色", "色板", "主色", "取色"]
        ),
        entry(
            "capture.saved.jpegQuality", .capture, "Quality", "JPEG quality",
            ["jpeg", "quality", "compression", "压缩", "质量", "画质"]
        ),

        // MARK: Capture — Share-ready look
        entry(
            "capture.share.enable", .capture, "Share-ready look",
            "Add a background, padding, and shadow",
            ["share", "mockup", "background", "padding", "美化", "分享", "背景", "内边距"]
        ),
        entry(
            "capture.share.template", .capture, "Share-ready look", "Template",
            ["template", "preset", "style", "模板", "样式"]
        ),

        // MARK: Capture — All displays
        entry(
            "capture.displays.layout", .capture, "All displays", "Layout",
            ["displays", "layout", "horizontal", "vertical", "多显示器", "显示器", "布局", "排列"]
        ),
        entry(
            "capture.displays.gap", .capture, "All displays", "Gap",
            ["displays", "gap", "spacing", "间隔", "间距"]
        ),
        entry(
            "capture.displays.alignment", .capture, "All displays", "Canvas alignment",
            ["displays", "align", "alignment", "center", "画布对齐", "对齐"]
        ),

        // MARK: Recording — Source & Quality
        entry(
            "recording.source.audio", .recording, "Source & Quality", "Screen recording audio",
            ["recording", "audio", "microphone", "system audio", "录音", "麦克风", "系统音频", "声音"]
        ),
        entry(
            "recording.source.audioQuality", .recording, "Source & Quality", "Screen audio quality",
            ["audio quality", "bitrate", "kbps", "音质", "码率", "声音质量"]
        ),
        entry(
            "recording.source.codec", .recording, "Source & Quality", "Codec",
            ["codec", "h264", "hevc", "编码", "编码器"]
        ),
        entry(
            "recording.source.resolution", .recording, "Source & Quality", "Resolution limit",
            ["resolution", "720p", "1080p", "4k", "分辨率", "清晰度"]
        ),
        entry(
            "recording.source.frameRate", .recording, "Source & Quality", "Frame rate",
            ["frame rate", "fps", "帧率", "帧数"]
        ),
        entry(
            "recording.source.videoBitrate", .recording, "Source & Quality",
            "Average video bitrate",
            ["bitrate", "mbps", "码率", "比特率", "视频码率"]
        ),

        // MARK: Recording — Storage, safety, control panel
        entry(
            "recording.storage.folder", .recording, "Storage", "Screen recording folder",
            ["folder", "destination", "save location", "storage", "文件夹", "保存位置", "存储", "录像位置"]
        ),
        entry(
            "recording.safety.hideShelf", .recording, "Segmentation & Safety",
            "Hide Screenshot Shelf while recording",
            ["shelf", "hide shelf", "recording", "截图架", "录制时隐藏", "隐藏"]
        ),
        entry(
            "recording.panel.opacity", .recording, "Control panel", "Panel opacity",
            ["panel", "opacity", "hud", "控制面板", "不透明度", "面板"]
        ),
        entry(
            "recording.panel.hoverRestore", .recording, "Control panel",
            "Restore full opacity while hovering",
            ["panel", "hover", "opacity", "悬停", "鼠标经过", "不透明度"]
        ),
        entry(
            "recording.panel.hidden", .recording, "Control panel",
            "Hide the floating panel during recordings",
            ["panel", "hide", "floating", "悬浮面板", "隐藏", "面板"]
        ),
        entry(
            "recording.panel.captureFrame", .recording, "Control panel",
            "Show a frame around the captured area",
            ["frame", "border", "capture area", "边框", "录制边框", "画面"]
        ),
        entry(
            "recording.panel.reveal", .recording, "Control panel",
            "Reveal in Finder when a recording finishes",
            ["finder", "reveal", "open folder", "访达", "显示文件", "录像完成"]
        ),

        // MARK: OCR
        entry(
            "ocr.recognition.engine", .ocr, "Recognition", "OCR Engine",
            ["ocr", "engine", "vision", "tesseract", "识别引擎", "引擎", "文字识别"]
        ),
        entry(
            "ocr.recognition.languagePriority", .ocr, "Recognition", "Language Priority",
            ["language", "priority", "english", "chinese", "语言", "优先级", "识别语言"]
        ),
        entry(
            "ocr.recognition.enabledLanguages", .ocr, "Recognition", "Enabled Languages",
            ["languages", "enable", "language list", "语言", "启用语言", "语言列表"]
        ),
        entry(
            "ocr.quality.confidence", .ocr, "Quality", "Confidence threshold",
            ["confidence", "threshold", "accuracy", "置信度", "阈值", "准确度"]
        ),

        // MARK: Shortcuts — Global
        entry(
            "shortcuts.global.area", .shortcuts, "Global Shortcuts", "Area Capture",
            ["shortcut", "hotkey", "area", "快捷键", "区域截图", "截图快捷键"]
        ),
        entry(
            "shortcuts.global.window", .shortcuts, "Global Shortcuts", "Window Capture",
            ["shortcut", "hotkey", "window", "快捷键", "窗口截图"]
        ),
        entry(
            "shortcuts.global.fullscreen", .shortcuts, "Global Shortcuts", "Fullscreen Capture",
            ["shortcut", "hotkey", "fullscreen", "快捷键", "全屏截图"]
        ),
        entry(
            "shortcuts.global.ocrClipboard", .shortcuts, "Global Shortcuts",
            "OCR from Clipboard",
            ["shortcut", "hotkey", "ocr", "clipboard", "快捷键", "剪贴板识别"]
        ),
        entry(
            "shortcuts.global.shelf", .shortcuts, "Global Shortcuts", "Toggle Screenshot Shelf",
            ["shortcut", "hotkey", "shelf", "快捷键", "截图架开关"]
        ),
        entry(
            "shortcuts.global.recording", .shortcuts, "Global Shortcuts",
            "Start Screen Recording",
            ["shortcut", "hotkey", "recording", "快捷键", "开始录屏"]
        ),

        // MARK: Shortcuts — Quick Menu and area selection
        entry(
            "shortcuts.quickMenu.enable", .shortcuts, "Quick Menu", "Enable Quick Menu",
            ["quick menu", "ring", "wheel", "快捷菜单", "圆环菜单", "环形菜单"]
        ),
        entry(
            "shortcuts.quickMenu.shortcut", .shortcuts, "Quick Menu", "Shortcut",
            ["quick menu", "shortcut", "hotkey", "快捷键", "快捷菜单快捷键"]
        ),
        entry(
            "shortcuts.quickMenu.ringSize", .shortcuts, "Quick Menu", "Ring Size",
            ["ring", "size", "圆环", "尺寸", "大小"]
        ),
        entry(
            "shortcuts.quickMenu.blur", .shortcuts, "Quick Menu", "Blur Amount",
            ["blur", "radius", "模糊", "模糊半径", "背景模糊"]
        ),
        entry(
            "shortcuts.quickMenu.material", .shortcuts, "Quick Menu", "Material",
            ["material", "glass", "材质", "玻璃"]
        ),
        entry(
            "shortcuts.areaSelection.pin", .shortcuts, "During Area Selection", "Pin Image",
            ["pin", "pin image", "selection", "钉住", "贴图", "固定图片"]
        ),

        // MARK: Library
        entry(
            "history.storage.maximum", .history, "Library Storage", "Screenshot storage limit",
            [
                "history storage", "library storage", "storage", "space", "limit",
                "maximum storage", "audio", "video", "cache", "storage breakdown",
                "历史存储", "资料库存储", "存储空间", "上限", "音频", "视频", "缓存",
            ]
        ),
        entry(
            "history.retention.maxItems", .history, "Screenshot Retention", "Maximum screenshots",
            [
                "retention", "maximum", "items", "history", "library",
                "保留数量", "保留", "上限", "截图数量", "历史", "资料库",
            ]
        ),
        entry(
            "history.retention.period", .history, "Screenshot Retention", "Retention period",
            ["retention", "days", "age", "保留期限", "保留天数", "天数"]
        ),
        entry(
            "history.retention.forever", .history, "Screenshot Retention", "Keep indefinitely",
            ["retention", "forever", "indefinite", "永久保留", "永久", "不过期"]
        ),
        entry(
            "history.window.defaultView", .history, "Library Window", "Default view",
            ["view", "gallery", "list", "视图", "画廊", "列表"]
        ),
        entry(
            "history.colorHistory.enable", .history, "Color History", "Record picked colors",
            ["color", "color history", "picker", "颜色", "取色", "颜色历史"]
        ),
        entry(
            "history.autoSave.enable", .history, "Save", "Auto-save captures to history",
            [
                "auto save", "auto-save", "history", "library", "automatic",
                "自动保存", "历史", "资料库", "保存到历史",
            ]
        ),

        // MARK: Intelligence
        entry(
            "intelligence.quickActions", .intelligence, "Quick Actions",
            "Enable quick actions after a screenshot",
            [
                "intelligence", "capture enhancements", "quick actions", "suggestions", "table", "qr", "link",
                "智能截图增强", "截图快捷操作", "下一步建议", "建议", "表格", "二维码", "链接",
            ]
        ),
        entry(
            "intelligence.table", .intelligence, "Table Recognition",
            "Table recognition engine",
            [
                "table recognition", "table automation", "table structure", "table",
                "grid", "cells", "engine", "locked", "subscription",
                "表格识别", "表格自动化", "表格结构", "表格", "网格", "单元格",
                "识别引擎", "锁定", "订阅",
            ]
        ),
        entry(
            "intelligence.recordingNames", .intelligence, "Recording Names",
            "Name new recordings",
            [
                "recording", "title", "name", "auto name", "录制自动命名", "录音", "录屏", "自动命名", "标题",
            ]
        ),
        entry(
            "intelligence.speech", .intelligence, "Speech Recognition",
            "Enable on-device speech recognition",
            ["speech", "voice", "transcription", "语音识别", "语音转文字", "本机语音"]
        ),
        entry(
            "intelligence.librarySearch", .intelligence, "Library Search",
            "Search screenshots and recordings",
            [
                "library", "content search", "search", "index", "transcript", "text",
                "资料库搜索", "内容搜索", "检索", "索引", "转录", "资料库", "文字",
            ]
        ),
        entry(
            "intelligence.cloud", .intelligence, "Cloud Comparison",
            "Cloud text analysis and cloud image analysis",
            [
                "cloud", "hosted", "subscription", "plan", "points", "upgrade",
                "云端对比", "云端增强", "云端", "订阅", "点数", "升级",
            ]
        ),

        // MARK: About & Updates
        entry(
            "about.updates.autoCheck", .aboutAndUpdates, "Update",
            "Automatically check for updates",
            ["update", "automatic", "check", "更新", "自动检查", "检查更新"]
        ),
        entry(
            "about.updates.autoInstall", .aboutAndUpdates, "Update",
            "Automatically download and install updates",
            ["update", "install", "download", "更新", "自动下载", "安装"]
        ),
    ]

    /// Matching entries, best match first.
    ///
    /// Title-prefix hits lead, then title-contains, then card-title and keyword
    /// hits, so typing `shelf` offers `Shelf material` before `Enable screenshot
    /// shelf`. Ties keep index order, which is the order the pages read in.
    static func results(for query: String) -> [PreferencesSearchEntry] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return [] }

        return index.enumerated()
            .compactMap { offset, entry -> RankedEntry? in
                guard let rank = entry.rank(for: needle) else { return nil }
                return RankedEntry(rank: rank, offset: offset, entry: entry)
            }
            .sorted { lhs, rhs in
                lhs.rank == rhs.rank ? lhs.offset < rhs.offset : lhs.rank < rhs.rank
            }
            .map(\.entry)
    }

    private static func entry(
        _ id: String,
        _ section: PreferencesSection,
        _ cardTitle: String,
        _ title: String,
        _ keywords: [String]
    ) -> PreferencesSearchEntry {
        PreferencesSearchEntry(
            id: id,
            section: section,
            cardTitle: cardTitle,
            title: title,
            keywords: keywords
        )
    }

    /// Sort key for one matching entry: better matches first, index order on ties.
    private struct RankedEntry {
        let rank: Int
        let offset: Int
        let entry: PreferencesSearchEntry
    }
}

extension PreferencesSearchEntry {
    /// `nil` when the entry does not match; lower is a better match.
    fileprivate func rank(for needle: String) -> Int? {
        let title = title.lowercased()
        if title.hasPrefix(needle) { return 0 }
        if title.contains(needle) { return 1 }
        if cardTitle.lowercased().contains(needle) { return 2 }
        if keywords.contains(where: { $0.lowercased().contains(needle) }) { return 3 }
        return nil
    }
}
