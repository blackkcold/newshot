# Orbit 第二轮：设置与菜单栏收口实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use `superpowers:subagent-driven-development` to execute each stage with a fresh subagent. 按阶段顺序派发；每个阶段只由一名实施者执行。每阶段开工前必须先完成“阶段锁定”，把真实文件、符号与验证写回本文件对应阶段；完成后更新进度文档。步骤使用复选框跟踪。

**Goal:** 在不改变任何截图、滚动截图、OCR、录音/录屏、权限、更新与持久化行为的前提下，把设置页收敛为 8 个导航目标，并把菜单栏收敛为“常用截图 + 多显示器子菜单 + 独立录音/录屏 + 截图架/历史/设置/退出 + 帮助/权限/更新”的原生结构。

**Architecture:** 菜单继续使用原生 `MenuBarExtra`，只重排与命名菜单项，不引入自定义弹窗；设置继续使用现有 `Window` 路由与 `@AppStorage` 绑定，只调整 `PreferencesSection`、页面容器和卡片外观。设置页从“多层玻璃 + 页面标题 + 卡片重复说明”改为“单层窗口材质 + 扁平卡片 + 侧栏即标题”；Orbit 语义色只用于选中与品牌强调。

**Tech Stack:** SwiftUI / AppKit、XcodeGen、现有四语言 `.strings`、现有 `DS.Semantic.orbitAccent`。

**Spec:** 用户 2026-11-30 确认的第二轮方案（见下“已确认决策”），以及 `Docs/superpowers/plans/2026-11-28-orbit-brand-upgrade.md` 中仍然有效的品牌、签名、更新与数据路径约束。

## 已确认决策（锁定，不再评审）

- 菜单保留原生 `MenuBarExtra`；顶部三项常用截图为区域、窗口、全屏；所有显示器两项收进子菜单。
- 录音与录屏保持独立入口和独立条件状态；音频来源菜单必须明确说明只作用于录音。
- 菜单保留截图架开关、历史、设置、退出；帮助、权限与更新收进帮助入口，同时保留顶部“有更新”显著状态与菜单栏更新点。
- 设置导航目标固定为：通用、外观、截图、录制（音频 + 屏幕，可区分）、文字识别、快捷键、历史记录、关于与更新。
- 高级选项移入通用页并保持可发现；不通过删除、隐藏或禁用功能来获得简洁。
- 页面标题收敛为简洁单行且始终可见（侧栏折叠时仍可定位），去掉玻璃叠层和逐字重复的说明；Orbit 语义色克制、统一。
- 必须继续支持 macOS 13+、深浅色、降低透明度；保留窗口路由、即时生效、原有 `@AppStorage` keys、四语言、权限流程、安全确认与更新逻辑。
- 不改变功能行为：菜单项条件、禁用条件、快捷键、权限请求、录制状态机、保存/导出、更新检查与 Sparkle 配置均不动。
- 不新增依赖，不改签名、Bundle ID、更新 feed/公钥、数据路径或持久化格式。
- 不手改 `SnapGlass.xcodeproj`；新增源码文件后只用 `xcodegen generate` 更新生成工程。DerivedData 使用计划给出的临时目录，不写入仓库。
- 不修改 `.build/`、`DerivedData`、`release/` 或任何运行中 App 的数据。

## Global Constraints

- 工作树已有约 49 个未提交变更（43 个已修改 + 6 个未跟踪，含上一轮计划、资源与代码），全部视为用户资产：不得回滚、清理、覆盖或格式化无关文件。
- 每阶段只允许改动该阶段“锁定文件清单”内的文件；需要新文件时先写回计划再执行。
- 不提交、不推送、不合并、不打 tag、不安装、不启动 App、不触碰运行中的 App 或其数据。
- 不运行全量测试、Package 测试、基线、专项评测、本地化脚本、lint、截图对比、GUI 自动化或独立评审。
- 只做改动后确有必要的一次编译/类型检查；不重复编译未变化的代码。
- 新增或修改的任何用户可见文案必须同阶段补齐 `en` / `zh-Hans` / `ja` / `ko`，并保持键与占位符一致。
- 不使用 `NSLocalizedString` / `String(localized:)`；视图树内用字面量，视图外用 `AppLocalization.string(_:)`。
- 不以降低对比度、缩小点击区、隐藏控件或删除状态来“简化”。

## 现状与预计接口（已核对）

| 现有文件 | 当前职责 | 本轮目标 |
|---|---|---|
| `App/SnapGlass/Sources/Windows/PreferencesNavigation.swift` | 11 个 `PreferencesSection`，含 `subtitle` 与 `PreferencesPageHeader` | 收敛为 8 个 case；阶段 1 保留 `subtitle` 与页头，阶段 2 把页头收敛为单行标题 |
| `App/SnapGlass/Sources/Windows/PreferencesView.swift` | 侧栏、页面切换、通用/OCR/快捷键页面 | 切换 8 个目标；通用页加入高级卡片；阶段 1 保留页头与材质，阶段 2 收口视觉 |
| `App/SnapGlass/Sources/Windows/PreferencesRouter.swift` | `selectedSection` 与 `presentAbout/Updates` | 增加关于页内部段落状态，保持原方法名与窗口路由 |
| `App/SnapGlass/Sources/Windows/RecordingPreferencesView.swift` | 屏幕录制设置页（自带 `ScrollView`） | 保持为屏幕录制子页，仅去掉重复说明 |
| `App/SnapGlass/Sources/Windows/AudioRecordingPreferencesView.swift` | 音频录制设置页（自带 `ScrollView`） | 保持为音频录制子页，仅去掉重复说明 |
| `App/SnapGlass/Sources/Windows/AboutPreferencesView.swift` | `AboutPreferencesView` + `UpdatesPreferencesView` | 保持两个子页与更新逻辑，由新容器组合 |
| `App/SnapGlass/Sources/Windows/DeveloperPreferencesView.swift` | 独立开发者页（自带 `ScrollView`） | 改为无滚动容器的 `AdvancedPreferencesCards`，嵌入通用页 |
| `App/SnapGlass/Sources/Windows/PreferencesLayout.swift` | 卡片网格、卡片、卡片标题（也被 Recordings 窗口复用） | 增加仅在设置窗口启用的扁平表面开关；其他窗口保持现状 |
| `App/SnapGlass/Sources/MenuBar/MenuBarView.swift` | 扁平菜单列表 | 重排菜单、增加子菜单、收口帮助/权限/更新 |
| `App/SnapGlass/Sources/Windows/MenuBarTipsSection.swift` | 菜单内提示与“重新显示引导” | 只读复用，移入帮助子菜单 |
| `App/SnapGlass/Resources/*.lproj/Localizable.strings` | 四语言文案 | 每阶段同步新增键，不改既有键含义 |
| `App/SnapGlass/Sources/MenuBar/MenuBarStatusLabel.swift` | 静态菜单栏标签与更新点 | **只读，不修改** |

**预计新增接口：**

```swift
enum PreferencesSection: String, CaseIterable, Identifiable {
    case general, appearance, capture, recording, ocr, shortcuts, history, aboutAndUpdates

    var id: String { rawValue }
    var title: LocalizedStringKey { ... }
    var systemImage: String { ... }
}
```

```swift
enum AboutPreferencesSegment: String, CaseIterable, Identifiable {
    case about, updates

    var id: String { rawValue }
    var title: LocalizedStringKey { ... }
}

struct AboutAndUpdatesPreferencesPage: View { /* 绑定 PreferencesRouter.aboutSegment */ }

struct RecordingPreferencesPage: View { /* 内部 @State 段落：屏幕录制 / 音频录制 */ }

struct AdvancedPreferencesCards: View { /* 无参数；保留 developerMode / engineComparison / editorShareCanvasPreview */ }
```

```swift
@MainActor
final class PreferencesRouter: ObservableObject {
    @Published var selectedSection: PreferencesSection = .general
    @Published var aboutSegment: AboutPreferencesSegment = .about

    func presentAbout()      // -> .aboutAndUpdates, .about
    func presentUpdates()    // -> .aboutAndUpdates, .updates
    func presentSettings()   // -> .general
}
```

```swift
// PreferencesLayout.swift；默认 false，Recordings 窗口不受影响。
private struct UsesFlatPreferencesSurfacesKey: EnvironmentKey {
    static let defaultValue = false
}
extension EnvironmentValues {
    var usesFlatPreferencesSurfaces: Bool { get set }
}
```

`PreferencesView` 在根视图设置 `.environment(\.usesFlatPreferencesSurfaces, true)`；`PreferencesCard` 与 `PreferencesCardHeader` 读取该值，仅在设置窗口切换为扁平表面与中性标题图标。`RecordingsWindow` 的 `RecordingExportView` 继续使用原玻璃卡片。

`PreferencesSection.rawValue` 未被 `@AppStorage` 或其他持久化使用（已检索 App/Packages/Tests），因此可安全调整；窗口 id（`preferences`）与 `presentAbout/presentUpdates` 方法名保持不变。

## Review Focus

- 菜单栏内容由 ControlCenter 远程 scene 渲染：不得加入计时器、`TimelineView` 或改变标签宽度；菜单项文本只能在菜单打开时静态生成。
- 菜单条件必须保持：捕获中、滚动截图中、录音中、录屏中、保存中、来源选择中、倒计时中各自可用的项目与禁用条件不变。
- 设置中所有 `@AppStorage` 键、即时生效绑定、历史保留确认、更新状态机、权限卡片与安全确认不得被容器重构改变。
- 深色/浅色与“降低透明度”下，扁平卡片、选中态和错误/警告/成功语义仍可辨认；不能用“只剩颜色”表达状态。
- 四语言键必须同步；新增导航名与菜单名不能硬编码英文或被其他语言的旧键复用。

---

## 阶段 0：每阶段开工前的锁定（强制）

实施者在写任何产品代码前必须：

- [ ] 运行 `git status --porcelain=v1` 并确认上一轮的 49 个基线变更仍在；新增差异只能来自已完成的阶段与本阶段锁定，不得清理或回滚基线文件。
- [ ] 读取本阶段“锁定文件清单”中的真实文件，核对类型名、属性名、行号与调用点；如与计划不符，先改本文件对应阶段而不是猜。
- [ ] 在本阶段末尾追加 `锁定记录（YYYY-MM-DD HH:MM）`：真实文件清单、精确符号、任务拆分、将运行的命令。
- [ ] 在进度文档对应阶段标记 `进行中` 并写明锁定结论。

> 阶段锁定属于文档变更，不触发编译。实现完成后再更新同一阶段的验收结果。

---

## 阶段 1：设置导航、合并页与高级选项

**依赖：** 无。
**职责：** 把 11 个设置分区收敛为 8 个目标，同时保证原有每个控件仍然可达；新增的“录制”页用内部段落区分音频与屏幕，“关于与更新”页用内部段落区分关于与更新，高级选项进入通用页。

**锁定记录（2026-11-30 10:51）：**

- 基线核对：`git status --porcelain=v1` 为 51 项（43 个已修改 + 8 个未跟踪），其中 49 项属于开工前资产，另 2 项为本轮计划/进度文档；无回滚、无清理。
- 已读真实文件：`PreferencesNavigation.swift`（11 case、`subtitle`、`PreferencesSidebarLabel`、`PreferencesPageHeader`）、`PreferencesView.swift`（侧栏 `ForEach(PreferencesSection.allCases)`、`content` switch、`GeneralPreferencesView` 的 `PreferencesCardGrid`）、`PreferencesRouter.swift`（`selectedSection`、`presentAbout/presentUpdates`）、`AboutPreferencesView.swift`（`AboutPreferencesView` + `UpdatesPreferencesView` 各自带 `ScrollView`）、`RecordingPreferencesView.swift` 与 `AudioRecordingPreferencesView.swift`（各自带 `ScrollView`）、`DeveloperPreferencesView.swift`（`DeveloperPreferencesView` 自带 `ScrollView` + 三个 `@AppStorage`）、`PreferencesLayout.swift`（`PreferencesCardGrid`/`PreferencesCard`/`PreferencesCardHeader`）。`PreferencesPageHeader` 与 `PreferencesSidebarLabel` 仅被 `PreferencesView` 使用；`.developer` 仅在 `content` switch 内被引用（已核对）。
- 阶段 1 页面标题规则（用户确认，替换原“删除标题”写法）：**阶段 1 不删除页头**，`PreferencesPageHeader` 与 `subtitle` 原样保留，仅随 8 个 case 收敛文案；**阶段 2** 才把页头改为简洁单行标题并保留标题文本，侧栏折叠时仍能定位当前页面。任何阶段都不允许出现“没有标题”的页面。
- 任务：8 个导航 case／录制分段／关于与更新分段／通用页高级卡片／router 增加 `aboutSegment`。
- 命令：`xcodegen generate`（新增两个 Swift 文件）→ 一次 `xcodebuild ... Debug ... -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build`（DerivedData 指到 `/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/orbit-round2-derived-data`）。不运行本地化脚本、lint、测试、基线、专项评测、GUI/截图。

**锁定文件清单：**

- `App/SnapGlass/Sources/Windows/PreferencesNavigation.swift` — `PreferencesSection` 改为 8 个 case，顺序锁定为 general / appearance / capture / recording / ocr / shortcuts / history / aboutAndUpdates；`title` 使用 `Recording Settings`、`About & Updates` 新键；`subtitle` 收敛为 8 条（录制与关于各一条合并说明，新增两键），`PreferencesPageHeader` 与 `PreferencesSidebarLabel` 阶段 1 原样保留。
- `App/SnapGlass/Sources/Windows/PreferencesView.swift` — `content` 的 `switch` 改为 8 个目标（`.recording` → `RecordingPreferencesPage()`，`.aboutAndUpdates` → `AboutAndUpdatesPreferencesPage()`）；**保留** `PreferencesPageHeader` 调用（阶段 2 再简化）；`GeneralPreferencesView` 的 `PreferencesCardGrid` 末尾加入 `AdvancedPreferencesCards()`。
- `App/SnapGlass/Sources/Windows/PreferencesRouter.swift` — 增加 `aboutSegment`；`presentAbout()` 设为 `.about`，`presentUpdates()` 设为 `.updates`，两者都跳 `.aboutAndUpdates`；`presentSettings()` 不变。
- `App/SnapGlass/Sources/Windows/RecordingPreferencesPage.swift` — 新增；顶部 `.segmented` 选择“屏幕录制 / 音频录制”，顺序固定为屏幕在前、音频在后，默认屏幕；两个子页各自保留自己的 `ScrollView`、全部卡片与绑定。内部段落状态用 `@State`，**不新增持久化键**。
- `App/SnapGlass/Sources/Windows/AboutAndUpdatesPreferencesPage.swift` — 新增；顶部 `.segmented` 选择“关于 / 更新”，绑定 `router.aboutSegment`；分别嵌入 `AboutPreferencesView()` 与 `UpdatesPreferencesView()`，两者保留自己的 `ScrollView` 与更新逻辑。
- `App/SnapGlass/Sources/Windows/DeveloperPreferencesView.swift` — 将 `DeveloperPreferencesView` 改为 `AdvancedPreferencesCards`：删除外层 `ScrollView` 与 `PreferencesCardGrid`，用 `VStack(spacing: PreferencesSpacing.cardGap)` 包住三张卡片（保证作为一个网格单元时仍有正确间距），保留 `@AppStorage` 键和 `if devMode` 条件；第一张卡标题改为 `Advanced`，内含原有 `Enable Developer Mode` 开关；文件底部的 `OCRLanguageOption` 保持不动。
- `App/SnapGlass/Resources/en.lproj/Localizable.strings`、`zh-Hans`、`ja`、`ko` — 新增 `Recording Settings`、`About & Updates`、`Advanced` 三键，以及两条合并页说明 `Choose screen and audio recording quality, sources, and save location.`、`Version, credits, updates, and project links.`；四语言值与占位符一致，不删除旧键。
- `CHANGELOG.md` — `[Unreleased] / Changed` 追加本阶段导航与合并页说明。
- `Docs/superpowers/plans/2026-11-30-orbit-settings-menu-upgrade.md` — 写回本阶段锁定记录与结果。
- `Docs/superpowers/plans/2026-11-30-orbit-settings-menu-upgrade-progress.md` — 标记阶段完成并记录证据。

**四语言新增键（锁定值）：**

| Key | en | zh-Hans | ja | ko |
|---|---|---|---|---|
| `Recording Settings` | Recording Settings | 录制 | 録音と録画 | 녹음 및 녹화 |
| `About & Updates` | About & Updates | 关于与更新 | 情報とアップデート | 정보 및 업데이트 |
| `Advanced` | Advanced | 高级 | 詳細 | 고급 |
| `Choose screen and audio recording quality, sources, and save location.` | Choose screen and audio recording quality, sources, and save location. | 选择屏幕与音频录制的画质、来源和保存位置。 | 画面収録と音声録音の画質、ソース、保存先を選択します。 | 화면 및 오디오 녹음 품질, 소스, 저장 위치를 선택하세요. |
| `Version, credits, updates, and project links.` | Version, credits, updates, and project links. | 版本信息、致谢、更新与项目链接。 | バージョン、クレジット、アップデート、プロジェクトリンク。 | 버전, 크레딧, 업데이트 및 프로젝트 링크. |

**行为与接口约束：**

- 侧栏顺序严格为：通用、外观、截图、录制、文字识别、快捷键、历史记录、关于与更新。
- 页面标题规则（用户确认）：阶段 1 保留现有页头与 `subtitle`，标题暂时在侧栏和页头各出现一次；阶段 2 必须把页头改为简洁单行标题并保留标题文本，确保侧栏折叠时仍能定位当前页面；任何阶段都不得出现无标题页面。
- 删除 `.audioRecording`、`.updates`、`.developer` 三个导航 case，但不得删除对应页面内容；它们分别进入“录制”子页、“关于与更新”子页与“通用”高级卡片。
- “录制”页默认显示屏幕录制，不写入任何新 `@AppStorage`；切换段落只影响当前窗口会话。
- “关于与更新”页通过 `router.aboutSegment` 响应菜单“关于 SnapGlass”与潜在的 `presentUpdates()`；不改变 `UpdatesPreferencesView` 的 `@EnvironmentObject updater` 注入。
- 所有既有 `@AppStorage` 键、`KeyboardShortcuts`、`RecordingDestinationPreferences`、`HistoryActor`、`UpdaterManager` 调用保持原样。
- 不把高级选项做成隐藏的“更多”菜单；它以卡片形式出现在通用页的可见滚动内容中。

**明确排除：** 不改窗口 id、`App.swift` 的 `Window` 场景、权限、更新、录制状态机、截图行为、历史存储、快捷键注册或四语言旧键；不做视觉去玻璃/改色（留给阶段 2）；不新增依赖或持久化。

**验收与必要检查：**

- 静态核对：8 个导航项、每个旧页面至少有一个可达入口；`AdvancedPreferencesCards` 三个开关仍写入原键；录音/录屏子页所有控件仍在。
- 因新增两个 Swift 文件，先运行 `xcodegen generate`，再运行一次：

```bash
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug -destination 'platform=macOS' -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/orbit-round2-derived-data -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build
```

- 仅记录该次编译的命令与退出码；不运行本地化脚本、lint、测试套件、基线、专项评测、GUI/截图，不做任何提交。四条新增文案键在改动时同步四语言并人工核对键名与占位符。

- [x] 8 个导航目标与顺序锁定，所有旧页面内容可达。
- [x] 页头保留且标题仍可见（阶段 2 再简化为单行）。
- [x] 录制与关于/更新子页保留原控件、绑定和更新逻辑。
- [x] 高级选项在通用页可见且保留原键。
- [x] 四语言新增五键（随改动同步）；一次 Debug 编译通过。

**阶段 1 结果（2026-11-30 10:54）：**

- 改动文件（与锁定清单一致，无额外文件）：`PreferencesNavigation.swift`（8 case + 8 条 subtitle + 图标）、`PreferencesView.swift`（8 目标 switch；`GeneralPreferencesView` 网格末尾加入 `AdvancedPreferencesCards()`；保留 `PreferencesPageHeader`）、`PreferencesRouter.swift`（`aboutSegment`；`presentAbout/presentUpdates` 指向 `.aboutAndUpdates`）、`DeveloperPreferencesView.swift`（`DeveloperPreferencesView` → `AdvancedPreferencesCards`，去掉外层 `ScrollView`/`PreferencesCardGrid`，第一张卡标题 `Advanced`，保留三个 `@AppStorage` 键与 `if devMode` 门控）、新增 `RecordingPreferencesPage.swift`（`RecordingPreferencesSegment` + 分段容器，屏幕在前、音频在后，`@State` 不持久化）、新增 `AboutAndUpdatesPreferencesPage.swift`（`AboutPreferencesSegment` + 绑定 `router.aboutSegment`，嵌入两个原有视图）、四语言 `Localizable.strings`（5 键）、`CHANGELOG.md`。
- 原有行为保持：`RecordingPreferencesView`、`AudioRecordingPreferencesView`、`AboutPreferencesView`、`UpdatesPreferencesView` 未改一行，仍各自持有 `ScrollView`、绑定与 `UpdaterManager` 注入；窗口 id `preferences` 与 `AppWindowPresenter` 路径未动；`PreferencesSection.rawValue` 无持久化引用（已检索）。
- 命令与退出码：`xcodegen generate` → 0（仅重写本地 `SnapGlass.xcodeproj`，该目录被 `.gitignore` 忽略）；`xcodebuild ... -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/orbit-round2-derived-data -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build` → 0，`** BUILD SUCCEEDED **`；依赖来自本机 SwiftPM 缓存，未新增网络解析。
- 未验证项：分段控件与两页滚动在真实窗口中的观感、窄侧栏折叠下的表现；未启动 App、未截图、未跑测试或本地化脚本。
- 工作树：开工 51 项 → 收尾 55 项，新增恰好为 2 个新 Swift 文件与本次真正改动的 2 个既有 Swift 文件（`PreferencesView`/`PreferencesNavigation` 等 4 个文件此前已属于用户未提交资产）；未回滚、未清理、未提交。

---

## 阶段 2：设置页面视觉与文案收口

**依赖：** 阶段 1。
**职责：** 把页头收敛为简洁单行标题（保留标题文本，侧栏折叠时仍可定位页面），去掉多层玻璃与逐字重复说明，统一卡片表面与 Orbit 语义色，同时保留所有控件、状态色和可访问性。

**锁定记录（2026-11-30 10:56）：**

- 基线核对：`git status --porcelain=v1` 为 55 项，HEAD `eac8c0a`。开工前 49 项用户资产完整；另有本轮计划/进度 2 项与阶段 1 新增的 `RecordingPreferencesPage.swift`、`AboutAndUpdatesPreferencesPage.swift`。未回滚、未清理、未提交。
- 已读真实文件与符号：`PreferencesView.swift`（`GlassGroup`、`windowTint`、`sidebar` 的 `.glassSurface`/`.shadow`、`PreferencesSidebarRow` 的 `.glassInteractive` 与 6pt `Circle`、根视图 `windowSizeReader`/`containerShape`、快捷键行 6 处 `Color.accentColor` 与 Pin 图标）；`PreferencesLayout.swift`（`PreferencesSpacing`、`PreferencesCardGrid`、`PreferencesCard.glassSurface`、`PreferencesCardHeader`）；`PreferencesNavigation.swift`（`PreferencesSection.subtitle`、`PreferencesSidebarLabel`、`PreferencesPageHeader` 的 `ultraThinMaterial` + 双层 Divider — 与 `PreferencesView.content` 里的 `Divider()` 重复）；`HistoryStorageDashboard.swift`（`.glassSurface(in: .rounded(14))`、标题 `chart.pie.fill` accent、`metricCard` 已是系统实色）；`TriValueControl.swift`（`.glassSurface`、选中预设三处 `Color.accentColor`）；`AboutPreferencesView.swift`（hero 的 `Text(appVersion)` 与 Version 卡 `App version` 同屏重复）；`Recording/AudioRecordingPreferencesView.swift`（`.accessibilityHint` 与可见 caption 同文）；`PreferencesGlass.swift`、`DesignSystem/GlassSurface.swift`（共享玻璃能力只读）；`RecordingExportView.swift`（复用 `PreferencesCard` 的其他窗口，必须保持原玻璃外观）。
- 与上文原清单的三处修正（已按本轮指令收敛，实施以本记录为准）：
  1. 侧栏选中行**不保留 6pt 圆点**：圆点不承载独有信息，改为低噪声 Orbit 底色 + 字重 + 图标色 + 原生 `.isSelected` 语义。
  2. **保留** `RecordingPreferencesView` / `AudioRecordingPreferencesView` 中可见的 `Default for Next Recording` caption：它是唯一可见的作用范围说明（影响说明），与仅供 VoiceOver 的 `.accessibilityHint` 不是同屏重复文案；这两个文件只把快捷键键盘图标改为 `.secondary`。
  3. 新增 `AboutPreferencesView.swift` 到本阶段清单：删除 hero 中重复的版本行，版本只在 Version 卡出现一次；不删除 Build、版权或更新状态。
- 任务：根视图单层窗口材质 + 降低透明度实色回退 / 侧栏透明 + 右侧分隔线 + Orbit 选中底色 / 页头单行标题 + `.isHeader` / 环境值限定扁平卡片 / 历史仪表盘与三值控件扁平化 / 快捷键中性图标 / 关于页版本去重。
- 检查：静态核对设置范围仅剩根视图一层材质；`PreferencesCard` 在 `RecordingsWindow` 无环境值时不改变；所有 `@AppStorage`、控件、`.help`、`.accessibilityHint` 数量不减少；四语言无新增键，沿用既有键。
- 命令：仅一次
  `xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug -destination 'platform=macOS' -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/orbit-round2-derived-data -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build`
  （本次不新增 Swift 文件，不运行 `xcodegen generate`；不跑本地化脚本、lint、基线、专项评测、测试套件、截图或独立评审）。

**锁定文件清单：**

- `App/SnapGlass/Sources/Windows/PreferencesView.swift` — 移除 `GlassGroup` 包裹与 `windowTint` 渐变；窗口只保留一层背景，并在 `accessibilityReduceTransparency` 下改用 `Color(nsColor: .windowBackgroundColor)` 实色；侧栏去掉 `glassSurface` 与阴影，改为透明背景 + 右侧 1pt 系统分隔线；选中行使用 `RoundedRectangle(cornerRadius: 8).fill(...)` 低噪声底色 + `semibold` 字重，删除 6pt 圆点，增加 `.isSelected` 无障碍语义；沿用阶段 1 的 8 页结构与页头调用；快捷键行的图标（含选区 Pin 图标）由系统强调色改为 `.secondary`；在根视图设置 `.environment(\.usesFlatPreferencesSurfaces, true)`。
- `App/SnapGlass/Sources/Windows/PreferencesLayout.swift` — 增加 `UsesFlatPreferencesSurfacesKey` 环境值（默认 `false`）；`PreferencesCard` 仅在设置窗口为 `true` 时改用 `Color(nsColor: .controlBackgroundColor)` 圆角填充 + `separatorColor` 细描边，否则保持原 `glassSurface`；`PreferencesCardHeader` 仅在 `true` 时把图标改为 `.secondary`；保留 `PreferencesSpacing` 数值与 `PreferencesCardGrid` 结构。
- `App/SnapGlass/Sources/Windows/PreferencesNavigation.swift` — `PreferencesPageHeader` 收敛为简洁单行标题：保留 `Text(section.title)`，去掉 `subtitle` 属性/行与页头材质和重复 Divider，保留图标并加 `.isHeader`；`PreferencesSidebarLabel` 中残留的 `Color.accentColor` 统一为 `DS.Semantic.orbitAccent`。
- `App/SnapGlass/Sources/Windows/AboutPreferencesView.swift` — 删除 hero 中与 Version 卡重复的版本行，版本、Build、版权与更新状态各自只出现一次；不改更新逻辑与链接。
- `App/SnapGlass/Sources/Windows/AudioRecordingPreferencesView.swift` — 快捷键卡片的键盘图标改为 `.secondary`；保留首次使用提示、全部控件与可见 caption。
- `App/SnapGlass/Sources/Windows/HistoryStorageDashboard.swift` — 仅用于设置历史页；把 `.glassSurface(in: .rounded(14))` 改为扁平系统填充 + 细描边；标题图标改 `.secondary`；存储图表继续使用系统强调色，保留所有数值与布局。
- `App/SnapGlass/Sources/Windows/TriValueControl.swift` — 仅用于设置历史页；把 `.glassSurface(in: .rounded(14))` 改为扁平系统填充 + 细描边；选中预设的填充、描边与文字改用 `DS.Semantic.orbitAccent`；保留步进/滑杆/输入行为与无障碍标签。
- `CHANGELOG.md` — 追加视觉与文案收口条目。
- 本计划与进度文档 — 写回锁定、结果与证据。

**视觉规则（锁定）：**

- 窗口材质只保留根视图一层；侧栏、卡片、历史仪表盘、三值控件与选中背景不再叠加 `glassEffect` / `ultraThinMaterial`。
- 卡片使用不透明/半透明系统填充与细描边，深浅色自动适配；不写死 RGB；macOS 13 可用。扁平表面只在 `PreferencesView` 作用域内生效，`RecordingsWindow` 等复用 `PreferencesCard` 的其他窗口保持原外观。
- `DS.Semantic.orbitAccent` 只用于：侧栏选中、外观选中、关于页品牌按钮、引导/品牌强调。卡片标题图标、快捷键行图标等中性信息改为 `.secondary`；不设全局 `.tint`。
- 录制红、成功绿、警告橙、错误红、更新检查/可用状态与历史存储图表保持系统强调色（这些是功能状态/数据语义，不纳入 Orbit 统一）。
- 降低透明度：使用系统材质/系统颜色，卡片边界与选中态不依赖透明度；不以自定义 alpha 作为唯一状态线索。
- 不删除信息性说明，只删除逐字重复的句子；删除后四语言旧键可保留但不得再被引用。

**明确排除：** 不改任何功能绑定、条件、快捷键、权限、更新、历史确认、录制状态；不改 `GlassSurface.swift` 供其他窗口使用的玻璃能力；不改菜单栏；不改字体层级与窗口尺寸 token；不新增文案键（如确需新文案，先写回计划再补四语言）。

**验收与必要检查：**

- 静态核对：设置范围内 `glassEffect` / `GlassGroup` / 多层 `ultraThinMaterial` 已去掉，仅根视图保留一层；卡片无嵌套玻璃；`RecordingsWindow` 的 `RecordingExportView` 不设置该环境值，仍走原玻璃卡片。
- 静态核对：所有 `@AppStorage`、`Toggle`、`Picker`、`Slider`、按钮与 `.help` / `.accessibilityHint` 数量未减少。
- 运行一次阶段 1 的 `xcodebuild` 命令（仅因 Swift 改动）；不运行本地化脚本、lint、测试、基线、专项评测、GUI/截图或独立评审；文案改动随改随同步四语言并人工核对键名与占位符。

- [x] 页头已收敛为简洁单行标题，标题仍可见、侧栏折叠时可定位；玻璃叠层与逐字重复说明已移除，信息未丢失。
- [x] 卡片与侧栏在深浅色下使用系统表面，降低透明度不依赖自定义 alpha。
- [x] Orbit 色仅用于选中/品牌强调，功能状态色保持原样。
- [x] 必要 Debug 编译通过。

**阶段 2 结果（2026-11-30 10:59）：**

- 改动文件（与锁定记录一致）：`PreferencesView.swift`（去掉 `GlassGroup`/`windowTint`；根视图单层背景，降低透明度改用 `windowBackgroundColor` 实色；侧栏透明 + 右侧 1pt 分隔线；选中行 Orbit 底色 + `semibold` + 图标色 + `.isSelected`，删除 6pt 圆点；快捷键与 Pin 图标改 `.secondary`；根视图注入扁平表面环境值）、`PreferencesLayout.swift`（`usesFlatPreferencesSurfaces` 环境键、`flatPreferencesSurface` 实色系统表面 + 细描边、标题图标 `.secondary`）、`PreferencesNavigation.swift`（单行页头 + `.isHeader`、删除 `subtitle` 与重复 Divider、侧栏残留色统一 Orbit）、`AboutPreferencesView.swift`（hero 版本去重，版本只在 Version 卡出现一次）、`AudioRecordingPreferencesView.swift`（键盘图标中性色）、`HistoryStorageDashboard.swift`（扁平表面、标题图标中性色）、`TriValueControl.swift`（扁平表面、选中预设 Orbit 填充/描边/文字）、`CHANGELOG.md`（一条）。
- 未改 `RecordingPreferencesView.swift`：按本轮“不删除影响说明”的要求，保留唯一可见的 `Default for Next Recording` 作用范围 caption；它与 VoiceOver 的 `.accessibilityHint` 是不同通道，不视为同屏重复文案。
- 玻璃与表面：设置窗口内只保留根视图一层 `.ultraThinMaterial`；卡片、侧栏、页头、历史仪表盘、三值控件均不再使用 `glassEffect`/嵌套材质；扁平表面使用 `controlBackgroundColor` 实色 + `separatorColor` 细描边，不依赖自定义 alpha。
- 作用域：`usesFlatPreferencesSurfaces` 默认 `false`，仅 `PreferencesView` 根视图设为 `true`；`RecordingsWindow` 的 `RecordingExportView` 未设置，继续使用原玻璃卡片。`HistoryStorageDashboard` 与 `TriValueControl` 仅被设置历史页引用。
- 行为保持：未改任何 `@AppStorage` 键、Toggle/Picker/Slider/按钮、窗口路由、权限、更新或录制状态；`.help` 与 `.accessibilityHint` 数量未减少；未新增文案键，四语言无新增同步项。
- 命令与退出码：一次
  `xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug -destination 'platform=macOS' -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/orbit-round2-derived-data -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build`
  → 0，`** BUILD SUCCEEDED **`；8 个改动 Swift 文件均实际 `SwiftCompile`，无新增 warning。未运行本地化脚本、lint、基线、专项评测、测试套件、截图或独立评审；未启动 App、未提交/推送/安装。
- 工作树：55 → 59 项，新增恰好为 `PreferencesLayout.swift`、`AudioRecordingPreferencesView.swift`、`HistoryStorageDashboard.swift`、`TriValueControl.swift` 4 个此前干净的设置文件；其余改动文件本就在用户未提交资产中。未回滚、未清理。
- 未验证：真实窗口中单层材质与扁平卡片在 macOS 13 / 26、深浅色、降低透明度与提高对比度下的观感；折叠侧栏时标题定位与选中态；VoiceOver 对 `.isHeader` / `.isSelected` 的实际播报；分段页与滚动区域的实际手感。

---

## 阶段 2b：页面内容语义收口（用户追加确认）

**依赖：** 阶段 1–2。阶段 2 已交付的导航、单行页头、单层材质、扁平卡片、Orbit 选中态与关于页版本去重全部沿用，本阶段不回退、不重做。
**职责：** 只改页面内部的信息组织与重复表达：截图页按“截图后行为 / 截图架 / 输出”排序并拆出保存文件卡；OCR 页把引擎与语言优先级前置，语言细项按需展开但保留当前状态摘要与原因说明；录屏与录音子页统一命名、说明位置与存储文案，只删除同屏重复的后果句；历史页去掉三值控件的卡中卡，并把“最大存储”并入存储总览，保留容量、保留策略、确认对话框和全部输入手段；关于页沿用阶段 2 的版本去重，不再改动。

**锁定记录（2026-11-30 11:02）：**

- 基线核对：`git status --porcelain=v1` 为 59 项，HEAD `eac8c0a`；阶段 2 收尾的 59 项完整保留，无回滚、无清理、无提交。本阶段只允许新增下列锁定文件的差异。
- 已读真实文件与符号：`CapturePreferencesView.swift`（23 个 `@AppStorage`、`screenshotShelfCard`/`afterCaptureCard`/`appearanceCard`/`displaysCard`/`imageCard`、`screenshotShelfAnchor` 绑定、`MockupPreview`）；`PreferencesView.swift` 的 `OCRPreferencesView`（`languagePriority`/`enabledLanguages`/`confidenceThreshold`/`engine`、`enabledBinding(for:)`、`recognitionCard`/`qualityCard`）；`RecordingPreferencesView.swift`（14 个 `@AppStorage`、`screenCard`/`destinationCard`/`safetyCard`/`controlPanelCard`、`screenAudioModeBinding`/`screenBitRateBinding`/`videoCodecBinding`/`hudOpacityBinding`、容量与估算 helper）；`AudioRecordingPreferencesView.swift`（7 个 `@AppStorage`、`sourceCard`/`destinationCard`/`shortcutCard`、`audioModeBinding`/`outputLayoutBinding`/`audioBitRateBinding`、首次使用提示、容量与估算 helper）；`HistoryPreferencesView.swift`（7 个 `@AppStorage`、`dashboardCard`/`retentionCard`/`storageCard`/`colorHistoryCard`/`saveCard`、三个 `.alert`、`requestPolicyChange`/`commitPolicyChange`/`revertPendingPolicyChange`）；`HistoryStorageDashboard.swift`（`storageSizeGB`、`metricGrid`/`modeBars`/`usageRing`/`refresh`）；`TriValueControl.swift`（预设 chip、文本框、滑杆、`onChanged`）；`PreferencesLayout.swift`（`flatPreferencesSurface`）；四语言 `.strings` 中既有的 `Image`、`Saved file` 新增位、`Audio Recording`、`Maximum storage`、`None` 等键。
- 依赖解释：`RecordingPreferencesPage` 的分段容器、两个子页各自的 `ScrollView`、`AboutAndUpdatesPreferencesPage` 的分段绑定都不动；`HistoryStorageDashboard` 与 `TriValueControl` 只被历史页引用（已检索），因此收紧其表面不会影响 `RecordingsWindow`；`usesFlatPreferencesSurfaces` 仍只由 `PreferencesView` 根视图注入。
- 依赖顺序：先改页面结构，再补四语言键，最后更新 CHANGELOG 与文档；页面改完后只运行一次必要 Debug 编译。
- 命令：改动完成后运行一次必要 Debug 编译；仅当编译失败需根因修复、或本轮继续修改了 Swift 时才重跑，最多 3 轮：
  `xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug -destination 'platform=macOS' -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/orbit-round2-derived-data -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build`
  （不新增 Swift 文件，不运行 `xcodegen generate`；不跑测试套件、本地化脚本、lint、基线、专项评测、截图、GUI 或独立评审；不联网解析依赖）。

**锁定文件清单：**

- `App/SnapGlass/Sources/Windows/CapturePreferencesView.swift` — 卡片顺序改为“截图后行为 → 截图架 → 图像内容 → 保存文件 → 分享外观 → 所有显示器”；`imageCard` 拆为 `imageCard`（包含指针、原生 Retina、圆角与阴影、选区样式、覆盖层预览及其说明）与新的 `savedFileCard`（保存格式、主色数量、JPEG 质量、Freeform 始终 PNG 说明）。**全部 23 个 `@AppStorage`、Stepper/Slider/Toggle/Picker、`ShelfPositionPicker`、`MockupPreview`、`.disabled(...)` 与 `screenshotShelfAnchor` 绑定原样保留**；不删任何控件，不改键名、默认值或条件。
- `App/SnapGlass/Sources/Windows/PreferencesView.swift` — 仅改 `OCRPreferencesView`：卡片内先放 `OCR Engine:`，再放 `Language Priority:`；`Enabled Languages` 改为可展开区（`@State private var showsLanguageDetails = false`），标题行始终显示“已启用数量/总数”和已启用语言名称摘要（无启用语言时显示既有 `None`），展开后仍是原来的 5 个 `Toggle` 与 `enabledBinding(for:)`；解释“为何关闭不常用语言”的 caption 留在展开区外始终可见。`Quality` 卡与 `confidenceThreshold` 滑杆不动；`ShortcutsPreferencesView`、`GeneralPreferencesView` 与页面切换不动。
- `App/SnapGlass/Sources/Windows/RecordingPreferencesView.swift` — `screenCard` 第一张卡的标题改为 `Source & Quality`、图标改为 `slider.horizontal.3`：顶部分段控件已经写着 `Screen Recording`，卡片不再逐字重复；`Default for Next Recording` 可见 caption 移到音频来源 picker 正下方（仍保留同文案的 `.accessibilityHint`）；删除 `destinationCard` 中与“更改位置不移动既有录制”重复的 “This folder is used for screen recordings. Existing files are not moved.”，保留 “Changing the destination does not move existing recordings or create this folder.” 与容量/估算说明。所有 picker、toggle、按钮、容量状态、`preparePreferences`/`refreshCapacity` 与 `videoCodecBinding` 的码率联动不变。
- `App/SnapGlass/Sources/Windows/AudioRecordingPreferencesView.swift` — 第一张卡同样改为 `Source & Quality`、图标 `slider.horizontal.3`，与录屏卡结构和标题一致，不再重复分段控件的 `Audio Recording`；`Default for Next Recording` 可见 caption 移到音频来源 picker 正下方；同样只删除重复的 “This folder is used for audio-only recordings. Existing files are not moved.”，保留路径变更后果与估算。首次使用提示、全部绑定、容量状态与快捷键记录器不变。
- `App/SnapGlass/Sources/Windows/HistoryPreferencesView.swift` — 删除独立 `storageCard`，把 `Maximum storage` 的容量值与滑杆作为 `HistoryStorageDashboard` 内的容量区（同一 `storageSize` 状态与 `requestPolicyChange()` 提交路径）；`retentionCard` 内两个 `TriValueControl` 之间加 `Divider()`，不再各自成卡；三个 `.alert`、`keepIndefinitely`/`lastFiniteRetentionDays`/`revertPendingPolicyChange`/`commitPolicyChange`、`maxItems`/`retentionDays`/`storageSize` 与颜色历史上限的完整输入手段全部保留。
- `App/SnapGlass/Sources/Windows/HistoryStorageDashboard.swift` — 接收 `@Binding var storageSizeGB` 与 `onCapacityCommit`；在标题下新增常驻容量区（`LabeledContent("Maximum storage")` + 0.1…10 GB、步进 0.1 的 `Slider`），即使统计加载失败也可见可改；移除环形图下与容量卡重复的 “of X GB limit” 可见文字，改用 `.accessibilityLabel`/`.accessibilityValue` 保留 VoiceOver 语义；`Refresh`、指标、模式条、空态与失败态不变。
- `App/SnapGlass/Sources/Windows/TriValueControl.swift` — 去掉组件自带的 `.flatPreferencesSurface()` 与内边距，让三值控件作为 `PreferencesCard` 内的普通内容行；预设 chip、文本框、滑杆、范围钳制、`onChanged` 与无障碍标签全部保留。`flatPreferencesSurface` 仍供 `PreferencesCard` 与仪表盘使用。
- `App/SnapGlass/Resources/en.lproj/Localizable.strings`、`zh-Hans`、`ja`、`ko` — 仅新增截图页拆卡所需的 `Saved file` 与录制首卡共用的 `Source & Quality` 两键；其余改动复用既有键（`Audio Recording`、`Maximum storage`、`None`、`Enabled Languages` 等）。旧键不删除、不改值。
- `CHANGELOG.md` — `[Unreleased] / Changed` 追加本阶段页面语义收口条目。
- 本计划与进度文档 — 写回锁定、结果、命令与未验证项。

**四语言新增键（锁定值）：**

| Key | en | zh-Hans | ja | ko |
|---|---|---|---|---|
| `Saved file` | Saved file | 保存文件 | 保存ファイル | 저장 파일 |
| `Source & Quality` | Source & Quality | 来源与质量 | ソースと品質 | 소스 및 품질 |

**保留与不可变项（逐项核对）：**

- 截图页 23 个键：`captureOpenEditor`、`captureCopyToClipboard`、`captureIncludeCursor`、`captureAutoOCR`、`captureCopyOCRText`、`captureSelectionStyle`、`captureOverlayMode`、`captureHighResolution`、`captureWindowStyling`、`captureMockupEnabled`、`captureMockupPreset`、`displayCanvasMode`、`displayCanvasGap`、`displayCanvasAlignment`、`captureImageFormat`、`captureJPEGQuality`、`pickerDominantColorCount`、`screenshotShelfEnabled`、`screenshotShelfCount`、`screenshotShelfCardHeight`、`screenshotShelfImageOpacity`、`screenshotShelfAnchor`、`screenshotShelfCollapseToRail`。
- OCR 4 个键：`ocrLanguagePriority`、`ocrEnabledLanguages`（经 `OCRLanguagePreferences`）、`ocrConfidenceThreshold`、`ocrEngine`；语言集合仍为 5 个 `OCRLanguageOption`。
- 录屏 14 个键与录音 6 个键：`recordingScreenAudioMode`、`recordingScreenAudioBitRate`、`recordingSystemAudio`、`recordingScreenCustomOutputDirectory`、`recordingHideShelfWhileRecording`、`recordingVideoCodec`、`recordingResolution`、`recordingFrameRate`、`recordingAverageVideoBitrate`、`recordingHUDOpacity`、`recordingHUDHoverRestore`、`recordingHUDHidden`、`recordingShowCaptureFrame`、`recordingRevealOnFinish`；`recordingAudioMode`、`recordingOutputLayout`、`recordingAudioBitRate`、`recordingAudioCustomOutputDirectory`、`recordingAudioShortcut`、`recordingShortcutHintShown`。
- 历史 7 个键：`historyRetentionDays`、`historyMaxItems`、`historyStorageSize`、`historyAutoSave`、`historySaveFullText`、`colorHistoryEnabled`、`colorHistoryMaxItems`；保留 `Apply New Retention Limits?` / `Clear Color History?` / `History unavailable` 三个确认或错误路径。
- 关于页：阶段 2 已让版本只在 `Version` 卡出现一次，`Build` 与版权保留；本阶段不改 `AboutPreferencesView.swift` / `AboutAndUpdatesPreferencesPage.swift`。

**短窗口、窄窗口、键盘、深浅模式与 VoiceOver 规则：**

- 所有新增/移动内容继续使用 `PreferencesCardGrid` 的自适应单列回退；OCR 摘要允许两行并随宽度换行，不能截断到看不到数量。
- 展开控件用原生 `DisclosureGroup`，可用键盘聚焦与空格切换；不拦截焦点、不加自定义手势。
- 选中态、禁用原因和状态说明仍由文字、系统控件与 `.accessibilityHint`/`.accessibilityLabel` 表达，不以颜色为唯一线索。
- 历史容量滑杆保留系统键盘步进与 VoiceOver 值；仪表盘环形图用无障碍标签说明百分比含义。

**明确排除：** 不改 `@AppStorage` 键、默认值、条件、窗口路由、权限、更新、录制状态机、签名、依赖或数据路径；不改 `AboutPreferencesView.swift`、`AboutAndUpdatesPreferencesPage.swift`、菜单栏、`RecordingPreferencesPage.swift`、`PreferencesLayout.swift` 的布局 token；不做菜单栏阶段工作；不新增依赖。

**验收与必要检查：**

- 静态核对：每个原控件仍有且仅有一个入口；截图页 23 键、OCR 4 键、录屏 14 键、录音 6 键、历史 7 键均未改名或删除；所有 `.disabled` 条件与 `@AppStorage` 绑定保持等价。
- 静态核对：OCR 折叠时标题行仍显示已启用数量/总数与语言名称；解释 caption 在折叠时仍可见；历史页三值控件不再自绘表面，容量仍可改且确认对话框仍在。
- 只运行上方 `xcodebuild` 必要编译；失败按根因修复后最多 3 轮，不重复编译未变化的代码；不运行本地化脚本、lint、测试套件、基线、专项评测、截图、GUI 或独立评审。四语言人工核对键名、占位符与重复键。
- [x] 截图页按“后行为 / 截图架 / 输出”分组，分享外观、跨显示器、格式等入口与全部设置保留。
- [x] OCR 引擎与语言优先级前置；语言细项可展开且折叠时状态摘要与原因说明可见。
- [x] 录屏/录音统一样式，只删除同屏重复句，路径变更后果与全部控件保留。
- [x] 历史页去除三值控件卡中卡、容量并入总览，容量/策略/确认对话框/输入手段完整。
- [x] 关于页版本仍只出现一次，Build 与版权保留。
- [x] 四语言新增键同步；必要 Debug 编译通过。

**阶段 2b 结果（2026-11-30 11:04）：**

- 改动文件（6 个 Swift + 四语言 + CHANGELOG；均在本阶段清单内）：`CapturePreferencesView.swift`（卡片顺序改为后行为→截图架→图像→保存文件→分享外观→所有显示器；`imageCard` 拆出 `savedFileCard`）、`PreferencesView.swift`（OCR 引擎/优先级前置；`DisclosureGroup` 语言细项 + 数量与语言名摘要；原因 caption 外置；`reduce` 拼接避免 SwiftLint 简写告警）、`RecordingPreferencesView.swift`（首卡 `Source & Quality`；作用范围 caption 紧随来源 picker；删除重复的存储用途/不移动句）、`AudioRecordingPreferencesView.swift`（同首卡标题与 caption 位置；同样删除重复句）、`HistoryPreferencesView.swift`（删除独立容量卡，容量并入 `HistoryStorageDashboard`；保留控件间加 `Divider`）、`HistoryStorageDashboard.swift`（`@Binding` 容量滑杆常驻；移除与容量重复的环形图下标；环形图仅保留无障碍标签）、`TriValueControl.swift`（去掉自带扁平表面与内边距）、四语言各新增 `Saved file`、`Source & Quality` 两键、`CHANGELOG.md`。
- 未改 `AboutPreferencesView.swift`：阶段 2 已把版本收敛到 `Version` 卡一次，`Build` 与版权保留；本阶段沿用。
- 保留核对：`grep` 计数为截图 23 个 `@AppStorage`、录屏 14 个、录音 6 个、历史 7 个；历史仍有 3 个 `.alert`（保留策略、清除颜色、历史不可用）；三处 `TriValueControl` 调用完整（截图上限、保留期、颜色上限）；`Default for Next Recording` 在录屏/录音各保留 2 处引用（可见 caption + picker 的 `.accessibilityHint`，分属视觉与 VoiceOver 通道）；旧存储重复句在源码中已无引用。
- 编译命令与退出码（同一命令，DerivedData 指向既有临时目录、关闭自动包解析、不联网）：
  1. 第 1 次 → 65，`** BUILD FAILED **`；根因是新增的 `enabledLanguageSummary` 用 `summary = summary + …` 触发 SwiftLint `shorthand_operator`（`PreferencesView.swift:386/388`）。改为 `reduce` 后重跑。
  2. 第 2 次 → 0，`** BUILD SUCCEEDED **`。
  3. 第 3 次 → 0，`** BUILD SUCCEEDED **`；仅因把录制首卡标题从与分段控件重复的 `Screen Recording`/`Audio Recording` 改为共用的 `Source & Quality`（并同步四语言），再编译一次确认。
- 未执行：测试套件、基线、专项评测、独立评审、本地化脚本、额外 lint、截图/GUI；未启动 App、未提交/推送/安装。
- 工作树：59 → 62 项；新增的 3 个已修改条目恰为此前干净的 `CapturePreferencesView.swift`、`RecordingPreferencesView.swift`、`HistoryPreferencesView.swift`，其余改动文件本就在用户未提交资产中；未回滚、未清理。
- 未验证：折叠语言区的实际手感与窄窗口下摘要换行、历史容量滑杆与仪表盘同卡后的纵向长度、两个录制子页首卡标题在分段控件下的视觉层级、VoiceOver 对 `DisclosureGroup` 摘要与容量滑杆的播报；均未做真实窗口或 GUI 验收。

---

## 阶段 3：菜单栏结构与命名收口

**依赖：** 可与阶段 2 文件不相交，但按顺序在阶段 2 之后执行。
**职责：** 用原生菜单子项重组菜单：三项常用截图置顶，多显示器收进子菜单，录音/录屏独立，音频来源准确命名，帮助/权限/更新收口，并保留更新显著状态与所有条件项。

**锁定记录（2026-11-30 11:05）：**

- 基线核对：`git status --porcelain=v1` 为 62 项，HEAD `eac8c0a`；阶段 2b 收尾的 62 项完整保留，49 项用户资产未被回滚、清理或提交。本阶段只允许新增下列锁定文件的差异。
- 已读真实文件与符号：`MenuBarView.swift`（完整 `body` 顺序：更新按钮 → `Capturing…` → 三项常用截图 → 两项所有显示器 → `Divider` → 截图架开关 → `recordingAction` → `audioSourceMenu` → 滚动截图条件块 → `Divider` → `OCR from Clipboard` → `Divider` → `History`/`Preferences...` → `Where is SnapGlass?` → `Divider` → `MenuBarTipsSection` → `Divider` → `Screen Recording Permission…`/`Check for Updates...` → `Divider` → `Quit SnapGlass`；`recordingAction` 的 `.idle`/`.selectingSource`/`.countdown`/`.starting,.recording`/`.saving` 分支；`localizedStopTitle` 与 `screenRecordingElapsed(at:)` 静态标题逻辑）；`MenuBarTipsSection.swift`（`tip` 按钮 + “Show the welcome guide again” 常驻行，`subtitle(for:)`）；`MenuBarStatusLabel.swift`（只读，未改）；`CaptureViewModel+ScreenshotShelf.swift`（`toggleScreenshotShelf()` 在 `isEditingSuppressed` 时 toast、`onStateChange` 四元组）；`ScreenshotShelfManager.swift:108`（`canToggle = isEnabled && hasItems && !isRecordingShelfHidden`）；`CaptureViewModel.swift:54-63`（`isScreenshotShelfVisible`/`hasScreenshotShelfItems`/`isScreenshotShelfEnabled`/`canToggleScreenshotShelf`）；`OnboardingRuntime.swift`（`menuTip`/`showCoach`/`replayGuide`）。
- 截图架不可用原因的可获得性：三个发布状态与 `canToggle` 的公式在本会话中已读，因此 `!canToggle` 时可按确定优先级给出原因，不靠猜测：① `!isScreenshotShelfEnabled` → 设置中已关闭；② `isEnabled && !hasItems` → 还没有截图；③ 其余（`isEnabled && hasItems && !canToggle`）只能等于 `isRecordingShelfHidden` → 录制期间隐藏。禁用条件与后台行为不变。原生菜单对禁用菜单项的 tooltip 是否可靠未经验证，因此把原因作为同一菜单项的第二行可见说明（该菜单已用 `VStack` + caption 的既有写法），同时保留原入口，不隐藏、不新增禁用动作。
- 用户裁决：删除与动作重名、且不可点的轮换提示行（原 `MenuBarTipsSection` 的 `tip` 按钮），不再把它塞进帮助子菜单；保留“重新显示欢迎引导”动作（最小改动 `MenuBarTipsSection`，只留常驻引导行）。
- 动作映射（逐项）：`Area Capture`→`captureArea()`+`.globalKeyboardShortcut(.captureArea)`；`Window Capture`→`captureWindow()`+`.captureWindow`；`Fullscreen Capture`→`captureFullscreen()`+`.captureFullscreen`；`All Displays Capture`→`captureAllDisplays()`；`All Displays (One per Display)`→`captureEachDisplay()`；截图架→`toggleScreenshotShelf()`+`.screenshotShelf`；`OCR from Clipboard`→`ocrFromClipboard()`+`.ocrFromClipboard`；`History`→`AppWindowPresenter.present(id:"history")`+`⌘⇧H`；`Preferences...`→`present(id:"preferences")`+`⌘,`；`Quit SnapGlass`→`NSApplication.shared.terminate(nil)`+`⌘Q`；`Check for Updates...`→`updater.presentUpdate()`+`disabled(updater.state.isChecking)`；`Screen Recording Permission…`→`present(id:"permission")`；`Where is SnapGlass?`→`onboarding.showCoach()`；引导重放→`onboarding.replayGuide()`。
- 条件状态：常用三项与所有显示器父/子项均 `disabled(isCapturing || isScrollCaptureActive)`；滚动截图块仍在 `isScrollCaptureActive` 时显示，三个动作与 `scrollCapturedFrameCount` 条件不变；录制 `switch` 五个分支与音频/屏幕停止按钮的 `RecordingMenuModel.isEnabled` 条件不变；音频来源菜单仍过滤 `.none`，`This Audio Recording` 段仍只在 `isAudioRecordingActive` 时出现。
- 任务：重排 + 子菜单 + 帮助收口 + 音频来源命名 + 截图架原因行 + 删除轮换提示行。
- 命令：改动完成后运行一次必要 Debug 编译；失败按根因修复后最多 3 轮（同一命令，DerivedData 指向既有临时目录，`-disableAutomaticPackageResolution`，不联网）：
  `xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug -destination 'platform=macOS' -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/orbit-round2-derived-data -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build`
  （不新增 Swift 文件，不运行 `xcodegen generate`；不跑测试套件、本地化脚本、lint、基线、专项评测、截图、GUI 或独立评审）。

**锁定文件清单：**

- `App/SnapGlass/Sources/MenuBar/MenuBarView.swift` — 仅重排与分组；保留所有 `viewModel` 调用、`.disabled(...)`、`.globalKeyboardShortcut(...)`、`.keyboardShortcut(...)`、录制状态 `switch` 与滚动截图条件块；`OCR from Clipboard` 菜单项原样保留（文案、动作 `viewModel.ocrFromClipboard()`、`.globalKeyboardShortcut(.ocrFromClipboard)` 均不变）；新增 `screenshotShelfUnavailableReason` 私有计算属性（只读现有发布状态，按上锁原因顺序返回文案）。
- `App/SnapGlass/Sources/Windows/MenuBarTipsSection.swift` — 最小调整：删除 `tip`/`argument`/`onAct`/`subtitle(for:)` 与轮换提示行，只保留 `onShowGuide` 与“Show the welcome guide again”常驻按钮；`onShowGuide` 仍调用 `onboarding.replayGuide()`，不删除引导功能。
- `App/SnapGlass/Resources/en.lproj/Localizable.strings`、`zh-Hans`、`ja`、`ko` — 新增 `All Displays`、`Help`、`Audio Recording Source`、`Default for Next Audio Recording`、`This Audio Recording`，以及截图架原因三键 `Screenshot shelf is off in Preferences.`、`No screenshots in the shelf yet.`、`Hidden while recording.`；不改旧键值。
- `CHANGELOG.md` — 追加菜单栏结构条目。
- 本计划与进度文档 — 写回锁定、结果与证据。

**四语言新增键（锁定值）：**

| Key | en | zh-Hans | ja | ko |
|---|---|---|---|---|
| `All Displays` | All Displays | 所有显示器 | すべてのディスプレイ | 모든 디스플레이 |
| `Help` | Help | 帮助 | ヘルプ | 도움말 |
| `Audio Recording Source` | Audio Recording Source | 录音来源 | 音声録音のソース | 오디오 녹음 소스 |
| `Default for Next Audio Recording` | Default for Next Audio Recording | 下次录音默认来源 | 次回の音声録音のデフォルト | 다음 오디오 녹음 기본값 |
| `This Audio Recording` | This Audio Recording | 本次录音 | 今回の音声録音 | 현재 오디오 녹음 |
| `Screenshot shelf is off in Preferences.` | Screenshot shelf is off in Preferences. | 截图架已在设置中关闭。 | スクリーンショットシェルフは設定でオフになっています。 | 스크린샷 선반이 설정에서 꺼져 있습니다. |
| `No screenshots in the shelf yet.` | No screenshots in the shelf yet. | 截图架中还没有截图。 | シェルフにはまだスクリーンショットがありません。 | 아직 선반에 스크린샷이 없습니다. |
| `Hidden while recording.` | Hidden while recording. | 录制期间已隐藏。 | 録画・録音中は非表示です。 | 녹음/녹화 중에는 숨겨집니다. |

**菜单顺序（锁定）：**

1. 有可用更新时，顶部保留 `Update to %@` 按钮与 `Divider`。
2. 捕获中提示（条件）与 `Divider`。
3. `Area Capture`、`Window Capture`、`Fullscreen Capture` 三项常用截图，保持原快捷键与禁用条件。
4. `Menu("All Displays")`：内含 `All Displays Capture` 与 `All Displays (One per Display)`，动作不变；父菜单与两个子项都使用原来的 `viewModel.isCapturing || viewModel.isScrollCaptureActive` 禁用条件，避免子菜单在不可用时仍显示为可打开。
5. 滚动截图条件块：仍在进行中时显示“下一帧 / 完成 / 取消”，条件与动作不变；位置移到截图组之后。
6. `Divider`，随后是录音/录屏条件区：`recordingAction` 原样保留；`audioSourceMenu` 改名为 `Audio Recording Source`，内部段落改为 `Default for Next Audio Recording` 与 `This Audio Recording`，仍过滤 `.none`。
7. `Divider`，截图架开关（保留 `canToggleScreenshotShelf` 禁用条件与快捷键）。
8. `OCR from Clipboard`：保留原动作 `viewModel.ocrFromClipboard()` 与 `.globalKeyboardShortcut(.ocrFromClipboard)`，位置在截图架之后、历史之前，确保功能与快捷键原样可达。
9. `Divider`，`History` 与 `Preferences...`（保留快捷键）。
10. `Divider`，`Menu("Help")`：`Where is SnapGlass?`、`MenuBarTipsSection`（提示 + 重新显示引导）、`Divider`、`Screen Recording Permission…`、`Check for Updates...`（保留 `updater.state.isChecking` 禁用）。
11. `Divider`，`Quit SnapGlass`（`⌘Q`）。

**行为与接口约束：**

- 不修改 `MenuBarStatusLabel`、`App.swift` 的 `MenuBarExtra`、`UpdaterManager` 或 `CaptureViewModel`。
- 顶部更新按钮与菜单栏更新点共同构成“有更新”显著状态；帮助子菜单内的检查更新不替代它。
- `Audio Recording Source` 只控制音频录制默认来源与当前录音来源；不得暗示影响屏幕录制。
- 子菜单仍使用原生 `Menu` / `Section` / `Button`；不加入自定义面板、计时器或动态宽度。
- 所有菜单项文本仍为本地化键或 `LocalizedStringKey`；不新增英文硬编码。
- `MenuBarTipsSection` 的传入参数与行为不变（仍把 `onboarding.menuTip`、`onboarding.areaShortcutLabel`、`perform`、`replayGuide` 传进去）。

**明确排除：** 不改截图/滚动截图/OCR/录制/保存/权限/更新动作；不改菜单栏标签、图标、更新点、无障碍文案；不改设置页；不新增菜单项功能或依赖。

**验收与必要检查：**

- 静态比对：每个原菜单项（含 `OCR from Clipboard`）都有且仅有一个新位置；所有 `.disabled`、快捷键与条件 `if`/`switch` 保持等价。
- 静态核对：`Audio Recording Source` 只出现在音频来源菜单；`All Displays` 子菜单只包含原两项。
- 运行一次阶段 1 的 `xcodebuild` 命令（仅因 Swift 改动）；不运行本地化脚本、lint 或测试，文案改动随改随同步四语言。
- 不启动 App、不截图、不做 GUI 自动化；菜单实际渲染与子菜单交互记为未验证。

- [x] 常用截图置顶，多显示器进入子菜单，动作与禁用条件不变。
- [x] 录音/录屏独立，音频来源命名准确，条件状态完整。
- [x] `OCR from Clipboard` 与截图架、历史、设置、退出、帮助/权限/更新均原样可达；更新显著状态保留。
- [x] 四语言新增八键（随改动同步）；必要 Debug 编译通过。

**阶段 3 结果（2026-11-30 11:09）：**

- 改动文件（与锁定清单一致，无额外文件）：`MenuBarView.swift`（`All Displays` 原生子菜单；滚动截图块移到截图组之后；录音/录屏区独立成组；截图架第二行原因说明；`Audio Recording Source` / `Default for Next Audio Recording` / `This Audio Recording`；`Help` 子菜单收口“Where is SnapGlass?”、重新显示欢迎引导、屏幕录制权限与检查更新；退出仍在最末）、`MenuBarTipsSection.swift`（只留 `onShowGuide` 与“Show the welcome guide again”，删除轮换提示行）、四语言 `.strings` 各 8 键、`CHANGELOG.md`。
- 保留核对：三项常用截图与所有显示器父/子项仍为 `disabled(isCapturing || isScrollCaptureActive)`；滚动截图三项动作与 `scrollCapturedFrameCount` 条件不变；录制 `switch` 的 `.idle`/`.selectingSource`/`.countdown`/`.starting,.recording`/`.saving` 全部分支、音频与屏幕停止按钮的 `RecordingMenuModel.isEnabled` 条件不变；音频来源仍过滤 `.none`，`This Audio Recording` 段仍只在 `isAudioRecordingActive` 时出现；`OCR from Clipboard`、`.globalKeyboardShortcut(.ocrFromClipboard)`、`.captureArea/.captureWindow/.captureFullscreen/.screenshotShelf`、`⌘⇧H`、`⌘,`、`⌘Q` 与 `NSApplication.shared.terminate(nil)` 均原样；顶部 `Update to %@` 与 `MenuBarStatusLabel` 未改，未加入计时器。
- 截图架原因：`canToggle = isEnabled && hasItems && !isRecordingShelfHidden`，前两项有独立发布状态，因此 `!canToggle` 时按“设置中关闭 → 还没有截图 → 录制期间隐藏”给出确定原因；禁用条件与后台行为不变，入口不隐藏。原生菜单禁用项 tooltip 不可靠，所以原因作为同一菜单项的第二行可见文字；不新增禁用动作，也不伪造第四条原因。
- 轮换提示行按用户裁决删除，帮助子菜单保留重新显示引导；`OnboardingRuntime` 的提示策略与 coach 路径未改。
- 命令与退出码：一次
  `xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug -destination 'platform=macOS' -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/orbit-round2-derived-data -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build`
  → 0，`** BUILD SUCCEEDED **`；`MenuBarView.o` 与 `MenuBarTipsSection.o` 均在 11:08 重新编译。未运行本地化脚本、lint、测试套件、基线、专项评测、截图或独立评审；未启动 App、未提交/推送/安装。
- 只读核对：8 个新键在四语言各出现 1 次；`MenuBarView.swift` 中旧的 `Audio Source`/`Default for Next Recording`/`This Recording` 引用为 0（旧键仍留在 `.strings` 供设置页使用）。
- 工作树：62 → 64 项；新增的两个已修改条目恰为此前干净的 `MenuBarView.swift` 与 `MenuBarTipsSection.swift`；未回滚、未清理。
- 未验证/剩余限制：ControlCenter 远程 scene 中子菜单层级、父项禁用外观、第二行说明在菜单中的高度与截断、VoiceOver 对两行禁用项的播报均未做 GUI 验收；`OnboardingRuntime.menuTip` 与 `areaShortcutLabel` 目前不再被菜单引用（保留在源码中，未超出本阶段范围改动）。

---

## 阶段 4：四语言、构建与收口

**依赖：** 阶段 1–3。
**职责：** 统一审计四语言键与新增文案，确认没有遗漏的旧导航名、英文硬编码或功能缺口；完成最终必要构建与文档收口。本阶段默认不改产品代码。

**锁定记录（2026-11-30 11:10，仅文档收口）：**

- 范围裁决（用户指令）：本阶段只做计划与进度文档收口，不改产品代码、资源、`site/`、`CHANGELOG.md` 或任何既有用户资产；不新增评测、复核、构建、测试、lint、本地化脚本、benchmark、截图/GUI、网络请求或子代理。
- 工作树核对：`git status --porcelain=v1` 为 64 项，与阶段 3 收尾一致；49 项用户资产仍在，未回滚、未清理、未提交。两份本轮文档仍是未跟踪文件，本阶段只在其中追加记录，不新增工作树条目。
- 证据来源：本阶段不产生新证据，只引用阶段 1、2、2b、3 已落盘的只读核对与编译结果；不重新构建，也不重新审计。
- 命令：仅只读 `git status --porcelain=v1` 与文档读写；本阶段未改 Swift，不运行 `xcodebuild`。

**锁定文件清单：**

- `App/SnapGlass/Resources/*.lproj/Localizable.strings` — 仅在审计发现缺键、占位符不一致或仍在引用旧导航名时修正。
- `CHANGELOG.md` — 合并/校对本轮四条阶段条目，确认仍位于 `[Unreleased]`，不改版本号；若既有条目已完整覆盖则不重复追加。
- 本计划与进度文档 — 填写最终验证记录、未验证项与剩余风险。
- 若审计发现必须改 Swift，先在本阶段锁定记录中追加具体文件与原因，再按阶段 1 命令重新编译。

**验收与必要检查：**

- 不单独运行本地化脚本或 lint；四语言键与占位符由实施者在每次文案改动时同步并人工核对（`grep` 只读比对允许）。
- `grep` 静态核对：`PreferencesSection` 不再包含 `.audioRecording` / `.updates` / `.developer`；侧栏 `ForEach(PreferencesSection.allCases)` 实际渲染 8 项；菜单源码不再引用旧 `Audio Source` 文案；新键在四语言中均存在。
- 运行 `git status --porcelain=v1` 与 `git diff --stat`，确认只改动了各阶段锁定文件，既有 49 个变更仍在。
- 最终代码已由阶段 3 编译验证；若本阶段未改 Swift，不重复编译。若改了 Swift，运行一次阶段 1 的 `xcodebuild` 命令。
- 不运行测试套件、基线、专项评测、GUI/截图或独立评审；不提交、不推送、不安装、不发布。

- [x] 四语言键与占位符一致，旧导航名与旧音频来源文案已清除。（依据阶段 1–3 既有只读记录：新增键四语言各 1 次、阶段 1/2b `plutil -lint` OK、阶段 3 旧音频来源引用为 0；本阶段未重跑这些检查，也未运行本地化脚本。）
- [x] 最终必要编译（如有代码改动）通过。（本阶段无代码改动，未重复编译；最终一次改动后编译为阶段 3 退出码 0。）
- [x] 进度文档记录实际命令、原始结果/退出码与未验证项。
- [x] 工作树仅含预期改动，上一轮 49 个变更完整保留。（64 项，与阶段 3 收尾一致；本阶段只改两份已存在的未跟踪文档。）

**阶段 4 结果（2026-11-30 11:10）：**

- 实际完成：仅文档收口——在本计划阶段 4 与进度文档写入最终状态、各阶段改动后构建命令/退出码、未运行项与待人工验收；未修改任何产品代码、资源、`site/`、`CHANGELOG.md` 或其他用户资产。`CHANGELOG.md` 的 `[Unreleased]` 已有覆盖阶段 1、2、2b、3 的四条 `Changed` 条目，本轮不重复追加。
- 四语言与旧文案：按既有记录归档——阶段 1 新增 5 键、阶段 2b 新增 2 键、阶段 3 新增 8 键，均在四语言 `.strings` 中各出现 1 次；阶段 1、2b 的四份 `.strings` `plutil -lint` 均为 OK；阶段 3 静态核对 `MenuBarView.swift` 中旧 `Audio Source` / `Default for Next Recording` / `This Recording` 引用为 0（旧键仍保留供设置页使用）。本阶段未重新执行这些只读检查。
- 构建记录（均为改动后必要 Debug 编译，同一命令：`xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug -destination 'platform=macOS' -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/orbit-round2-derived-data -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build`）：
  - 阶段 1：`xcodegen generate` → 0；随后构建 → 0，`** BUILD SUCCEEDED **`（依赖来自本机 SwiftPM 缓存）。
  - 阶段 2：→ 0，`** BUILD SUCCEEDED **`；8 个改动 Swift 文件实际编译。
  - 阶段 2b：第 1 次 → 65，`** BUILD FAILED **`（SwiftLint `shorthand_operator`，`PreferencesView.swift:386/388`）；改为 `reduce` 后第 2 次 → 0、第 3 次 → 0，均 `** BUILD SUCCEEDED **`。
  - 阶段 3（最新一次改动后编译）：→ 0，`** BUILD SUCCEEDED **`；`MenuBarView.o`、`MenuBarTipsSection.o` 于 11:08 重新编译。
  - 阶段 4 未改 Swift，未重复编译。
- 执行偏差（如实记录）：用户要求“仅改后必要编译”，但已完成的代理在阶段 1、2b、3 额外做了 `git diff --check`、四份 `.strings` 的 `plutil -lint` 与若干 `grep`/静态核对；这些均已在各阶段结果中记录。除这些既有只读检查外，本轮未再执行其他构建、测试、lint、本地化脚本、benchmark 或专项评测；本阶段自身只运行了只读 `git status --porcelain=v1`。
- 未运行：测试套件、基线、专项评测、独立评审、本地化脚本、额外 lint、benchmark、截图/GUI 自动化；未启动或安装 App，未提交、推送、打 tag 或发布。
- 待人工验收：设置窗口在 macOS 13/26、深浅色、降低透明度/提高对比度下的单层材质与扁平卡片观感；侧栏折叠时标题定位与选中态；录制与关于/更新分段页、OCR 语言展开区在窄窗口下的表现；历史页容量滑杆与仪表盘布局；菜单栏在 ControlCenter 远程 scene 中的子菜单层级、父项禁用外观、截图架第二行原因的高度/截断；VoiceOver 对 `.isHeader`、`.isSelected`、`DisclosureGroup` 摘要、容量滑杆与两行禁用菜单项的实际播报；截图/滚动截图/OCR/录制/保存/更新等真实功能回归（本轮未改逻辑，但未做运行时验证）。
- 工作树：仍为 64 项；本阶段只改两份已存在的未跟踪文档，未新增条目，49 项用户资产完整保留。

---

## 阶段门与验证

- 阶段锁定未完成，不得派发实现；阶段完成未更新进度，不得进入下一阶段。
- 每阶段只跑该阶段必要的构建/类型检查；不跑改动前基线，不重复构建未变化代码，不跑测试套件、本地化脚本、lint 或专项评测。
- 若 `xcodegen generate` 触发联网解析依赖，停止并记录阻塞；不下载依赖。
- 任何超出锁定清单的改动先停下，写回计划并重新确认；不“顺手”扩展。
- 本计划不包含 GUI 自动化、视觉验收、签名验收或发行验收。

## 当前状态

本文件只落盘计划与阶段记录，不改产品代码范围以外的内容。**阶段 1–2、阶段 2b、阶段 3 与阶段 4（仅文档收口）均已完成**；最新一次改动后 Debug 编译为阶段 3 的 `** BUILD SUCCEEDED **`（退出码 0），阶段 4 未改代码、未重复编译。图形界面、菜单交互、VoiceOver 与真机表现仍待人工验收。进度与既有变更保护记录见 `2026-11-30-orbit-settings-menu-upgrade-progress.md`。
