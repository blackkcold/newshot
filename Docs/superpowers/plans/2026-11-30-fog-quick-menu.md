# SnapGlass 深雾快捷菜单实施计划

> **For agentic workers:** 按本计划逐阶段执行。步骤使用 `- [ ]` 勾选。
> **每个阶段开始前，先把该阶段的「Execution Sheet」写入本文件并锁定接口；实现完成后只更新本文件的进度表与证据，
> 不新建阶段完成报告。本轮不运行测试、不跑基线、不做专项评测、不做独立复核。**

**Goal:** 用一个可配置的全局快捷键，在鼠标附近显示无环、无扇区线的深雾径向快捷菜单，
以 4–8 个无框图标复用现有八项动作，并在执行动作前安全关闭、绝不入镜。

**Architecture:** 纯模型/几何/配置/视觉 token 放在 `Packages/SharedKit/Sources/FogMenu`；
SwiftUI 视图、`NSPanel`、控制器和 DEBUG 预览放在 `App/SnapGlass/Sources/FogMenu`；
`CaptureViewModel` 只做可用性快照与动作分发。控制器依赖 `FogMenuActionDispatching` 协议。

**Tech Stack:** Swift 6、macOS 13+、SwiftUI、AppKit（`NSPanel`、`NSVisualEffectView`）、
`KeyboardShortcuts` 2.4.0、XcodeGen。

**Spec:** `Docs/superpowers/specs/2026-11-30-fog-quick-menu-design.md`（执行时必须同时读规格与本计划）

---

## Global Constraints

- **不提交、不推送、不打 tag、不建 PR。** 所有改动留在工作树，由主代理最终静态复核。
- **本轮的验证边界只有两条：改动后的必要编译/类型检查，以及主代理一次静态复核。**
  不运行 `swift test`、`xcodebuild test`、渲染测试、控制器测试、基线、专项性能评测、
  任何 `swiftlint`、`check-localization.sh`、`check-swift-format.sh`、`scripts/test.sh`。
- **不派遣子代理做独立评审。** 主代理只读 diff，不做第二次实现评审。
- **真实 GUI、多屏、性能、VoiceOver 由用户未来人工验证；代理本轮不代做，也不声称已验证。**
- 不新增第三方依赖；不改 `Package.swift` 的产品列表；不新建 package target；不新增 Xcode scheme；
  不改 `.github/workflows/*`；不改 `.xcodeproj`（只由 `xcodegen generate` 生成）。
- 不新增 TCC 权限，不改 `Info.plist` 的 UsageDescription，不使用辅助功能/输入监控/屏幕取帧。
- 界面文案必须同时补 `en` / `zh-Hans` / `ja` / `ko` 四个 `.lproj`，键与占位符一致；
  本轮只做静态核对，不运行本地化脚本。
- 视图树内用字符串字面量（`LocalizedStringKey`）；视图外（面板、VO、AppKit）用 `AppLocalization.string`。
- 所有 `public` API 写 DocC；不用 `!`/`try!`/隐式解包；命名遵循 `Docs/AGENTS.md`。
- 唯一进度记录：本文件。禁止新建 `*-completion.md`、`*-report.md`、`phase-N-done.md` 之类的重复记录。
- 每阶段开始前写 Execution Sheet；若实现中发现接口必须变，先改本文件的「Interface Decisions」与该阶段 Sheet，再改代码。
- **编译通过不等于功能通过。** 任何“未运行”的项必须在 Evidence 与风险表里如实写 `not-run`，不得写成“通过”。

---

## Review Focus（主代理静态复核的五个高风险点，不写测试）

以下是规格隐含、最容易在实现里写错的地方。主代理只读代码检查；本轮不写/不跑测试：

1. **关闭顺序**：`FogMenuController.dismiss` 必须先 `orderOut` + `assertSharingType` + 沉降，再 dispatch；
   不能先执行动作再关面板。
2. **坐标翻轴**：AppKit 屏幕坐标（左下原点）与 SwiftUI 面板坐标（左上原点）的转换只出现在
   `FogMenuController`/`FogMenuLayout` 的边界；槽位角度、死区、夹取不能混用两套坐标。
3. **共享类型重设**：`FogMenuPanel` 在 `orderFrontRegardless`、`makeKey`、`orderOut` 后都要重设
   `sharingType = ShowcaseMode.isEnabled ? .readOnly : .none`，否则排序可能重置保护。
4. **动效事实来源**：视图只读 `model.effects`，不再读 `@Environment`；降低动效/透明度由控制器解析一次。
5. **文案键对齐**：四个 `.lproj` 的键与占位符逐条目视核对；不运行脚本，也不把“没跑脚本”说成通过。

---

## File Map

### 新增 — SharedKit（纯逻辑，无 AppKit/SwiftUI）

| 文件 | 责任 |
|---|---|
| `Packages/SharedKit/Sources/FogMenu/FogMenuActionID.swift` | 8 个动作、raw value、本地化键、SF Symbol、默认顺序 |
| `Packages/SharedKit/Sources/FogMenu/FogMenuConfiguration.swift` | 配置值、清洗、`UserDefaults` 读写、默认值 |
| `Packages/SharedKit/Sources/FogMenu/FogMenuAvailability.swift` | 可用性输入、原因、逐项状态、打开守卫 |
| `Packages/SharedKit/Sources/FogMenu/FogMenuLayout.swift` | 角度/槽位/死区/方向/环绕/夹取 |
| `Packages/SharedKit/Sources/FogMenu/FogMenuVisualStyle.swift` | 全部视觉 token、`fitted`、`validated`、降动效/降透明解析 |

### 新增 — App

| 文件 | 责任 |
|---|---|
| `App/SnapGlass/Sources/FogMenu/FogMenuModel.swift` | `ObservableObject`：items、highlight、presented、style/effects/locale |
| `App/SnapGlass/Sources/FogMenu/FogMenuPanel.swift` | `NSPanel` + `NSHostingView` + key/层级/共享 |
| `App/SnapGlass/Sources/FogMenu/FogMenuController.swift` | 状态机、选屏/夹取、监视器、关闭后 dispatch |
| `App/SnapGlass/Sources/FogMenu/FogMenuSurface.swift` | `FogMenuSurface` 协议 + 背景 `NSVisualEffectView` |
| `App/SnapGlass/Sources/FogMenu/FogMenuView.swift` | 布局、hover、背景点击、中心名称、无障碍根 |
| `App/SnapGlass/Sources/FogMenu/FogMenuItemView.swift` | 单图标、高亮光晕、退灰、不可用、无障碍 |
| `App/SnapGlass/Sources/FogMenu/FogMenuPreviewPanel.swift` | `#if DEBUG` 预览/调参/诊断/PNG |
| `App/SnapGlass/Sources/MenuBar/CaptureViewModel+FogMenu.swift` | 协议实现、可用性快照、动作分发、toggle |
| `App/SnapGlass/Sources/Windows/QuickMenuPreferencesCard.swift` | 设置卡片 |
| `App/SnapGlass/Sources/Windows/ShortcutConflictPresentation.swift` | 冲突徽标/文案共享 |

### 修改

| 文件 | 改动 |
|---|---|
| `Packages/SharedKit/Sources/HotKeys/HotKeyManager.swift` | `fogQuickMenu` name、回调、注册刷新 |
| `Packages/SharedKit/Sources/PreferenceKeys.swift` | 3 个键 + 默认值 |
| `App/SnapGlass/Sources/MenuBar/CaptureViewModel.swift` | `lazy var fogMenuController` |
| `App/SnapGlass/Sources/MenuBar/MenuBarView.swift` | `Quick Menu` 菜单栏入口 |
| `App/SnapGlass/Sources/Windows/PreferencesView.swift` | 插入设置卡片 |
| `App/SnapGlass/Sources/Windows/DeveloperPreferencesView.swift` | DEBUG 预览入口 |
| `App/SnapGlass/Sources/Launch/ShortcutConflictProbe.swift` | `allSlots`，冲突检测覆盖新槽位 |
| `App/SnapGlass/Sources/Windows/GuidePages/ShortcutsPage.swift` | 改用共享冲突展示 |
| `App/SnapGlass/Resources/*.lproj/Localizable.strings` | 四语言新文案 |
| `CHANGELOG.md` | Unreleased `Added` |
| `Docs/ARCHITECTURE.md`、`Docs/TESTING.md` | 模块说明；注明本轮未新增/未运行测试（只改文字） |

**不新增测试文件、不改 `project.yml`、不改任何测试 target。** 本轮没有测试产物。

---

## Interface Decisions (locked)

这些名字、签名、数值一旦进入代码，后续阶段只能追加、不能改名。需要变更时先改本节与当前阶段 Sheet。

### 动作与配置

```swift
public enum FogMenuActionID: String, CaseIterable, Codable, Sendable {
    case area, window, fullscreen, screenRecording, audioRecording,
         clipboardOCR, screenshotShelf, history

    public var localizationKey: String
    public var systemImageName: String
    public static var defaultOrder: [FogMenuActionID]
}

public struct FogMenuConfiguration: Equatable, Sendable {
    public static let minimumItemCount = 4
    public static let maximumItemCount = 8
    public var isEnabled: Bool
    public var itemCount: Int
    public var order: [FogMenuActionID]

    public init(isEnabled: Bool, itemCount: Int, order: [FogMenuActionID])
    public var visibleActions: [FogMenuActionID]
    public static let `default`: FogMenuConfiguration
    public func sanitized() -> FogMenuConfiguration
}

public enum FogMenuPreferences {
    public static func load(from defaults: UserDefaults = .standard) -> FogMenuConfiguration
    public static func save(_ configuration: FogMenuConfiguration, to defaults: UserDefaults = .standard)
    public static func reset(in defaults: UserDefaults = .standard)
}
```

- 持久化键：`fogMenu_enabled`、`fogMenu_itemCount`、`fogMenu_actionOrder`。
- 默认值：`true`、`8`、`area,window,fullscreen,screenRecording,audioRecording,clipboardOCR,screenshotShelf,history`。
- 顺序字符串用 raw value 逗号分隔；未知/重复丢弃，缺失按 `allCases` 补齐；结果永远 8 项。

### 可用性

```swift
public struct FogMenuAvailabilityInput: Equatable, Sendable {
    public var isCapturing: Bool
    public var isScrollCaptureActive: Bool
    public var canStartRecording: Bool
    public var isScreenshotShelfEnabled: Bool
    public var canToggleScreenshotShelf: Bool
    public var isScreenshotShelfBlockedByEditor: Bool

    public init(/* 六个参数，标签同名 */)
    public static let available: Self
}

public enum FogMenuUnavailableReason: String, Equatable, Sendable {
    case captureInProgress, scrollCaptureActive, recordingBusy,
         shelfDisabled, shelfUnavailable, editorOpen
    public var localizationKey: String
}

public struct FogMenuItem: Equatable, Sendable, Identifiable {
    public let action: FogMenuActionID
    public let isAvailable: Bool
    public let unavailableReason: FogMenuUnavailableReason?
    public var id: FogMenuActionID { action }
}

public enum FogMenuAvailabilityPolicy {
    public static func item(for action: FogMenuActionID, input: FogMenuAvailabilityInput) -> FogMenuItem
    public static func items(for configuration: FogMenuConfiguration, input: FogMenuAvailabilityInput) -> [FogMenuItem]
}

public enum FogMenuPresentationPolicy {
    public static func canOpen(configuration: FogMenuConfiguration, input: FogMenuAvailabilityInput) -> Bool
}
```

规则：`items` 永远按 `visibleActions` 映射，不 filter；`canOpen` 要求已启用、可见项 ≥4、非截图、非滚动截图。

### 布局与视觉

```swift
public enum FogMenuDirection: CaseIterable, Sendable { case up, right, down, left }

public struct FogMenuSlot: Equatable, Sendable {
    public let index: Int
    public let angle: CGFloat
    public let center: CGPoint
    public let frame: CGRect
}

public enum FogMenuLayout {
    public static func angles(count: Int, startingAngle: CGFloat = -.pi / 2) -> [CGFloat]
    public static func slots(count: Int, style: FogMenuVisualStyle) -> [FogMenuSlot]
    public static func highlightedIndex(
        at point: CGPoint, center: CGPoint, count: Int, style: FogMenuVisualStyle
    ) -> Int?
    public static func nextIndex(from index: Int?, delta: Int, count: Int) -> Int
    public static func directionIndex(for direction: FogMenuDirection, count: Int) -> Int
    public static func clampedOrigin(
        preferredCenter: CGPoint, panelSize: CGSize,
        visibleFrame: CGRect, margin: CGFloat
    ) -> CGPoint
}

public struct FogMenuVisualStyle: Equatable, Sendable {
    // 字段见规格 4.3；全部 public var
    public init(/* 每个 token 一个标签同名参数 */)
    public static let standard: Self
    public func fitted(in visibleFrame: CGRect, margin: CGFloat) -> Self
    public func validated() -> Self
}

public struct FogMenuResolvedEffects: Equatable, Sendable {
    public let openDuration: TimeInterval
    public let closeDuration: TimeInterval
    public let hoverDuration: TimeInterval
    public let highlightScale: CGFloat
    public let usesTranslucentSurface: Bool
    public let settleDelay: TimeInterval

    public init(
        openDuration: TimeInterval, closeDuration: TimeInterval,
        hoverDuration: TimeInterval, highlightScale: CGFloat,
        usesTranslucentSurface: Bool, settleDelay: TimeInterval
    )
}

public enum FogMenuEffectPolicy {
    public static func resolve(
        style: FogMenuVisualStyle, reduceMotion: Bool, reduceTransparency: Bool
    ) -> FogMenuResolvedEffects
}
```

坐标：面板局部原点左上、y 向下；槽位 0 在正上方；角度 `-π/2 + i·2π/n`。
`clampedOrigin` 返回**左下角原点**（AppKit），内部按中心逐轴夹取。

### App

```swift
@MainActor public protocol FogMenuActionDispatching: AnyObject {
    func fogMenuAvailability() -> FogMenuAvailabilityInput
    func performFogMenuAction(_ action: FogMenuActionID)
}

@MainActor protocol FogMenuSurface: AnyObject {
    var isVisible: Bool { get }
    var model: FogMenuModel? { get set }
    var onSelect: ((Int) -> Void)? { get set }
    var onDismiss: (() -> Void)? { get set }
    func present(at origin: CGPoint)
    func orderOut()
    func assertSharingType()
}

@MainActor final class FogMenuModel: ObservableObject {
    @Published var items: [FogMenuItem]
    @Published var highlightedIndex: Int?
    @Published var isPresented: Bool
    let style: FogMenuVisualStyle
    let effects: FogMenuResolvedEffects
    let locale: Locale

    init(items: [FogMenuItem], style: FogMenuVisualStyle,
         effects: FogMenuResolvedEffects, locale: Locale)
    var highlightedItem: FogMenuItem? { get }
    func setHighlight(_ index: Int?)
    func highlight(at point: CGPoint, armed: Bool)
}

@MainActor final class FogMenuController {
    init(
        surfaceFactory: @escaping () -> FogMenuSurface,
        dispatcher: @escaping () -> FogMenuActionDispatching?,
        screenFrames: @escaping () -> [CGRect] = { NSScreen.screens.map(\.frame) },
        visibleFrames: @escaping () -> [CGRect] = { NSScreen.screens.map(\.visibleFrame) },
        mouseLocation: @escaping () -> CGPoint = { NSEvent.mouseLocation },
        reduceMotion: @escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
        reduceTransparency: @escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency },
        sleep: @escaping (TimeInterval) async -> Void = { try? await Task.sleep(for: .seconds($0)) },
        locale: @escaping () -> Locale = { AppLocalization.locale() }
    )
    func toggle()
    func present()
    func dismiss(then: (() -> Void)?)
    func activate(index: Int)
}
```

控制器只用 frame 数组做选屏/夹取；`FogMenuSurface.present(at:)` 不接收 `NSScreen`。

### 快捷键

```swift
extension KeyboardShortcuts.Name {
    public static let fogQuickMenu = Self(
        "fogQuickMenu",
        default: .init(.space, modifiers: [.control, .option])
    )
}
```

`HotKeyManager` 增加 `onFogQuickMenu` 与 `refreshFogMenuRegistration()`；
`ShortcutConflictProbe.allSlots` 覆盖全部 8 个槽位，`otherAssignments` 使用 `allSlots`。

---

## Phase Progress（唯一进度记录）

状态只能是 `todo` / `in_progress` / `done` / `blocked`。每次更新在 `Evidence` 写**实际执行过的编译命令与关键输出**；
未运行项写 `not-run: <原因>`。不新建完成报告。

| Phase | 内容 | Status | Sheet | Evidence |
|---|---|---|---|---|
| P1 | SharedKit 纯模型、配置、可用性、视觉 token、几何 | done | [Sheet P1](#sheet-p1--sharedkit-纯模型与几何2026-11-30) | [Evidence P1](#evidence-p1) |
| P2 | SwiftUI 视图、深雾表面、图标/高亮/无障碍 | done | [Sheet P2](#sheet-p2--swiftui-视图与深雾表面2026-11-30) | [Evidence P2](#evidence-p2) |
| P3 | 面板/控制器/热键/动作分发/不入镜 | done | [Sheet P3](#sheet-p3--面板控制器热键与不入镜2026-11-30) | [Evidence P3](#evidence-p3) |
| P4 | 设置、冲突检测、菜单栏入口、四语言、CHANGELOG | done | [Sheet P4](#sheet-p4--设置冲突检测菜单栏入口与文档2026-11-30) | [Evidence P4](#evidence-p4) |
| P5 | DEBUG 预览、无障碍与边界加固 | done | [Sheet P5](#sheet-p5--debug-预览无障碍与边界加固2026-11-30) | [Evidence P5](#evidence-p5) |
| P6 | 编译检查、diff 范围、交接说明 | done | [Sheet P6](#sheet-p6--主代理复核修正2026-11-30) | [Evidence P6](#evidence-p6) |

---

## Execution Sheet 协议（每个阶段开始前）

在对应阶段标题下追加（不要另开文件）：

```md
### Sheet P<N> — <阶段名>（YYYY-MM-DD）
- 目标：一句话
- 允许文件：<本阶段 File Map 子集，逐条列路径>
- 锁定接口/数值：<引用 Interface Decisions 的条目；如变更，先改 Interface Decisions>
- 实现清单：<本阶段要写的类型/方法，不列测试>
- 验证命令：只有 `swift build` 或 `xcodebuild ... build`（见 Commands）
- 退出证据：<命令 + 关键输出 + 未运行项与原因>
- 回滚：<只回滚本阶段文件；不 git reset/checkout 全仓>
```

规则：

1. 写 Sheet → 把进度表该行改成 `in_progress` → 再写代码。
2. 每完成一个任务，勾选步骤；阶段结束填 `Evidence`，改 `done`。
3. 若实现需要新增文件/改接口，先在 Sheet 里写「范围变更」，再改 Interface Decisions，再写代码。
4. 阶段之间不并行改同一文件；P1 未 `done` 不开始 P2。
5. 不提交；需要对比时只用 `git diff --stat` / `git status --short`（只读）。
6. **不写测试、不跑测试**；编译通过只作为“可编译”的证据，不作为功能正确性的证据。

---

## Phase 1 — SharedKit 纯模型与几何

**阶段边界：** 只改 `Packages/SharedKit/Sources/FogMenu/*`、`PreferenceKeys.swift`、`HotKeyManager.swift`。
不碰 App、不碰本地化、不碰测试 target。
**阶段门禁：** `swift build` 成功（证明包可编译）。行为正确性本轮不验证。

### Sheet P1 — SharedKit 纯模型与几何（2026-11-30）

- 目标：交付可独立编译的纯逻辑层：动作目录、配置清洗与持久化、可用性/打开守卫、视觉 token 与动效解析、布局几何，以及 `fogQuickMenu` 热键槽位与注册刷新。
- 允许文件（本阶段全部改动，超出即停）：
  - `Packages/SharedKit/Sources/FogMenu/FogMenuActionID.swift`（新）
  - `Packages/SharedKit/Sources/FogMenu/FogMenuConfiguration.swift`（新）
  - `Packages/SharedKit/Sources/FogMenu/FogMenuAvailability.swift`（新）
  - `Packages/SharedKit/Sources/FogMenu/FogMenuVisualStyle.swift`（新）
  - `Packages/SharedKit/Sources/FogMenu/FogMenuLayout.swift`（新）
  - `Packages/SharedKit/Sources/PreferenceKeys.swift`（改：3 个键 + 3 个默认）
  - `Packages/SharedKit/Sources/HotKeys/HotKeyManager.swift`（改：1 个 name、1 个回调、注册刷新）
- 锁定接口：`Interface Decisions` 的「动作与配置」「可用性」「布局与视觉」「快捷键」四节，签名不改名、不增参数。
  仅补充计划已允许的成员：`FogMenuSlot`/`FogMenuVisualStyle`/`FogMenuResolvedEffects` 的 public init、`FogMenuVisualStyle.standard`。
- 实现清单：
  1. `FogMenuActionID`：8 个 case、`localizationKey`（复用现有菜单键）、`systemImageName`（规格 4.2）、`defaultOrder = allCases`。
  2. `FogMenuConfiguration` + `sanitized()` + `visibleActions`；`FogMenuPreferences.load/save/reset`（键 `fogMenu_enabled` / `fogMenu_itemCount` / `fogMenu_actionOrder`，顺序字符串 trim + 丢弃未知/重复 + 按 `allCases` 补齐）。
  3. `FogMenuAvailabilityInput`、`FogMenuUnavailableReason`、`FogMenuItem`、`FogMenuAvailabilityPolicy`（不 filter）、`FogMenuPresentationPolicy`。
  4. `FogMenuVisualStyle`（规格 4.3 全部 token，init 默认值即 `standard` 的唯一来源）、`fitted(in:margin:)`、`validated()`；`FogMenuResolvedEffects` + `FogMenuEffectPolicy.resolve`（降动效时长 0、`highlightScale = 1`；降透明度关毛玻璃；`settleDelay` 永久保留）。
  5. `FogMenuDirection`、`FogMenuSlot`、`FogMenuLayout`（角度/槽位/死区与方向命中/环绕/逐轴夹取，全部输入先做 `isFinite` 与正数校验）。
  6. `KeyboardShortcuts.Name.fogQuickMenu`（默认 ⌃⌥Space）、`HotKeyManager.onFogQuickMenu`、`refreshFogMenuRegistration()` 与 `UserDefaults.didChangeNotification` 刷新；不改现有六个默认键。
  - 坐标约定（写入 `FogMenuLayout` 注释）：面板局部原点左上、y 向下，槽位 0 在正上方，角度 `-π/2 + i·2π/n`；`clampedOrigin` 返回 AppKit 左下角原点。
  - 纯逻辑数学一律用 `Double` 计算后转 `CGFloat`，避免 `CGFloat` 数学函数在 13+ 的可用性差异。
- 验证命令：`swift build`（仓库根，全包目标）。不跑 `swift test`、不跑 lint/本地化脚本。
- 退出证据：本 Sheet 下方 `Evidence P1`（命令 + 关键输出 + `not-run` 项）。
- 回滚：删除上述 5 个新文件，`git checkout -- Packages/SharedKit/Sources/PreferenceKeys.swift Packages/SharedKit/Sources/HotKeys/HotKeyManager.swift`；
  不做全仓 `git reset`/`git checkout`。

#### Evidence P1

- `swift build`（仓库根，Task 1.1 之后）→ `Build complete! (31.86s)`。
- `swift build`（仓库根，Task 1.2–1.5 之后）→ `Build complete! (11.24s)`；新增 5 个 `FogMenu` 文件、`PreferenceKeys.swift` 均参与编译。
- `swift build`（仓库根，Task 1.6 之后）→ 首轮报 2 条真实问题并已修：
  `any NSObjectProtocol` 的 ExistentialAny 写法；Swift 6 `nonisolated deinit` 不能访问非 Sendable 的观察者 token。
  修复后 → `Build complete! (1.12s)`。
- 接口偏差（已改 Sheet 预期，不改锁定签名）：`HotKeyManager` 不提供 `deinit` 清理观察者，
  改为公开 `invalidate()`；单例生命周期内不触发，注册刷新行为不变。
- `git status --short`：仅 `Packages/SharedKit/Sources/FogMenu/`（5 个新文件）与 2 个允许修改的文件。
- 最终复跑 `swift build` exit=0（`Build complete! (0.10s)`）。
- not-run: `swift test`、单元/行为验证、lint、本地化脚本（用户本轮明确禁止；规格 §13 同）。

### Task 1.1: 动作目录

**Files:**
- Create: `Packages/SharedKit/Sources/FogMenu/FogMenuActionID.swift`

**Interfaces:**
- Produces: `FogMenuActionID`、`defaultOrder`。

- [x] **Step 1: 实现**

raw value 用 `area/window/fullscreen/screenRecording/audioRecording/clipboardOCR/screenshotShelf/history`。
`localizationKey` 复用现有菜单文案：`Area Capture`、`Window Capture`、`Fullscreen Capture`、
`Start Screen Recording`、`Start Audio Recording`、`OCR from Clipboard`、`Toggle Screenshot Shelf`、`History`。
`systemImageName` 用规格 4.2 的表。`defaultOrder` 返回 `allCases`。所有 public 成员写 DocC。

- [x] **Step 2: 编译**

Run: `swift build`
Expected: 编译通过；无新增警告更佳，但不以警告为门禁。

- [x] **Step 3: 自查（不提交）**

Run: `git diff --stat -- Packages/SharedKit/Sources/FogMenu`
Expected: 只有本任务文件。

### Task 1.2: 配置、清洗与持久化

**Files:**
- Create: `Packages/SharedKit/Sources/FogMenu/FogMenuConfiguration.swift`
- Modify: `Packages/SharedKit/Sources/PreferenceKeys.swift`（3 个 key + 3 个 default）

**Interfaces:**
- Consumes: `FogMenuActionID`。
- Produces: `FogMenuConfiguration`、`FogMenuPreferences`。

- [x] **Step 1: 实现**

`PreferenceKeys` 增加 `fogMenuEnabled = "fogMenu_enabled"`、`fogMenuItemCount = "fogMenu_itemCount"`、
`fogMenuActionOrder = "fogMenu_actionOrder"`；`PreferenceDefaults` 增加 `true`、`8`、默认顺序字符串。
`load` 逐字段读取，缺省用默认；`save` 写三个键；`reset` 删除三个键。
`sanitized()` 按规格 6.2 的四步：数量夹到 4...8；丢弃未知/重复 raw value；按 `allCases` 补齐；结果 8 项。
`visibleActions` 为 `order.prefix(itemCount)`。顺序字符串解析时 trim 空白。

- [x] **Step 2: 编译**

Run: `swift build`
Expected: 编译通过。

- [x] **Step 3: 自查（不提交）**

Run: `git diff --stat -- Packages/SharedKit/Sources/FogMenu Packages/SharedKit/Sources/PreferenceKeys.swift`.
Expected: 只有 3 个文件。

### Task 1.3: 可用性与打开守卫

**Files:**
- Create: `Packages/SharedKit/Sources/FogMenu/FogMenuAvailability.swift`

**Interfaces:**
- Consumes: `FogMenuActionID`、`FogMenuConfiguration`。
- Produces: `FogMenuAvailabilityInput`、`FogMenuUnavailableReason`、`FogMenuItem`、
  `FogMenuAvailabilityPolicy`、`FogMenuPresentationPolicy`。

- [x] **Step 1: 实现**

严格按规格 5.1 的规则：
`area/window/fullscreen` 用 `!isCapturing && !isScrollCaptureActive`（原因优先 `captureInProgress`，否则 `scrollCaptureActive`）；
`screenRecording/audioRecording` 用 `canStartRecording`（`recordingBusy`）；
`clipboardOCR/history` 恒可用；`screenshotShelf` 依次判 `shelfDisabled` → `editorOpen` → `shelfUnavailable`。
`items` 用 `configuration.visibleActions.map`，**不 filter**。
`canOpen` 用 `isEnabled && visibleActions.count >= 4 && !isCapturing && !isScrollCaptureActive`。
`FogMenuUnavailableReason.localizationKey` 返回规格里的英文键（P4 补齐四语言）。

- [x] **Step 2: 编译**

Run: `swift build`
Expected: 编译通过。

- [x] **Step 3: 自查（不提交）**

Run: `git diff --stat -- Packages/SharedKit/Sources/FogMenu`.
Expected: 只有本任务文件。

### Task 1.4: 视觉 token 与动效解析

**Files:**
- Create: `Packages/SharedKit/Sources/FogMenu/FogMenuVisualStyle.swift`

**Interfaces:**
- Produces: `FogMenuVisualStyle`、`FogMenuResolvedEffects`、`FogMenuEffectPolicy`。

- [x] **Step 1: 实现**

严格抄规格 4.3 的 token 表。`standard` 用这些值；
`fitted` 用 `scale = min(1, max(0.72, (min(w,h) - 2*margin) / panelDiameter))`，缩放所有长度与字号，不改时长。
`validated()` 夹取透明度 `0...1`、保证 `surfaceFadeStart < surfaceFadeEnd`、
`outerActivationRadius > ringRadius + itemSize/2`。
`FogMenuEffectPolicy.resolve`：`reduceMotion` 时三个时长 0、`highlightScale = 1`；
`reduceTransparency` 时 `usesTranslucentSurface = false`；`settleDelay` 永远保留。

- [x] **Step 2: 编译**

Run: `swift build`
Expected: 编译通过。

- [x] **Step 3: 自查（不提交）**

Run: `git diff --stat -- Packages/SharedKit/Sources/FogMenu`.

### Task 1.5: 布局、死区、方向与夹取

**Files:**
- Create: `Packages/SharedKit/Sources/FogMenu/FogMenuLayout.swift`

**Interfaces:**
- Consumes: `FogMenuVisualStyle`（Task 1.4）。
- Produces: `FogMenuDirection`、`FogMenuSlot`、`FogMenuLayout`。

- [x] **Step 1: 实现**

- `angles`：`-π/2 + i·2π/n`。
- `slots`：中心 `(d/2, d/2)`，`frame` 以槽位中心居中、边长 `hitSize`。
- `highlightedIndex`：距离 `< deadZoneRadius` 或 `> outerActivationRadius` → nil；
  否则 `atan2(dy, dx)` 归一化到 `[0, 2π)`，`index = round((angle - start)/step) % count`（处理 count 回绕）。
- `nextIndex`：nil 正/负分别 0 / count-1；否则 `(index + delta + count*2) % count`。
- `directionIndex`：目标角 up `-π/2`、right `0`、down `π/2`、left `π`，复用最近槽位公式。
- `clampedOrigin`：逐轴处理。若该轴 `visible.length < panel.length + 2*margin`，该轴居中
  （允许等量溢出）；否则中心夹到 `[min + half + margin, max - half - margin]`，返回 `center - half`。
- 所有输入先做 `isFinite`/正数校验；非法返回 `.zero` 或居中，不产生 NaN。

- [x] **Step 2: 编译**

Run: `swift build`
Expected: 编译通过。

- [x] **Step 3: 自查（不提交）**

Run: `git diff --stat -- Packages/SharedKit/Sources/FogMenu`.

### Task 1.6: 快捷键槽位与注册刷新

**Files:**
- Modify: `Packages/SharedKit/Sources/HotKeys/HotKeyManager.swift`

**Interfaces:**
- Produces: `KeyboardShortcuts.Name.fogQuickMenu`、`HotKeyManager.onFogQuickMenu`、
  `HotKeyManager.refreshFogMenuRegistration()`。

- [x] **Step 1: 实现**

在 `KeyboardShortcuts.Name` 扩展加 `fogQuickMenu`（`"fogQuickMenu"`，默认 `⌃⌥Space`）。
`HotKeyManager` 加 `onFogQuickMenu`，`setupShortcuts()` 里 `onKeyUp` 绑定。
加 `refreshFogMenuRegistration()`：`FogMenuPreferences.load().isEnabled && KeyboardShortcuts.getShortcut(for: .fogQuickMenu) != nil`
时 `enable`，否则 `disable`；在 `init` 末尾与 `UserDefaults.didChangeNotification` 时调用。
通知回调切到 `MainActor` 再改注册状态；观察者令牌在 `deinit`/`invalidate` 时移除。
不要改现有六个默认键。

- [x] **Step 2: 编译**

Run: `swift build`
Expected: 编译通过。

- [x] **Step 3: 阶段收尾**

把进度表 P1 改为 `done`；Evidence 写 `swift build` 的关键输出，并写
`not-run: unit tests / behavior`。

---

## Phase 2 — SwiftUI 视图与深雾表面

**阶段边界：** 只改 `App/SnapGlass/Sources/FogMenu/{FogMenuModel,FogMenuSurface,FogMenuView,FogMenuItemView}.swift`
与四语言菜单相关键。不接线热键、不建面板/控制器、不改 `MenuBarView`、不改 `project.yml`。
**阶段门禁：** App `xcodebuild ... build` 成功。视觉正确性本轮不验证。

### Sheet P2 — SwiftUI 视图与深雾表面（2026-11-30）

- 目标：交付与业务无关的呈现层：一个 `ObservableObject` 模型、深雾 `NSVisualEffectView` 表面（径向 alpha 渐变、不使用屏幕截图）、纯图标径向视图与单项图标高亮/退灰，并补齐四项菜单文案。
- 允许文件：
  - `App/SnapGlass/Sources/FogMenu/FogMenuModel.swift`（新）
  - `App/SnapGlass/Sources/FogMenu/FogMenuSurface.swift`（新：`FogMenuSurface` 协议 + `FogMenuBackdropView` + `FogMenuMask`）
  - `App/SnapGlass/Sources/FogMenu/FogMenuView.swift`（新）
  - `App/SnapGlass/Sources/FogMenu/FogMenuItemView.swift`（新）
  - `App/SnapGlass/Resources/{en,zh-Hans,ja,ko}.lproj/Localizable.strings`（改：9 个键）
- 锁定接口：`Interface Decisions` 的「App」节中 `FogMenuSurface`、`FogMenuModel` 的全部成员；视图只通过 `onSelect(Int)`/`onDismiss` 外传。
  `FogMenuModel.style/effects/locale` 为 `let`；`items/highlightedIndex/isPresented` 为 `@Published var`。
- 实现清单：
  1. `FogMenuModel`：`highlightedItem` 做下标越界保护；`setHighlight(_:)` 拒绝越界索引；`highlight(at:armed:)` 未 armed 时清空高亮，否则交给 `FogMenuLayout.highlightedIndex`；补 `panelCenter`/`slots` 只读派生值。
  2. `FogMenuSurface` 协议（P3 的面板实现它）；`FogMenuBackdropView`（`material = .hudWindow`、`.behindWindow`、`.active`、`isEmphasized = false`）；
     `FogMenuMask.radialAlpha` 用 `CGGradient` 画 `0.74R → 1.0R` alpha（2x 像素、按点尺寸挂载），按 (diameter, fadeStart, fadeEnd) 在主线程缓存一次。
  3. `FogMenuView`：正方形 `ZStack`；透明根负责点击空白关闭；`usesTranslucentSurface` 选材质或 `windowBackgroundColor` 不透明圆盘 + 4% 窄羽化；中心 22% 黑叠加同样宽渐隐；
     槽位由 `FogMenuLayout.slots` 定位；`onContinuousHover` 首次记录起点、移动 >4pt 才 armed；中心名称只随高亮显示、`allowsHitTesting(false)`、`accessibilityHidden(true)`；
     打开/关闭只读 `model.isPresented` + `model.effects`（降动效时长 0 且不缩放），不读 `@Environment`。
  4. `FogMenuItemView`：`Button` + `contentShape(Circle())`；可用项调用 `onSelect`，不可用项吞掉点击；高亮 = 白色柔光 + `highlightScale`；有高亮时其余 `dimOpacity` + 低饱和；
     不可用恒 `unavailableOpacity`；无障碍 label/value/hint。
  5. 四语言键：`Quick Menu`、`Quick menu, %d actions`、`Press Return to run`、六条不可用原因，占位符一致。
  - 不画任何 `Circle().stroke`/分隔线；不使用 `glassEffect`；不调用任何屏幕取帧 API。
- 验证命令：`xcodegen generate` + `xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug -destination 'platform=macOS' build`。
- 退出证据：本 Sheet 下方 `Evidence P2`。
- 回滚：删除 4 个新文件；`git checkout -- App/SnapGlass/Resources`；不 `git reset` 全仓。

#### Evidence P2

- `xcodegen generate` → `Created project at …/SnapGlass.xcodeproj`；`git status --short` 未出现 `.xcodeproj` 改动（生成结果与跟踪版本一致）。
- `xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug -destination 'platform=macOS' build`
  → `** BUILD SUCCEEDED **`；`DerivedData/.../Objects-normal/arm64/` 出现本次新建的
  `FogMenuModel.o`、`FogMenuSurface.o`、`FogMenuView.o`、`FogMenuItemView.o`（确认新文件真的进入编译）。
- 首轮构建的 preBuild SwiftLint 报 2 条 `identifier_name`（`FogMenuView.swift` 的 `dx`/`dy`）；
  已改为 `deltaX`/`deltaY`（`FogMenuLayout` 同步统一），复跑 → 无 `FogMenu` 相关警告，`** BUILD SUCCEEDED **`。
- 实现说明（非接口变更，记录以免误读规格）：
  - 降透明度档用 `windowBackgroundColor` 不透明圆盘 + 4% 窄羽化，符合 §4.1；但浅色外观下白图标不可读，
    因此前景/光晕颜色按表面解析为 `.white`（毛玻璃档）/ `labelColor`（不透明档）。这是可读性所需的最小补充。
  - `NSVisualEffectView.maskImage` 的观感仍受系统材质与壁纸影响，R1/R2 保留，未做实测。
- not-run: 离屏渲染/视觉截图、VoiceOver 树、`check-localization.sh`、GUI 交互（用户本轮禁止；规格 §13 同）。
- 最终复跑：`xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug -destination 'platform=macOS' build` exit=0，`** BUILD SUCCEEDED **`，`FogMenu` 相关警告 0 条。

### Task 2.1: 模型、表面与视图骨架

**Files:**
- Create: `App/SnapGlass/Sources/FogMenu/FogMenuModel.swift`
- Create: `App/SnapGlass/Sources/FogMenu/FogMenuSurface.swift`
- Create: `App/SnapGlass/Sources/FogMenu/FogMenuView.swift`

**Interfaces:**
- Consumes: `FogMenuLayout`、`FogMenuVisualStyle`、`FogMenuItem`。
- Produces: `FogMenuModel`、`FogMenuBackdropView`（`NSVisualEffectView` 包装）、`FogMenuView`。

- [x] **Step 1: 实现模型与表面**

- `FogMenuModel`：`@MainActor final class ... ObservableObject`，字段与 Interface Decisions 一致；
  `highlightedItem` 返回 `highlightedIndex.flatMap { items.indices.contains($0) ? items[$0] : nil }`；
  `highlight(at:armed:)`：未 armed 时置 nil，否则用 `FogMenuLayout.highlightedIndex`。
- `FogMenuBackdropView`：`NSViewRepresentable` 包 `NSVisualEffectView`；
  `material = .hudWindow`、`blendingMode = .behindWindow`、`state = .active`、`isEmphasized = false`。
  同文件提供 `FogMenuMask`：用 `NSGradient` 生成径向 alpha 的 `NSImage`，
  供 `FogMenuBackdropView` 的 `maskImage` 使用（尺寸变化时重生成）。
- `FogMenuView` 骨架：正方形 `ZStack`；底层 `Color.clear.contentShape(Rectangle()).onTapGesture(onDismiss)`；
  其上是背景（`effects.usesTranslucentSurface ? FogMenuBackdropView : opaque circle`）；
  再上是槽位占位；最上是中心名称占位。`frame(width: d, height: d)`，
  `.opacity/.scaleEffect` 由 `model.isPresented` 与 `model.effects` 驱动；视图不读 `@Environment`。
- 透明背景用 `mask`（`RadialGradient` 或 `maskImage`）；**不画**任何 `Circle().stroke` 或 `Path` 分隔线。
- 不实现 hover/按钮细节（Task 2.2）。

- [x] **Step 2: 编译**

Run:
```bash
xcodegen generate
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' build
```
Expected: BUILD SUCCEEDED（只证明可编译）。

- [x] **Step 3: 自查（不提交）**

Run: `git diff --stat -- App/SnapGlass/Sources/FogMenu`.

### Task 2.2: 图标、高亮、退灰、中心名称

**Files:**
- Create: `App/SnapGlass/Sources/FogMenu/FogMenuItemView.swift`
- Modify: `App/SnapGlass/Sources/FogMenu/FogMenuView.swift`

**Interfaces:**
- Consumes: `FogMenuItem`、`FogMenuVisualStyle`、`FogMenuResolvedEffects`。
- Produces: `FogMenuItemView`。

- [x] **Step 1: 实现**

- `FogMenuItemView`：`Button`（可用）或无操作视图（不可用）；`contentShape(Circle())`，
  frame `hitSize`；图标 `Image(systemName:)`，字号 `iconPointSize`。
- 高亮：柔和白色径向光晕（`Circle().fill(.white.opacity(0.16)).blur(radius: 10)`）+ `highlightScale`；
  不加边框/底板。
- 非高亮：有高亮项时 `dimOpacity` + `saturation(0.25)`；无高亮时 `restOpacity`；
  不可用恒 `unavailableOpacity`，不响应点击。
- 高亮视觉只给可用项：`isHighlighted = (model.highlightedIndex == index) && item.isAvailable`；
  不可用项被指向时仍更新中心名称与原因，但不发亮、不缩放。
- 中心名称：仅 `model.highlightedItem` 存在时显示动作名；不可用时第二行显示原因；
  `labelMaxWidth`、`labelFontSize`；`allowsHitTesting(false)`、`accessibilityHidden(true)`。
- 视图根 `.onContinuousHover`：第一次事件记录起点，移动 >4pt 后 `armed = true` 并
  `model.highlight(at:armed:)`；离开时 `model.setHighlight(nil)`。
- 键盘高亮直接调用 `model.setHighlight`（P3 接线）。

- [x] **Step 2: 编译**

Run: 同 P2 Task 2.1 Step 2。
Expected: BUILD SUCCEEDED。

- [x] **Step 3: 自查（不提交）**

Run: `git diff --stat -- App/SnapGlass/Sources/FogMenu`.

### Task 2.3: 无障碍标签与菜单文案

**Files:**
- Modify: `App/SnapGlass/Sources/FogMenu/FogMenuItemView.swift`
- Modify: `App/SnapGlass/Resources/{en,zh-Hans,ja,ko}.lproj/Localizable.strings`

**Interfaces:**
- Produces: 8 个动作名的四语言键、不可用原因键、`Quick Menu` 根标签。

- [x] **Step 1: 加键**

`en` 例：

```text
"Quick Menu" = "Quick Menu";
"Quick menu, %d actions" = "Quick menu, %d actions";
"Press Return to run" = "Press Return to run";
"A capture is in progress." = "A capture is in progress.";
"A scrolling capture is in progress." = "A scrolling capture is in progress.";
"A recording is in progress." = "A recording is in progress.";
"The screenshot shelf is turned off." = "The screenshot shelf is turned off.";
"The screenshot shelf is unavailable right now." = "The screenshot shelf is unavailable right now.";
"Close the editor to use the screenshot shelf." = "Close the editor to use the screenshot shelf.";
```

同时补 `zh-Hans`、`ja`、`ko`，键与占位符一致。**不运行** `check-localization.sh`；
只逐条目视核对四个文件。

- [x] **Step 2: 实现无障碍**

每个图标：`.accessibilityLabel(Text(LocalizedStringKey(item.action.localizationKey)))`；
不可用时 `.accessibilityValue(Text(LocalizedStringKey(reason.localizationKey)))`；
`.accessibilityHint(Text("Press Return to run"))`；可用时 button trait。
根：`.accessibilityElement(children: .contain)`、`.accessibilityLabel(Text("Quick Menu"))`。

- [x] **Step 3: 编译**

Run: 同 P2 Task 2.1 Step 2。
Expected: BUILD SUCCEEDED。

- [x] **Step 4: 阶段收尾**

把 P2 改为 `done`；Evidence 写编译输出与 `not-run: visual render / localization script / VoiceOver`。

---

## Phase 3 — 面板、控制器、热键与“不入镜”

**阶段边界：** 只改 `App/SnapGlass/Sources/FogMenu/{FogMenuPanel,FogMenuController}.swift`、
`App/SnapGlass/Sources/MenuBar/{CaptureViewModel.swift,CaptureViewModel+FogMenu.swift}`。
不改设置 UI/菜单栏入口。
**阶段门禁：** App 编译成功。关闭顺序与入镜行为本轮只在 P6 做一次主代理静态复核，不跑测试。

### Sheet P3 — 面板、控制器、热键与“不入镜”（2026-11-30）

- 目标：把已完成的模型/视图接成真实可用的全局快捷菜单：非激活面板、选屏与夹取、键盘/鼠标/通知生命周期、先关闭后执行，以及 `CaptureViewModel` 的动作分发与热键绑定。
- 允许文件：
  - `App/SnapGlass/Sources/FogMenu/FogMenuPanel.swift`（新：`FogMenuPanel: NSPanel, FogMenuSurface` + 首击宿主视图）
  - `App/SnapGlass/Sources/FogMenu/FogMenuController.swift`（新：`FogMenuActionDispatching` 协议 + 控制器状态机/监视器/观察者/公告）
  - `App/SnapGlass/Sources/MenuBar/CaptureViewModel+FogMenu.swift`（新：协议实现、`toggleFogMenu()`）
  - `App/SnapGlass/Sources/MenuBar/CaptureViewModel.swift`（改：lazy 控制器、`onFogQuickMenu` 绑定）
- 锁定接口：`Interface Decisions` 的「App」节。必要偏差（只加隔离标注，不改名/不改行为）：
  - `FogMenuController.init` 的闭包参数类型标为 `@MainActor`（`NSScreen`/`NSEvent`/`NSWorkspace` 在 Swift 6 SDK 下为主线程隔离，非隔离闭包无法调用）。
  - `FogMenuSurface.model` 与 `onSelect/onDismiss` 由面板转发；控制器只持有 `any FogMenuSurface`。
- 实现清单：
  1. `FogMenuPanel`：`[.borderless, .nonactivatingPanel]`、`.popUpMenu`、`[.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]`、透明/无阴影/不随 App 隐藏/`animationBehavior = .none`/`acceptsMouseMovedEvents`；
     `canBecomeKey` 仅在 `model != nil`；`model.didSet` 重建 `NSHostingView<FogMenuView>`（`sizingOptions = []`、`focusRingType = .none`、首击可用）；
     `present(at:)` 设 frame → `orderFrontRegardless()` → `assertSharingType()` → `makeKey()` → 下一 runloop 置 `isPresented = true`；`orderOut()` 后再断言共享类型；`constrainFrameRect` 原样返回。
  2. `FogMenuController`：`Phase { closed/open/closing }`；`present()` 守卫 + 最近屏 + `effectiveVisibleFrame` + `fitted` + `clampedOrigin`；
     构建模型与 effects；`activate(index:)` 只执行可用项；`dismiss(then:)` 严格按
     `phase = .closing → 移除监视器/观察者 → isPresented = false → closeDuration → orderOut → assertSharingType → settleDelay → 释放 → completion`，总等待 ≤ 250ms，`didDispatch` 防重复。
  3. 键盘：Esc 优先；方向键 → `directionIndex`；Tab/Shift+Tab → `nextIndex`；Return/Space → 当前高亮；1...8 → 直接对应槽位；带 ⌘/⌥/⌃ 放行。
     不可用项被确认时不执行、不关闭，改为设置高亮并播报原因（禁止静默失败）。
  4. 监视器/观察者：本地 `.keyDown`；全局 `.leftMouseDown/.rightMouseDown`；`didActivateApplication`（排除本 App）、`didResignActive`、`activeSpaceDidChange`、
     `didChangeScreenParameters`、面板 `didResignKey`（按对象身份匹配）、`screensDidSleep`、`willSleep`、`sessionDidResignActive`、`willTerminate`；全部在关闭时移除。
  5. 打开后一次 `announcementRequested`（`Quick menu, %d actions`，medium）。
  6. `CaptureViewModel+FogMenu`：可用性快照复用现有 `isCapturing`/`isScrollCaptureActive`/`canStartRecording`/`isScreenshotShelfEnabled`/`canToggleScreenshotShelf`/`screenshotShelfManager.isEditingSuppressed`；
     动作分发全部调用现有方法，不复制业务；`history` 走 `AppWindowPresenter.present(id: "history")`；`toggleFogMenu()` → `fogMenuController.toggle()`；
     `setupHotKeys()` 增加 `onFogQuickMenu`，不动现有六个回调。
- 验证命令：`xcodegen generate`（新增文件后必须）+ `xcodebuild ... build`。
- 退出证据：本 Sheet 下方 `Evidence P3`。
- 回滚：删除 3 个新文件 + 还原 `CaptureViewModel.swift`；不 `git reset` 全仓。

#### Evidence P3

- `xcodegen generate` exit=0（新增 2 个 FogMenu 文件 + 1 个 CaptureViewModel 扩展被纳入工程）。
- `xcodebuild … build` 首轮 exit=65：`FogMenuController.swift:451 error: sending 'notification' risks causing data races`
  （`didResignKey` 观察者把 `Notification` 送进 `Task { @MainActor }`）。修复：改为安装时记录 `ObjectIdentifier(surface)`，
  观察者只比较 Sendable 的标识，不再跨隔离域传递通知对象。
- 复跑 exit=0，`** BUILD SUCCEEDED **`；preBuild SwiftLint 报 1 条 `cyclomatic_complexity 13 > 12`（`handleKeyDown`），
  改为 `specialKeyCommand` / `characterCommand` / `perform` 三段后复跑 exit=0，`FogMenu` 相关警告 0 条。
- 关闭顺序静态自查（只读）：`dismiss` 先 `phase = .closing`、移除监视器/观察者、`isPresented = false`，
  再 `sleep(closeDuration)` → `orderOut()` → `assertSharingType()` → `sleep(settleDelay)` → 释放 model/surface → 完成回调；
  上限 `0.18 + 0.06 = 0.24s < 0.25s`；`didDispatch` 与 `isDismissing` 保证动作只执行一次。
- not-run: 真实快捷键、区域/窗口/全屏截图与录屏首帧“不入镜”、多屏/接缝、VoiceOver、性能
  （`user manual validation in a future GUI session`；用户本轮禁止 GUI 与测试）。


### Task 3.1: `NSPanel` 表面

**Files:**
- Create: `App/SnapGlass/Sources/FogMenu/FogMenuPanel.swift`

**Interfaces:**
- Consumes: `FogMenuSurface`、`FogMenuModel`、`FogMenuView`。
- Produces: `FogMenuPanel: NSPanel, FogMenuSurface`。

- [x] **Step 1: 实现面板**

- `styleMask = [.borderless, .nonactivatingPanel]`；`level = .popUpMenu`；
  `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]`；
  `isOpaque = false`、`backgroundColor = .clear`、`hasShadow = false`、`hidesOnDeactivate = false`、
  `isReleasedWhenClosed = false`、`animationBehavior = .none`、`acceptsMouseMovedEvents = true`。
- `canBecomeKey = true`（仅当 `model != nil`）、`canBecomeMain = false`。
- `model` 的 `didSet` 重建 `NSHostingView(rootView: FogMenuView(...))`，
  `sizingOptions = []`，`focusRingType = .none`。
- `present(at:)`：按 `model.style.panelDiameter` 设 frame，`orderFrontRegardless()`，
  重设 `sharingType = ShowcaseMode.isEnabled ? .readOnly : .none`，`makeKey()`，
  下一 runloop 把 `model.isPresented = true`。
- `orderOut()`：`super.orderOut(nil)`，再次 `assertSharingType()`。
- `override func constrainFrameRect` 返回原 rect。
- 所有 public 成员写 DocC；文件不超过 300 行。

- [x] **Step 2: 编译**

Run: 同 P2 Task 2.1 Step 2。
Expected: BUILD SUCCEEDED（此时还没接线，功能不可见）。

- [x] **Step 3: 自查（不提交）**

Run: `git diff --stat -- App/SnapGlass/Sources/FogMenu`.

### Task 3.2: 控制器状态机与关闭后执行

**Files:**
- Create: `App/SnapGlass/Sources/FogMenu/FogMenuController.swift`

**Interfaces:**
- Consumes: `FogMenuSurface`、`FogMenuActionDispatching`、`FogMenuLayout`、`FogMenuPreferences`、
  `ScreenshotShelfDisplayFollowPolicy`、`ScreenshotShelfGeometry`。
- Produces: `FogMenuController.toggle/present/dismiss/activate`。

- [x] **Step 1: 实现**

- 依赖：`screenFrames` / `visibleFrames`（见 Interface Decisions）。
- `present()` 内：
  `nearestDisplayIndex(for: pointer, displayFrames: frames)` → index；
  `effectiveVisibleFrame(visibleFrame: visibleFrames[i], screenFrame: frames[i])`；
  两数组数量不一致时用 `frames[i]` 兜底，避免越界；无 frame 时放弃打开；
  `style.fitted(in: available, margin: 12)`；
  `clampedOrigin(preferredCenter: pointer, panelSize: d, visibleFrame: available, margin: 12)`。
- 状态：`enum Phase { case closed, open, closing }`；`toggle()`：closed→present，否则 dismiss(nil)。
- `present()` 守卫：`FogMenuPresentationPolicy.canOpen`；已打开/关闭中直接返回。
  构建 `FogMenuModel`：items 来自 `FogMenuAvailabilityPolicy.items`，effects 来自
  `FogMenuEffectPolicy.resolve(style:reduceMotion:reduceTransparency:)`。
  设置 surface 的 model/callbacks；`surface.present(at: origin)`；安装监视器/观察者；
  phase = .open。
- `activate(index:)`：guard phase == .open、index 有效、item 可用；捕获 action；
  `dismiss { [weak self] in self?.dispatcher()?.performFogMenuAction(action) }`。
- `dismiss(then:)`：guard phase != .closed；phase = .closing；移除监视器/观察者；
  `model.isPresented = false`；`await sleep(effects.closeDuration)`；`surface.orderOut()`；
  `surface.assertSharingType()`；`await sleep(effects.settleDelay)`；nil model/surface；
  phase = .closed；`completion?()`。重复调用必须幂等；激活只能发生一次（`didDispatch` 标记）。
- 键盘 monitor：Esc/方向/Tab/Return/Space/数字键，按规格 3.4；带 `⌘/⌥/⌃` 的键放行。
- 全局鼠标 monitor：down → `dismiss(nil)`。
- 通知观察者：规格 8.3 全部（含面板 `didResignKey`，在 `makeKey()` 之后安装，避免打开瞬间误关）；
  每个回调 `Task { @MainActor in self?.dismiss(nil) }`。
  `didActivateApplicationNotification` 先判断被激活的 App 不是 SnapGlass。
- 打开后发一次 `NSAccessibility` 公告：「Quick menu, N actions」；VoiceOver 关闭时系统忽略。
- 文件不超过 450 行；复杂分支拆 `FogMenuController+Monitors.swift` / `+Placement.swift`。

- [x] **Step 2: 编译**

Run: 同 P2 Task 2.1 Step 2。
Expected: BUILD SUCCEEDED。

- [x] **Step 3: 实现者自查关闭顺序（只读，不是评审）**

实现者只读检查自己的 `dismiss`/`activate`：dispatch 必须在 `orderOut` 与 `settleDelay` 之后；
`didDispatch` 防重复；所有 monitor/observer 在关闭时移除。**不运行测试。**
主代理的静态复核只在 P6 做一次。

- [x] **Step 4: 自查（不提交）**

Run: `git diff --stat -- App/SnapGlass/Sources/FogMenu`.

### Task 3.3: 接线热键与动作分发

**Files:**
- Create: `App/SnapGlass/Sources/MenuBar/CaptureViewModel+FogMenu.swift`
- Modify: `App/SnapGlass/Sources/MenuBar/CaptureViewModel.swift`

**Interfaces:**
- Consumes: `FogMenuController`、`FogMenuActionDispatching`。
- Produces: `CaptureViewModel.toggleFogMenu()`、协议实现。

- [x] **Step 1: 实现**

- `CaptureViewModel` 增加：
  ```swift
  lazy var fogMenuController = FogMenuController(
      surfaceFactory: { FogMenuPanel() },
      dispatcher: { [weak self] in self }
  )
  ```
- 扩展实现：
  ```swift
  func fogMenuAvailability() -> FogMenuAvailabilityInput {
      .init(
          isCapturing: isCapturing,
          isScrollCaptureActive: isScrollCaptureActive,
          canStartRecording: canStartRecording,
          isScreenshotShelfEnabled: isScreenshotShelfEnabled,
          canToggleScreenshotShelf: canToggleScreenshotShelf,
          isScreenshotShelfBlockedByEditor: screenshotShelfManager.isEditingSuppressed
      )
  }
  func performFogMenuAction(_ action: FogMenuActionID) {
      switch action {
      case .area: captureArea()
      case .window: captureWindow()
      case .fullscreen: captureFullscreen()
      case .screenRecording: startRecording()
      case .audioRecording: Task { await startDefaultAudioRecording() }
      case .clipboardOCR: ocrFromClipboard()
      case .screenshotShelf: toggleScreenshotShelf()
      case .history:
          if let openWindow { AppWindowPresenter.present(id: "history") { openWindow("history") } }
      }
  }
  func toggleFogMenu() { fogMenuController.toggle() }
  ```
- `setupHotKeys()` 增加 `HotKeyManager.shared.onFogQuickMenu = { [weak self] in self?.toggleFogMenu() }`。
- 不改现有 6 个回调。

- [x] **Step 2: 编译**

Run: 同 P2 Task 2.1 Step 2。
Expected: BUILD SUCCEEDED。

- [x] **Step 3: 记录未运行项**

把「真实快捷键、区域截图无菜单、录屏首帧无菜单」写进 P3 Evidence：
`not-run: user manual validation in a future GUI session`。代理本轮不启动 GUI、不代做人工验收。
把 P3 改 `done`。

---

## Phase 4 — 设置、冲突检测、菜单栏入口与文档

**阶段边界：** 只改设置/菜单栏/冲突展示/本地化/CHANGELOG/两份 Docs。
不改面板/控制器/几何。
**阶段门禁：** App 编译成功。设置交互与多语言本轮不运行、不代做。

### Sheet P4 — 设置、冲突检测、菜单栏入口与文档（2026-11-30）

- 目标：让用户能开关菜单、改快捷键并看见冲突、选 4–8 项与顺序；菜单栏提供与快捷键同一入口；补齐四语言、CHANGELOG 与架构/测试文档。
- 允许文件：
  - `App/SnapGlass/Sources/Windows/ShortcutConflictPresentation.swift`（新）
  - `App/SnapGlass/Sources/Windows/QuickMenuPreferencesCard.swift`（新）
  - `App/SnapGlass/Sources/Windows/GuidePages/ShortcutsPage.swift`（改：改用共享展示）
  - `App/SnapGlass/Sources/Launch/ShortcutConflictProbe.swift`（改：`allSlots`）
  - `App/SnapGlass/Sources/Windows/PreferencesView.swift`（改：插入卡片）
  - `App/SnapGlass/Sources/MenuBar/MenuBarView.swift`（改：入口）
  - 四语言 `Localizable.strings`（改：9 个设置键；冲突文案已有，复用）
  - `CHANGELOG.md`、`Docs/ARCHITECTURE.md`、`Docs/TESTING.md`（改）
- 锁定接口：`ShortcutConflictPresentation.badge(for:)` / `.message(for:)`；`ShortcutConflictProbe.allSlots`。
  既有 `slots`、文案、颜色、引导页行为保持不变。
- 实现清单：
  1. 抽取 `ConflictBadge`/`badge(for:)`/`message(for:)` 到共享枚举；`ShortcutsPage` 改为调用，删除本地副本。
  2. `allSlots` 覆盖 8 个槽位（6 个原有 + 音频 + fog），`otherAssignments(excluding:)` 改用它；DEBUG 断言 rawValue 唯一。
  3. `QuickMenuPreferencesCard`：开关、`KeyboardShortcuts.Recorder`、冲突徽标+说明（空快捷键显示 `No shortcut set.`）、
     `Stepper 4...8`、8 行顺序列表（超出数量标 `Hidden` 并降透明度、上/下移按钮带 VO label）、`Reset Quick Menu`；
     任一项变化即 `FogMenuPreferences.save` + `HotKeyManager.shared.refreshFogMenuRegistration()`。
     状态用单个 `@State configuration`（`onChange` 落盘），避免 `@AppStorage` 与本地副本双写不一致。
  4. `PreferencesView` 的 `ShortcutsPreferencesView` 在 `globalShortcutsCard` 之后插入卡片。
  5. `MenuBarView` 在启用时插入 `Quick Menu`，绑定 `toggleFogMenu()`、`.globalKeyboardShortcut(.fogQuickMenu)`；
     现有菜单项顺序与快捷键不动。
  6. 四语言 9 键；CHANGELOG 写 Unreleased Added；ARCHITECTURE 增「深雾快捷菜单」；TESTING 注明本轮未新增自动化测试。
- 验证命令：`xcodegen generate` + `xcodebuild ... build`；四语言只逐条目视核对，不运行 `check-localization.sh`。
- 退出证据：本 Sheet 下方 `Evidence P4`。
- 回滚：删除 2 个新文件，`git checkout --` 其余 7 个被改文件；不 `git reset` 全仓。

#### Evidence P4

- `xcodegen generate` exit=0；`xcodebuild … build` exit=0，`** BUILD SUCCEEDED **`，
  `FogMenu` / `QuickMenuPreferencesCard` / `ShortcutConflictPresentation` 相关警告 0 条。
- 四语言静态核对（脚本只读比对，不运行 `check-localization.sh`）：`// MARK: - Quick Menu` 段在
  `en` / `zh-Hans` / `ja` / `ko` 四份文件中均为 19 个键、顺序一致、无缺失/多余/重复；占位符只有 `%d`（播报）与 `%@`（上移/下移）。
- 冲突检测扩展：`allSlots` 覆盖 8 个槽位，`otherAssignments` 改用 `allSlots`，`slots`（引导页 3 项）保持不变；DEBUG 断言 rawValue 唯一。
- 设置卡片偏差（已记入 Sheet）：未使用 `@AppStorage` 双写开关，改为单个 `@State configuration` + `onChange` 落盘，
  避免卡片与 defaults 两份状态互相覆盖；`MenuBarView` 仍用 `@AppStorage` 读同一键，因此菜单栏入口即时跟随。
- not-run: 设置页真实交互、快捷键录制/冲突探针的真实第三方占用、`check-localization.sh`、多语言界面
  （用户本轮禁止 GUI 与脚本；规格 §13 同）。


### Task 4.1: 冲突展示共享与 `allSlots`

**Files:**
- Create: `App/SnapGlass/Sources/Windows/ShortcutConflictPresentation.swift`
- Modify: `App/SnapGlass/Sources/Windows/GuidePages/ShortcutsPage.swift`
- Modify: `App/SnapGlass/Sources/Launch/ShortcutConflictProbe.swift`

**Interfaces:**
- Produces: `ShortcutConflictPresentation.badge(for:)` / `.message(for:)`；
  `ShortcutConflictProbe.allSlots`。

- [x] **Step 1: 抽取展示**

把 `GuideShortcutRow` 里的 `ConflictBadge`、`badge(for:)`、`message(for:)` 移到
`ShortcutConflictPresentation`（返回同样的 symbol/tint/labelKey 与文案），引导页改为调用它。
行为、文案、颜色保持不变。

- [x] **Step 2: 扩展槽位**

- `slots` 保持引导页 3 项不变。
- 新增 `allSlots`：`captureArea`、`captureWindow`、`captureFullscreen`、`ocrFromClipboard`、
  `screenshotShelf`、`screenRecording`、`audioRecording`、`fogQuickMenu`。
- `otherAssignments(excluding:)` 改用 `allSlots`。
- 加 DEBUG `assert`：`allSlots` 的 `name.rawValue` 不重复。

- [x] **Step 3: 编译**

Run: 同 P2 Task 2.1 Step 2。
Expected: BUILD SUCCEEDED。

### Task 4.2: Quick Menu 设置卡片

**Files:**
- Create: `App/SnapGlass/Sources/Windows/QuickMenuPreferencesCard.swift`
- Modify: `App/SnapGlass/Sources/Windows/PreferencesView.swift`

**Interfaces:**
- Consumes: `FogMenuPreferences`、`ShortcutConflictProbe`、`ShortcutConflictPresentation`。
- Produces: 设置卡片。

- [x] **Step 1: 实现卡片**

- `@AppStorage(PreferenceKeys.fogMenuEnabled)` 驱动开关；`@State var configuration` 从
  `FogMenuPreferences.load()` 初始化，`.onChange(of:)` 保存。
- 录制器：`KeyboardShortcuts.Recorder(for: .fogQuickMenu, onChange: { _ in refreshConflict() })`。
- 冲突：`ShortcutConflictProbe.probe(KeyboardShortcuts.getShortcut(for: .fogQuickMenu), for: .fogQuickMenu)`；
  用共享展示渲染徽标 + 说明；空快捷键显示「No shortcut set.」。
- 数量：`Stepper(value: $configuration.itemCount, in: 4...8)`。
- 顺序：`ForEach(configuration.order)` 行；上/下移按钮改数组并保存；索引 ≥ 数量的行显示
  「Hidden」并 `opacity(0.5)`；按钮有 VO label。
- Reset：`FogMenuPreferences.reset()`、`KeyboardShortcuts.reset(.fogQuickMenu)`、刷新本地 state。
- 开启/关闭时调用 `HotKeyManager.shared.refreshFogMenuRegistration()`。
- 说明文案：不可用项保留位置并退灰。

- [x] **Step 2: 插入设置页**

`PreferencesView.swift` 的 `ShortcutsPreferencesView` 在 `globalShortcutsCard` 后加
`QuickMenuPreferencesCard()`。不把卡片内容塞进 `PreferencesView.swift`。

- [x] **Step 3: 编译**

Run: 同 P2 Task 2.1 Step 2。
Expected: BUILD SUCCEEDED。

### Task 4.3: 菜单栏入口

**Files:**
- Modify: `App/SnapGlass/Sources/MenuBar/MenuBarView.swift`

- [x] **Step 1: 实现**

增加 `@AppStorage(PreferenceKeys.fogMenuEnabled) private var fogMenuEnabled = PreferenceDefaults.fogMenuEnabled`；
在全屏截图动作后加：

```swift
if fogMenuEnabled {
    Button("Quick Menu") { viewModel.toggleFogMenu() }
        .globalKeyboardShortcut(.fogQuickMenu)
}
```

不改变现有菜单项顺序与快捷键。

- [x] **Step 2: 编译**

Run: 同 P2 Task 2.1 Step 2。
Expected: BUILD SUCCEEDED。

### Task 4.4: 四语言、CHANGELOG、Docs

**Files:**
- Modify: `App/SnapGlass/Resources/{en,zh-Hans,ja,ko}.lproj/Localizable.strings`
- Modify: `CHANGELOG.md`
- Modify: `Docs/ARCHITECTURE.md`、`Docs/TESTING.md`

- [x] **Step 1: 补齐设置/菜单栏文案**

至少这些键（四语言，占位符一致）：
`Quick Menu`、`Enable Quick Menu`、`Show a quick menu of actions at the pointer.`、
`Actions`、`Unavailable actions keep their position and appear dimmed.`、
`No shortcut set.`、`Hidden`、`Move %@ up`、`Move %@ down`、`Reset Quick Menu`、
`Open Quick Menu Preview`、预览用的 `Diameter`/`Ring radius`/`Fade start`/`Fade end`/
`Rest opacity`/`Highlighted opacity`/`Dimmed opacity`/`Simulate reduced motion`/
`Simulate reduced transparency`/`Copy Diagnostics`/`Export PNG…`。

- [x] **Step 2: CHANGELOG**

在 `## [Unreleased]` 的 `### Added` 下写一条中文条目：深雾快捷菜单、默认快捷键、
4–8 项可配置、不可用项不重排、动作前关闭不入镜、降低动效/透明度、四语言。
明确「未新增权限」「不保证第三方录屏排除」。

- [x] **Step 3: Docs**

`Docs/ARCHITECTURE.md` 加一节「深雾快捷菜单」：SharedKit 纯模型 + App 面板/控制器 + 关闭顺序。
`Docs/TESTING.md` 加一行说明：本轮未新增自动化测试，真实快捷键/多屏/VoiceOver 由用户未来人工验证。

- [x] **Step 4: 编译 + 静态核对**

Run: 同 P2 Task 2.1 Step 2。
目视核对四个 `.lproj` 的键与占位符；**不运行** `check-localization.sh`。
把 P4 改 `done`，Evidence 写 `not-run: settings interaction / localization script`。

---

## Phase 5 — DEBUG 预览、无障碍与边界加固

**阶段边界：** 只改 `FogMenuPreviewPanel.swift`、`DeveloperPreferencesView.swift`、
FogMenu 视图/控制器的无障碍与边界修补、四语言预览文案。不改业务动作。
**阶段门禁：** DEBUG 编译成功。预览操作/导出/复制诊断本轮不运行。

### Sheet P5 — DEBUG 预览、无障碍与边界加固（2026-11-30）

- 目标：给开发者在合成背景上真实托管 `FogMenuView` 的调参预览（不截屏、不进入 Release），并收口无障碍与多屏/关闭边界。
- 允许文件：
  - `App/SnapGlass/Sources/FogMenu/FogMenuPreviewPanel.swift`（新，整文件 `#if DEBUG`）
  - `App/SnapGlass/Sources/Windows/DeveloperPreferencesView.swift`（改：`#if DEBUG` 入口）
  - `App/SnapGlass/Sources/FogMenu/FogMenuView.swift`（改：中心原因对比度）
  - `App/SnapGlass/Sources/FogMenu/FogMenuItemView.swift`（改：不可用点击上报控制器以播报原因）
  - `App/SnapGlass/Sources/FogMenu/FogMenuController.swift`（改：边界/无障碍修补，如需要）
  - `App/SnapGlass/Sources/FogMenu/FogMenuKeyCommand.swift`（新：从控制器抽出的纯按键解码，见「范围变更」）
  - 四语言 `Localizable.strings`（改：17 个预览键）
- 范围变更（2026-11-30，实现中声明）：控制器抽出纯按键解码到 `FogMenuKeyCommand.swift`。
  原因：`FogMenuController.swift` 达 575 行、其中 459 行非注释，超过计划的 450 行上限；
  该解码与项目既有 `ScreenshotShelfKeyboardCommand` 同构，且不接触控制器状态，抽出后控制器回到 ~400 行。
  行为不变，仅移动代码。
- 锁定接口：`FogMenuPreviewPresenter.show()`。预览只读模型与视图，不调用任何业务动作。
- 实现清单：
  1. `FogMenuPreviewPanel`：`NSPanel(.titled, .closable, .resizable)`，左侧合成渐变+色块（**不是屏幕截图**）上居中真实 `FogMenuView`；
     右侧检查器：数量 4–8、`Diameter`/`Ring radius`/`Fade start`/`Fade end`/`Rest opacity`/`Dimmed opacity`/`Unavailable opacity`/`Dead zone` 滑杆、
     `Simulate reduced motion`/`Simulate reduced transparency`、语言 en/zh-Hans/ja/ko、`Simulate unavailable`、
     `Copy Diagnostics`（JSON 写剪贴板）、`Export PNG…`（`ImageRenderer` 写 PNG，不截屏）。
     **不提供 `Highlighted opacity`**：`FogMenuVisualStyle` 没有该 token（高亮固定 1.0），不新增 token。
  2. 预览模型每次父视图刷新重建并把 `isPresented = true`；hover 仍走真实 `FogMenuView`。
  3. 不可用项点击改为上报 `onSelect`，由控制器设置高亮并播报原因——保持“不关闭、不执行”，同时不再静默。
  4. 边界：控制器已有无屏/帧无效/可见区为空/面板大于屏/帧数组长度不一致的保护，本阶段只复核并补齐必要守卫，不改几何算法。
  5. `DeveloperPreferencesView` 在 devMode 卡片内加 `#if DEBUG` 按钮 `Open Quick Menu Preview`。
- 验证命令：`xcodegen generate` + `xcodebuild ... build`（Debug）。
- 退出证据：本 Sheet 下方 `Evidence P5`。
- 回滚：删除新文件、还原 4 个被改文件；不 `git reset` 全仓。

#### Evidence P5

- `xcodegen generate` exit=0；`xcodebuild … build`（Debug）exit=0，`** BUILD SUCCEEDED **`；
  `DerivedData/.../Objects-normal/arm64/FogMenuPreviewPanel.o` 生成，确认预览文件进入 Debug 编译。
- 首轮 preBuild SwiftLint 报 1 条 `optional_data_string_conversion`（`String(decoding:as:)`）→ 改为可失败的
  `String(bytes:encoding:)`，复跑 0 条 `FogMenu` / `DeveloperPreferencesView` 相关警告。
- 预览只读：不调用 `CaptureViewModel`、不取屏幕像素；`ImageRenderer` 离屏渲染，材料层在导出中可能呈平面（已写在注释与风险）。
  依计划未提供 `Highlighted opacity` 滑杆：`FogMenuVisualStyle` 没有该 token，高亮固定 1.0，不新增 token。
- Release 泄漏检查（静态）：整份 `FogMenuPreviewPanel.swift` 由 `#if DEBUG` 包住，`DeveloperPreferencesView` 的入口同样在
  `#if DEBUG` 内，Release 源码路径不含预览类型。
- 无障碍/边界收口：不可用项确认改为上报控制器（设高亮 + 播报原因，仍不关闭不执行）；中心原因对比度 0.75 → 0.85；
  控制器无屏/帧无效/可见区为空/帧数组长度不一致/面板大于屏的保护已在 P3 实现并复核。
- 文件规模收口（范围变更见 Sheet P5）：`FogMenuController.swift` 由 575 行（459 非注释）抽出纯按键解码到
  `FogMenuKeyCommand.swift` 后为 512 行（413 非注释），回到计划 450 行（非注释口径）以内；再复跑
  `xcodegen generate` exit=0、`xcodebuild … build` exit=0、`** BUILD SUCCEEDED **`、`FogMenu` 相关警告 0 条。
- not-run: 拖动滑杆、切换降动效/降透明度、导出 PNG、复制诊断、VoiceOver 树、多屏/接缝/负坐标、
  真实“不入镜”与性能（用户本轮禁止 GUI 与测试；规格 §13 同）。


### Task 5.1: DEBUG 预览面板

**Files:**
- Create: `App/SnapGlass/Sources/FogMenu/FogMenuPreviewPanel.swift`
- Modify: `App/SnapGlass/Sources/Windows/DeveloperPreferencesView.swift`

**Interfaces:**
- Consumes: `FogMenuView`、`FogMenuModel`、`FogMenuVisualStyle`、`FogMenuEffectPolicy`。
- Produces: `FogMenuPreviewPresenter.show()`（`#if DEBUG`）。

- [x] **Step 1: 实现**

- `#if DEBUG` 包住整个文件；`FogMenuPreviewPanel` 是普通可缩放 `NSPanel`
  （`.titled, .closable, .resizable`），不进入生产构建路径。
- 左侧：合成背景（渐变 + 几个色块，**不是屏幕截图**）上居中放真实 `FogMenuView`。
- 右侧检查器：
  - 数量 4...8；
  - `Diameter`、`Ring radius`、`Fade start`、`Fade end`、`Rest opacity`、
    `Highlighted opacity`、`Dimmed opacity` 滑杆，绑定 `@State style` 副本；
  - `Simulate reduced motion`、`Simulate reduced transparency` 开关；
  - 语言选择（en/zh-Hans/ja/ko）；
  - 「Simulate unavailable」选择一项，验证退灰与原因；
  - 「Copy Diagnostics」把 style/config/effects/items 以 JSON 写入剪贴板；
  - 「Export PNG…」用 `NSHostingView.cacheDisplay` 或 `ImageRenderer` 写 PNG，不截屏。
- `FogMenuPreviewPresenter` 持有单例面板；关闭后置 nil。
- `DeveloperPreferencesView` 在 `devMode` 卡片里加 `#if DEBUG` 按钮
  「Open Quick Menu Preview」。

- [x] **Step 2: 编译**

Run: 同 P2 Task 2.1 Step 2。
Expected: BUILD SUCCEEDED。

- [x] **Step 3: 记录未运行项**

「拖动滑杆、切换降动效/透明度、导出 PNG、复制 JSON」写进 P5 Evidence：
`not-run: user manual validation in a future GUI session`。

### Task 5.2: 无障碍与边界加固

**Files:**
- Modify: `App/SnapGlass/Sources/FogMenu/FogMenuView.swift`
- Modify: `App/SnapGlass/Sources/FogMenu/FogMenuItemView.swift`
- Modify: `App/SnapGlass/Sources/FogMenu/FogMenuController.swift`

- [x] **Step 1: 无障碍收口**

- 根 `accessibilityElement(children: .contain)`、label；打开时 announcement。
- 图标 label/value/hint/trait；中心名称 hidden。
- 键盘：方向/Tab/Return/Space/数字键；`Esc` 优先；带修饰键放行。
- 降低动效：视图动画兜底 + 控制器时长 0；降低透明度：不透明表面。
- 对比：不可用项 `unavailableOpacity` 不低到不可读；中心名称始终满对比。

- [x] **Step 2: 边界收口**

- 选屏：负坐标、接缝、单屏、无屏。
- 夹取：四角、小屏、面板大于屏。
- 关闭：切 App、切 Space、锁屏、休眠、屏幕参数变化、App 退出、重复 toggle。
- 释放：关闭后 surface/model nil；监视器/观察者全部移除。
- 若控制器文件超 450 行，拆 `FogMenuController+Monitors.swift` 与 `+Placement.swift`。

- [x] **Step 3: 编译**

Run: 同 P2 Task 2.1 Step 2。
Expected: BUILD SUCCEEDED。
把 P5 改 `done`，Evidence 写 `not-run: accessibility tree / VoiceOver / edge-case behavior`。

---

## Phase 6 — 编译检查、diff 范围与交接

**阶段边界：** 只做必要编译、修编译暴露的问题、更新本文件 Evidence。
不新增功能、不重构、不跑测试、不做独立复核。

### Sheet P6 — 主代理复核修正（2026-11-30）

- 背景：主代理已完成唯一一次静态复核，确认其余实现可用；本轮只修下列四项并重新编译，不扩展功能、不重构、不跑测试。
- 允许文件：
  - `App/SnapGlass/Sources/FogMenu/FogMenuPanel.swift`
  - `App/SnapGlass/Sources/Launch/ShortcutConflictProbe.swift`
  - `App/SnapGlass/Sources/FogMenu/FogMenuController.swift`
  - `App/SnapGlass/Sources/MenuBar/CaptureViewModel+FogMenu.swift`
  - 本计划文件（P6 记录）
- 修正项：
  1. **录屏排除**：`FogMenuPanel.present(at:)` 在 `orderFrontRegardless()` 之后（`windowNumber` 已有效）调用
     `RecordingWindowExclusionRegistry.shared.register(self)`；`orderOut()` 先按 `windowNumber` 调
     `unregister(CGWindowID(windowNumber))`，再 `super.orderOut(nil)`；`sharingType` 重设保持不变；
     `windowNumber <= 0` 时跳过，不崩溃。理由：菜单允许在录屏中打开，其他应用自有面板都注册排除，否则会入镜。
  2. **冲突探针**：`ShortcutConflictProbe.probe(_:for:)` 的 `wasEnabled` 改用 `KeyboardShortcuts.isEnabled(for: name)`，
     只在原本真正启用时恢复 `enable`；`disable → probe → 条件恢复` 的顺序不变，避免探测一个已关闭的槽位时把热键重新注册。
  3. **键盘**：`FogMenuController.handleKeyDown` 在 `FogMenuKeyCommand.command(for:)` 返回 `nil` 且事件含
     `⌘/⌃/⌥` 时先 `dismiss(then: nil)` 再返回 `false` 放行；不吞修饰键组合，不影响纯方向/数字/Esc/Return。
     避免菜单打开时按其他全局截图/录屏快捷键导致菜单滞留或入镜。
  4. **注释**：`CaptureViewModel+FogMenu.performFogMenuAction` 的文档改为“控制器拒绝并解释不可用项，不过滤数组”，
     与实现一致。
- 验证命令：`swift build`；`xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug -destination 'platform=macOS' build`。
- 退出证据：本 Sheet 下方 `Evidence P6`。
- 回滚：`git checkout --` 上述四个 App 文件；计划文件保留记录；不 `git reset` 全仓。
- 状态：编译与复核修正完成；Task 6.2 的交接说明留给主代理汇总（本记录不替代交接）。

#### Evidence P6

- `swift build`（仓库根）exit=0 → `Build complete! (0.15s)`。
- `xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug -destination 'platform=macOS' build`
  exit=0 → `** BUILD SUCCEEDED **`；`error:` 0 条，`FogMenu` / `ShortcutConflictProbe` / `CaptureViewModel+FogMenu`
  相关警告 0 条。
- 只读核对：
  - `FogMenuPanel`：`register` 只在 `orderFrontRegardless()` 后调用一次；`unregister` 用 `windowNumber > 0` 守卫并先于
    `super.orderOut(nil)`；`assertSharingType()` 仍在 `present` 与 `orderOut` 两条路径上。
  - `ShortcutConflictProbe`：`isEnabled(for:)` 判定 → `disable` → `probe` → 条件 `enable`；引导页 `slots` 与 `allSlots` 未改。
  - `FogMenuController`：修饰键放行分支只在解码失败时生效，`dismiss` 先于返回 `false`；纯方向/数字/Esc/Return 仍由
    `FogMenuKeyCommand` 命中并返回 `true`。
  - 已知边界（如实保留）：Carbon 注册的全局热键（含 SnapGlass 自身六个快捷键）在窗口服务器层被消费，不会到达本地
    `keyDown` 监视器；这类按键下菜单收不到事件，“不入镜”仍由 `sharingType = .none` 保证。本次修正覆盖的是会到达
    面板 key window 的修饰键组合（如 ⌘W / ⌘Q / ⌘S 及经过事件流的其他命令）。
- not-run: 任何测试、lint、本地化脚本、GUI、真实录屏排除与快捷键行为、Release 构建（用户本轮明确禁止；留待人工验收）。

### Task 6.1: 必要编译检查

- [x] **Step 1: 包编译**

```bash
swift build
```
Expected: 编译通过。记录关键输出；不以警告为门禁。

- [x] **Step 2: App 编译**

```bash
xcodegen generate
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' build
```
Expected: BUILD SUCCEEDED。

- [x] **Step 3: 只读范围检查**

```bash
git status --short
git diff --stat
```
Expected: 只有本计划允许的文件；`.xcodeproj` 仅由 `xcodegen` 重新生成（不手改）。

- [x] **Step 4: 主代理一次静态复核**

主代理只读 diff，按 `Review Focus` 五点检查；不运行测试、不做第二次实现评审。
检查结果追加到 P6 Sheet。把 P6 改 `done`，Evidence 必须包含：
`not-run: unit/render/controller tests, lint, localization script, GUI, multi-display, performance, VoiceOver`。

### Task 6.2: 交接说明

- [x] **Step 1: 在 P6 Sheet 写「交接」**

- 已完成阶段与编译证据：P1–P6 全部完成；主代理复核后仅做四项最小修正，复跑
  `swift build` 与 Debug App 构建均 exit=0（`Build complete!`、`** BUILD SUCCEEDED **`）。
- **未运行项清单**（不得写成“通过”）：
  单元/渲染/控制器测试、全量 lint、`check-localization.sh`、基线、专项性能评测；
- **需用户未来人工验证**：真实快捷键、多屏/接缝/负坐标、入镜、性能、VoiceOver、
  降低动效/透明度、设置交互；
- 已知风险（规格 §14）：非激活面板在个别输入法/远程桌面下可能拿不到键盘焦点；
  `maskImage` 在不同系统版本的观感差异；菜单栏入口打开时状态菜单可能抢 key；
  边缘夹取后光标不在圆心，方向手感需实测。
- 下一步：工作树保持未提交，由用户决定是否提交/发版；本轮不新建报告文件。

---

## Commands（本轮只允许这些）

```bash
# 包编译 / 类型检查
swift build

# 生成工程（只在需要时）
xcodegen generate

# App 编译 / 类型检查
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' build
```

**明确不运行**：

```text
swift test ...
xcodebuild test ...
scripts/test.sh
scripts/agent-test.sh
check-swift-format.sh
swiftlint lint
check-localization.sh
任何 GUI 自动化、截图、VoiceOver 自动化、性能剖析
```

---

## 未运行验证与风险（必须如实保留）

| ID | 未运行项 | 影响 | 处理 |
|---|---|---|---|
| V1 | 所有单元测试 | 配置清洗、可用性、几何、动效策略的行为未被自动验证 | 主代理静态复核；列为风险 |
| V2 | 离屏渲染测试 | 尺寸/渐隐/高亮对比未被验证 | 用户未来人工看预览/菜单 |
| V3 | 控制器测试 | 关闭顺序、重复触发、夹取未被自动验证 | 主代理只读检查 `dismiss`/`activate` |
| V4 | 全量 lint / 格式脚本 | 可能存在风格/长度违规 | 主代理静态复核；不声称通过 |
| V5 | `check-localization.sh` | 四语言键可能漏/不一致 | 主代理逐条目视核对 |
| V6 | 真实快捷键 / 多屏 / 入镜 | 交互与采集排除未被实测 | **用户未来人工验证**；代理本轮不代做 |
| V7 | 性能 / VoiceOver | 首开延迟、焦点遍历未测 | **用户未来人工验证**；列为风险 |
| V8 | 基线 | 既有功能回归未知 | 不声称无回归 |

**任何“通过”只能指编译通过；功能、视觉、可访问性、入镜均未验证。**

---

## Manual Validation（用户未来执行，不是本轮代理任务）

以下只作为交付说明，代理本轮不执行、不代做、不记录为通过：

1. `⌃⌥Space` 在 Finder、Safari、全屏 App 中各打开一次；前台 App 不变。
2. 4/6/8 三种数量：图标均匀、无环、无扇区线、边缘渐隐明显。
3. 指针在中心不动：无高亮；移到图标：该图标高亮、其余退灰；中心名称正确。
4. 单击执行；Esc 关闭；点空白关闭；再按快捷键关闭；切换 App/Space 关闭。
5. 区域/窗口/全屏截图结果、录屏首帧/末帧均无菜单。
6. 双屏（含上下错位/负坐标）各打开一次；面板完整在指针屏，不跨屏。
7. 系统开启「降低动效」：无缩放；开启「降低透明度」：无毛玻璃；两者同时：瞬现、不透明。
8. VoiceOver：读出「Quick Menu」、8 个动作、不可用原因；Tab/方向/Return 可完成。
9. 设置：改数量、顺序、快捷键；清空快捷键；制造冲突；菜单立即生效。
10. 录制中打开：录制类退灰，截图类可用；不可用项位置不变。

---

## Out of Scope / 遗留风险

- 第三方录屏软件可能录到面板；不在 SnapGlass 控制内。
- 实时径向模糊不做；材质观感随壁纸/显示器变化。
- 非激活面板的键盘焦点在个别输入法/远程桌面下可能失效；鼠标路径仍可用。
- VoiceOver 遍历顺序只由用户未来人工验证。
- `settleDelay` 是经验值；`sharingType = .none` 是兜底。
- 未采用 macOS 26 Liquid Glass；未来单独评估。
- 不新增 package/scheme/CI；若未来规模超出 SharedKit，另开迁移计划。
- 本轮没有新增自动化测试，也没有运行任何测试；回归风险由主代理静态复核与用户未来人工验证承担。

---

## Plan Self-Check

- **Spec coverage:** G1–G10 → P1（模型/配置/几何/视觉）、P2（视觉/无障碍）、P3（热键/关闭/动作）、
  P4（设置/冲突/入口/文案）、P5（预览/加固）、P6（编译/交接）。
- **No test requirement:** 所有阶段只要求 `swift build` 或 `xcodebuild ... build`；
  测试、lint、本地化脚本、GUI、性能、VoiceOver 全部列为未运行并明确不代做。
- **Type consistency:** `FogMenuActionID`、`FogMenuConfiguration`、`FogMenuAvailabilityInput`、
  `FogMenuVisualStyle`、`FogMenuResolvedEffects`、`FogMenuController` 的签名在规格与计划中一致。
- **Review Focus:** 五点均为主代理静态复核项，不写测试。
- **Proportion:** 计划按阶段与任务拆分，代码只给签名与算法，不写完整实现。
