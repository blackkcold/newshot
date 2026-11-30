# Orbit 品牌升级实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use `subagent-driven-development` to execute each stage. Each stage is assigned to a subagent; the main agent owns direction and acceptance. Steps use checkbox syntax for tracking.

**Goal:** 将 SnapGlass 的视觉方向升级为 Orbit，同时完整保留 SnapGlass 产品身份与现有技术身份。

**Architecture:** Orbit 只作为默认品牌配色与图形方向；应用内颜色通过语义 token 映射，图标、macOS 界面、网站和 DMG 分阶段更新。只采用品牌包中已确认的 Orbit 方案，不整体移植其跨平台示例或增加可切换主题功能。

**Tech Stack:** SwiftUI / AppKit、XcodeGen、现有 HTML/CSS/SVG/PNG 资源，以及现有 DMG 背景生成脚本。

**Spec:** 已确认的 Orbit 品牌决策；授权品牌包 `NewShot-Brand-Kit-v1.0.zip` 中的 `brand/tokens.json`、`brand/implementation.md`、`brand/copywriting.md` 与 `brand/contrast-audit.csv`。

## Global Constraints

- Orbit 为默认方向；浅色主色 `#5145AE`，深色主色 `#AAA0FF`。颜色须按语义角色使用，不将品牌渐变或主色直接用于长正文。
- 产品名称继续使用 **SnapGlass**。不得直接使用含 “NewShot” 字样的字标、文案或用户可见品牌名称；只使用批准的 Orbit 图形/配色。
- 保留 Bundle ID `com.snapglass.app`、签名身份与 designated requirement、Sparkle feed / 公钥、应用数据路径及现有持久化格式。
- `dev` 长期用于测试开发并保持独立；本轮不将 `dev` 合并到 `main`，本计划范围内也不进行其他分支合并。
- 每阶段开始前，主代理须在本文对应阶段补齐并锁定该阶段的具体文件清单、任务、验收条件与必要检查，再交由 subagent 执行。主代理负责方向管理和阶段验收。
- 不加依赖、不做外部网络访问、不改权限或发布配置；不重复基线、专项评测或独立评审；禁止 GUI 自动化。
- 只运行改动后确有必要的编译/类型检查；不运行全量测试、基准或截图流程。不得提交、推送、合并、重置或发布。

## Review Focus

- 浅/深色模式使用正确的 Orbit 语义值；交互焦点、正文和状态颜色保持可辨识。品牌包中的对比度表是 token 级参考，不等同于对实际界面的完整无障碍审计。
- 成功、警告、错误等语义色不得被 Orbit 主色取代；主色与其前景色须按品牌包规定成对使用。
- 菜单栏标签由 ControlCenter 远程 scene 渲染：保留静态内容、固定尺寸与状态指示契约，不加入计时器或录制状态下的宽度变化。
- 所有用户可见名称继续为 SnapGlass；若改动界面文案，遵守现有四语言本地化约定。
- 不改变 Bundle ID、签名、Sparkle 更新身份/配置或数据路径。

## 阶段计划

### 阶段 1：Orbit 语义色基础

**依赖：** 无。
**预期范围：** 新增 Orbit 自适应语义强调色 token，并仅迁移已确认的导航/选中态；不全局替换系统强调色。

**目标：** 建立浅色 `#5145AE`、深色 `#AAA0FF` 的不透明、随 macOS 外观自适应的 `DS.Semantic.orbitAccent`。只用于有明确品牌/导航/选中语义的视图入口；不改变交互、透明度、材质或状态表达。

**精确修改清单（锁定）：**

- `App/SnapGlass/Sources/DesignSystem/DesignTokens.swift` — 增加 `DS.Semantic.orbitAccent`，基于 `NSColor` 动态外观 provider 映射浅/深色；不触碰 `Palette.selectionStroke`、`handleHoverStroke`、`defaultAnnotationColor` 等画布/标注颜色。
- `App/SnapGlass/Sources/Windows/PreferencesView.swift` — 仅偏好设置侧栏当前 section 的图标、选中底色与指示点。
- `App/SnapGlass/Sources/Library/LibrarySidebar.swift` — 仅资料库侧栏当前 section 的文本、计数与选中底色。
- `App/SnapGlass/Sources/Library/LibraryRows.swift` — 仅条目列表/网格的选择背景与轮廓，以及列表行勾选图标；网格勾选图标叠在任意截图缩略图上，继续使用系统强调色以保留对比度。不改分段编号、缺失状态或其他内容颜色。
- `App/SnapGlass/Sources/Editor/EditorWorkspaceView.swift` — 仅当前编辑器标签的选中底色；未保存状态指示点保持原样。
- `App/SnapGlass/Sources/Editor/ToolPickerView.swift` — 仅 `toolButton` 当前工具的选中填充与轮廓；不改修剪控件、标注颜色或截图选框。
- `CHANGELOG.md` — 在 `[Unreleased] / Changed` 记录本阶段语义强调色变更。
- `Docs/superpowers/plans/2026-11-28-orbit-brand-upgrade.md` — 本阶段锁定清单、验收与状态。
- `Docs/superpowers/plans/2026-11-28-orbit-brand-upgrade-progress.md` — 更正准备期措辞并记录实现与验证。

**明确排除：** 不设置全局 `.tint`，不替换其他 `Color.accentColor` / `NSColor.controlAccentColor`；保留系统控件与焦点颜色、截图选框、标注工具颜色、录制/错误/成功/警告/更新状态；不改阶段 2 图标/菜单栏、阶段 3 关于/外观/欢迎引导等页面、网站、DMG、产品名、签名、更新配置或数据路径。不给界面增加文案，不需改本地化。玻璃材质和 `accessibilityReduceTransparency` 降级不改；token 本身 alpha 为 1，既有选中背景透明度保持不变。

**验收与构建：**

- 静态核对 token 的浅/深色映射、仅清单内选中/导航调用点迁移，以及其他系统/功能语义调用保持原样。
- 本阶段开工时 `SnapGlass.xcodeproj/project.pbxproj` 不存在，已执行 `xcodegen generate`；然后执行：
  `xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug -destination 'platform=macOS' -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/orbit-stage1-derived-data -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build`
- 禁止联网解析依赖；如果缓存依赖不足且构建要求联网，停止并记录阻塞。仅运行上述必要编译和 `git diff --check`；不跑测试套件、基线、专项评测、GUI/截图或独立评审。
- progress 必须记录实际改动、构建命令、原始结果/退出码，以及未执行的检查；编译问题按根因最多尝试三轮。

- [x] 增加浅/深色自适应 `DS.Semantic.orbitAccent`，保持 token 不透明且不改动透明度/材质降级。
- [x] 只迁移本阶段清单中的偏好设置/资料库导航、条目选择、编辑器当前标签与工具选择状态。
- [x] 保留清单外系统强调色、画布/标注颜色与录制、错误、成功、警告、更新等功能语义。
- [x] 执行限定的 SnapGlass Debug 编译与 `git diff --check`，将最终代码对应的命令、结果和退出码记录到 progress。

### 阶段 2：应用图标与菜单栏标识

**依赖：** 阶段 1 验收。
**目标：** 使用品牌包批准的 Orbit 图形更新 SnapGlass 应用图标，并只在菜单栏空闲态显示适配 16pt 的单色 Orbit 模板标识。

**精确修改清单（锁定）：**

- `App/SnapGlass/Resources/AppIcon.svg` — 以品牌包 `assets/logos/02-orbit.svg` 为应用图标源；保留原始 1:1 图形比例与构图，将 SVG 标题元数据改为 SnapGlass，不引入 NewShot 字标或文字。
- `App/SnapGlass/Resources/AppIcon.iconset/` — 重生成现有 10 张 PNG：`icon_16x16.png` (16)、`icon_16x16@2x.png` (32)、`icon_32x32.png` (32)、`icon_32x32@2x.png` (64)、`icon_128x128.png` (128)、`icon_128x128@2x.png` (256)、`icon_256x256.png` (256)、`icon_256x256@2x.png` (512)、`icon_512x512.png` (512)、`icon_512x512@2x.png` (1024)。
- `App/SnapGlass/Resources/AppIcon.icns` — 由上述同一 iconset 使用系统 `iconutil` 重建；`App/SnapGlass/Sources/Info.plist` 中现有 `CFBundleIconFile = AppIcon.icns` 契约保持不变。
- `scripts/generate-app-icons.swift` — 新增无第三方依赖的可复现导出脚本；以 `AppIcon.svg` 为唯一栅格化源，使用 macOS AppKit 导出上述尺寸，再调用 `/usr/bin/iconutil` 生成 `.icns`。运行入口为 `swift scripts/generate-app-icons.swift`。
- `App/SnapGlass/Resources/MenuBarOrbitMark.svg` — 新增独立 24×24 单色模板 SVG，从官方 Orbit 图形提炼粗线取景角框与叠层卡片轮廓，适配菜单栏 16pt 显示；不含品牌文字。
- `project.yml` — 将 `MenuBarOrbitMark.svg` 作为 SnapGlass App 的 bundle resource 声明；不改签名、Bundle ID 或其他资源路径。
- `App/SnapGlass/Sources/MenuBar/MenuBarStatusLabel.swift` — 仅当现有 indicator 为 `.camera` 时加载 Orbit 模板图，模板模式显示并固定为 16×16pt；若资源缺失或无法解码，回退原 `indicator.systemImage`。录制/准备/保存/失败/截图捕获/更新点、无障碍 label/value、28pt 最小宽度、18pt 高度及静态布局保持原样。
- `CHANGELOG.md` — 在 `[Unreleased] / Changed` 追加阶段 2 图标与空闲态菜单栏标识说明，不覆盖阶段 1 条目。
- `Docs/superpowers/plans/2026-11-28-orbit-brand-upgrade.md` — 本阶段精确范围、导出链和验收条件。
- `Docs/superpowers/plans/2026-11-28-orbit-brand-upgrade-progress.md` — 实际改动、命令、原始结果/退出码、局限与剩余风险。

**明确排除：** 不改 `CaptureCore`、状态映射、录制/失败/更新等状态行为、无障碍文案、Info.plist、Bundle ID、签名/Sparkle/数据路径；不新增依赖，不运行测试套件、基线/专项评测，不启动 App、不截图、不做 GUI 自动化或独立评审。

**验收与必要检查：**

- 通过 `swift scripts/generate-app-icons.swift` 从当前 SVG 成功生成全部 iconset PNG 和 `.icns`；用 `sips -g pixelWidth -g pixelHeight` 核对每个 PNG 的目标尺寸，并静态核对 SVG 与 iconset 均为 1:1。
- `project.yml` 明确包含模板资源，`MenuBarStatusLabel` 只在 `.camera` 路径使用模板图且保留缺失资源回退；其余 indicator 与 accessibility / 固定尺寸 / 静态 scene 代码不改变。
- 因 `project.yml` 新增一个资源声明，运行 `xcodegen generate` 更新本地生成工程；不手改 `SnapGlass.xcodeproj`，不联网解析依赖。
- 运行必要的 SnapGlass Debug build：
  `xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug -destination 'platform=macOS' -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/orbit-stage1-derived-data -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build`
- 运行 `git diff --check`；progress 记录实际命令、原始结果与退出码。App 未启动，故菜单栏视觉效果、实时 ControlCenter 渲染和缺失资源运行时回退不做 GUI 验收并明确记为未验证。

- [x] 从批准的 Orbit SVG 可复现地生成 iconset 与 `.icns`，保持尺寸、比例和现有 Info.plist 图标资源契约。
- [x] 仅为空闲 `.camera` 菜单栏状态接入 16pt 单色模板标识与安全回退；其他状态、无障碍及静态布局不变。
- [x] 完成限定的资源静态检查、SnapGlass Debug 编译与 `git diff --check`，将命令、原始结果/退出码及未执行检查记入 progress。

### 阶段 3：macOS 设置、关于与引导界面

**依赖：** 阶段 1、2 验收。
**目标：** 在设置（外观）、关于、欢迎引导、菜单栏提示和相关权限品牌入口中，复用阶段 2 的 Orbit 应用图标与菜单栏标识，并只在品牌/选中语义处使用 `DS.Semantic.orbitAccent`；保留 SnapGlass 名称、原生控件、现有引导流程、权限说明与更新链路。

**精确修改清单（锁定）：**

- `App/SnapGlass/Sources/DesignSystem/AppIdentityMarks.swift` — 新增一个小型复用视图文件，只含两个展示组件：读取运行中 App 的 bundle 图标；读取菜单栏 `MenuBarOrbitMark.svg` 模板图，资源缺失时回退为与 `MenuBarStatusLabel` 空闲态相同的 `camera.viewfinder`。两者均纯展示，不承担状态或业务逻辑。
- `App/SnapGlass/Sources/Windows/AboutPreferencesView.swift` — 仅把关于卡片顶部的 `camera.viewfinder` 身份图标换成 bundle 应用图标，并给 `Website` 主按钮加 Orbit tint；`UpdatesPreferencesView`（更新卡片）保持原样。
- `App/SnapGlass/Sources/Windows/AppearancePreferencesView.swift` — 仅外观选项的图标、选中底色、描边、`Selected` 标签的强调色改为 `DS.Semantic.orbitAccent`；布局、文案、`@AppStorage` 键不变。
- `App/SnapGlass/Sources/Windows/WelcomeView.swift` — 仅引导页脚指示点当前页填充色改为 `DS.Semantic.orbitAccent`；页面切换、退出上报、Dock 开关逻辑不变。
- `App/SnapGlass/Sources/Windows/GuidePages/GuidePages.swift` — 更新第 1 页定位副标题（菜单栏标识已不是相机）；`Try a capture` 主按钮加 Orbit tint，`camera.viewfinder` 作为截图功能符号保留；其他页面与权限说明不变。
- `App/SnapGlass/Sources/Windows/GuidePages/WelcomeGuideGraphics.swift` — 菜单栏示意图的相机图标换成菜单栏 Orbit 标识、强调色改为 Orbit；截图流程图的强调色改为 Orbit；录制示意图及其红色状态符号保持原样。
- `App/SnapGlass/Sources/Windows/MenuBarCoachPanel.swift` — full/compact 两种布局的身份图标换成菜单栏 Orbit 标识、强调色改为 Orbit；更新 location 副标题，使“看哪个图标”与空闲态菜单栏一致；录制/教程文案、尺寸测量、定时关闭与呈现逻辑不变。
- `App/SnapGlass/Sources/Permissions/PermissionGuideView.swift` — 仅把权限卡片顶部的身份图标换成 bundle 应用图标；权限状态机、按钮、文案、窗口尺寸与关闭逻辑不变。
- `App/SnapGlass/Sources/Windows/PreferencesNavigation.swift` — 仅把偏好设置侧栏顶部的 `logoView` 相机图标换成 bundle 应用图标；侧栏导航项、选中态、折叠按钮与布局不变。
- `App/SnapGlass/Resources/en.lproj/Localizable.strings`、`zh-Hans.lproj`、`ja.lproj`、`ko.lproj` — 同步替换两条引用相机图标的键（见下），不新增/删除键，不改占位符。
- `CHANGELOG.md` — 在 `[Unreleased] / Changed` 追加阶段 3 文案与品牌入口说明，不覆盖阶段 1、2 条目。
- `Docs/superpowers/plans/2026-11-28-orbit-brand-upgrade.md` — 本阶段锁定清单与验收。
- `Docs/superpowers/plans/2026-11-28-orbit-brand-upgrade-progress.md` — 实施、命令、原始结果/退出码与未验证项。

**应用标识加载与回退方案（锁定）：**

- App 身份图标：用 `NSApplication.shared.applicationIconImage` 读取运行中 bundle 的 `AppIcon.icns`（阶段 2 产物），不新增资源、不硬解包、不复制图标文件；视图通过 `@MainActor` 的 `body` 访问，`Image(nsImage:)` + `resizable` + `interpolation(.high)`。图标仅作装饰，`accessibilityHidden(true)`，页面标题仍由既有 `SnapGlass` 文本承担。
- 菜单栏标识：`Bundle.main.url(forResource: "MenuBarOrbitMark", withExtension: "svg")` + `NSImage(contentsOf:)`，设置 `isTemplate = true`，用 `@MainActor` 静态属性只加载一次；SwiftUI 以 `.renderingMode(.template)`、原尺寸比例和 Orbit tint 显示。资源缺失或解码失败时回退到 `camera.viewfinder`——即 `RecordingMenuBarIndicator.camera.systemImage`，与 `MenuBarStatusLabel` 实际显示的空闲态符号相同；不使用 `camera.fill`。
- 新增 Swift 文件位于被 `project.yml` 的 `App/SnapGlass/Sources` 通配范围内；因生成工程的源码清单在生成时固化，实施时运行一次 `xcodegen generate`，不手改 `.xcodeproj`，不改 `project.yml`。

**本地化改动（锁定）：**

- `"Look for the camera icon on the right, near the clock."` → `"Look for the SnapGlass icon on the right, near the clock."`（zh-Hans：`请看屏幕右上角、时钟附近的 SnapGlass 图标。`；ja：`画面右上、時計の近くにある SnapGlass のアイコンを探してください。`；ko：`화면 오른쪽 위, 시계 근처의 SnapGlass 아이콘을 찾아보세요.`）
- `"The camera icon in the menu bar opens everything."` → `"The SnapGlass icon in the menu bar opens everything."`（zh-Hans：`菜单栏里的 SnapGlass 图标可以打开所有功能。`；ja：`メニューバーの SnapGlass のアイコンからすべてを開けます。`；ko：`메뉴 막대의 SnapGlass 아이콘에서 모든 기능을 열 수 있습니다.`）
- 文案用位置与产品身份描述菜单栏入口，不绑定图标的具体形状，因此 Orbit 模板图与 `camera.viewfinder` 回退都成立；不把设计方向名 “Orbit” 或 “NewShot” 当作用户可见产品名；不新增界面文案键。
- **验收修正（2026-11-30）：** 初版回退用 `camera.fill`、文案写「层叠窗口图标」，与阶段 2 菜单栏真实的空闲态回退 `camera.viewfinder` 不一致，且资源失效时形状描述会误导。现统一回退符号，并把文案改为不依赖图形形状的「SnapGlass 图标」位置描述；其余阶段 3 范围不变。

**明确排除：**

- 不改 `UpdatesPreferencesView` 的更新状态、Sparkle 配置、按钮或文案；不改任何权限判断/请求/授权逻辑、权限说明与 `Settings` 跳转。
- 不改录制状态、录制示意图、红色录制符号、截图/OCR/滚动截图行为、失败/成功/警告/更新等语义色。
- 不替换表示截图、选区、快捷键、资料库等功能的 SF Symbol（`camera.viewfinder`、`viewfinder` 等）；只替换表示“应用/菜单栏身份”的相机图标。
- 不引入全局 `.tint` 或全局强调色替换；不改玻璃材质、透明度或降低透明度降级；不改无障碍 label/value。
- 不改 SnapGlass 名称、`com.snapglass.app`、签名/DR、Sparkle feed/公钥、数据路径或持久化格式；不新增依赖、资源、网络访问；不跑测试套件、基线/专项评测、GUI/截图或独立评审；不提交/推送/合并。

**验收与必要检查：**

- 关于卡片显示当前 bundle 的应用图标；权限引导卡片顶部显示同一身份图标；欢迎引导菜单栏示意图与菜单栏 coach 显示模板化 Orbit 标识，资源缺失时回退 `camera.viewfinder`，与 `MenuBarStatusLabel` 的空闲态符号一致。
- 外观设置选中态与引导页脚指示点使用 `DS.Semantic.orbitAccent`；系统按钮、焦点环、录制红色与状态色保持原生；浅/深色由动态 token 自适应，token 与既有选中背景透明度不变；装饰性图标均对 VoiceOver 隐藏。
- 四语言中不再有引导/coach 文案称菜单栏图标为相机，或绑定具体图形形状；两条键的键名、行数与占位符保持一致，`bash scripts/check-localization.sh` 通过。
- 运行一次 `xcodegen generate`（新增源码文件），随后运行必要的 SnapGlass Debug 编译：
  `xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug -destination 'platform=macOS' -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/orbit-stage1-derived-data -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build`
- 运行 `git diff --check`；不联网、不跑测试套件/基线/专项评测/GUI。App 不启动，16pt 实际辨识度、coach 在深色/降低透明度下的渲染与运行时资源缺失回退不做 GUI 验收，明确记为未验证；编译失败按根因最多尝试三轮。

- [x] 仅在应用/菜单栏身份入口复用 Orbit 图标与语义色，功能类 SF Symbol、录制状态、权限与更新链路保持原样。
- [x] 两条菜单栏图标文案在四语言中改为准确描述，且键与占位符一致。
- [x] 完成必要的 `xcodegen generate`、SnapGlass Debug 编译、`check-localization.sh` 与 `git diff --check`，并将证据与未验证项记入 progress。

### 阶段 4：官网、favicon 与社交分享图

**依赖：** 阶段 1、2 验收。
**目标：** 让中英文官网、favicon、站点 Open Graph 卡片与仓库社交预览统一使用阶段 2 的 Orbit 图形和克制的 `#5145AE` / `#AAA0FF` 配色，同时保留现有页面内容、主题切换、键盘操作与响应式布局。

**精确修改清单（锁定）：**

- `App/SnapGlass/Resources/AppIcon.svg` — 只读复用，不改动；作为 favicon 图形、站点头尾标识和社交图片的唯一图形源。
- `site/assets/favicon.svg` — 用同一 Orbit 图形重绘 64×64 favicon：浅色瓦片、`#5145AE` 取景角框、白色/`#AAA0FF` 叠层卡片；保留 `role="img"` 与 `aria-label="SnapGlass"`，不含文字或版本号。
- `site/index.html`、`site/en/index.html` — 头尾 `.logo-mark` 的内联旧“太阳”图标改为引用同目录/上级目录的 `favicon.svg`（装饰性 `alt=""`，品牌文字仍为 SnapGlass）；OG/Twitter 图片路径保持 `assets/og.png` / `../assets/og.png`，补充 `og:image:alt` 与 `twitter:image:alt`；不改页面文案、导航、下载链接、主题脚本或交互。
- `site/assets/styles.css` — 将浅色 `--accent` 改为 `#5145AE`、深色改为 `#AAA0FF`，并同步 `--accent-2`、`--accent-soft`、`--accent-contrast` 与背景微光；`.gradient-text` 改为纯色 `var(--accent)`，主按钮改为纯色 `var(--accent)` 并使用可读的 `--accent-contrast`，不把渐变覆盖在正文或截图上；`.logo-mark` 改为显示 favicon 图片；保留绿色/红色等功能语义色、现有布局、动效与 `prefers-reduced-motion`；为链接和按钮补充 `:focus-visible` Orbit 焦点环。
- `site/og.html` — 将 1200×630 社交卡源文件同步为 Orbit 配色与同一图形方向，文案仍为 SnapGlass，保持无版本号；作为设计参考，不新增页面或脚本入口。
- `site/404.html` — 仅将页面内联的浅/深色强调色 token 更新为 `#5145AE` / `#AAA0FF`，保留现有文案、链接、布局与 404 行为。该页无品牌标识，只做配色一致性收口。
- `scripts/generate-social-images.swift` — 新增无第三方依赖的可复现导出脚本；读取 `App/SnapGlass/Resources/AppIcon.svg`，用系统 AppKit/CoreGraphics 绘制同一套排版，分别输出 `site/assets/og.png`（1200×630）与 `Docs/images/social-preview.png`（1280×640）；不联网、不启动浏览器、不引入依赖，运行入口为 `swift scripts/generate-social-images.swift`。
- `site/assets/og.png` — 由上述脚本重生成，保持 1200×630，不含版本号。
- `Docs/images/social-preview.png` — 由上述脚本重生成，保持 1280×640，不含版本号。
- `Docs/RELEASE.md` — 在 Social Preview 段落补充一条可复现生成命令，说明两个文件由同一脚本产生但仍需分别上传/部署；不改发版流程。
- `CHANGELOG.md` — 在 `[Unreleased] / Changed` 追加阶段 4 官网与社交素材说明，不覆盖阶段 1–3 条目。
- `Docs/superpowers/plans/2026-11-28-orbit-brand-upgrade.md` — 本阶段锁定清单、验收与状态。
- `Docs/superpowers/plans/2026-11-28-orbit-brand-upgrade-progress.md` — 实施、命令、原始结果/退出码与未验证项。

**图形与资源复用（锁定）：**

- favicon、头尾标识、OG 卡片和仓库社交预览使用同一套 Orbit 取景角框 + 叠层卡片构图；不复制品牌包里的 NewShot 字标，不使用含 “NewShot” 字样的文件名、文案或元数据。
- 网页不新增远程字体、图片、脚本或 CDN；社交图不嵌入截图、不覆盖现有产品界面截图。
- 社交图统一采用深色中性底 + Orbit 强调色，但正文与标题保持纯色高对比；两个尺寸由同一绘制函数按高度缩放并居中，避免版式漂移。

**浅/深色与无障碍（锁定）：**

- 浅色：`#5145AE` 作为强调色，白字对比度充足；深色：`#AAA0FF` 作为强调色，按钮前景改用深色 `#0B0A14`，链接/小标签使用 `#AAA0FF`；正文继续使用现有 `--text` / `--muted`，状态绿 `#30d158` 与录制红保持不变。
- 不使用渐变裁切文字；品牌渐变只允许出现在图标/装饰图形内部，不覆盖正文、说明文字或产品截图。
- 键盘焦点：所有链接、按钮和主题切换保留可见 `:focus-visible` 轮廓；跳过导航链接继续可用；图标按钮保留 `aria-label` 与 `aria-pressed`。
- 品牌标识为装饰图片时使用空 `alt` 并由相邻 SnapGlass 文本承担名称；社交图在 meta 中提供 `alt` 描述。

**明确排除：**

- 不改任何 Swift 源码、应用图标源文件、菜单栏标识、Info.plist、Bundle ID、签名/Sparkle/数据路径或阶段 1–3 的行为。
- 不改网站现有文案、章节、链接、下载地址、版本号显示、主题切换逻辑、响应式断点或页面结构；除品牌名称与必要无障碍属性外不加新文案。
- 不添加依赖、构建步骤、外部服务或网络请求；不运行浏览器自动化、截图对比、测试套件、基线/专项评测或独立评审；不提交、推送、合并或发布。

**验收与必要检查：**

- `site/assets/favicon.svg`、`site/assets/og.png`、`Docs/images/social-preview.png` 均使用 Orbit 图形/配色且不含 “NewShot” 或版本号；两张 PNG 尺寸分别保持 1200×630 与 1280×640。
- 中英文页面头尾品牌区引用同一 favicon，OG/Twitter 图片路径与尺寸 meta 保持一致；CSS 浅/深色 token 为 `#5145AE` / `#AAA0FF`，主按钮与强调文字在各自背景上可读，焦点轮廓未被移除。
- 运行 `swift scripts/generate-social-images.swift`，记录退出码与生成尺寸；用 `sips -g pixelWidth -g pixelHeight` 核对两张 PNG；用 `file` 核对 PNG 格式；用 Python 解析 SVG/HTML 引用并检查无 “NewShot” 字样。
- 运行 `git diff --check`；不做浏览器渲染、视觉截图、测试套件、基线/专项评测或独立评审。网站浅/深色实际渲染、favicon 在浏览器标签页中的辨识度、社交平台抓取缓存与真实上传结果不做验收，明确记为未验证。

- [x] 将 Orbit 图形与配色用于官网、favicon、Open Graph 社交图和仓库社交预览。
- [x] 保持网站所描述的产品为 SnapGlass；不引入含 NewShot 字样的字标、远程资源或新增构建依赖。
- [x] 验收资源引用、格式与尺寸；只做必要的静态检查，不启动浏览器自动化。

### 阶段 5：DMG 背景

**依赖：** 阶段 1、2 验收。
**预期范围：** 只改 `scripts/generate-dmg-background.swift`；`scripts/dmg-settings.py` 只读核对，确认坐标契约后保持原样。

**目标：** 将现有蓝绿渐变与散点替换为克制的 Orbit 夜色底、靛紫光晕与轨道纹理，保留 SnapGlass 名称、副标题、拖放箭头、安装提示语义，以及与 Finder 图标坐标对齐的全部固定位置。

**布局契约（实施前已核对）：**

- Finder 窗口 800×500pt；背景同为 800×500pt，`scale = 2` 输出 1600×1000px。
- `dmg-settings.py`：`window_rect = ((220, 180), (800, 500))`，`icon_size = 128`，`text_size = 16`，`label_pos = "bottom"`；`icon_locations` 为 `SnapGlass.app: (180, 255)`、`Applications: (620, 255)`，是 Finder 顶左坐标。
- NSGraphicsContext 以左下为原点，因此图标中心在背景坐标 y = 500 − 255 = 245，与现有箭头 y=245 对齐；图标占位约为 x 116–244 / y 181–309 与 x 556–684 / y 181–309。
- 固定位置（不得移动）：标题 `SnapGlass` rect `(160, 408, 480, 52)`；副标题 `Capture clearly. Install simply.` rect `(160, 376, 480, 28)`；箭头 310→490、y=245、5pt 圆头；提示 `Drag SnapGlass to Applications` rect `(240, 116, 320, 28)`。
- 新增纹理（轨道弧线、取景角标）只允许出现在 y ≥ 366 的标题区；顶部光晕底缘不低于 y = 310（图标顶边 309，边缘 alpha 为 0）。全部装饰不得进入图标占位、Finder 文件名标签区（约 y 145–181）或提示文字区（y 116–144）。

**精确修改清单（锁定）：**

- `scripts/generate-dmg-background.swift`：
  - 底色改为 `#08080A → #141128 → #1E1840` 三停渐变，保持 `angle 18`，替换原蓝绿渐变。
  - 删除原 120×120 散点；改为顶部中心低透明径向光晕：中心 `(400, 520)`、半径 210pt，`#7263CD` 30% → `#5145AE` 12%（55% 处）→ 透明；底缘 y=310，不触及图标区。
  - 增加三条同心椭圆轨道纹理：720×260、600×210、480×160，中心 `(400, 500)`，1pt `#AAA0FF` 描边，alpha 分别为 0.05 / 0.07 / 0.09；仅作背景纹理，不承载语义。
  - 增加围绕标题块的四个 16pt 圆角 L 形取景角标，外接矩形 `(148, 366, 504, 104)`，1.5pt `#AAA0FF` alpha 0.18，呼应 Orbit 应用图标的取景框；不进入图标区。
  - 箭头几何完全不变，描边色改为 `#C9C4FF`、alpha 0.90，保证在深底与真实图标之间清晰可见。
  - 标题、副标题与提示文案的内容、字体、字号、矩形与文字颜色保持不变（白 / 白 72% / 白 78%）；仅背景与箭头配色变化。
- `scripts/dmg-settings.py` — 只读：不修改窗口尺寸、图标坐标、`icon_size`、`Applications` symlink、格式、卷标或其它打包参数。
- `CHANGELOG.md` — 在 `[Unreleased] / Changed` 追加阶段 5 条目。
- `Docs/superpowers/plans/2026-11-28-orbit-brand-upgrade.md` — 本阶段锁定清单、验收与状态。
- `Docs/superpowers/plans/2026-11-28-orbit-brand-upgrade-progress.md` — 记录实施、原始命令/退出码与未验证项。

**明确排除：**

- 不打包、签名、挂载或安装 DMG；不改 `scripts/package-dmg.sh`、发布配置、版本号、签名身份、Bundle ID、安装路径、Sparkle feed / 公钥或升级身份。
- 不新增浅/深色自适应背景变体或图片资源，不引入第三方库、网络请求或新字体；背景仍为固定深色画布。
- 不启动 Finder 或任何 GUI，不运行测试套件、基线、专项评测、独立评审；不提交、推送、合并。

**验收与必要检查：**

- 静态核对：五个固定位置（标题、副标题、箭头、提示、图标中心）在 diff 中未改动；轨道弧线与角标全部位于 y ≥ 366，光晕底缘 y = 310 且边缘透明；`scripts/dmg-settings.py` 无 diff。
- `xcrun swiftc -typecheck scripts/generate-dmg-background.swift` — 退出码 0。
- `xcrun swift scripts/generate-dmg-background.swift <临时 PNG>` — 退出码 0；`sips -g pixelWidth -g pixelHeight` 为 1600×1000；`file` 为 PNG。
- 用系统 AppKit 读取生成的 PNG 采样：图标区（含 8pt padding）相对亮度最大值低于 0.06，确保真实 App/Applications 图标与系统文件名标签可辨；箭头所在中段存在 `#C9C4FF` 像素；标题、提示区无装饰亮块进入。
- 静态对比度计算：白色标题、白 72% 副标题、白 78% 提示对最深/最亮底色及光晕峰值合成色的对比度 ≥ 4.5:1（提示为 15pt semibold），标题 ≥ 7:1。
- `git diff --check` — 退出码 0；未运行的 GUI/打包/测试检查在 progress 中明确标记为未运行。

- [x] 将 Orbit 配色与图形应用到 DMG 背景，保留 SnapGlass 名称、Applications 拖放关系与现有安装提示语义。
- [x] 不实际打包、签名或发布 DMG；不改发布配置与版本号。
- [x] 如修改 Swift 生成脚本，只做必要的编译/类型检查；验收脚本输出契约和资源路径。

## 阶段门与验证

- 阶段开始前锁定该阶段的任务、精确文件范围、验收点及必要检查；未锁定不得派发实现。
- 每阶段由一个 subagent 实施；主代理检查其范围与验收条件后再决定是否进入下一阶段。超出阶段范围时先停止并重新确认，不顺带扩展。
- 若需要编译 App，而 `SnapGlass.xcodeproj/project.pbxproj` 仍不存在，先运行仓库规定的 `xcodegen generate`；随后只在改动 Swift 的阶段运行必要的 `SnapGlass` Debug 编译检查。若解析依赖将触发网络访问则停止，不下载依赖。
- 资源阶段只验证改动资源的格式、尺寸和引用；使用 `git diff --check` 做文档/补丁空白检查。没有运行的检查必须标记为未运行。
- 本计划不包含 GUI 自动化、全量测试、基线/专项评测、独立评审、签名验收或发行验收。

## 当前状态

本文件锁定各阶段方向与约束；阶段 1–5 已按各自锁定清单完成。阶段 1–3 的必要 SnapGlass Debug 编译、本地化检查与 `git diff --check` 均通过；阶段 4 的网站/社交图已完成静态引用、尺寸与格式检查，未做浏览器或 GUI 验收；阶段 5 的 DMG 背景生成脚本已完成类型检查、实际生成与像素采样，未打包、签名或挂载 DMG。
