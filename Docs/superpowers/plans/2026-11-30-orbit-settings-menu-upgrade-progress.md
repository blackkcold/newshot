# Orbit 第二轮：设置与菜单栏收口进度

最后更新：2026-11-30

## 当前状态

- 计划已落盘：[`2026-11-30-orbit-settings-menu-upgrade.md`](./2026-11-30-orbit-settings-menu-upgrade.md)。
- 阶段 1–2 已完成：设置收敛为 8 个导航目标，录制/关于与更新使用分段控件，高级选项进入通用页末尾；设置窗口收口为单行页头、单层材质、扁平系统卡片与克制的 Orbit 选中态，关于页版本去重；两次 Debug 编译均通过。
- 阶段 2b（用户追加确认）已完成：截图页语义排序与拆卡、OCR 前置引擎/优先级并按需展开语言、录制两子页统一命名与去重、历史页去卡中卡并把容量并入总览；关于页沿用阶段 2 结果。必要 Debug 编译通过（退出码 0）。
- 阶段 3 已完成（2026-11-30 11:09）：菜单改为常用截图置顶 + `All Displays` 子菜单 + 独立录音/录屏 + 截图架/文字识别/历史/设置/退出 + `Help` 子菜单；音频来源改名为录音专用并区分默认/本次；截图架不可用时在同一项内说明真实原因；必要 Debug 编译通过（退出码 0）。
- 阶段 4 已完成（2026-11-30 11:10，仅文档收口）：未改产品代码、资源、`site/` 或 `CHANGELOG.md`；只在本计划与进度文档记录最终状态、各阶段构建命令/退出码、未运行项与待人工验收。`CHANGELOG.md` 的 `[Unreleased]` 已有覆盖四阶段改动的条目，未重复追加。
- 最新一次改动后 Debug 编译为阶段 3 的 `** BUILD SUCCEEDED **`（退出码 0）；阶段 4 无代码改动，未重复编译。本轮仅做到必要编译，图形界面、菜单交互、VoiceOver 与真机表现均未验证。
- 未改签名、权限、更新链、依赖、持久化格式或数据路径；未提交、未推送、未安装。
- 当前分支：`feature/orbit-brand-upgrade`；HEAD：`eac8c0a`。
- 工作树在本轮开始时已有 **49** 个未提交变更：43 个已修改 + 6 个未跟踪。它们属于上一轮 Orbit 升级及用户现有工作，**不得回滚、清理、覆盖或格式化**。

## 开工前基线快照（2026-11-30）

`git status --porcelain=v1` 在本轮开始前为 49 项，分组如下（以命令实时结果为准）：

| 分组 | 数量 | 说明 |
|---|---:|---|
| 应用图标资源 | 12 | `AppIcon.icns`、`AppIcon.iconset/` 10 张 PNG、`AppIcon.svg` |
| 四语言文案 | 4 | `en` / `zh-Hans` / `ja` / `ko` 的 `Localizable.strings` |
| 设置/资料库/编辑器 Swift | 7 | `DesignTokens`、`EditorWorkspaceView`、`ToolPickerView`、`LibraryRows`、`LibrarySidebar`、`MenuBarStatusLabel`、`PermissionGuideView` |
| 设置与引导 Swift | 8 | `About`、`Appearance`、`GuidePages`、`WelcomeGuideGraphics`、`MenuBarCoachPanel`、`PreferencesNavigation`、`PreferencesView`、`WelcomeView` |
| 文档/工程/站点 | 12 | `CHANGELOG`、`Docs/RELEASE`、社交预览 PNG、`project.yml`、DMG 脚本、7 个 `site/` 文件 |
| 未跟踪新文件 | 6 | `MenuBarOrbitMark.svg`、`AppIdentityMarks.swift`、上一轮计划与进度、两个生成脚本 |

保护规则：

- 每阶段开工与收尾都记录 `git status --porcelain=v1 | wc -l`；只允许该阶段锁定文件新增变化。
- 禁止 `git stash`、`git checkout -- .`、`git reset --hard`、`git clean`、批量 `swift-format format -i` 或任何回滚/覆盖操作。
- 禁止提交、推送、合并、打 tag、安装或启动 App。
- 不触碰运行中的 App、其容器、历史数据或录制文件。

## 已确认决策

完整锁定见计划“已确认决策”。摘要：

- 菜单保留原生 `MenuBarExtra`；常用三项截图置顶，多显示器进子菜单；录音/录屏独立；音频来源准确命名；截图架/历史/设置/退出保留；帮助/权限/更新收口且保留更新显著状态。
- 设置固定 8 个导航目标：通用、外观、截图、录制（音频 + 屏幕）、文字识别、快捷键、历史记录、关于与更新；高级选项进入通用页且可发现。
- 去掉页面冗余标题、玻璃叠层与逐字重复说明；Orbit 语义色克制统一。
- 保持 macOS 13+、深浅色、降低透明度、窗口路由、即时生效、原有 `@AppStorage` keys、四语言、权限、安全确认与更新逻辑。
- 不改变功能行为，不以裁剪或隐藏功能达到简洁。

## 阶段进度

| 阶段 | 内容 | 状态 | 备注 |
|---|---|---|---|
| 1 | 设置导航、合并页与高级选项 | 完成 | 8 目标；录制/关于分段；高级卡片；Debug 编译通过 |
| 2 | 设置页面视觉与文案收口 | 完成 | 单行标题、单层材质、扁平卡片、Orbit 克制、关于页版本去重；Debug 编译通过（退出码 0） |
| 2b | 页面内容语义收口（用户追加确认） | 完成 | 截图分组/拆卡、OCR 按需展开、录制去重、历史去卡中卡；Debug 编译通过（退出码 0） |
| 3 | 菜单栏结构与命名收口 | 完成 | 原生 `All Displays` 子菜单、独立录音/录屏、`OCR from Clipboard` 保留、帮助收口、截图架原因说明；Debug 编译通过（退出码 0） |
| 4 | 四语言、构建与收口 | 完成（仅文档） | 未改代码；四语言/旧文案沿用阶段 1–3 记录；最新编译为阶段 3 退出码 0；未验证项已列明 |

## 每阶段执行模板

### 开工锁定

1. 运行 `git status --porcelain=v1` 与 `git diff --stat`，确认上一轮 49 个基线变更仍在；新增差异只来自已完成的阶段与本阶段锁定。
2. 读取计划中本阶段的锁定文件，核对真实符号与调用点。
3. 在计划本阶段末尾追加“锁定记录（日期时间）”：文件、符号、任务、命令。
4. 将本表对应阶段改为 `进行中`，记录锁定结论。

### 完成记录

必须记录：

- 实际改动文件与关键符号；
- 运行过的命令、原始关键输出与退出码；
- 未执行的检查及原因；
- 与锁定清单的差异（应为空）；
- 剩余风险/未验证项；
- `git status` 变化是否仅限锁定文件。

## 验证记录

### 本轮计划落盘（2026-11-30）

- 新增：计划与进度两份文档；产品代码未改。工作树由 49 项变为 51 项，新增两项均为 `Docs/superpowers/plans/` 下的未跟踪文档。
- `git diff --check` — 退出码 0，无空白错误。
- `git diff --no-index --check /dev/null Docs/superpowers/plans/2026-11-30-orbit-settings-menu-upgrade.md` — 无空白诊断；退出码 1 是未跟踪文件与 `/dev/null` 存在内容差异的预期状态。
- `git diff --no-index --check /dev/null Docs/superpowers/plans/2026-11-30-orbit-settings-menu-upgrade-progress.md` — 同上，无空白诊断。
- 未运行构建、测试、基线、专项评测、GUI 或独立评审；未提交/推送/安装。

### 阶段 1

状态：完成（2026-11-30 10:54）。锁定结论见计划阶段 1 的“锁定记录”。

- 开工锁定：`git status --porcelain=v1` = 51 项（43 M + 8 ??），49 项用户资产完整；新增两项为本轮计划/进度文档。
- 计划修正并锁定：① 阶段 1 保留页头，阶段 2 才收敛为单行标题（侧栏折叠时仍可定位）；② 阶段 3 显式保留 `OCR from Clipboard`；③ 各阶段只保留必要 Debug 编译，去掉独立本地化脚本/lint/专项评测，文案改动随改随同步四语言。
- 改动：`PreferencesNavigation.swift`（8 case）、`PreferencesView.swift`（8 目标 + 通用页 `AdvancedPreferencesCards()`，保留页头）、`PreferencesRouter.swift`（`aboutSegment`）、`DeveloperPreferencesView.swift`（`AdvancedPreferencesCards`）、新增 `RecordingPreferencesPage.swift`、新增 `AboutAndUpdatesPreferencesPage.swift`、四语言 `Localizable.strings` 各 5 键、`CHANGELOG.md`。
- 行为保持：`RecordingPreferencesView` / `AudioRecordingPreferencesView` / `AboutPreferencesView` / `UpdatesPreferencesView` 未改动；两个子页仍自带 `ScrollView`、原绑定、原更新逻辑；`@AppStorage` 键与窗口路由、`presentAbout/presentUpdates` 深链接结果不变（改为落到 `.aboutAndUpdates` 的对应分段）。
- 命令与退出码：
  - `xcodegen generate` → 0（重写被忽略的 `SnapGlass.xcodeproj`）。
  - `xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug -destination 'platform=macOS' -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/orbit-round2-derived-data -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build` → 0，`** BUILD SUCCEEDED **`；依赖来自本机 SwiftPM 缓存（KeyboardShortcuts / Sparkle 已在缓存），无额外网络解析。
- 未执行：测试套件、本地化脚本、lint（构建内的 SwiftLint 脚本阶段由工程自身触发）、基线、专项评测、GUI/截图、独立评审；未提交/推送/安装。
- 额外完整性检查：四份 `.strings` 的 `plutil -lint` 均 OK（退出码 0，仅验证表可解析，未运行项目本地化脚本）；5 个新键在四语言中各出现 1 次。
- 工作树：51 → 55 项，新增仅为 2 个新 Swift 文件与本次真正改动的 2 个既有 Swift 文件；没有回滚或清理任何既有变更。
- 剩余未验证：分段控件在真实窗口与折叠侧栏下的观感、子页滚动手感；两页标题暂时在侧栏与页头各出现一次，阶段 2 收口。

### 阶段 2

状态：完成（2026-11-30 10:59）。锁定结论见计划阶段 2 的“锁定记录”。

- 开工锁定：`git status --porcelain=v1` = 55 项，HEAD `eac8c0a`；49 项用户资产完整。按本轮指令修正计划：侧栏删除 6pt 圆点；保留 `Default for Next Recording` 可见 caption（唯一可见的作用范围说明，不视为同屏重复）；新增 `AboutPreferencesView.swift` 用于版本去重。
- 改动：`PreferencesView.swift`（根视图单层材质 + 降低透明度系统实色；侧栏透明 + 右侧分隔线；选中态 Orbit 底色/字重/图标 + `.isSelected`；快捷键与 Pin 图标中性色；注入扁平表面环境值）、`PreferencesLayout.swift`（`usesFlatPreferencesSurfaces` 环境键 + `flatPreferencesSurface` 实色表面 + 标题图标中性色）、`PreferencesNavigation.swift`（单行页头 + `.isHeader`；删除 `subtitle` 与页头重复 Divider；侧栏残留色统一 Orbit）、`AboutPreferencesView.swift`（版本只在 Version 卡出现一次）、`AudioRecordingPreferencesView.swift`（键盘图标中性色）、`HistoryStorageDashboard.swift`（扁平表面 + 标题图标中性色）、`TriValueControl.swift`（扁平表面 + Orbit 选中预设）、`CHANGELOG.md`。
- 玻璃收敛：设置窗口内只剩根视图一层 `.ultraThinMaterial`；卡片、侧栏、页头、历史仪表盘与三值控件均无 `glassEffect`/嵌套材质。降低透明度时根背景与侧栏选中分别回退到 `windowBackgroundColor`、`unemphasizedSelectedContentBackgroundColor` 系统实色；卡片本身始终为 `controlBackgroundColor` 实色。
- 作用域：`usesFlatPreferencesSurfaces` 默认 `false`，仅 `PreferencesView` 设为 `true`；`RecordingsWindow` 的 `RecordingExportView` 未设置，保持原玻璃卡片。`HistoryStorageDashboard`、`TriValueControl` 仅被设置历史页引用。
- 行为保持：未改任何 `@AppStorage` 键、控件、窗口路由、权限、更新、录制状态；`.help` / `.accessibilityHint` 数量未减少；未新增文案键，因此四语言无需新增；`PreferencesSection.subtitle` 的旧键保留在 `.strings` 中但不再引用。
- 命令与退出码：一次 `xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug -destination 'platform=macOS' -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/orbit-round2-derived-data -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build` → 0，`** BUILD SUCCEEDED **`；8 个改动 Swift 文件均实际编译，无新增 warning。未运行本地化脚本、lint、基线、专项评测、测试套件、截图或独立评审；未启动 App、未提交/推送/安装。
- 工作树：55 → 59 项，新增恰好为 `PreferencesLayout.swift`、`AudioRecordingPreferencesView.swift`、`HistoryStorageDashboard.swift`、`TriValueControl.swift` 4 个此前干净的设置文件；其余改动文件本就在用户未提交资产中。未回滚、未清理。
- 剩余未验证：真实窗口中单层材质与扁平卡片在 macOS 13 / 26、深浅色、降低透明度与提高对比度下的观感；折叠侧栏时标题定位与选中态；VoiceOver 对 `.isHeader` / `.isSelected` 的实际播报；分段页与滚动区域的实际手感。

### 阶段 2b

状态：完成（2026-11-30 11:04）。锁定结论见计划阶段 2b 的“锁定记录”。

- 开工锁定：`git status --porcelain=v1` = 59 项，HEAD `eac8c0a`；阶段 2 收尾的 59 项完整保留。只允许改动计划阶段 2b 列出的 7 个 Swift、四语言 `.strings`、`CHANGELOG.md` 与两份文档。
- 改动：`CapturePreferencesView.swift`（后行为→截图架→图像→保存文件→分享外观→所有显示器；拆出 `savedFileCard`）、`PreferencesView.swift`（OCR 引擎/优先级前置、可展开语言与始终可见的名称摘要/原因说明）、`RecordingPreferencesView.swift` 与 `AudioRecordingPreferencesView.swift`（首卡统一为 `Source & Quality`；作用范围 caption 紧随来源 picker；删除同屏重复的存储用途句）、`HistoryPreferencesView.swift`（删除独立容量卡并把容量并入总览；控件间加分隔线）、`HistoryStorageDashboard.swift`（常驻容量滑杆、移除重复环形图下标、补无障碍标签）、`TriValueControl.swift`（去掉自带表面）、四语言各新增 `Saved file` 与 `Source & Quality`、`CHANGELOG.md`。
- 保留核对：截图 23 个 `@AppStorage`、录屏 14 个、录音 6 个、历史 7 个；历史 3 个 `.alert` 与 3 处三值控件输入完整；`Default for Next Recording` 在两个录制子页各保留可见 caption + `.accessibilityHint` 两通道；关于页未改，版本仍只在 `Version` 卡出现一次，`Build` 与版权保留。
- 命令与退出码（同一 `xcodebuild … Debug … -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build`，DerivedData 为既有临时目录，不联网）：
  1. 第 1 次 → 65，`** BUILD FAILED **`；新增摘要代码用 `summary = summary + …` 触发 SwiftLint `shorthand_operator`（`PreferencesView.swift:386/388`），改为 `reduce`。
  2. 第 2 次 → 0，`** BUILD SUCCEEDED **`。
  3. 第 3 次 → 0，`** BUILD SUCCEEDED **`；仅因把录制首卡标题从与分段控件逐字重复的 `Screen Recording`/`Audio Recording` 改为共用 `Source & Quality` 并同步四语言，再确认一次。
- 附加只读检查：四份 `.strings` 的 `plutil -lint` 均 OK；`git diff --check` 退出码 0；`grep` 确认新增两键在四语言各 1 次，重复存储句已无源码引用。
- 未执行：测试套件、基线、专项评测、独立评审、本地化脚本、额外 lint、截图/GUI；未启动 App、未提交/推送/安装。
- 工作树：59 → 62 项；新增的 3 个已修改条目恰为此前干净的 `CapturePreferencesView.swift`、`RecordingPreferencesView.swift`、`HistoryPreferencesView.swift`；其余改动文件本就在用户未提交资产中。未回滚、未清理。
- 剩余未验证：OCR 折叠区在窄窗口中的摘要换行与手感、历史仪表盘并入容量后的纵向长度、录制两子页首卡的视觉层级、VoiceOver 对 `DisclosureGroup` 摘要和容量滑杆的实际播报；均未做真实窗口或 GUI 验收。

### 阶段 3

状态：完成（2026-11-30 11:09）。锁定结论与逐项动作映射见计划阶段 3 的“锁定记录”。

- 开工锁定：`git status --porcelain=v1` = 62 项，HEAD `eac8c0a`；阶段 2b 收尾的 62 项完整保留。只允许改动 `MenuBarView.swift`、`MenuBarTipsSection.swift`、四语言 `.strings`、`CHANGELOG.md` 与两份文档。
- 改动：`MenuBarView.swift`（`All Displays` 子菜单、滚动截图块移位、录制区独立、截图架原因行、录音来源重命名、`Help` 子菜单收口、退出置末）、`MenuBarTipsSection.swift`（只留重新显示引导行）、四语言各 8 键、`CHANGELOG.md`。
- 结构：更新提醒 → `Capturing…` → 区域/窗口/全屏 → `All Displays`（两项）→ 滚动截图条件块 → 分隔 → 开始录音/开始录屏 → `Audio Recording Source` → 分隔 → 截图架（不可用时第二行原因）→ `OCR from Clipboard` → 分隔 → 历史/设置 → 分隔 → `Help`（Where is SnapGlass?、重新显示欢迎引导、权限、检查更新）→ 分隔 → 退出。
- 行为保持：全部动作、`.disabled` 条件、`.globalKeyboardShortcut`（区域/窗口/全屏/截图架/文字识别/录屏）、`⌘⇧H`、`⌘,`、`⌘Q`、录制状态 `switch`、滚动截图三项条件、音频来源 `.none` 过滤与本次录音段条件、`updater.state.isChecking`、`NSApplication.shared.terminate` 均未改；`MenuBarStatusLabel` 与顶部更新按钮未动，未加入计时器。
- 截图架原因：`canToggle = isEnabled && hasItems && !isRecordingShelfHidden`，按“设置中关闭 / 还没有截图 / 录制期间隐藏”给出确定原因；禁用条件与后台行为不变，入口不隐藏；因原生禁用项 tooltip 不可靠，原因写成同一菜单项的第二行可见文字。
- 轮换提示：按用户裁决删除与动作重名且不可点的提示行，不塞进帮助；`MenuBarTipsSection` 只保留 `replayGuide` 常驻行，引导功能保留。
- 命令与退出码：一次 `xcodebuild … Debug … -derivedDataPath /private/var/…/orbit-round2-derived-data -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build` → 0，`** BUILD SUCCEEDED **`；`MenuBarView.o` 与 `MenuBarTipsSection.o` 于 11:08 重新编译。
- 只读核对：8 个新键在四语言各 1 次；`MenuBarView` 中旧 `Audio Source`/`Default for Next Recording`/`This Recording` 引用为 0；旧键保留在 `.strings` 供设置页使用。
- 未执行：测试套件、本地化脚本、lint、基线、专项评测、独立评审、截图/GUI；未启动 App、未提交/推送/安装。
- 工作树：62 → 64 项；新增的两个已修改条目恰为此前干净的 `MenuBarView.swift` 与 `MenuBarTipsSection.swift`；未回滚、未清理。
- 剩余未验证：ControlCenter 远程 scene 中子菜单层级与父项禁用外观、第二行说明的菜单高度/截断、VoiceOver 对两行禁用项的播报；`OnboardingRuntime.menuTip` 与 `areaShortcutLabel` 目前不再被菜单引用，保留在源码中（超出本阶段锁定范围，未删改）。

### 阶段 4

状态：完成（2026-11-30 11:10，仅文档收口）。锁定结论见计划阶段 4 的“锁定记录”。

- 范围：只改计划与进度两份已存在的未跟踪文档；未改产品代码、资源、`site/`、`CHANGELOG.md` 或任何用户资产，未派发子代理，未联网。`CHANGELOG.md` 的 `[Unreleased]` 已有阶段 1–3 的四条覆盖条目，本轮不重复修改。
- 实际完成：写入阶段 4 的真实完成项、各阶段改动后构建命令/退出码、未运行检查与待人工验收清单；未把既有只读检查说成“零额外检查”。
- 四语言/旧文案证据（引用，不重跑）：阶段 1 新增 5 键、阶段 2b 新增 2 键、阶段 3 新增 8 键，均四语言各 1 次；阶段 1、2b 的 `plutil -lint` 均 OK；阶段 3 旧 `Audio Source` / `Default for Next Recording` / `This Recording` 在 `MenuBarView.swift` 中引用为 0。
- 构建状态（同一 `xcodebuild … Debug … -derivedDataPath …/orbit-round2-derived-data -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build`）：
  - 阶段 1：`xcodegen generate` → 0；构建 → 0，`** BUILD SUCCEEDED **`。
  - 阶段 2：→ 0，`** BUILD SUCCEEDED **`。
  - 阶段 2b：第 1 次 → 65，`** BUILD FAILED **`（`shorthand_operator`）；修复后第 2 次 → 0、第 3 次 → 0，均 `** BUILD SUCCEEDED **`。
  - 阶段 3（最新一次代码改动后）：→ 0，`** BUILD SUCCEEDED **`。
  - 阶段 4：无 Swift 改动，未重复编译。
- 执行偏差（如实记录）：用户要求仅做改动后必要编译；已完成的代理在阶段 1、2b、3 额外执行了 `git diff --check`、四份 `.strings` 的 `plutil -lint` 与 `grep`/静态核对，均已写入各阶段记录。除此以外本轮未跑其他构建、测试、lint、本地化脚本、benchmark、专项评测或独立评审；本阶段自身只运行了只读 `git status --porcelain=v1`。
- 未执行：测试套件、基线、专项评测、独立评审、本地化脚本、额外 lint、benchmark、截图/GUI；未启动或安装 App，未提交、推送、打 tag 或发布。
- 待人工验收：设置窗口在 macOS 13/26、深浅色、降低透明度/提高对比度下的材质与卡片观感；侧栏折叠时标题定位与选中态；录制/关于与更新分段页与 OCR 展开区在窄窗口下的表现；历史页容量区与仪表盘布局；菜单栏子菜单层级、父项禁用外观、截图架原因行高度/截断；VoiceOver 对页头、选中态、展开区、容量滑杆与两行禁用菜单项的播报；截图/滚动截图/OCR/录制/保存/更新的运行时回归。
- 工作树：仍为 64 项；本阶段只改两份已存在的未跟踪文档，未新增条目；49 项用户资产完整保留，未回滚、未清理。

## 风险与未验证项（计划阶段）

- 菜单栏实际由 ControlCenter 远程 scene 渲染；子菜单层级、提示区在深浅色/降低透明度下的呈现未通过 GUI 验证。
- 去掉玻璃叠层后的卡片层次、选中态在 macOS 13 与 macOS 26 上的观感未做视觉验收。
- “录制”页与“关于与更新”页的内部段落是否在窄窗口下仍清晰，未做实际窗口验收。
- 四语言新增导航名/菜单名的措辞由实施者按现有术语表复核；四语言锁定值已写入计划，改动时同步四语言并人工核对键名与占位符，不单独运行本地化脚本。
- 本计划没有承诺自动重新安装或自动升级；更新仍走现有 Sparkle 流程。
