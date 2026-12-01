# SnapGlass「深雾快捷菜单」设计规格

- 状态：规格已落版，待分阶段实施；本轮只写文档，不改产品代码
- 日期：2026-11-30
- 分支：`feature/fog-quick-menu`
- Base：`eac8c0a`（与 `main` 同点）
- 范围：`Packages/SharedKit`、`App/SnapGlass/Sources/FogMenu`、`App/SnapGlass/Sources/MenuBar`、
  `App/SnapGlass/Sources/Windows`、`App/SnapGlass/Sources/Launch/ShortcutConflictProbe.swift`、
  四语言 `Localizable.strings`、`CHANGELOG.md`；**不修改 `project.yml`**
- 证据边界：本文的现状判断来自当前工作树的静态阅读（文件与行号见正文）；未运行构建、测试、基线或 GUI 验收。
  文中所有尺寸、时长、阈值都是**设计目标**，不是实测结论。
- 项目约定来源：`Docs/AGENTS.md`、`Docs/CONTRIBUTING.md`、`Docs/TESTING.md`、`Docs/AUTOMATION_POLICY.md`。
  当前仓库没有 `.memory/PROJECT_BOOTSTRAP.md`，因此以这三份文档为准。

---

## 0. 一页结论

新增一个**全局快捷键召唤的深雾径向快捷菜单**：菜单在鼠标附近出现，无环、无扇区线，
中心是死区，4–8 个无框图标沿圆周均匀排列；指针方向上的图标高亮，其余退灰；
点选或键盘确认后，**先把面板移出屏幕，再执行原有动作**，因此不会进入 SnapGlass 的截图或录屏。

它不新造业务：八个动作全部复用现有入口（`CaptureViewModel` 的截图、录屏、录音、
剪贴板 OCR、截图架，以及 History 窗口），原快捷键与菜单栏项保持不变。

核心约束：

1. 不新增 TCC 权限，不申请辅助功能权限，不使用屏幕截图当作背景模糊。
2. 视觉参数只有一个来源（`FogMenuVisualStyle`），生产用 `.standard`，开发预览可改副本。
3. 不可用动作**保留原位置**并退灰，不从环上移除、不重排。
4. 面板关闭完成（`orderOut` + 一帧沉降）后才触发动作；生产环境 `sharingType = .none` 作为第二道保险。
5. 纯逻辑进 `SharedKit`，UI 进 App；**本轮不新增、不运行任何测试**，
   只保留改动后的必要编译/类型检查 + 主代理一次静态复核；不新增 package、不新增 Xcode scheme、不改 CI。

---

## 1. 目标与非目标

### 1.1 目标

| ID | 目标 | 可观察结果 |
|---|---|---|
| G1 | 任意 App 前台时，用可配置全局快捷键在鼠标附近召唤菜单 | 快捷键后 100ms 内出现，指针所在屏 |
| G2 | 深模糊、宽渐隐、无环、无扇区线 | 视觉上是一团雾，不是圆环或饼图 |
| G3 | 4–8 项可配置顺序 | 设置里改数量/顺序后立即生效 |
| G4 | 方向高亮、其余退灰、中心死区 | 指针在中心不选中任何项 |
| G5 | 鼠标点选确认、Esc/外部点击关闭 | 单击执行一次；关闭不执行 |
| G6 | 键盘与 VoiceOver 可完成全流程 | 不依赖鼠标也能选中并执行 |
| G7 | 多屏、屏幕边缘、全屏 Space、锁屏/休眠安全 | 面板完整落在指针所在屏，异常时关闭 |
| G8 | 动作前关闭，不入镜 | 区域/窗口/全屏截图与录屏中都不出现菜单 |
| G9 | 保留旧快捷键 | 现有六个默认快捷键与菜单栏行为不变 |
| G10 | 仅开发用预览/调试 | DEBUG 下可调参数、导出 PNG、复制诊断 JSON |

### 1.2 非目标

- 不做环形/扇形命中区，不画分隔线，不做多级子菜单。
- 不做“按住快捷键拖拽选择”的按压式径向菜单；本轮是“按一下打开，点一下确认”。
- 不替换菜单栏、截图架、历史窗口的任何现有入口。
- 不引入新的第三方依赖；`KeyboardShortcuts` 已在 `project.yml` 与 `Package.swift` 中。
- 不新增 package target；避免改 `.github/workflows/ci.yml` 的 package 矩阵与 `scripts/test.sh` 的显式列表。
- 不使用 `CGWindowListCreateImage`、`SCScreenshotManager`、私有 `CABackdropLayer`/`CAFilter`
  或任何“先截一张桌面再模糊”的做法作为默认背景。
- 不承诺实时径向模糊（编辑器的 mockup/beautify 渲染链与本功能无关）。

---

## 2. 用户流程

```
按下快捷键
  → 若正在截图/滚动截图：忽略（不叠在选区覆盖层上）
  → 取指针所在屏（最近屏算法），按 effectiveVisibleFrame 计算可用区
  → 面板以指针为中心出现；越界则整体内移，保证完整可见
  → 指针在中心死区内：无高亮，中心不显示名称
  → 指针移出死区且移动超过 4pt：最近方向图标高亮，其余退灰
  → 单击图标 / Return / 数字键：记录动作 → 面板淡出并 orderOut → 一帧沉降 → 执行动作
  → Esc / 点击空白 / 切到别的 App / 切换 Space / 锁屏 / 休眠 / 屏幕参数变化：关闭，不执行
```

### 2.1 首次使用

- 默认启用，默认快捷键 `⌃⌥Space`；设置 → 快捷键 → Quick Menu 可改。
- 如果快捷键被系统或其他 App 占用，设置页显示冲突徽标与解释；不弹窗、不阻塞。
- 默认 8 项，顺序为：区域截图、窗口截图、全屏截图、屏幕录制、音频录制、剪贴板 OCR、截图架、历史图库。

### 2.2 打开期间的状态

- 不激活 SnapGlass（`.nonactivatingPanel`），前台 App 不变。
- 面板可获得键盘焦点（`makeKey()`），因此 Esc/方向键/Return 可用；关闭后键盘回到原 App。
- 指针按钮按下不触发任何动作；只有一次新的点击才确认。

---

## 3. 交互规格

### 3.1 召唤与呈现

| 项 | 规格 |
|---|---|
| 触发 | `KeyboardShortcuts.Name.fogQuickMenu` 的 `onKeyUp`；菜单栏项「Quick Menu」同一入口 |
| 打开守卫 | `isEnabled && 4...8 项 && !isCapturing && !isScrollCaptureActive` |
| 屏幕 | 指针最近的 `NSScreen`；用 `ScreenshotShelfDisplayFollowPolicy.nearestDisplayIndex` |
| 可用区 | `ScreenshotShelfGeometry.effectiveVisibleFrame(visibleFrame:screenFrame:)`（自动隐藏菜单栏预留 28pt） |
| 中心 | 指针位置；按 `FogMenuLayout.clampedOrigin` 整体内移 |
| 层级 | `NSWindow.Level.popUpMenu`，`collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]` |
| 焦点 | `orderFrontRegardless()` 后 `makeKey()`；`canBecomeKey = true`，`canBecomeMain = false` |
| 共享 | `sharingType = ShowcaseMode.isEnabled ? .readOnly : .none`，每次前置后重设 |

**坐标约定（必须写进实现注释）：**

- AppKit 屏幕坐标：原点左下，y 向上；用于选屏、`setFrameOrigin`。
- SwiftUI 面板局部坐标：原点左上，y 向下；用于槽位、指针角度、死区。
- 面板永远是正方形 `panelDiameter × panelDiameter`，局部中心 `(d/2, d/2)`。
- 槽位 0 在正上方，顺时针递增：`angle = -π/2 + i·2π/n`。

### 3.2 指针、方向高亮、死区

| 状态 | 行为 |
|---|---|
| 距离中心 `< deadZoneRadius` | 不高亮；中心名称隐藏 |
| 距离中心 `deadZoneRadius...outerActivationRadius` | 命中最近角度槽位；高亮该项 |
| 距离中心 `> outerActivationRadius` | 不高亮；点击视为“点空白”，关闭 |
| 首次打开 | 无论指针在哪都不高亮，直到指针相对打开点移动超过 `4pt`（armed） |
| 高亮项不可用 | 不高亮为可执行态；显示名称 + 不可用原因；点击不执行 |

方向映射：`highlightedIndex(at:center:count:style:)` 用角度最近槽位，不用扇形命中区。
8 项时上/右/下/左分别是 0/2/4/6；4 项时是 0/1/2/3。6 项等非 4 倍数时取最近槽位（允许近似）。

### 3.3 鼠标

- 移动：`onContinuousHover` 更新 `highlightedIndex`。
- 单击可用图标：确认并执行。
- 单击不可用图标：吞掉点击，不关闭、不执行（让用户先读到原因）。
- 单击面板内空白：关闭，不执行。
- 单击面板外：全局鼠标监视器关闭，不执行（不申请辅助功能权限；鼠标全局监视器不需要 AX）。
- 面板的透明区域仍属于窗口，会吞掉一次点击；这是瞬时菜单的可接受行为。

### 3.4 键盘

| 按键 | 行为 |
|---|---|
| `Esc` | 关闭，不执行 |
| `←/→/↑/↓` | 高亮该方向最近槽位；无高亮时从对应方向开始 |
| `Tab` / `Shift+Tab` | 下一个/上一个槽位（循环） |
| `Return` / `Space` | 执行当前高亮；无高亮时不做事 |
| `1...8` | 直接执行第 n 项（不可用则不执行） |
| 带 `⌘/⌥/⌃` 的其他键 | 不拦截，交给系统/原 App |

键盘高亮不受 armed 限制；armed 只约束鼠标，避免面板在屏幕边缘内移后指针恰好落在图标上造成误选。

### 3.5 VoiceOver 与可访问性

- 面板根：`accessibilityElement(children: .contain)`，label「Quick Menu」。
- 每个图标：label = 动作名，value = 不可用原因（可用时为空），hint =「Press Return to run」，
  trait 为 button；不可用项为 disabled/dimmed。
- 中心名称文本 `accessibilityHidden(true)`，避免与图标重复播报。
- 打开时向 `NSApplication.shared` 发一次 `announcementRequested`：「Quick menu, N actions」。
  优先级 `.medium`；VoiceOver 关闭时系统忽略。
- 焦点：面板 `makeKey()` 后成为 key window；VoiceOver 可遍历图标。关闭后原 App 仍是前台。
- 降低动效：去掉缩放，时长归零；只保留瞬时出现/消失。
- 降低透明度：改用不透明底色 + 窄羽化（约 4% 半径），不使用毛玻璃。
- 不以颜色作为唯一区分：高亮同时使用尺寸、亮度、中心名称；退灰只是辅助。

### 3.6 关闭路径（全部幂等）

| 触发 | 是否执行动作 |
|---|---|
| `Esc` | 否 |
| 点击空白/面板外 | 否 |
| 再次按快捷键 / 菜单栏项 | 否（toggle 关闭） |
| 切换到其他 App（`NSWorkspace.didActivateApplicationNotification`） | 否 |
| 切换 Space（`activeSpaceDidChange`） | 否 |
| 屏幕参数变化（`didChangeScreenParameters`） | 否 |
| 屏幕休眠/系统休眠/会话失活 | 否 |
| 执行动作 | 是，且必须先完成关闭 |
| App 退出 | 否，`orderOut` 后释放 |

关闭必须移除键盘监视器、全局鼠标监视器、所有通知观察者，并把控制器持有的面板置 nil。
重复调用关闭不得重复执行动作、不得留下孤儿窗口。

---

## 4. 视觉规格

### 4.1 表面

- 形状：一个正方形面板内的**径向渐隐圆盘**；没有描边、没有圆环、没有扇区分隔线。
- 材质：`NSVisualEffectView`，`material = .hudWindow`，`blendingMode = .behindWindow`，`state = .active`。
- 渐隐：`maskImage` 用 `NSGradient` 画径向 alpha，从 `0.74R` 开始淡出，到 `1.0R` 完全透明；
  在 420pt 面板上约 55pt 的宽渐隐带。
- 中心加深：叠加 `Color.black.opacity(0.22)` 的同形渐隐层，让图标对比度稳定。
- 降低透明度：不用 `NSVisualEffectView`；用 `windowBackgroundColor` 不透明圆盘 + 4% 半径窄羽化。
- 不使用投影（`hasShadow = false`）；雾的边缘本身就是层次。
- 不在 macOS 26 上改用 `glassEffect`：Liquid Glass 的边缘高光会形成可见“环”，与本设计冲突。
- 若 `maskImage` 在 13–26 的某些版本表现不一致，退回 SwiftUI `Material` + `RadialGradient` mask；
  两者都是系统材质，仍然禁止截图模拟。该回退必须记录在阶段执行单里。

### 4.2 图标与高亮

| 状态 | 视觉 |
|---|---|
| 静止（无高亮） | 全部 `restOpacity`，正常饱和度 |
| 某项高亮 | 该项 1.0 不透明度、`highlightScale`、柔和白色光晕；其余 `dimOpacity` + 低饱和 |
| 不可用 | 始终 `unavailableOpacity` + 低饱和；不参与高亮 |
| 图标 | SF Symbol，无边框、无底板；命中区 `hitSize` 大于视觉尺寸 |
| 名称 | 只在中心显示当前高亮项；1 行标题 + 可选 1 行原因；最长 `labelMaxWidth` |

图标映射（与现有菜单栏一致）：

| 动作 | SF Symbol |
|---|---|
| 区域截图 | `viewfinder` |
| 窗口截图 | `macwindow` |
| 全屏截图 | `rectangle.inset.filled` |
| 屏幕录制 | `record.circle` |
| 音频录制 | `waveform` |
| 剪贴板 OCR | `text.viewfinder` |
| 截图架 | `rectangle.stack` |
| 历史图库 | `clock.arrow.circlepath` |

### 4.3 参数（唯一来源 `FogMenuVisualStyle.standard`）

> 2026-12-01 更新：面板收口为 420/112，新增三档整体尺寸与可调模糊半径；下表为当前代码值。

| Token | 值 | 说明 |
|---|---:|---|
| `panelDiameter` | 420 | 正方形面板边长（标准档） |
| `ringRadius` | 112 | 图标中心所在圆半径（标准档） |
| `itemSize` | 48 | 图标视觉边长 |
| `hitSize` | 64 | 命中区边长 |
| `iconPointSize` | 20 | SF Symbol 字号 |
| `deadZoneRadius` | 54 | 中心死区 |
| `outerActivationRadius` | 150 | 超出后不再高亮 |
| `surfaceFadeStart` | 0.74 | 渐隐起点（占半径比例） |
| `surfaceFadeEnd` | 1.0 | 渐隐终点 |
| `restOpacity` | 0.86 | 无高亮时图标不透明度 |
| `dimOpacity` | 0.38 | 有高亮时其余图标 |
| `unavailableOpacity` | 0.26 | 不可用 |
| `highlightScale` | 1.10 | 高亮缩放 |
| `labelMaxWidth` | 160 | 中心名称最大宽度 |
| `labelFontSize` | 13 | 名称字号 |
| `openDuration` | 0.16s | 打开 |
| `closeDuration` | 0.10s | 关闭 |
| `hoverDuration` | 0.10s | 高亮切换 |
| `settleDelay` | 0.05s | `orderOut` 后、执行动作前的沉降 |
| `FogMenuSize.scale` | 0.75 / 1.00 / 1.04 | 用户可选整体尺寸，在 `fitted` 前乘到全部几何长度；标签字号保持 13 |
| 模糊半径 | 10...36，默认 18 | 实时 backdrop 的 `inputRadius`，不是视觉 token |

`FogMenuVisualStyle.fitted(in:margin:)`：当可用区小于面板时按比例缩小所有长度（下限 0.72），
时长不变。用户尺寸先乘到 `standard` 上，再交给 `fitted`，所以三档在小屏上会收敛到可用区大小。
`validated()` 保证 `outerActivationRadius > ringRadius + itemSize/2`、
`surfaceFadeStart < surfaceFadeEnd`、透明度在 0...1。

### 4.4 动效与降级

| 条件 | 打开 | 关闭 | 高亮 |
|---|---|---|---|
| 默认 | 0.94→1.0 缩放 + 淡入 0.16s | 1.0→0.97 + 淡出 0.10s | 0.10s |
| 降低动效 | 不缩放，0.0s 瞬现（仍先 `orderFront`） | 0.0s | 0.0s，仅亮度/名称变化 |
| 降低透明度 | 同上 | 同上 | 同上；表面改不透明 |
| 降低动效 + 降低透明度 | 瞬现、不透明 | 瞬关 | 瞬切 |

`settleDelay` 在降低动效时也**不能为 0**：它是防止入镜的沉降，不是装饰。

---

## 5. 动作目录与可用性

### 5.1 目录（持久化标识不可本地化）

```swift
public enum FogMenuActionID: String, CaseIterable, Codable, Sendable {
    case area, window, fullscreen, screenRecording, audioRecording,
         clipboardOCR, screenshotShelf, history
}
```

| 动作 | 复用的现有方法 | 可用条件 | 不可用原因 |
|---|---|---|---|
| `area` | `CaptureViewModel.captureArea()` | `!isCapturing && !isScrollCaptureActive` | 截图/滚动截图中 |
| `window` | `captureWindow()` | 同上 | 同上 |
| `fullscreen` | `captureFullscreen()` | 同上 | 同上 |
| `screenRecording` | `startRecording()` | `canStartRecording` | 录制忙碌/截图中 |
| `audioRecording` | `Task { await startDefaultAudioRecording() }` | `canStartRecording` | 同上 |
| `clipboardOCR` | `ocrFromClipboard()` | 总是可用 | —（无图时由现有 toast 报错） |
| `screenshotShelf` | `toggleScreenshotShelf()` | 已启用 + 可切换 + 编辑器未占用 | 已关闭/空或受抑制/编辑器打开 |
| `history` | `AppWindowPresenter.present(id: "history")` | 总是可用 | — |

**不做**：不复制截图/录屏逻辑，不在菜单里新开权限检查；麦克风/屏幕权限仍由原流程处理。

### 5.2 不可用项不重排

`FogMenuAvailabilityPolicy.items(for:input:)` 永远按配置顺序映射，**不 filter**。
不可用项留在原槽位，只改 `isAvailable` 与 `unavailableReason`。
实现时必须保证（主代理静态复核）：第 4 项不可用时，`items.map(\.action)` 仍是配置的前 N 项。

### 5.3 打开守卫

`FogMenuPresentationPolicy.canOpen`：已启用、可见项 4–8、`!isCapturing`、`!isScrollCaptureActive`。
正在截图时快捷键被忽略（不弹 toast、不排队），避免叠在 `.screenSaver` 级别的选区覆盖层上。
录制进行中允许打开：截图类仍可用，录制类退灰。

---

## 6. 配置与持久化

### 6.1 键

| 键 | 类型 | 默认 | 说明 |
|---|---|---|---|
| `fogMenu_enabled` | Bool | `true` | 总开关 |
| `fogMenu_itemCount` | Int | `8` | 4...8 |
| `fogMenu_actionOrder` | String | `area,window,fullscreen,screenRecording,audioRecording,clipboardOCR,screenshotShelf,history` | 逗号分隔的 raw value |
| `fogMenu_material` | String | `hudWindow` | `hudWindow` / `underWindowBackground` |
| `fogMenu_size` | String | `standard` | `compact` / `standard` / `large` |
| `fogMenu_blurRadius` | Double | `18` | 10...36，读取时夹取 |
| `fogMenu_backgroundSamplingEnabled` | Bool | `false` | 实时模糊同意位；Reset 不重置 |
| `KeyboardShortcuts["fogQuickMenu"]` | Shortcut | `⌃⌥Space` | 由 `KeyboardShortcuts` 自己存储 |

### 6.2 读取与清洗

```swift
public struct FogMenuConfiguration: Equatable, Sendable {
    public static let minimumItemCount = 4
    public static let maximumItemCount = 8
    public var isEnabled: Bool
    public var itemCount: Int
    public var order: [FogMenuActionID]

    public var visibleActions: [FogMenuActionID] { Array(order.prefix(itemCount)) }
    public static let `default`: FogMenuConfiguration
    public func sanitized() -> FogMenuConfiguration
}

public enum FogMenuPreferences {
    public static func load(from defaults: UserDefaults = .standard) -> FogMenuConfiguration
    public static func save(_ configuration: FogMenuConfiguration, to defaults: UserDefaults = .standard)
    public static func reset(in defaults: UserDefaults = .standard)
    public static func size(in defaults: UserDefaults = .standard) -> FogMenuSize
    public static func setSize(_ size: FogMenuSize, in defaults: UserDefaults = .standard)
    public static func blurRadius(in defaults: UserDefaults = .standard) -> CGFloat
    public static func setBlurRadius(_ radius: CGFloat, in defaults: UserDefaults = .standard)
}
```

清洗规则（顺序固定）：

1. `itemCount` 夹到 `4...8`。
2. 丢弃未知 raw value、重复项（保留第一次出现）。
3. 按 `FogMenuActionID.allCases` 顺序补齐缺失项。
4. 结果永远包含全部 8 项；`visibleActions` 取前 N 项。
5. `fogMenu_size` 的未知 raw value 回退 `standard`；`fogMenu_blurRadius` 缺失/损坏回退 `18`，越界夹到 `8...36`，读取不写盘。

`load` 只读不写；`save` 在用户操作时写。没有旧版本迁移（新功能），但必须容忍未来新增未知 ID 和损坏的字符串。`reset` 清除尺寸、模糊半径与材质，但保留实时模糊同意位。

### 6.3 设置 UI（设置 → 快捷键）

新增独立卡片 `QuickMenuPreferencesCard`（不塞进已 520 行的 `PreferencesView.swift`）：

- 「Enable Quick Menu」开关。
- 「Quick Menu」快捷键录制器 + 冲突徽标/说明。
- 「Actions」`Stepper` 4...8。
- 顺序列表：8 行，每行图标 + 本地化名称 + 上移/下移按钮；超过 N 的行标「Hidden」并降透明度。
- 说明：不可用项保留位置并退灰。
- 「Reset Quick Menu」：恢复默认顺序/数量/开关，并 `KeyboardShortcuts.reset(.fogQuickMenu)`。
- 所有移动按钮有 VoiceOver label（例如「Move Area Capture up」）。

### 6.4 菜单栏入口

`MenuBarView` 在启用时显示「Quick Menu」按钮，绑定同一个 `toggleFogMenu()` 与
`.globalKeyboardShortcut(.fogQuickMenu)`，给快捷键冲突时留一个可用入口。
禁用时不显示（用 `@AppStorage(PreferenceKeys.fogMenuEnabled)` 驱动）。

---

## 7. 快捷键与冲突检测

### 7.1 注册

- `KeyboardShortcuts.Name.fogQuickMenu = Self("fogQuickMenu", default: .init(.space, modifiers: [.control, .option]))`
- `HotKeyManager` 增加 `onFogQuickMenu` 与 `onKeyUp` 绑定。
- 启用且有快捷键时 `KeyboardShortcuts.enable(.fogQuickMenu)`；否则 `disable`。
- `HotKeyManager` 监听 `UserDefaults.didChangeNotification`，在开关/录制变化后重新应用注册状态。
- 不改现有六个默认快捷键，不改它们的 name/raw value。

### 7.2 冲突来源

复用现有三层检测（`Packages/SharedKit/Sources/Onboarding/ShortcutConflict.swift`）：

1. App 内重复：`ShortcutConflictDetector`。
2. macOS 保留：`SystemShortcutCatalog`。
3. 第三方占用：`ShortcutConflictProbe.probe`（Carbon `RegisterEventHotKey` + 立即注销）。

`ShortcutConflictProbe` 当前只有 3 个引导页槽位，`otherAssignments` 也只看这 3 个；
新增 `allSlots`（现有 6 + 音频 + fog），`otherAssignments` 改用 `allSlots`，
`slots` 仍只给引导页用。这样新快捷键会与全部现有快捷键做重复检测。

### 7.3 限制（必须如实告知）

- `KeyboardShortcuts` 注册失败是静默的；设置页的探针是唯一可检测入口。
- 第三方 App 可能在设置之后才占用组合；本轮不做常驻轮询。
- 冲突时仍允许保存，但显示橙色徽标与解释；不阻止用户。

---

## 8. 窗口、多屏与安全关闭

### 8.1 面板属性

| 属性 | 值 |
|---|---|
| 类型 | `NSPanel`，`styleMask = [.borderless, .nonactivatingPanel]` |
| 尺寸 | `panelDiameter × panelDiameter`，不随内容缩放 |
| 背景 | `.clear`、`isOpaque = false`、`hasShadow = false` |
| 层级 | `.popUpMenu` |
| 行为 | `[.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]` |
| 关闭 | `isReleasedWhenClosed = false`；控制器关闭后置 nil |
| 事件 | `acceptsMouseMovedEvents = true`；`animationBehavior = .none`（动画在 SwiftUI） |
| 共享 | `sharingType = ShowcaseMode.isEnabled ? .readOnly : .none`，`orderFrontRegardless` 后重设 |
| 约束 | `constrainFrameRect` 返回原 frame（自己夹取） |

### 8.2 选屏与夹取

1. 指针 `NSEvent.mouseLocation`。
2. `nearestDisplayIndex(for:displayFrames:)` 选屏；无屏则放弃打开。
3. `effectiveVisibleFrame` 得到可用区（菜单栏自动隐藏时预留 28pt）。
4. `style.fitted(in: available, margin: 12)` 适配小屏。
5. `clampedOrigin(preferredCenter:panelSize:visibleFrame:margin:)` 求左下角原点。
6. 面板永不跨屏；夹取后可能整体内移，armed 规则防止误选。

边界：屏幕比面板还小时，面板居中并允许等量溢出（可用区仍保留 margin），不崩溃、不出现 NaN。

### 8.3 生命周期观察者

打开时安装，关闭时全部移除：

- `NSWorkspace.didActivateApplicationNotification`（别的 App 成为前台）
- `NSApplication.didResignActiveNotification`
- `NSWorkspace.activeSpaceDidChangeNotification`
- `NSApplication.didChangeScreenParametersNotification`
- 面板的 `NSWindow.didResignKeyNotification`（焦点被本 App 的其他窗口拿走时关闭）
- `NSWorkspace.screensDidSleepNotification`
- `NSWorkspace.willSleepNotification`
- `NSWorkspace.sessionDidResignActiveNotification`
- `NSApplication.willTerminateNotification`
- 本地 `.keyDown` monitor
- 全局 `.leftMouseDown/.rightMouseDown` monitor

所有回调都走同一个幂等 `dismiss()`；`phase == .closing/.closed` 时直接返回。

---

## 9. 动作前关闭与“不可入镜”

### 9.1 顺序（必须可静态复核）

```
phase = .closing
移除输入监视器/观察者
model.isPresented = false
await closeDuration（降低动效时为 0）
surface.orderOut()
surface.assertSharingType()          // .none（Showcase 模式除外）
await settleDelay（≥ 1 帧，默认 50ms）
phase = .closed
dispatch(action)
```

- 动作只在 `surface.isVisible == false` 之后执行。
- 总等待上限 250ms；即使窗口系统异常，也必须在 `sharingType = .none` 之后执行，不能永久卡住。
- 关闭不执行动作的路径（Esc 等）复用同一函数，但 completion 为 nil。

### 9.2 为什么两道保险

1. **先关闭**：截图/录屏的取帧发生在动作开始后；先 `orderOut` 保证面板不在取景里。
2. **`sharingType = .none`**：即使窗口系统晚一帧才真正移除，SnapGlass 自己的 CG/SCK 取帧也会排除它。
   这与现有选区覆盖层、截图架、录制 HUD 的处理一致（`ScreenshotShelfPanel`、`AreaSelectionTypes`）。
3. 录屏还叠加 `RecordingWindowExclusionRegistry`；面板不注册（因为它先关闭），但注册表仍排除其他 HUD。

### 9.3 验证

- 本轮：P6 主代理只读检查 `FogMenuController.dismiss`/`activate`，确认 `orderOut`、`assertSharingType`、
  沉降都排在 dispatch 之前。**不运行控制器测试。**
- 未来用户人工验证：打开菜单 → 触发区域截图 → 覆盖层与结果图中无菜单；
  打开菜单 → 开始录屏 → 首帧无菜单。代理本轮不代做，也不声称已验证。

### 9.4 明确不保证

- 第三方录屏软件可能录到面板；这不在 SnapGlass 的权限与控制范围内。
- Showcase 模式（`SNAPGLASS_SHOWCASE=1`）故意把 `sharingType` 放宽为 `.readOnly` 以便文档导出；
  生产环境不会进入该分支。

---

## 10. 架构与接口

### 10.1 依赖方向

```
SharedKit/FogMenu（纯模型、几何、配置、可用性、视觉 token）
        ↑
App/FogMenu（SwiftUI 视图、NSPanel、控制器、DEBUG 预览）
        ↑
App/MenuBar/CaptureViewModel+FogMenu（动作分发、热键接线）
```

- `SharedKit` 不依赖 AppKit/SwiftUI；只用 Foundation/CoreGraphics 的 `CGFloat`、`CGPoint`、`CGRect`。
- 控制器不依赖 `CaptureViewModel`，只依赖 `FogMenuActionDispatching` 协议；便于隔离，但本轮不写 fake、不跑测试。
- 视图不直接调用业务；只通过 `onSelect(Int)` / `onDismiss` 回到控制器。

### 10.2 文件清单

**新增（SharedKit）**

| 文件 | 职责 |
|---|---|
| `Packages/SharedKit/Sources/FogMenu/FogMenuActionID.swift` | 8 个动作、本地化键、SF Symbol、默认顺序 |
| `Packages/SharedKit/Sources/FogMenu/FogMenuConfiguration.swift` | 配置、清洗、读写 UserDefaults |
| `Packages/SharedKit/Sources/FogMenu/FogMenuAvailability.swift` | 可用性输入、原因、逐项状态、打开守卫 |
| `Packages/SharedKit/Sources/FogMenu/FogMenuLayout.swift` | 角度、槽位、死区命中、方向、环绕、夹取 |
| `Packages/SharedKit/Sources/FogMenu/FogMenuVisualStyle.swift` | 全部视觉 token、适配小屏、降低动效/透明度解析 |

**新增（App）**

| 文件 | 职责 |
|---|---|
| `App/SnapGlass/Sources/FogMenu/FogMenuModel.swift` | `ObservableObject`：items、highlight、presented、style、locale |
| `App/SnapGlass/Sources/FogMenu/FogMenuPanel.swift` | `NSPanel` + `NSHostingView` + key/共享/层级 |
| `App/SnapGlass/Sources/FogMenu/FogMenuController.swift` | 状态机、选屏/夹取、监视器、关闭后执行 |
| `App/SnapGlass/Sources/FogMenu/FogMenuSurface.swift` | `FogMenuSurface` 协议 + `NSVisualEffectView` 背景 |
| `App/SnapGlass/Sources/FogMenu/FogMenuView.swift` | 布局、hover、背景点击、中心名称、无障碍根 |
| `App/SnapGlass/Sources/FogMenu/FogMenuItemView.swift` | 单个图标、高亮光晕、退灰、无障碍 |
| `App/SnapGlass/Sources/FogMenu/FogMenuPreviewPanel.swift` | `#if DEBUG` 预览、参数滑杆、诊断 JSON、PNG 导出 |
| `App/SnapGlass/Sources/MenuBar/CaptureViewModel+FogMenu.swift` | 协议实现、可用性快照、动作分发、toggle |
| `App/SnapGlass/Sources/Windows/QuickMenuPreferencesCard.swift` | 设置卡片 |
| `App/SnapGlass/Sources/Windows/ShortcutConflictPresentation.swift` | 冲突徽标/文案，供引导页与设置共用 |

**修改**

| 文件 | 改动 |
|---|---|
| `Packages/SharedKit/Sources/HotKeys/HotKeyManager.swift` | 新 name、回调、注册状态刷新 |
| `Packages/SharedKit/Sources/PreferenceKeys.swift` | 3 个键 + 默认值 |
| `App/SnapGlass/Sources/MenuBar/CaptureViewModel.swift` | 持有 lazy `fogMenuController` |
| `App/SnapGlass/Sources/MenuBar/MenuBarView.swift` | 「Quick Menu」入口 |
| `App/SnapGlass/Sources/Windows/PreferencesView.swift` | 插入 `QuickMenuPreferencesCard` |
| `App/SnapGlass/Sources/Windows/DeveloperPreferencesView.swift` | DEBUG 预览入口 |
| `App/SnapGlass/Sources/Launch/ShortcutConflictProbe.swift` | `allSlots`，冲突检测覆盖新槽位 |
| `App/SnapGlass/Sources/Windows/GuidePages/ShortcutsPage.swift` | 改用共享冲突展示 |
| `Resources/{en,zh-Hans,ja,ko}.lproj/Localizable.strings` | 新文案四语言 |
| `CHANGELOG.md` | Unreleased 条目 |
| `Docs/TESTING.md` / `Docs/ARCHITECTURE.md` | 模块说明；注明本轮未新增/未运行测试（只改文字） |

**本轮不新增测试文件、不改任何测试 target、不运行测试。** 验证方式只有编译/类型检查与主代理静态复核。

### 10.3 关键接口（锁定）

```swift
public enum FogMenuActionID: String, CaseIterable, Codable, Sendable {
    case area, window, fullscreen, screenRecording, audioRecording,
         clipboardOCR, screenshotShelf, history
    public var localizationKey: String { get }
    public var systemImageName: String { get }
    public static var defaultOrder: [FogMenuActionID] { get }
}

public struct FogMenuAvailabilityInput: Equatable, Sendable {
    public var isCapturing: Bool
    public var isScrollCaptureActive: Bool
    public var canStartRecording: Bool
    public var isScreenshotShelfEnabled: Bool
    public var canToggleScreenshotShelf: Bool
    public var isScreenshotShelfBlockedByEditor: Bool
    public static let available: Self
}

public struct FogMenuItem: Equatable, Sendable, Identifiable {
    public let action: FogMenuActionID
    public let isAvailable: Bool
    public let unavailableReason: FogMenuUnavailableReason?
    public var id: FogMenuActionID { action }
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
    // 见 4.3 的 token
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
}

public enum FogMenuEffectPolicy {
    public static func resolve(
        style: FogMenuVisualStyle, reduceMotion: Bool, reduceTransparency: Bool
    ) -> FogMenuResolvedEffects
}
```

App 侧：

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

### 10.4 为什么进 SharedKit 而不是新 Package

- `scripts/test.sh` 与 `.github/workflows/ci.yml` 都维护**显式** package 列表；新 package 必须改 CI，
  而 `Docs/AGENTS.md` 把 CI 改动列为 Ask First。
- `SharedKit` 已经承载 `HotKeys`、`Onboarding/ShortcutConflict`、`PreferenceKeys`，是这些纯模型的自然位置。
- 不新增依赖、不改 `Package.swift` 的产品列表；本轮只跑 `swift build`，不跑 `swift test`。

---

## 11. 降级矩阵

| 条件 | 降级 | 用户可见结果 |
|---|---|---|
| 降低透明度 | 不透明底色 + 窄羽化 | 无毛玻璃，仍可读 |
| 降低动效 | 无缩放、0 时长 | 瞬现/瞬关 |
| 小屏 | `fitted` 缩放长度，下限 0.72 | 图标更紧凑，不溢出 |
| 屏幕比面板还小 | 居中并允许等量溢出 | 仍可操作，不崩溃 |
| `NSVisualEffectView.maskImage` 异常 | SwiftUI `Material` + `RadialGradient` mask | 仍是系统模糊，不用截图 |
| 快捷键被占用 | 设置页橙色徽标 | 可改键；不阻塞保存 |
| 无可用屏幕 | 不打开 | 快捷键无反应（记录日志） |
| 正在截图 | 不打开 | 不叠在选区上 |
| 面板无法成为 key | 仍显示，鼠标可用；键盘路径失效 | 记录日志；属于需人工确认的降级 |
| 动作失败 | 现有 toast/权限引导 | 菜单已关闭，错误由原流程承担 |
| 第三方录屏 | 不保证排除 | 文档明示 |
| VoiceOver 未开启 | 无障碍标签仍在 | 无播报；不影响鼠标/键盘 |

---

## 12. 安全与隐私

- **不新增 TCC 权限**：不使用屏幕录制、麦克风、辅助功能、输入监控、Apple Events。
  `Info.plist` 不新增 UsageDescription。
- **不使用全局键盘监听**：快捷键走 Carbon 热键；面板内键盘走本地 monitor；关闭靠全局鼠标 monitor
  （不需要 AX）与系统通知。
- **不做截图背景**：不调用任何屏幕取帧 API；模糊来自系统材质。
- **不写敏感数据**：只存开关、数量、顺序、快捷键；不含用户内容。
- **日志**：只记录阶段/错误类别，不记录剪贴板内容、窗口标题、用户路径。
- **动作复用现有权限判断**：音频/录屏的权限提示与原入口一致；菜单不绕过。

---

## 13. 验证策略

**本轮的验证边界（用户明确要求）**：只保留改动后的必要编译/类型检查，以及主代理一次静态复核。
不重复基线、不做专项评测、不做独立复核、不运行测试、不运行 lint/本地化脚本、不启动 GUI。

| 层 | 内容 | 本轮是否执行 | 能声明 |
|---|---|---|---|
| 编译/类型检查 | `swift build`；App `xcodebuild ... build` | **执行** | 代码可编译 |
| 主代理静态复核 | 读 diff，按计划 `Review Focus` 五点检查 | **执行一次** | 代码与规格/接口一致（阅读判断） |
| 单元测试 | 配置、可用性、几何、动效策略 | **不执行** | 不声明行为正确 |
| 离屏渲染/控制器测试 | 尺寸、渐隐、高亮、关闭顺序、夹取 | **不执行** | 不声明视觉/状态机正确 |
| lint / 格式 / 本地化脚本 | `swiftlint`、`check-swift-format.sh`、`check-localization.sh` | **不执行** | 不声明通过 |
| 基线 / 性能 / VoiceOver / 多屏 / 入镜 | 真实环境行为 | **不执行** | 由用户未来人工验证 |

**明确不声称**：编译通过不等于功能正确、视觉正确、可访问或可安全入镜。
所有未执行项必须在计划 Evidence 与风险表中写 `not-run`，不得写成“通过”。

**未来用户人工验证（不在本轮代理职责内）**：真实快捷键、前后台切换、多屏/接缝/负坐标、
区域/窗口/全屏截图与录屏入镜、首开延迟/性能、VoiceOver、降低动效/降低透明度、设置交互。
代理本轮不代做这些验证，也不记录为已通过。

---

## 14. 遗留风险

| ID | 风险 | 影响 | 处理 |
|---|---|---|---|
| R1 | 实时径向模糊不保证；材质在不同壁纸/显示器上观感不同 | 视觉非像素级可控 | 用系统材质 + alpha 掩膜；不承诺模糊半径 |
| R2 | `NSVisualEffectView.maskImage` 在 13–26 可能有版本差异 | 渐隐边缘不一致 | 预留 SwiftUI Material 回退；本轮只记未验证，未来人工确认 |
| R3 | 第三方 App 在设置后占用快捷键 | 快捷键无反应 | 设置页探针 + 文档说明；不做常驻轮询 |
| R4 | 非激活面板的键盘焦点在个别输入法/远程桌面下可能拿不到 | 键盘路径失效 | 鼠标路径仍可用；用户未来人工验收 |
| R5 | VoiceOver 对非激活面板的遍历顺序不可自动断言 | 可访问性缺口 | 用户未来人工 VO 验收；标签/顺序在代码中固定 |
| R6 | `settleDelay` 是经验值，窗口系统时序不可完全证明 | 极窄帧窗口内仍可能入镜 | `sharingType = .none` 兜底；本轮只做静态顺序复核，时序未验证 |
| R7 | 多屏接缝处“最近屏”可能选到相邻屏 | 菜单位置与预期差一屏 | 与截图架/coach 同一算法；用户未来人工多屏验收 |
| R8 | 面板透明方形会吞掉一次点击 | 空白处点击先关闭而不是穿透 | 瞬时菜单的常规行为；文档说明 |
| R9 | 改数量/顺序会改变图标位置 | 肌肉记忆只在设置不变时成立 | 设置页说明；不做动画迁移 |
| R10 | 本轮未新增/未运行任何测试 | 逻辑、视觉、关闭顺序均无自动证据 | 主代理静态复核 + 用户未来人工验证；风险保留 |
| R11 | 未采用 macOS 26 Liquid Glass | 与系统新视觉语言不完全一致 | 深雾设计优先；未来可单独评估 |
| R12 | 录屏/截图“不入镜”只覆盖 SnapGlass 自身取帧 | 外部录屏不受控 | 文档明示边界 |
| R13 | 本轮未运行 lint/格式/本地化脚本 | 可能存在风格、长度或四语言键遗漏 | 主代理逐条目视核对；不声称通过 |
| R14 | 未跑基线 | 既有功能是否回归未知 | 不声称无回归；由主代理复核与用户后续验证承担 |

---

## 15. 验收标准（EARS）

> 以下是**产品验收目标**，不是本轮已验证结论。本轮只保证可编译 + 主代理静态复核；
> 真实行为、视觉、可访问性、入镜与多屏由用户未来人工验证。未验证项不得表述为通过。

- **[Ubiquitous]** SnapGlass 自身产生的区域/窗口/全屏截图与录屏中，永不出现快捷菜单。
- **[Ubiquitous]** 菜单顺序与配置一致；不可用项不移动、不隐藏、不改变数量。
- **[Event-driven]** 当用户按下已配置快捷键且当前不在截图/滚动截图中时，系统应在 100ms 内
  在指针所在屏显示菜单，且不激活 SnapGlass、不改变前台 App。
- **[Event-driven]** 当指针离开死区并移动超过 4pt 时，最近方向的可执行项高亮，其余退灰。
- **[Event-driven]** 当用户点击可用图标、按 Return/Space 或数字键时，系统应先完成 `orderOut`
  与沉降，再执行且仅执行一个动作。
- **[Event-driven]** 当用户按 Esc、点击空白/面板外、再次按快捷键、切换 App/Space、
  锁屏/休眠或屏幕参数变化时，系统应关闭菜单且不执行动作。
- **[Unwanted]** 菜单不得执行不可用动作，不得自行重排，不得申请新权限，
  不得以屏幕截图作为背景，不得在关闭前触发动作。
- **[Accessibility]** 键盘可完成“高亮→确认”；VoiceOver 可读出每项名称、状态与原因；
  降低动效/降低透明度生效。
- **[Multi-display]** 菜单完整落在指针所在屏的可用区内，不跨屏、不被菜单栏/Dock 遮挡。

---

## 16. 决策记录

| ID | 决策 | 理由 |
|---|---|---|
| D1 | 纯逻辑放 `SharedKit/FogMenu`，不新建 package | 避免改 CI/测试脚本的显式矩阵；本轮无需新增测试目标 |
| D2 | 不新增第三方依赖 | `KeyboardShortcuts` 已够用；减少供应链与构建风险 |
| D3 | `NSVisualEffectView` + 径向 `maskImage`，不用截图/私有模糊 | 真实系统模糊；无权限；可降级 |
| D4 | 非激活面板 + `makeKey()`，不用全局键盘监听 | 不申请 AX；Esc/方向键可用 |
| D5 | 先关闭再执行 + `sharingType = .none` | 双保险防止入镜 |
| D6 | 8 项全量顺序 + 数量 4–8；不可用项不 filter | 稳定肌肉记忆与可预期布局 |
| D7 | 默认启用，默认 `⌃⌥Space` | 可发现；可改；冲突可见 |
| D8 | 指针中心 + 越界内移 + armed 4pt | 多屏边缘安全与防误触 |
| D9 | 降低动效归零时长；沉降不为零 | 动效偏好与入镜安全分开 |
| D10 | 四语言键与现有菜单同名 | 遵循 `Docs/AGENTS.md` 本地化规则 |
| D11 | 本轮不新增/不运行测试；验证=编译/类型检查 + 主代理静态复核 | 遵循用户验证边界；未运行项列为风险 |
| D12 | 全程不提交/不推送 | 用户明确要求；主代理最终静态复核 |

---

## 17. 变更记录

| 日期 | 变更 |
|---|---|
| 2026-11-30 | 初版规格：目标、交互、视觉 token、动作/可用性、配置、快捷键、多屏、关闭顺序、接口、降级、验证与风险 |
| 2026-11-30 | 修正验证边界：移除测试/渲染/控制器测试、lint/本地化脚本、专项评测与独立复核；只保留编译/类型检查 + 主代理一次静态复核；真实 GUI/多屏/性能/VoiceOver 交由用户未来人工验证 |
