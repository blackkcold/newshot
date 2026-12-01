# 深雾快捷菜单 · 持续背景取色 — 任务总计划与阶段台账

> **已被 `2026-11-30-fog-blur-backdrop.md` 取代（2026-11-30）：持续取色管线已移除，菜单背景改由单帧抓取 + 高斯模糊提供；本文件仅保留历史记录，不再作为当前实现依据。**

> 任务 ID：`fog-background-sampling` ／ 版本：**v1.0（2026-11-30）**
> 本文件是**本任务专用**的持久化阶段计划，与 `2026-11-30-fog-quick-menu-optimization.md`
> （P0–P3 台账）分开维护，不覆盖、不改写前者。
>
> 规则：每个阶段先在本文件写「实施细节」，再动代码；只记录真实执行过的命令与原始结果；
> 未运行项写 `not-run: <原因>`，不写「通过」。不 commit、不 push、不建工作树、不跑测试、
> 不启动 App、不做 GUI/截图/真实屏幕抓取。

**Repo：** `/Users/11169285/Documents/Opencode project/snapocr-fog-menu`
**Branch：** `release/v1.10.0`
**开工时工作树（observed，`git status --short --branch`）：** 18 个已修改文件
（4 个 `.strings`、6 个 `FogMenu/*`、4 个 `CaptureViewModel*`、`CHANGELOG.md`、
`Docs/ARCHITECTURE.md`、`Docs/TESTING.md`、`FogMenuVisualStyle.swift`）
+ 4 个未跟踪测试文件 + 既有 plan，均为本轮之前的工作。
**本任务只新增文件，不修改、不删除、不清理这些内容。**

---

## 1. 已批准规格（用户口径，作为验收依据）

1. **默认不采样。** 只有同时满足以下条件才允许启动：
   - 用户在设置中明确开启；
   - 屏幕捕获已授权；
   - 快捷菜单**实际打开**。
2. **菜单打开期间绝不触发系统授权请求。** 只做不弹窗的 preflight；未授权直接 fail-closed。
3. **无法确认「菜单自身被排除」时 fail-closed**，不采样。`sharingType = .none`
   **不能**作为排除已生效的证据。
4. 通过 ScreenCaptureKit **公共 API** 持续采样菜单所在显示器的局部区域，支持动态背景，
   不是单张快照。
5. 明确传递显示器 ID、AppKit→SCK 坐标转换、Retina 缩放。
6. 防自身捕获仅在能依据 **API contract / 可靠窗口或应用过滤**确认时开启。
7. 无权限、不可排除、API 失败、切换显示器时**快速回退**，不影响菜单显示。
8. 颜色只在内存中转换/降采样，限频、合理平滑；**不写磁盘、不写日志、不进历史、不上传**。
9. 后台处理；关闭/取消后彻底停止流，迟到帧不得影响下一次会话。
10. 提供清晰的 typed status（不含用户内容），以及合法的持久化/同意接入建议。
11. 保持数据竞态安全与显式生命周期；不改现有截图/录屏主流程。
12. API 能力不足时保留已有工作并明确 `BLOCKED`，不以假数据代替。

---

## 2. 阶段总览

| 阶段 | 范围 | 入口条件 | 状态 |
|---|---|---|---|
| **S1（本轮）** | 新建本计划；在 `CaptureCore` 内实现安全采样服务、typed status、取消/排除生命周期；App 内**不接线**、不加设置项、不改视图 | 用户已批准方案 | `done（代码 + 2 级编译；真实屏幕效果未验证）` |
| **S2** | 同意持久化 + 设置页开关（四语言）+ `FogMenuSurface` 暴露窗口/屏幕信息 + 控制器在 present/dismiss 接线 + 视图按采样结果着色与回退 | S1 编译通过 + 用户确认 | `done（代码 + 编译；真实视觉/权限行为未验证）` |
| S3 | 真机验收：权限拒绝、菜单打开不弹窗、动态背景、排除自身、多显示器/切换、降透明度、性能与回退 | S2 完成 + 用户确认 | pending |
| S4 | CHANGELOG/文档、发版前证据收口（仅在用户要求发版时） | S3 通过 | pending |

**S1 当时的「本轮不做」：** S2/S3/S4 的任何代码或文案；不新增 `PreferenceKeys`；不改
`project.yml`、`.xcodeproj`、依赖、CI、权限系统、`*.lproj`。

---

## 3. S1 — 实施细节（动代码前落版）

### 3.1 目标

交付一个**可被下一阶段直接注入**的低开销持续采样服务：

- 输入一个不可变请求（同意、菜单打开、显示器、坐标、缩放、菜单窗口号）；
- 自身完成 fail-closed 判定、自身排除确认、区域换算、限频/降采样/平滑；
- 以 typed status + 内存颜色样本对外汇报；
- `stop()` / 新会话后彻底停止流，迟到帧被 generation token 丢弃；
- 不依赖 AppKit 视图、不读 UserDefaults、不申请权限、不写任何持久化。

### 3.2 放置位置与理由

放在 **`Packages/CaptureCore/Sources/FogMenu/`**：

- 已是 ScreenCaptureKit 平台适配层，已有 `SCContentFilter` / `sourceRect` /
  `excludingWindows` 的成熟用法可对齐；
- 属于 SPM target，新增文件由 SwiftPM 自动纳入，**无需改 `.xcodeproj` 或
  `project.yml`**，也不会触碰 App 侧现有截图/录屏入口；
- `App` 已依赖 `CaptureCore`，S2 可直接 `import CaptureCore`。

### 3.3 新增文件（仅新增，不修改既有文件）

1. `Packages/CaptureCore/Sources/FogMenu/FogBackgroundSamplingTypes.swift`
   —— 请求、配置、样本、状态、失败/阻塞原因、自身排除模式、handler 别名。
2. `Packages/CaptureCore/Sources/FogMenu/FogBackgroundColorMath.swift`
   —— BGRA 像素 → 线性光平均 → sRGB；相对亮度。内部类型，不扩大 public API。
3. `Packages/CaptureCore/Sources/FogMenu/FogBackgroundSampleOutput.swift`
   —— `SCStreamOutput` / `SCStreamDelegate`；专用串行队列上做降采样、限频、EMA 平滑、
     死区；把样本 / 帧心跳 / 失败回调给 actor，携带 generation token。
4. `Packages/CaptureCore/Sources/FogMenu/FogBackgroundSampler.swift`
   —— `public actor`；生命周期、权限 preflight、自身排除确认、坐标换算、流启动/停止、
     看门狗、状态发布。
5. 本计划文件。

**明确不改：** `SCKAdapter.swift`、`ScreenRecordingEngine.swift`、
`ScreenRecordingEngine+Segmented.swift`、`RecordingWindowExclusionRegistry`、
`FogMenu*`、`CaptureViewModel*`、`App.swift`、`project.yml`、`.xcodeproj`、依赖、CI、
权限、`*.lproj`、`*.strings`。

### 3.4 锁定接口（下一阶段按此接入）

```swift
import CoreGraphics
import Foundation

public struct FogBackgroundSamplingIntent: Sendable, Equatable {
    public let isUserEnabled: Bool      // 用户明确开启（持久化开关的读取结果）
    public let isMenuPresented: Bool    // 菜单实际已显示
    public init(isUserEnabled: Bool, isMenuPresented: Bool)
}

public struct FogBackgroundSamplingRequest: Sendable, Equatable {
    public let intent: FogBackgroundSamplingIntent
    public let displayID: CGDirectDisplayID
    public let displayFrame: CGRect     // NSScreen.frame（AppKit 全局点，左下原点）
    public let displayScale: CGFloat    // NSScreen.backingScaleFactor
    public let menuFrame: CGRect        // FogMenuPanel.frame（AppKit 全局点）
    public let menuWindowNumber: Int    // FogMenuPanel.windowNumber（CGWindowID）
    public init(intent:displayID:displayFrame:displayScale:menuFrame:menuWindowNumber:)
}

public struct FogBackgroundSamplingConfiguration: Sendable, Equatable {
    public var maximumSampleDimension: Int      // 输出最长边像素，默认 48，钳制 16...96
    public var framesPerSecond: Int             // 流上限，默认 3，钳制 1...10
    public var minimumDeliveryInterval: TimeInterval // 交付限频，默认 0.25s，钳制 0.1...2
    public var smoothingFactor: Double          // EMA，默认 0.35，钳制 0.05...1
    public var changeThreshold: Double          // sRGB 死区，默认 0.01，钳制 0...0.2
    public var frameStallTimeout: TimeInterval  // 无帧看门狗，默认 2.0s，钳制 0.5...10
    public init(...)                            // 全部带默认值
}

public struct FogBackgroundSample: Sendable, Equatable {
    public let red: Double          // sRGB 0...1（已平滑）
    public let green: Double
    public let blue: Double
    public let luminance: Double    // 线性相对亮度 0...1
    public let sampledAt: TimeInterval // systemUptime 单调时钟
    public init(...)
}

public enum FogBackgroundSelfExclusion: Sendable, Equatable {
    case excludingOwningApplication(processID: Int32)
    case excludingOwnedWindows(menuWindowID: CGWindowID, windowCount: Int)
}

public struct FogBackgroundSamplingRun: Sendable, Equatable {
    public let displayID: CGDirectDisplayID
    public let menuWindowNumber: Int
    public let sourceRect: CGRect       // 显示器局部、左上原点的点坐标
    public let pixelSize: CGSize        // 输出像素尺寸
    public let sampleInterval: TimeInterval
    public let selfExclusion: FogBackgroundSelfExclusion
    public init(...)
}

public enum FogBackgroundSamplingBlock: Sendable, Equatable {
    case userDisabled
    case menuNotPresented
    case permissionNotGranted
    case invalidRequest
    case displayUnavailable
    case displayGeometryMismatch
    case menuNotOwnedByThisProcess
    case selfExclusionUnavailable
}

public enum FogBackgroundSamplingFailure: Sendable, Equatable {
    case contentUnavailable
    case streamStartFailed
    case streamStoppedUnexpectedly
    case frameUnreadable
    case streamStalled
}

public enum FogBackgroundSamplingStatus: Sendable, Equatable {
    case idle
    case blocked(FogBackgroundSamplingBlock)
    case starting
    case running(FogBackgroundSamplingRun)
    case stopping
    case failed(FogBackgroundSamplingFailure)
}

public typealias FogBackgroundSampleHandler = @Sendable (FogBackgroundSample) -> Void
public typealias FogBackgroundStatusHandler = @Sendable (FogBackgroundSamplingStatus) -> Void

public actor FogBackgroundSampler {
    public init(
        configuration: FogBackgroundSamplingConfiguration = .init(),
        preflightPermission: @escaping @Sendable () -> Bool = { CGPreflightScreenCaptureAccess() }
    )
    public func setHandlers(
        sample: FogBackgroundSampleHandler?,
        status: FogBackgroundStatusHandler?
    )
    @discardableResult
    public func start(_ request: FogBackgroundSamplingRequest) async -> FogBackgroundSamplingStatus
    public func stop() async
    public func currentStatus() -> FogBackgroundSamplingStatus
    public func currentRun() -> FogBackgroundSamplingRun?
}
```

**调用约束（必须写进 S2）：**

- `preflightPermission` 默认是 **`CGPreflightScreenCaptureAccess`**：不弹窗、不请求。
  **禁止**把 `CGRequestScreenCaptureAccess` / 打开系统设置传进来。
- 每次菜单打开调用一次 `start`；菜单开始关闭时立刻调用 `stop`，不要等淡出完成。
- `start` 会**取代**旧会话：generation 递增、旧流先停、迟到帧丢弃。
- 同一显示器同一位置不必重复 `start`；菜单移动到另一块屏 / 屏幕参数变化时用新请求再调
  `start`，或先 `stop` 再 `start`。
- handler 在采样 actor 的执行器上同步调用，**不保证主线程**；S2 必须自行
  `Task { @MainActor in ... }` 后更新 UI。
- `status` 只含枚举、显示器 ID、窗口号、矩形、尺寸；**不含窗口标题、应用名、颜色**。
- 样本只含颜色/亮度/单调时间；**不落盘、不打日志、不进历史、不上传**。

### 3.5 生命周期（显式状态机）

```
idle
  └─ start(request)
       ├─ userDisabled / menuNotPresented / invalidRequest / permissionNotGranted
       │     / displayUnavailable / displayGeometryMismatch
       │     / menuNotOwnedByThisProcess / selfExclusionUnavailable
       │        → blocked(reason)            （无流）
       ├─ starting → contentUnavailable / streamStartFailed
       │        → failed(reason)             （无流）
       └─ starting → running(run)            （流已启动）
             ├─ stop()                      → stopping → idle
             ├─ 新 start()                   → 旧流 stop → 新会话
             ├─ 流错误                        → failed(streamStoppedUnexpectedly)
             ├─ 连续不可读帧                  → failed(frameUnreadable)
             └─ 超过 frameStallTimeout 无帧   → failed(streamStalled)
```

- **generation token**：每次 `start` / `stop` / 失败收口递增。样本、帧心跳、失败回调
  携带创建时的 token；actor 只接受 `token == generation` 且状态为 `.running` 的样本。
- **停止顺序**：递增 generation → 取消看门狗 → 摘除 output → `stopCapture()` →
  清空 `run` / 平滑状态 → 发布 `.idle`。任何 await 之后都重新校验 generation。
- **旧流先停**：`start` 一开始就把旧流摘除并尝试停止，再构建新流；避免两条流并存。
- **看门狗**：每 250ms 检查一次 `lastFrameUptime`；超时即失败并停流。
- **不阻塞主线程**：所有等待都在 actor / 采样串行队列上；S2 的调用点用 `Task` 包裹。

### 3.6 权限与同意（fail-closed）

启动判定顺序（任何一步失败都不启动、不弹窗）：

1. `intent.isUserEnabled == true`，否则 `.blocked(.userDisabled)`。
2. `intent.isMenuPresented == true`，否则 `.blocked(.menuNotPresented)`。
3. 请求字段有限、`displayID != 0`、`menuWindowNumber > 0`、尺寸/缩放有效，
   否则 `.blocked(.invalidRequest)`。
4. `preflightPermission() == true`，否则 `.blocked(.permissionNotGranted)`。
   **此处绝不调用任何 request API，也不打开系统设置。**
5. 只有 preflight 通过后，才枚举 `SCShareableContent`；枚举失败即
   `.failed(.contentUnavailable)`，不再重试、不弹窗。

**已知限制（必须保留）：** 仓库注释记录 macOS 15 对临时/ad-hoc 签名构建
`CGPreflightScreenCaptureAccess()` 可能恒为 `false`。按本规格，这类构建会一直
`.blocked(.permissionNotGranted)`，采样不可用但**安全**。S3 真机验收时若确认
preflight 不可用，需要另行评审「如何在菜单打开前取得可缓存授权快照」，
不得在本阶段擅自改成调用 `CGRequestScreenCaptureAccess`。

### 3.7 自身排除（不依赖 `sharingType`）

`SCShareableContent` 枚举后：

1. 取当前进程 `SCShareableApplication`：`processID == ProcessInfo.processInfo.processIdentifier`。
2. 若存在 `windowID == menuWindowNumber` 的可共享窗口，其 `owningApplication.processID`
   **必须**等于本进程；否则 `.blocked(.menuNotOwnedByThisProcess)`。
3. 排除模式二选一，均为可验证模式：
   - **首选**：找到本进程 `SCRunningApplication` →
     `SCContentFilter(display:excludingApplications:[ownApp], exceptingWindows:[])`，
     依据公开 API contract：该应用的所有窗口都不进入捕获，包含本菜单面板。
     `sharingType` 不参与判定。
   - **回退**：仅当菜单窗口可枚举且属于本进程时，使用
     `SCContentFilter(display:excludingWindows: ownWindows ∪ [menuWindow])`；
     状态标记 `.excludingOwnedWindows(menuWindowID:windowCount:)`。
   - 两者都无法确认 → `.blocked(.selfExclusionUnavailable)`，不采样。

### 3.8 坐标、显示器与缩放

- AppKit 全局坐标：左下原点、Y 向上；`SCStreamConfiguration.sourceRect`：
  **显示器局部、左上原点、单位 points**。
- 换算（不依赖主屏，天然支持负坐标/多屏）：

```
localX   = menuFrame.minX - displayFrame.minX
localTop = displayFrame.maxY - menuFrame.maxY
local    = CGRect(x: localX, y: localTop, width: menuFrame.width, height: menuFrame.height)
```

- 与 `CGRect(origin: .zero, size: SCDisplay.frame.size)` 求交并钳制；交点小于 8×8
  points 视为 `.invalidRequest`。
- 用 `displayFrame` 与 `SCDisplay.frame` 的宽高比对（容差 1pt）；不一致视为
  `.blocked(.displayGeometryMismatch)`，避免把菜单采到另一块屏。
- 输出像素：`regionPoints × displayScale`，按 `maximumSampleDimension` 等比缩小，
  最小 1×1；`sourceRect` 仍用 points，`width/height` 用像素。

### 3.9 流配置（低开销）

```swift
configuration.width  = 输出像素宽
configuration.height = 输出像素高
configuration.minimumFrameInterval = CMTime(value: 1, timescale: framesPerSecond)
configuration.queueDepth = 2
configuration.pixelFormat = kCVPixelFormatType_32BGRA
configuration.showsCursor = false
configuration.capturesAudio = false
configuration.scalesToFit = false   // 只缩小，不放大
```

- 专用串行队列 `DispatchQueue(label:qos:.utility)` 接收帧。
- 输出帧本身已 ≤ 96px；像素循环再按 `step` 抽稀，最多约 64×64 个采样点。
- 线性光平均 + sRGB 编码；EMA 在**线性空间**做，避免暗部发灰。
- 死区：与上次交付相比 sRGB 最大分量差 < `changeThreshold` 时不重复交付。
- 不分配与整屏成比例的缓冲区；不持有 `CGImage`。

### 3.10 失败处理矩阵

| 触发 | 状态 | 动作 | 菜单影响 |
|---|---|---|---|
| 用户未开启 / 菜单未打开 | `.blocked` | 不枚举内容、不建流 | 无 |
| preflight 无权限 | `.blocked(.permissionNotGranted)` | 不请求、不弹窗、不建流 | 无 |
| 显示器不存在 / 几何不一致 | `.blocked` | 不建流 | 无 |
| 自身排除无法确认 | `.blocked(.selfExclusionUnavailable)` | 不建流 | 无 |
| `SCShareableContent` 失败 | `.failed(.contentUnavailable)` | 不重试、不弹窗 | 无 |
| `startCapture` 抛错 | `.failed(.streamStartFailed)` | 移除 output，保持 idle 资源 | 无 |
| 流中途停止 | `.failed(.streamStoppedUnexpectedly)` | 停流、清状态 | 无 |
| 连续 8 帧不可读 | `.failed(.frameUnreadable)` | 停流、清状态 | 无 |
| 2s 无帧 | `.failed(.streamStalled)` | 停流、清状态 | 无 |
| 切换显示器 / 关闭菜单 | 新 `start` / `stop` | 旧流先停，迟到帧丢弃 | 无 |

S2 的 UI 规则：只有 `.running` 才使用采样色；其余状态一律保留系统材质基线。

### 3.11 隐私与数据边界

- 无 `Logger`、无 `print`、无文件 I/O、无 UserDefaults、无网络。
- `FogBackgroundSamplingStatus` 不含标题/应用名；`FogBackgroundSample` 只含颜色/亮度/时间。
- 不缓存图像；`CMSampleBuffer` / `CVPixelBuffer` 只在回调作用域内使用，不逃逸。
- 不在 `start` 之外触发任何权限 API。

### 3.12 持久化 / 同意接入建议（S2 实施，不在本轮落代码）

- 新键：`PreferenceKeys.fogMenuBackgroundSamplingEnabled = "fogMenu_backgroundSamplingEnabled"`，
  默认 **`false`**（`PreferenceDefaults` 同步），只存 `Bool`，不存颜色/采样样本/显示器历史。
- 读取封装：`FogMenuPreferences.isBackgroundSamplingEnabled(in:)`，缺省/损坏一律 `false`。
- 设置页：`QuickMenuPreferencesCard` 增加一个默认关闭的开关；文案四语言键建议
  `"Sample background colors while the quick menu is open"` +
  说明「仅在本机内存中取色，不保存、不上传」。
- 同意流程：**只在设置页**、且用户主动开启时，才允许走既有的
  `ScreenCapturePermissionGate` 请求/引导；菜单打开路径只读开关 + preflight。
- 关闭开关时：立即 `stop()`，不保留任何颜色缓存；下次打开菜单按未开启处理。
- 若系统权限被撤销：`start` 返回 `.blocked(.permissionNotGranted)`，UI 自动回退系统材质，
  不弹窗、不跳设置。

### 3.13 S2 接线配方（本轮不执行）

1. `FogMenuSurface` 增加只读：`frame: CGRect`、`windowNumber: Int`、
   `backingScaleFactor: CGFloat`（由 `NSWindow` / `NSScreen` 提供）。
2. `FogMenuController.present()` 在 `surface.isVisible` 校验通过后：
   - 读取 `FogMenuPreferences.isBackgroundSamplingEnabled()`；
   - 组装 `FogBackgroundSamplingRequest`（intent 两个 Bool、displayID 由
     `NSScreen.deviceDescription["NSScreenNumber"]`、displayFrame、scale、panel frame、
     windowNumber）；
   - `Task { await sampler.start(request) }`；handler 回主线程写
     `FogMenuModel.backgroundSample` / 视图 tint。
3. `dismiss(then:)` 一开始（`phase = .closing` 之后、淡出之前）：
   `Task { await sampler.stop() }`，不等待、不参与关闭 completion。
4. `NSApplication.didChangeScreenParametersNotification` → 若仍 `.running` 且请求字段变化，
   用新请求重新 `start`；失败则保持系统材质。
5. 视图：`.running` 时以样本色做低幅度 tint / 材质着色；`.blocked` / `.failed` / `.idle`
   时完全保持当前 `FogMenuSurface` 的 `.hudWindow + .behindWindow` 基线。
   降低透明度（`reduceTransparency`）时优先系统实色降级，不叠加采样色。

### 3.14 验证命令（本轮唯一允许）

```bash
# 1) 快速类型检查 / 包编译（新文件所在包）
swift build --package-path Packages/CaptureCore

# 2) 必要 App Debug 编译（确认 App 目标可链接新 API）
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' build
```

- 不跑任何测试（含 `swift test`、`--build-tests`）、不跑 lint/本地化脚本、不跑基线/专项评测。
- 不运行 `xcodegen generate`（仅新增 SPM 包内文件，工程无需重生成）。
- 不启动 App、不截图、不读取用户屏幕、不做 GUI 自动化。

### 3.15 失败处理与回滚

- 动工前只新增文件，不改既有文件；无需备份既有源码。
- 编译失败：先读原始错误、单点修复；**连续 3 次**构建失败即停止，
  删除本任务新增的 4 个源码文件（保留本计划与既有未提交内容），在本文件记录 `BLOCKED`。
- 回滚命令（仅在需要时、且确认只删除本轮新增文件）：

```bash
rm Packages/CaptureCore/Sources/FogMenu/FogBackgroundSamplingTypes.swift \
   Packages/CaptureCore/Sources/FogMenu/FogBackgroundColorMath.swift \
   Packages/CaptureCore/Sources/FogMenu/FogBackgroundSampleOutput.swift \
   Packages/CaptureCore/Sources/FogMenu/FogBackgroundSampler.swift
```

- 绝不 `git checkout` / `git reset` / `git clean`：工作树含此前多文件未提交改动。

### 3.16 本轮明确不验证（不得当作已通过）

- 真实屏幕取色效果、动态背景跟随、颜色准确性。
- 菜单自身是否真的不入镜（只验证 API 过滤模式与前置校验，不做真实抓取）。
- 权限拒绝/已授权两种真实 TCC 状态（不弹窗、不改系统设置）。
- 多显示器切换、负坐标、接缝、Retina 实际像素。
- 性能/功耗真实数据（只有静态配置与复杂度约束）。
- S2/S3 的 UI、设置、四语言、回退观感。

---

## 4. S1 Evidence（2026-11-30 回填）

### 4.1 实际新增文件（未修改任何既有文件）

| 文件 | 行数 | 内容 |
|---|---:|---|
| `Packages/CaptureCore/Sources/FogMenu/FogBackgroundSamplingTypes.swift` | 270 | 请求/配置/样本/自身排除/运行描述/阻塞/失败/状态/handler |
| `Packages/CaptureCore/Sources/FogMenu/FogBackgroundColorMath.swift` | 110 | BGRA → 线性光平均 → sRGB；相对亮度；死区比较 |
| `Packages/CaptureCore/Sources/FogMenu/FogBackgroundSampleOutput.swift` | 125 | `SCStreamOutput`/`SCStreamDelegate`；串行队列；限频；EMA；8 帧不可读失败 |
| `Packages/CaptureCore/Sources/FogMenu/FogBackgroundSampler.swift` | 540 | `public actor`；fail-closed 门禁；应用/窗口排除；坐标换算；流启动/停止；看门狗；generation 防迟到帧 |
| `Docs/superpowers/plans/2026-11-30-fog-background-sampling.md` | 本文件 | 任务总计划与阶段台账 |

### 4.2 实现中确认的关键事实（observed / 代码与 SDK 头文件）

1. `SCStreamConfiguration.sourceRect` 的公开头文件写明：**points，显示器逻辑坐标**；
   `width/height` 是**像素**。因此本实现用 `displayScale` 把点换算成输出像素，
   `sourceRect` 保持点坐标，与仓库 `ScreenRecordingEngine` 的既有用法一致。
2. `SCContentFilter(display:excludingApplications:exceptingWindows:)` 的公开 contract：
   **被排除应用的所有窗口都不进入捕获**；桌面背景与 Dock 仍会包含。本实现优先用该模式，
   不把 `FogMenuPanel.sharingType = .none` 当作排除证据。
3. 回退模式 `excludingWindows:` 只有在**菜单窗口本身可枚举且属于本进程**时才启用；
   否则 `.blocked(.selfExclusionUnavailable)`。这条分支不会用空排除列表“假装安全”。
4. 权限只调用 `CGPreflightScreenCaptureAccess`（不弹窗）；代码中不存在
   `CGRequestScreenCaptureAccess`、系统设置跳转、`SCShareableContent` 之外的请求路径。
5. `FogBackgroundSampleOutput` 的可变状态全部限定在串行 `queue`；actor 只接收
   `token == generation` 且状态 `.running` 的样本，并按 `sampledAt` 单调交付。
6. 未新增 `Logger` / `print` / 文件 / UserDefaults / 网络调用；颜色只在内存中流转。

### 4.3 验证台账

| # | 检查 | 命令 / 方法 | 原始结果（关键行） | Exit | 状态 |
|---|---|---|---|---|---|
| 1 | CaptureCore 首次编译（4 个新文件） | `swift build --package-path Packages/CaptureCore` | `Build complete! (22.85s)`；日志含 4 个 `Compiling CaptureCore FogBackground*.swift` | 0 | ran/pass |
| 2 | 生命周期重构后 CaptureCore 复编 | 同一命令 | `Build complete! (2.13s)`；仅 `FogBackgroundSampler.swift` 重编 | 0 | ran/pass |
| 3 | App Debug 首次编译 | 下方 xcodebuild | `** BUILD SUCCEEDED **`；App 构建日志含 4 个新文件在 `CaptureCore` target 的 `SwiftCompile` | 0 | ran/pass |
| 4 | 加入单调交付守卫后的 CaptureCore 复编 | `swift build --package-path Packages/CaptureCore` | `Build complete! (1.39s)` | 0 | ran/pass |
| 5 | 最终 App Debug 编译（终稿源码） | 下方 xcodebuild | `** BUILD SUCCEEDED **`；仅 `FogBackgroundSampler.swift` 增量重编 | 0 | ran/pass（最终源码） |
| 6 | 新文件 `warning:` / `error:` 计数 | `grep` 构建日志 | 4 个新文件的 `warning:` / `error:` 均为 0；日志中的 `error:` 行是既有源码参数名，不是诊断 | — | ran/pass |
| 7 | 真实屏幕取色 / 动态背景 / 自身不入镜 | — | 未启动 App、未抓屏 | — | not-run: 本轮禁止 GUI/截图/屏幕抓取 |
| 8 | 权限拒绝 / 已授权真实 TCC 行为 | — | 未改系统设置、未触发权限 | — | not-run: 本轮禁止 |
| 9 | 多显示器/负坐标/接缝/Retina 实际像素 | — | 仅静态换算与容差校验 | — | not-run: 无实机 |
| 10 | 性能 / 功耗 | — | 仅静态配置（3fps、≤96px、queueDepth 2） | — | not-run: 无实机 |
| 11 | 单元/集成/基线/专项评测 / 本地化脚本 | — | — | — | not-run: 本轮明确禁止 |
| 12 | 格式静态检查（补充，只读） | `xcrun swift-format lint --configuration .swift-format <4 个新文件>` | 无输出 | 0 | ran/pass |
| 13 | SwiftLint 静态检查（补充，只读） | `swiftlint lint --strict --config .swiftlint.yml Packages/CaptureCore/Sources/FogMenu` | `Found 0 violations, 0 serious in 4 files.` | 0 | ran/pass |

```bash
# 包级编译
swift build --package-path Packages/CaptureCore

# App Debug 编译（唯一 App 验证层级）
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' build
```

构建日志（仅本机临时目录）：

- `/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/fog-s1-capturecore-build.log`
- `/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/fog-s1-capturecore-build2.log`
- `/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/fog-s1-app-build.log`
- `/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/fog-s1-app-build-final.log`

### 4.4 未验证 / 已知风险（不得当作已通过）

1. **真实取色效果未验证。** 没有启动 App、没有抓取任何屏幕，因此不能声称背景跟随、
   颜色准确、雾感改善。
2. **自身排除只做了 contract 级验证。** 代码优先排除本进程应用；但本机 SnapGlass
   作为菜单栏应用时，`SCShareableContent.applications` 是否一定包含本进程
   **未实测**。若不包含且菜单窗口因 `.none` 不可枚举，会 `.blocked(.selfExclusionUnavailable)`
   并回退系统材质——这是安全方向，不是功能已通过。
3. **macOS 15 临时签名构建的 preflight 限制。** 仓库既有注释指出 ad-hoc 构建
   `CGPreflightScreenCaptureAccess()` 可能恒为 false；本实现会一直
   `.blocked(.permissionNotGranted)`。这是 fail-closed 行为，需要 S3 真机确认是否影响
   正常签名构建；不得擅自改成请求 API。
4. **多显示器/切换显示器未实测。** 只保证同一套显示帧换算与 generation 失效；
   真实热插拔、菜单跨屏、负坐标接缝未运行。
5. **性能未实测。** 只有静态预算：3fps、最长边 48px（上限 96）、queueDepth 2、
   串行 utility 队列、线性光平均。真实 CPU/GPU/功耗影响未知。
6. **S2 接线未做。** 当前没有任何视图或设置读取该服务；`FogBackgroundSampler` 不会被
   App 启动路径创建或调用。因此本轮不会触发生产采样或权限弹窗。
7. **未改 `FogMenuSurface` / `FogMenuController` / 视图 / 四语言 / 工程 / 依赖。**
   下一阶段接线时必须按 §3.13 与 §3.4 的调用约束执行。
8. **`stopCapture()` 失败时的边界。** 停止前已递增 generation 并摘除 output/stream
   引用，迟到帧会被丢弃；`stopCapture()` 抛错只被忽略，不重试、不阻塞关闭。若真实环境
   出现“流未彻底停止”的情况，需要 S3 观察并另行加固（本轮不宣称已覆盖）。
9. **应用级排除会连带排除 SnapGlass 的其他窗口。** 这是为了避免菜单自身入镜的
   保守选择；若菜单背后正好压着 SnapGlass 自己的窗口，采样会看到该窗口下方的桌面，
   而不是那个窗口本身。该行为需在 S3 的观感验收中确认。

### 4.5 变更边界证据

- `git status --short` 相对开工基线**只多出**：
  - `?? Docs/superpowers/plans/2026-11-30-fog-background-sampling.md`
  - `?? Packages/CaptureCore/Sources/FogMenu/`（4 个新文件）
- `git diff --stat` 仍只列出开工前的 18 个已修改文件；新增文件是 untracked，
  没有出现在既有文件的 diff 中。
- 未改 `project.yml`、`SnapGlass.xcodeproj`、依赖、CI、权限、`*.lproj`、用户数据；
  未 commit / push / 建 PR。

---

## 5. S2 — 实施细节（动代码前落版）

> 触发：用户批准完整方案并反馈「旧版仍灰」，要求由子代理边核查边执行。
> 本轮只做 S2 的接线、同意入口、颜色呈现与降级；不做真机验收（S3），
> 不跑测试 / GUI / App / 抓屏。

### 5.1 S2 目标（可验收的行为）

1. **默认零采集。** 新开关默认 `false`；关闭时不创建 `FogBackgroundSampler` 会话、
   不枚举 `SCShareableContent`、不 preflight、不弹窗。
2. **唯一入口在设置。** 只有设置页的独立 opt-in 能写这个开关；菜单打开路径只读，
   绝不写、绝不请求系统权限。
3. **面板可见后才采样。** 先 `present` → 校验 `surface.isVisible` → 组装真实
   `NSScreen` / 面板 frame / windowNumber → 异步 `start`。着色出现前始终是系统材质。
4. **任何关闭路径立即停流。** 淡出开始、失焦、切 App、切 Space、显示器参数变化、
   休眠/会话切换、终止、设置里关掉、权限被撤销 → 立刻停流并把色调清空。
5. **迟到样本不可跨会话。** 协调器自己维护 session token，actor 内部 generation
   仍然保留；两层都要求 token 匹配，下一次打开拿到的是干净模型。
6. **失败即回退，不弹窗。** `blocked` / `failed` 一律保留系统材质；VoiceOver 每次打开
   最多播报一次「已改用系统材质」；设置页同步显示权限缺口与入口。
7. **颜色只在内存。** 不新增日志、文件、历史、网络写入；状态与样本不含标题/应用名。

### 5.2 改动范围（文件清单，按依赖顺序）

| # | 文件 | 类型 | 改动 |
|---|---|---|---|
| 1 | `Packages/SharedKit/Sources/PreferenceKeys.swift` | 修改 | 新增 `fogMenuBackgroundSamplingEnabled` 键与 `false` 默认值 |
| 2 | `Packages/SharedKit/Sources/FogMenu/FogMenuConfiguration.swift` | 修改 | `FogMenuPreferences` 增加读写该开关的方法；`reset` 不动该键 |
| 3 | `Packages/SharedKit/Sources/FogMenu/FogMenuBackgroundTint.swift` | 新增 | 展示用色调值类型：钳制、去饱和上限、线性亮度、前景选择 |
| 4 | `Packages/SharedKit/Sources/FogMenu/FogMenuVisualStyle.swift` | 修改 | 新增 `tintedCenterTintOpacity`、`backgroundTintOpacity` 并纳入 `validated()` |
| 5 | `Packages/CaptureCore/Sources/FogMenu/FogBackgroundColorMath.swift` | 修改 | 修正 S1 均值算法：色相桶按彩度质量选代表色、保亮度、低彩度回中性、限饱和 |
| 6 | `App/SnapGlass/Sources/FogMenu/FogMenuSurface.swift` | 修改 | 新增 `FogMenuSamplingTarget` 与协议只读属性 `samplingTarget` |
| 7 | `App/SnapGlass/Sources/FogMenu/FogMenuPanel.swift` | 修改 | 用真实 `NSScreen` / `frame` / `windowNumber` 实现 `samplingTarget` |
| 8 | `App/SnapGlass/Sources/FogMenu/FogMenuBackgroundSampling.swift` | 新增 | `@MainActor` 协调器：串行命令链、session token、回调、权限复检 |
| 9 | `App/SnapGlass/Sources/FogMenu/FogMenuModel.swift` | 修改 | 新增 `@Published var backgroundTint: FogMenuBackgroundTint?` |
| 10 | `App/SnapGlass/Sources/FogMenu/FogMenuController.swift` | 修改 | present 后启动、所有关闭路径停止、观察设置/权限变化、一次性回退播报 |
| 11 | `App/SnapGlass/Sources/FogMenu/FogMenuView.swift` | 修改 | 材质上叠加钳制后的色调；按亮度选前景；高对比/降透明度不叠加 |
| 12 | `App/SnapGlass/Sources/Windows/QuickMenuPreferencesCard.swift` | 修改 | 独立 opt-in、常驻本地采样说明、权限缺口提示与系统设置入口 |
| 13 | `App/SnapGlass/Resources/{en,zh-Hans,ja,ko}.lproj/Localizable.strings` | 修改 | 新增 5 个键，四语言同步 |

**明确不改：** `FogBackgroundSamplingTypes.swift`、`FogBackgroundSampler.swift`、
`FogBackgroundSampleOutput.swift` 的公开接口（除非编译证明必须）、`project.yml`、
`.xcodeproj`、依赖、CI、TCC/权限配置、`SCKAdapter`、录屏/截图主流程、历史存储。

### 5.3 新增接口（锁定）

```swift
// SharedKit
public extension PreferenceKeys {
    static let fogMenuBackgroundSamplingEnabled = "fogMenu_backgroundSamplingEnabled"
}
public extension PreferenceDefaults {
    static let fogMenuBackgroundSamplingEnabled = false
}
public extension FogMenuPreferences {
    static func isBackgroundSamplingEnabled(in defaults: UserDefaults = .standard) -> Bool
    static func setBackgroundSamplingEnabled(_ enabled: Bool, in defaults: UserDefaults = .standard)
}

public struct FogMenuBackgroundTint: Equatable, Sendable {
    public let red: Double            // sRGB 0...1，已限饱和
    public let green: Double
    public let blue: Double
    public let linearLuminance: Double
    public init(red: Double, green: Double, blue: Double)
    public var prefersDarkForeground: Bool
}

// App
struct FogMenuSamplingTarget: Equatable, Sendable {
    let displayID: CGDirectDisplayID
    let displayFrame: CGRect
    let displayScale: CGFloat
    let menuFrame: CGRect
    let menuWindowNumber: Int
}
@MainActor protocol FogMenuSurface {
    var samplingTarget: FogMenuSamplingTarget? { get }
}

@MainActor final class FogMenuBackgroundSampling {
    var onFallback: (@MainActor () -> Void)?
    var isActive: Bool { get }
    func attach(model: FogMenuModel?)
    func start(target: FogMenuSamplingTarget, isUserEnabled: Bool, isMenuPresented: Bool)
    func stop()
    func revalidatePermission()
}
```

### 5.4 生命周期接线（控制器）

| 时机 | 动作 |
|---|---|
| `present()` 且 `isVisible` 通过 | 读开关；为 true 时用 `surface.samplingTarget` 调 `start`；false 时什么都不做 |
| `dismiss(then:)` 进入 `.closing` | `stop()`：同步清 tint、异步停流，不参与关闭 completion |
| `closeImmediatelyForCapture()` | 在 `orderOut` 前 `stop()` |
| `restoreAfterFailedClose` | 保持停止；tint 已清空，菜单以系统材质继续可用 |
| `didResignKey` / `didResignActive` / 切 App / 切 Space / 屏幕参数 / 休眠 / 会话切换 / 终止 | 仍走既有 `dismiss(then: nil)`，因此自动停流 |
| `NSApplication.didBecomeActive`（菜单仍打开） | `revalidatePermission()`：仍授权则不动作；被撤销则停流并回退 |
| `.fogMenuBackgroundSamplingPreferenceDidChange` | 打开→`start`；关闭→`stop` 并清 tint |
| 状态 `blocked` / `failed` | 保留系统材质；协调器每次会话最多触发一次低优先级播报 |
| 状态 `running` / 样本到达 | 主线程写 `model.backgroundTint`；token 不匹配则丢弃 |

**并发与顺序：**

- 协调器用 `Task` 串行链（`await previous?.value`）保证 `stop → start` 的发送顺序，
  避免快速开合时旧 `stop` 杀掉新会话；关闭路径不 `await`。
- actor 的 generation 仍是最外层防线；协调器 token 负责「不写到下一次打开的模型」。
- 所有 `await` 都在后台任务里；主线程只做开关读取、目标组装与 UI 赋值。

### 5.5 颜色算法修正（S1 回填项）

S1 的 `averageLinearColor` 是纯线性均值，红/绿各半会抵消成灰。本轮改为：

1. 单次像素遍历里累计线性 RGB 均值（亮度基准）与每像素 sRGB 彩度 `max-min`。
2. 按色相分 12 个桶，用「彩度质量」（彩度累加）选出代表桶。
3. 平均彩度低于 `0.035` → 直接返回线性均值（低饱和背景保持中性，不硬造颜色）。
4. 否则代表色 = `均值 + (代表桶均值 - 均值) × 0.6`，再按线性亮度回拉到整体均值亮度
   （缩放比钳制在 `0.25...4`）。
5. sRGB 饱和度上限 `0.55`，超出时以最大分量为中心收彩度（不改色相）。
6. 输出仍是线性 RGB，交给 S1 既有的线性空间 EMA + 死区，平滑与限频不变。

`FogBackgroundSample` 的字段与语义不变；算法是启发式代表色，不宣称感知准确。

### 5.6 呈现与无障碍规则

- 系统材质（`.hudWindow` + `.behindWindow`）始终在底层；样本只在其上加一层径向渐隐色调：
  有色调时黑色 scrim 从 `0.18` 降到 `tintedCenterTintOpacity`，色调以
  `backgroundTintOpacity` 叠在上面，总暗度接近原值。
- `reduceTransparency`：不叠色调，继续用不透明 `windowBackgroundColor` + `labelColor`。
- `increaseContrast`：不叠色调，黑色 scrim 加深（`+0.12`）。
- 前景色：有色调且 `prefersDarkForeground`（线性亮度 ≥ `0.42`）→ 深色前景；否则白。
  **不再是固定白字压浅材质。**
- 色调切换用 `hoverDuration` 的 easeOut；降低动效时为 0（瞬时切换）。
- 设置页说明常驻显示（开启前即可读），不含任何颜色值或屏幕内容。

### 5.7 同意与权限边界

- 开关只写一个 `Bool`；不存颜色、样本、显示器历史、时间戳。
- 新代码中**不出现** `CGRequestScreenCaptureAccess`、不调用
  `PermissionService.requestScreenCapturePermission`。
- 设置页只在已开启且 preflight 为 false 时显示提示与「Open Screen Recording Settings」
  按钮（`PermissionService.openScreenCaptureSettings()`，用户主动点击才打开系统设置）。
- 菜单打开时的 preflight 仍是 `CGPreflightScreenCaptureAccess`；失败即系统材质。
- macOS 15 ad-hoc 签名下 preflight 可能恒为 false：表现为一直是系统材质 + 设置页提示，
  这是 fail-closed，不在本轮修改，也不改用请求 API。

### 5.8 已知限制与不做的事

- **不做真人视觉验证**：不启动 App、不截图、不抓屏，因此不能声称「灰已解决」。
  系统材质基线就是对照：关掉开关即纯系统材质；是否真正消除灰感需 S3 真人 A/B。
- 不新增「材质候选选择器」这一额外持久化设置；以开关作为 A/B 对照。
- 不声称「无授权也能取色」，也不声称「不会用到已开启的录屏权限」——采样确实依赖
  用户已授予的屏幕录制权限，只是绝不在采样路径请求或提升它。
- 不覆盖 `FogMenuSamplingTarget` 之外的面板几何逻辑；面板位置仍由既有 placement 决定。

### 5.9 验证计划（本轮允许项）

```bash
swift build --package-path Packages/SharedKit
swift build --package-path Packages/CaptureCore
xcodegen generate            # App target 的新增源文件需要重新生成工程
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' build
plutil -lint App/SnapGlass/Resources/{en,zh-Hans,ja,ko}.lproj/Localizable.strings
xcrun swift-format lint --configuration .swift-format <本轮改动的 .swift>
swiftlint lint --strict --config .swiftlint.yml <本轮改动的 .swift>
```

- 不跑 `swift test`、不跑 `scripts/test.sh`、不跑基线、不启动 App、不截图、不抓屏。
- 连续 3 次构建失败即停，回到本阶段改前状态（只回滚本轮改动，不动既有未提交内容）。

---

## 6. 变更清单（S1）

| 文件 | 类型 | 说明 |
|---|---|---|
| `Docs/superpowers/plans/2026-11-30-fog-background-sampling.md` | 新增 | 本任务总计划与阶段台账 |
| `Packages/CaptureCore/Sources/FogMenu/FogBackgroundSamplingTypes.swift` | 新增 | 请求/配置/样本/状态/失败类型 |
| `Packages/CaptureCore/Sources/FogMenu/FogBackgroundColorMath.swift` | 新增 | BGRA→线性平均→sRGB、亮度 |
| `Packages/CaptureCore/Sources/FogMenu/FogBackgroundSampleOutput.swift` | 新增 | SCStreamOutput、限频、EMA、死区 |
| `Packages/CaptureCore/Sources/FogMenu/FogBackgroundSampler.swift` | 新增 | actor 生命周期、权限/排除/坐标、看门狗 |

未修改任何既有文件；未改工程、依赖、CI、权限、本地化、用户数据。

---

## 7. S2 Evidence（2026-11-30 回填）

### 7.1 实际改动的文件

**新增（2 个源码文件）**

| 文件 | 行数 | 内容 |
|---|---:|---|
| `Packages/SharedKit/Sources/FogMenu/FogMenuBackgroundTint.swift` | 102 | 展示用色调：非有限值归零、`0...1` 钳制、饱和度上限 `0.55`、线性亮度、`prefersDarkForeground` |
| `App/SnapGlass/Sources/FogMenu/FogMenuBackgroundSampling.swift` | 217 | `@MainActor` 协调器：串行命令链、session token、`attach(model:)`、`start/stop/revalidatePermission`、一次性回退回调、`Notification.Name.fogMenuSamplingPreferenceDidChange` |

**修改（既有文件）**

| 文件 | 改动摘要 |
|---|---|
| `Packages/SharedKit/Sources/PreferenceKeys.swift` | `fogMenuBackgroundSamplingEnabled` 键 + `false` 默认值 |
| `Packages/SharedKit/Sources/FogMenu/FogMenuConfiguration.swift` | `FogMenuPreferences.isBackgroundSamplingEnabled(in:)` / `setBackgroundSamplingEnabled(_:in:)`；`reset` 明确不动该键 |
| `Packages/SharedKit/Sources/FogMenu/FogMenuVisualStyle.swift` | `tintedCenterTintOpacity = 0.12`、`backgroundTintOpacity = 0.22`；`validated()` 新增 `softOpacity` 上限 `0.5` |
| `Packages/CaptureCore/Sources/FogMenu/FogBackgroundColorMath.swift` | **S1 算法修正**：12 色相桶按彩度质量选代表色、0.6 权重、保亮度、低彩度回中性、饱和度上限 `0.55`（文件 271 行） |
| `App/SnapGlass/Sources/FogMenu/FogMenuSurface.swift` | `FogMenuSamplingTarget`（Sendable/Equatable）+ 协议 `samplingTarget`；`FogMenuBackdropView` 注释改为「自身不抓屏，可选色调由视图叠加」 |
| `App/SnapGlass/Sources/FogMenu/FogMenuPanel.swift` | 由 `windowNumber` / `NSWindow.screen` / `ScreenshotShelfScreenResolver.displayID` 实现 `samplingTarget`，任一缺失返回 `nil` |
| `App/SnapGlass/Sources/FogMenu/FogMenuModel.swift` | `@Published var backgroundTint: FogMenuBackgroundTint?`，每次打开重置为 `nil` |
| `App/SnapGlass/Sources/FogMenu/FogMenuController.swift` | present 后 `startBackgroundSamplingIfNeeded()`；dismiss / closeImmediatelyForCapture 开头 `stopBackgroundSampling()`；新增 `didBecomeActive` 权限复检观察、设置变更观察、一次性回退播报；init 增加 `backgroundSampling` 注入 |
| `App/SnapGlass/Sources/FogMenu/FogMenuView.swift` | 材质之上叠加径向渐隐色调；`scrimOpacity` 在有色调时降为 `tintedCenterTintOpacity`；高对比 / 降低透明度不叠色调；前景按色调亮度切换 |
| `App/SnapGlass/Sources/Windows/QuickMenuPreferencesCard.swift` | 独立 opt-in（默认 off）、常驻本地采样说明、未授权提示 + 「Open Screen Recording Settings」按钮；`onAppear` 只读 preflight |
| `App/SnapGlass/Resources/{en,zh-Hans,ja,ko}.lproj/Localizable.strings` | 各 +5 键，键名四语言完全一致 |

**未改：** `FogBackgroundSamplingTypes.swift`、`FogBackgroundSampler.swift`、
`FogBackgroundSampleOutput.swift` 的接口与实现；`project.yml`；依赖；CI；TCC/权限配置；
`SCKAdapter`；录屏/截图/历史主流程。`SnapGlass.xcodeproj` 为生成产物且未被 git 跟踪，
重新生成后 `git status` 无项目文件变更。

### 7.2 最终接口

```swift
public extension PreferenceKeys {
    static let fogMenuBackgroundSamplingEnabled = "fogMenu_backgroundSamplingEnabled"
}
public extension FogMenuPreferences {
    static func isBackgroundSamplingEnabled(in defaults: UserDefaults = .standard) -> Bool
    static func setBackgroundSamplingEnabled(_ enabled: Bool, in defaults: UserDefaults = .standard)
}

public struct FogMenuBackgroundTint: Equatable, Sendable {
    public let red, green, blue: Double
    public let linearLuminance: Double
    public var prefersDarkForeground: Bool
}

struct FogMenuSamplingTarget: Equatable, Sendable {
    let displayID: CGDirectDisplayID
    let displayFrame: CGRect
    let displayScale: CGFloat
    let menuFrame: CGRect
    let menuWindowNumber: Int
}

@MainActor final class FogMenuBackgroundSampling {
    var onFallback: (@MainActor () -> Void)?
    private(set) var isActive: Bool
    func attach(model: FogMenuModel?)
    func start(target: FogMenuSamplingTarget, isUserEnabled: Bool, isMenuPresented: Bool)
    func stop()
    func revalidatePermission()
}
```

### 7.3 关键行为（代码级，非实测）

1. **默认关闭的三层保证**：`PreferenceDefaults.fogMenuBackgroundSamplingEnabled = false`；
   `isBackgroundSamplingEnabled` 在键缺失或类型不符时返回 `false`；控制器在
   `startBackgroundSamplingIfNeeded()` 里先读开关，`false` 时直接返回，连 `samplingTarget`
   都不读取。开关关闭时不存在任何 `FogBackgroundSampler` 会话。
2. **无隐式权限请求**：新代码只调用 `CGPreflightScreenCaptureAccess`（设置页 `onAppear`、
   协调器 `revalidatePermission`）。设置页的「Open Screen Recording Settings」按钮调用
   既有 `PermissionService.openScreenCaptureSettings()`，只在用户点击时打开系统设置；
   采样路径中没有 `CGRequestScreenCaptureAccess`，也没有
   `PermissionService.requestScreenCapturePermission`。
3. **先材质后采样**：`present()` 依次 `present(at:)` → `guard surface.isVisible` →
   `startBackgroundSamplingIfNeeded()`。模型初始 `backgroundTint = nil`，首帧样本到达前
   始终是系统材质。
4. **真实几何来源**：`FogMenuPanel.samplingTarget` 用 `windowNumber > 0`、`NSWindow.screen`、
   `screen.frame`、`screen.backingScaleFactor`、窗口 `frame`；缺任一返回 `nil`，不猜屏。
5. **所有关闭路径停流**：`dismiss`（淡出前）、`closeImmediatelyForCapture`（orderOut 前）都
   调 `stop()`；其余生命周期（失焦、切 App、切 Space、显示器参数、休眠、会话切换、终止）
   走既有 `dismiss(then: nil)`，因此同样停流。`stop()` 同步清 `backgroundTint`，
   停流本身不 `await`，不参与关闭 completion。
6. **迟到样本双重防护**：actor 内部 generation（S1）+ 协调器 session token；样本/状态
   必须 `token == generation` 才被接受，且 `model` 为弱引用，关闭后不再写入。
7. **命令顺序**：`stop`/`start` 通过同一条 `Task` 链串行（`await previous?.value`），
   快速开合不会让旧 `stop` 杀掉新会话。
8. **隐私**：采样路径无 `Logger`、无 `print`、无文件/UserDefaults/网络写入；样本只转成
   `FogMenuBackgroundTint` 存入模型，随模型一起释放。
9. **无障碍**：`reduceTransparency` → 不叠色调，用不透明 `windowBackgroundColor`；
   `increaseContrast` → 不叠色调，黑 scrim `+0.12`；色调亮度 ≥ `0.42` → 深色前景，
   避免固定白字压浅材质；色调变化用 `hoverDuration`（降低动效时为 0）。

### 7.4 验证台账

| # | 检查 | 命令 / 方法 | 原始结果（关键行） | Exit | 状态 |
|---|---|---|---|---|---|
| 1 | SharedKit 编译（新色调 + 偏好方法） | `swift build --package-path Packages/SharedKit` | `[4/8] Compiling SharedKit FogMenuBackgroundTint.swift`；`Build complete! (1.16s)` | 0 | ran/pass |
| 2 | CaptureCore 编译（颜色算法重写） | `swift build --package-path Packages/CaptureCore` | `Build complete! (6.36s)` | 0 | ran/pass |
| 3 | App Debug 首次编译 | `xcodebuild ... build` | `EXIT:65`；`FogMenuController.swift:61/104: error: cannot find type 'FogMenuBackgroundSampling' in scope`；`Notification.Name has no member` | 65 | ran/fail（预期：生成工程尚未包含新 App 文件） |
| 4 | 重新生成工程 | `xcodegen generate` | `Created project at .../SnapGlass.xcodeproj`；`git status` 无被跟踪的项目变更 | 0 | ran/pass |
| 5 | App Debug 编译（接入后） | 同一命令 | `** BUILD SUCCEEDED **` | 0 | ran/pass |
| 6 | 重构协调器后的 App 编译 | 同一命令 | `BUILD SUCCEEDED`；剩 3 条 lint warning（行宽 2 + 文件长度 1） | 0 | ran/pass（有 warning） |
| 7 | 收窄文件与文案后的 App 编译 | 同一命令 | `BUILD SUCCEEDED`；本轮文件 0 warning / 0 error | 0 | ran/pass |
| 8 | 最终 App Debug 编译（终稿源码） | 同一命令 | `EXIT:0`；`** BUILD SUCCEEDED **`；日志共 2 条 warning，均在 `LibraryQuickLookCoordinator.swift` 与 `UpdaterManager.swift`（既有、与本轮无关）；其后又依次收紧回退播报 `phase` 守卫、把色调层改成常驻淡入，各编译一次，均 `EXIT:0` 且本任务文件 0 warning | 0 | ran/pass（最终源码） |
| 9 | `.strings` 语法 | `plutil -lint` ×4 | 四个文件均 `OK` | 0 | ran/pass |
| 10 | 四语言键对齐 | 本地一次性 Python 解析 | 4 文件各 5 键；`missing set()` / `extra set()` | 0 | ran/pass |
| 11 | 格式静态检查 | `xcrun swift-format lint --configuration .swift-format`（12 个文件） | 首次 1 条 DocC 参数顺序 warning → 修正后无输出 | 0 | ran/pass（终稿） |
| 12 | SwiftLint 静态检查 | `swiftlint lint --strict --config .swiftlint.yml`（同 12 个文件） | `Found 0 violations, 0 serious in 12 files.` | 0 | ran/pass |
| 13 | 真实背景取色 / 动态跟随 | — | 未启动 App、未抓屏 | — | not-run: 本轮禁止 GUI/抓屏 |
| 14 | 真实 TCC：已授权 / 拒绝 / 撤销 | — | 未改系统设置、未触发权限 | — | not-run: 本轮禁止 |
| 15 | 菜单自身是否真的不入镜 | — | 仅 S1 的 contract 级排除；未实测 | — | not-run: 禁止真实抓取 |
| 16 | 灰感是否解决 / 颜色观感 | — | 只做代码与静态检查 | — | not-run: 需 S3 真人 A/B |
| 17 | 性能 / 功耗 | — | 仅静态配置（3fps、≤96px、queueDepth 2） | — | not-run: 无实机 |
| 18 | 单元 / 集成 / 基线 / 本地化脚本 | — | — | — | not-run: 本轮明确禁止 |

构建日志（本机临时目录）：

- `/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/fog-s2-app-build.log`
  （同名文件被第 5 行的重跑覆盖，现存为成功日志；第 3 行的原始报错以本节引用为准）
- `/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/fog-s2-app-build2.log`
- `/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/fog-s2-app-build3.log`
- `/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/fog-s2-app-build-final.log`
- `/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/fog-s2-app-build-final2.log`
  （收紧回退播报 `phase` 守卫后的编译）
- `/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/fog-s2-app-build-final3.log`
  （色调层改为常驻淡入后的终稿编译）

### 7.5 与 S1 计划 §3.13 的偏差（已记录）

1. **显示器参数变化不重新采样，而是停流。** §3.13 原打算用新请求重新 `start`；实际控制器
   在这些通知上直接 `dismiss`，菜单已离开屏幕，重新采样没有对象。停流是 fail-closed
   且更简单，符合「切屏即停」的硬约束。
2. **必须执行 `xcodegen generate`。** App target 的源码由 `project.yml` 目录 glob 生成，
   新增的 `FogMenuBackgroundSampling.swift` 不在既有工程文件列表里；不生成工程就无法编译。
   工程产物未被 git 跟踪，生成后无跟踪文件变化。
3. **`reset()` 不清除采样同意键。** 「重置快捷菜单」只重置布局/开关/顺序；隐私同意必须由
   用户在独立开关上显式改变。
4. **回退播报去重移到协调器。** 控制器不再持有 `hasAnnouncedSamplingFallback`；协调器按
   会话重置，保证每次打开最多一次。
5. **设置页不调用请求 API。** 只给系统设置入口，避免「开启开关」触发系统弹窗。

### 7.6 已知限制 / 未验证（不得当作已通过）

1. **灰感是否解决未验证。** 本轮只在系统材质之上增加一层受钳制的色调，并把黑 scrim 在有
   色调时降到 `0.12`；材质本身没有替换、没有新增可选材质。没有真人 A/B，不能声称
   「不灰了」。开关关闭即系统材质基线，作为对照手段。
2. **颜色算法是启发式。** 色相分桶按彩度质量选代表色，可能偏向画面中面积小但更鲜艳的
   区域；低彩度阈值 `0.035`、代表权重 `0.6`、饱和上限 `0.55` 都未经观感校准。
3. **语义前景依赖色调亮度阈值 `0.42`。** 这是对「合成后表面」的近似；浅色背景 +
   `.hudWindow` 材质的真实对比度未实测。
4. **真实权限行为未验证。** 授权、拒绝、撤销、macOS 15 ad-hoc 构建 preflight 恒 false
   的表现都只做了代码路径检查；这类构建会一直显示系统材质（安全但功能不可见）。
5. **自身排除未实测。** 只确认代码按 S1 的 contract 级策略执行；SnapGlass 作为菜单栏应用
   是否出现在 `SCShareableContent.applications` 未验证。
6. **设置页权限状态不是实时的。** 只在 `onAppear`、切换开关、菜单打开时读取 preflight；
   用户在系统设置里改完后若不重新进入设置页，提示可能短暂滞后。
7. **VoiceOver 回退播报只对辅助技术可见。** 视觉用户看到的「反馈」就是回到系统材质；
   没有额外的可见提示条。
8. **没有测试覆盖。** 本轮禁止运行测试；新增的 `FogMenuPreferences` 读写、色调钳制、
   颜色分桶都没有自动化回归保护。
9. **性能未实测。** 只有静态预算；新增的色调层是一个带径向遮罩的 `Circle`，真实合成
   开销未知。

### 7.7 回滚（仅在需要时）

- 新增文件：`App/SnapGlass/Sources/FogMenu/FogMenuBackgroundSampling.swift`、
  `Packages/SharedKit/Sources/FogMenu/FogMenuBackgroundTint.swift`。
- 代码回滚按 §5.2 的 13 个文件逐项撤回本轮增量；不得 `git checkout` / `git reset` /
  `git clean`（工作树含此前多文件未提交改动）。
- 回滚后需再跑一次 `xcodegen generate` 与 App Debug 编译确认。
- 同意键 `fogMenu_backgroundSamplingEnabled` 若已写入用户 defaults，回滚代码后成为
  无害残留；不主动删除用户偏好。

---

## 8. S2b — 两处缺口补全（动代码前落版）

> 触发：控制器复核 S2 发现两处未达到已批准方案：
> ① 系统材质仍是写死的 `.hudWindow`，没有可对照的候选；
> ② 采样不可用只有 VoiceOver 播报，没有视觉可见状态。
> 本轮只补这两处，不改 S1 采样服务、不动既有截图/录屏/权限机制。

### 8.1 缺口一：可选的系统材质候选

**决定**

- 新增持久化候选 `FogMenuMaterial`：`.hudWindow`（现状）与 `.underWindowBackground`。
  两者都是 `NSVisualEffectView.Material` 的公开语义值，macOS 13 可用。
- **默认仍是 `.hudWindow`**：不改变任何现有用户已看到的表面，不静默切换观感。
- **不写「更清透 / 更好」的文案**，只说明「两者都是系统材质，可在菜单打开时比较」。
  哪一个在真实桌面上观感更好，本轮不做视觉验证。
- 选择真正驱动 `FogMenuBackdropView.makeNSView` / `updateNSView`；预览检查器用同一个
  持久化值并可直接切换，保证预览与实际窗口同源。
- 新键 `fogMenu_material`，只存枚举 raw value；缺失/未知值回退 `.hudWindow`。

**新增接口**

```swift
// SharedKit
public enum FogMenuMaterial: String, CaseIterable, Sendable, Hashable {
    case hudWindow
    case underWindowBackground
    public static let `default`: FogMenuMaterial = .hudWindow
    public var localizationKey: String
}
public extension FogMenuPreferences {
    static func material(in defaults: UserDefaults = .standard) -> FogMenuMaterial
    static func setMaterial(_ material: FogMenuMaterial, in defaults: UserDefaults = .standard)
}
```

- `FogMenuModel` 增加 `let material: FogMenuMaterial`（每次打开读取一次）。
- `FogMenuBackdropView` 增加 `let material: FogMenuMaterial`；App 层扩展映射到
  `NSVisualEffectView.Material`（`.hudWindow` / `.underWindowBackground`）。
- 设置页新增「Material」行（`Picker`），改动即持久化；`Reset Quick Menu` 一并恢复默认。
- DEBUG 预览检查器新增同名选择器；诊断 JSON 增加 `material` 字段。

### 8.2 缺口二：采样不可用的可见反馈

**决定**

- 在菜单内、中心死区内加一条**被动状态**（文字 + `info.circle`），只在「用户已开启采样
  且本次会话被拒绝/失败」时显示；不弹窗、不 toast、不阻断指针与键盘，不改变关闭时序。
- 文案统一为一句通用状态：「Sampling unavailable. Using the system material.」
  权限不足、自身排除无法确认、内容枚举失败、流失败共用这一句，不暴露窗口/应用/屏幕内容。
- 状态由协调器写入 `FogMenuModel.isUsingSystemMaterialFallback`；`.running` 立即清除，
  `stop()` / `attach()` 归零。VoiceOver 播报仍然保留，且仍每次会话最多一次。
- 采样关闭时不会出现该状态（没有会话、没有回调）。

**设置页权限刷新**

- `onAppear` 与 `NSApplication.didBecomeActiveNotification` 各读一次
  `CGPreflightScreenCaptureAccess`；**只读**，不启动采样、不调用任何请求 API。
  从系统设置返回后提示能自行更新。

### 8.3 改动文件（最小集）

| 文件 | 改动 |
|---|---|
| `Packages/SharedKit/Sources/FogMenu/FogMenuMaterial.swift` | 新增：候选枚举 + 本地化键 |
| `Packages/SharedKit/Sources/PreferenceKeys.swift` | `fogMenu_material` 键与默认 raw value |
| `Packages/SharedKit/Sources/FogMenu/FogMenuConfiguration.swift` | `material(in:)` / `setMaterial(_:in:)`；`reset` 一并删除材质键 |
| `App/SnapGlass/Sources/FogMenu/FogMenuSurface.swift` | `FogMenuBackdropView.material` + AppKit 映射扩展 |
| `App/SnapGlass/Sources/FogMenu/FogMenuModel.swift` | `material`、`isUsingSystemMaterialFallback` |
| `App/SnapGlass/Sources/FogMenu/FogMenuController.swift` | `makeModel` 传入材质（仅此一处） |
| `App/SnapGlass/Sources/FogMenu/FogMenuView.swift` | 传递材质；渲染被动状态 |
| `App/SnapGlass/Sources/FogMenu/FogMenuBackgroundSampling.swift` | 在状态回调里维护可见回退标记 |
| `App/SnapGlass/Sources/FogMenu/FogMenuPreviewPanel.swift` | 材质选择器 + 诊断字段 + 模型传值 |
| `App/SnapGlass/Sources/Windows/QuickMenuPreferencesCard.swift` | 材质行、重置同步、激活时刷新权限 |
| 4 × `Localizable.strings` | 新增 5 键 |

**不做：** 新依赖、工程/CI/权限配置、S1 采样服务与类型、`FogMenuBackdropView` 之外的
基线层、任何「更清透」或「已解决灰感」的表述。

### 8.4 新增文案（5 键）

1. `Material`
2. `HUD material`
3. `Under window background`
4. `Both choices are system materials. Compare them while the menu is open.`
5. `Sampling unavailable. Using the system material.`

### 8.5 验证（只做一次必要构建）

```bash
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' build
```

- 本轮不跑测试、lint、格式检查、本地化脚本、GUI、App、真实抓屏。
- 连续 3 次构建修复失败即停，只回滚本轮 §8.3 的增量，不动既有未提交内容与 S1 代码。
- 不新增 App target 文件，因此**不需要** `xcodegen generate`。

### 8.6 明确不宣称

- 不宣称任一候选在真实桌面上观感更好、或灰感已解决。
- 不宣称采样在无授权时可用；不宣称不会用到已授予的录屏权限。
- 可见状态只证明「UI 有反馈路径」，不证明真实 TCC/自身排除行为正确。

### 8.7 本轮执行结果（2026-11-30 回填）

**构建（唯一一次）**

```
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' build
→ EXIT 0, ** BUILD SUCCEEDED **
日志：.../T/opencode/fog-s2b-app-build.log
```

- 本轮 12 个改动文件在日志中均出现编译记录；`FogMenuMaterial.swift` 编译 0 warning / 0 error。
- 日志共 57 条 warning，全部位于本轮未触碰的既有文件（`CaptureCore/Recording/*`、
  `LibraryCore/*`、`OCRCore/*`、`UpdaterManager.swift` 等）。本次因 SharedKit 新增文件
  触发包级重编，才把这些既有 warning 一起打印出来；本轮未新增任何 warning。
- 未执行 `xcodegen generate`（本轮没有新增 App target 文件）。

**实际落地的行为**

- 设置页新增「Material」选择器（`.hudWindow` / `.underWindowBackground`），默认
  `.hudWindow`，改动立即写 `fogMenu_material`；`Reset Quick Menu` 恢复默认；
  说明文案只陈述「两者都是系统材质、可比较」，不含优劣判断。
- 同一值经 `FogMenuModel.material` 传入 `FogMenuBackdropView.material`，同时驱动
  `makeNSView` 与 `updateNSView`；DEBUG 预览检查器用同一存储值并提供同名选择器。
- 采样被拒绝/失败时，菜单中心死区内显示 `info.circle` + 「Sampling unavailable.
  Using the system material.」；`.running` 立即清除，`stop()`/`attach()` 归零；
  VoiceOver 每次会话仍只播报一次。
- 设置页在 `onAppear` 与 `App active` 时各读一次 preflight；只读，不启动采样、
  不调用请求 API。

**仍未验证（不得当作已通过）**

1. 两个材质在浅色/深色/彩色壁纸下的真实观感、可读性和「灰感」是否改善：未启动 App，
   未做任何视觉比较。
2. 菜单内状态条的真实排版（2 行是否挤压、与高亮标签的间距）、显示时机与淡入观感。
3. 真实 TCC 下 blocked/failed 的到达顺序与文案是否与实际体验一致。
4. 设置页的 `didBecomeActive` 刷新在真实系统设置往返中的表现。
5. 无测试、无 lint/格式/本地化脚本检查（本轮按要求不运行）。

**回滚（仅本轮）**

- 新增文件：`Packages/SharedKit/Sources/FogMenu/FogMenuMaterial.swift`。
- 撤回 §8.3 其余文件的增量；`fogMenu_material` 键成为无害残留，不主动删除。
- 撤回后需重新编译一次确认；不得 `git checkout` / `git reset` / `git clean`。

---

## 9. S2c — 文档收尾与事实核对（2026-11-30 落版，动文档前写入）

> 触发：S1/S2/S2b 已落地并通过必要 App Debug 编译，但 `PRIVACY.md` / `TESTING.md` /
> `ARCHITECTURE.md` / `CHANGELOG.md` 尚未记录「实时背景采样默认关闭、仅在用户明确开启时
> 运行」等事实；其中 `ARCHITECTURE.md` 仍写着「不使用任何屏幕取帧」，与当前实现直接冲突。
>
> 本阶段只改文档，不改任何产品行为、不新增或修改文案键、不运行测试/GUI/抓屏。

**状态：** `done（仅文档 + 一次必要编译；真实视觉/隐私行为未验收）`。

### 9.1 本阶段目标（只写事实，不写结论）

1. `Docs/PRIVACY.md` 记录：
   - 实时背景采样默认关闭，只有用户在「设置 → 快捷菜单」明确开启才可能启动；
   - 复用用户已授予的屏幕录制权限；菜单打开路径只做不弹窗的 preflight，
     **绝不**在菜单路径请求权限或打开系统设置；
   - 菜单打开期间持续采样菜单所在显示器的局部区域（不是单张快照），
     颜色只在内存中处理，不保存、不写日志、不进历史、不上传；
   - 未授权、无法确认菜单自身被排除、内容不可用或流失败时立即回退系统材质；
   - 两个系统材质候选（HUD / 窗口背景下层）都未做真实视觉验收。
2. `Docs/TESTING.md` 记录：采样接线与材质选择没有自动化测试；本轮只做编译与键集合比对；
   权限、动态背景、自身排除、多屏与两种材质的观感仍需人工验收。
3. `Docs/ARCHITECTURE.md` 修正「不使用任何屏幕取帧」的过时表述，改为「默认不取帧；
   用户开启后经 CaptureCore 的 ScreenCaptureKit 服务取菜单局部颜色」，并记录
   fail-closed、停流时机与材质候选。
4. `CHANGELOG.md` 的 `[Unreleased]` 增加本轮产品变更（可选采样、材质候选、回退提示），
   并明确证据只到「代码 + 编译」。

### 9.2 允许文件（超出即停）

- `Docs/PRIVACY.md`
- `Docs/TESTING.md`
- `Docs/ARCHITECTURE.md`
- `CHANGELOG.md`
- 本计划文件

明确不改：任何 `App/`、`Packages/*/Sources`、测试文件、`project.yml`、`.xcodeproj`、
`*.lproj`、依赖、CI、权限配置、用户数据；不 commit / push。

### 9.3 步骤

1. 追加本节（本步骤）。
2. 只读核对代码事实：consent 默认值、采样路径是否出现请求 API、关闭/截图前是否停流、
   preflight 边界、四语言键集合。
3. 按 §9.1 更新四份文档；不复制实现细节、配置常量或大段代码。
4. 只做一次必要 App Debug 编译，回填原始结果。
5. 回填 §9.6。

### 9.4 验证（唯一允许）

```bash
# 键集合比对（只读、纯文本；不运行 check-localization.sh）
python3 一次性脚本  # 解析四份 .strings 的键集合并比较

# 唯一一次 App Debug 编译
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' build
```

不跑测试、lint、格式检查、本地化脚本、GUI、截图、抓屏、真实权限请求。

### 9.5 失败处理与回滚

- 文档编辑失败：反向编辑对应段落；本计划保留记录。
- 编译失败：先读原始错误，单点修复；若由与本轮文档无关的代码导致，连续 3 次修复失败即停止，
  只恢复本轮**文档无关**的代码变更（本轮不应存在），绝不覆盖用户与其他子代理文件。
- 不 `git checkout` / `git reset` / `git clean`。

### 9.6 结果（2026-11-30 回填）

**状态：** `done（仅文档 + 一次必要编译；真实视觉/隐私行为未验收）`。

#### 实际改动（只动文档）

1. `Docs/PRIVACY.md`
   - 新增「快捷菜单背景取色（可选，默认关闭）」：默认不采样；仅设置中明确开启且菜单显示时
     才取菜单所在显示器的一小块区域；复用已授予的屏幕录制权限，菜单路径只做不弹窗 preflight，
     不请求权限、不代开系统设置；持续局部取色而非整屏快照；仅内存处理，不保存/不写日志/
     不进历史/不上传；任一失败回退系统材质；两个系统材质候选均未做真实视觉验收。
   - 权限表「屏幕录制」补充该可选用途与「回退系统材质」的后果；表后加一条只读边界说明。
   - 最后更新改为 2026-11-30。
2. `Docs/TESTING.md`
   - 新增一段：采样与材质选择没有自动化测试；现有证据只到代码路径、App Debug 编译与
     `.strings` 键集合比对；真实权限、动态背景、自身排除、多屏与两种材质观感待人工验收；
     编译成功不代表行为已验证。最后更新保持 2026-11-30。
3. `Docs/ARCHITECTURE.md`
   - 修正「深雾……不使用任何屏幕取帧」为「默认不读取任何屏幕内容」。
   - 新增可选采样的数据流与 fail-closed 边界、仅内存/停流清空、两个材质候选未验收三条。
   - 呈现层组件列表补 `FogMenuBackgroundSampling`。
4. `CHANGELOG.md`（`[Unreleased]`）
   - `Added`：可选背景取色（默认关闭、复用已授予权限、菜单路径不请求、失败回退、
     仅内存、未验收）；两个系统材质候选（默认 HUD、均未视觉验收）；采样不可用时的被动状态。
   - 段末边界句补充「背景取色与权限行为、两种材料观感」仍在人工验收范围。
5. 本计划文件（本节）。

**未改：** 所有 `App/`、`Packages/*/Sources` 产品源码、测试文件、`Package.swift`、
`project.yml`、`.xcodeproj`、依赖、CI、权限配置、`*.lproj`、用户设置与数据；未 commit / push。

#### 静态核对（只读，非行为验证）

| # | 检查 | 命令 / 方法 | 原始结果 | 状态 |
|---|---|---|---|---|
| 1 | 四语言键集合一致 | 一次性 Python 解析四份 `.strings` 的 `"key" =` 行并比较 | en/zh-Hans/ja/ko 各 **1235** 键；missing 与 extra 均为空 | ran/pass（仅键集合） |
| 2 | consent 默认关闭 | `grep` `PreferenceKeys.swift` | `fogMenuBackgroundSamplingEnabled = false`（:285） | observed |
| 3 | 材质默认值 | `grep` `FogMenuMaterial.swift` | `default = .hudWindow`（:15） | observed |
| 4 | 采样路径无请求 API | `grep CGRequestScreenCaptureAccess / requestScreenCapturePermission` 于 `App/.../FogMenu`、`CaptureCore/.../FogMenu`、`SharedKit/.../FogMenu` | 无匹配；采样只调用 `CGPreflightScreenCaptureAccess` | observed |
| 5 | 关闭/截图前停流 | 读 `FogMenuController.swift` | `dismiss`、`closeImmediatelyForCapture` 均调用 `stopBackgroundSampling()`；设置关闭时同样停流并清空 tint | observed（静态） |
| 6 | 新增文案是否都有键 | 对照 `QuickMenuPreferencesCard` / `FogMenuMaterial` / `FogMenuView` 的新字符串 | 均为本地化键；四份文件键集合相等；无新增硬编码用户可见文案 | observed |
| 7 | 设置项是否默认开启 | 读 `QuickMenuPreferencesCard` / `PreferenceDefaults` | 采样开关默认 `false`；材质默认 `.hudWindow`（既有行为） | observed |
| 8 | 真实权限/动态背景/自身排除/两材质观感 | — | 未启动 App、未抓屏、未请求权限 | not-run: 本轮禁止 GUI/抓屏/权限请求 |
| 9 | 测试 / lint / 本地化脚本 / 专项评测 | — | — | not-run: 本轮明确禁止 |

#### 编译（唯一一次）

```bash
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' build
```

- 原始结尾：`** BUILD SUCCEEDED **`；`EXIT_CODE=0`。
- 本轮未改源码，因此是增量构建：日志中没有 `SwiftCompile`，只有既有文件的 lint 与增量链接/校验；
  没有出现编译错误。日志中 `FogMenu{BackgroundSampling,Surface,View,Controller,Model,Material,Configuration,VisualStyle}.swift`
  的 `warning:` / `error:` 计数为 **0**。
- 日志：`/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/fog-s2c-docs-build.log`。
- **编译成功只证明当前工作树可构建；它不验证采样、权限、材质观感或任何运行时行为。**

#### 仍未验证（不得当作已通过）

1. 真实 TCC：已授权、拒绝、撤销，以及 macOS 15 ad-hoc 构建下 preflight 恒 `false` 的表现。
2. 菜单打开时不弹权限窗、不跳系统设置——只有代码路径与无请求 API 的静态证据。
3. 动态背景跟随、颜色准确性、性能/功耗。
4. 菜单自身是否真的不入镜；自身排除只在 API contract 与静态分支层面成立。
5. 多显示器热插拔、负坐标/接缝、Retina 实际采样。
6. `.hudWindow` 与 `.underWindowBackground` 在浅色/深色/彩色壁纸下的观感、可读性与灰感是否改善。
7. 采样不可用状态条的真实排版、显示时机与 VoiceOver 播报。
8. 所有自动化测试未运行；`check-localization.sh`、lint、格式检查未运行。

#### 回滚

反向编辑上述 4 份文档的对应段落；本计划保留记录。不 `git checkout` / `git reset` / `git clean`，
不触碰工作树中此前未提交的源码、测试与其他子代理文件。

---

## 10. S2d — 新材料选项的前景可读性修正（动代码前落版）

> 触发：S2b 最终复核。`FogMenuView.foregroundColor` 在「无采样色调」时无条件返回 `.white`，
> 注释的前提是「材质一定是深色 HUD」。新增的 `.underWindowBackground` 会跟随系统外观，
> 浅色外观下白字/白图标不再可读。本轮只修这一处判断。

### 10.1 目标规则（最小改动）

| 情形 | 前景 | 与现状 |
|---|---|---|
| 实色降级（`!usesTranslucentSurface`） | `Color(nsColor: .labelColor)` | 不变 |
| 有采样色调（`tintColor != nil`）且 `prefersDarkForeground` | 深色前景（`black(0.92)`） | 不变 |
| 有采样色调且不需要深色前景 | 白 | 不变 |
| 无色调 + `.hudWindow` | 白 | 不变（HUD 材质按约定是深色） |
| 无色调 + `.underWindowBackground` | `Color(nsColor: .labelColor)` | **本轮修正**：跟随系统外观的语义标签色 |

- 只用已存在、已验证可用的 `NSColor.labelColor`，不引入新 API、不新增材质、不改默认材质。
- `glowColor` 继续等于 `foregroundColor`，因此高亮光晕随前景一起可读。
- 高对比下 `tintColor` 为 `nil`，按上表回落到材质分支：`.hudWindow` 仍是白，
  `.underWindowBackground` 用语义标签色——这是本次修正的自然结果，不是新增行为分支。
- 不改采样、授权、布局、文案、四语言、状态条与默认材质。

### 10.2 允许文件

- `App/SnapGlass/Sources/FogMenu/FogMenuView.swift`（仅 `foregroundColor` 及其注释）
- 本计划文件

### 10.3 验证

- 只做一次必要 App Debug 构建（`xcodebuild ... -configuration Debug -destination 'platform=macOS' build`）。
- 不跑测试、lint、格式、本地化脚本、GUI、抓屏。
- 构建失败最多修 3 次后停止，只回滚本轮这两处改动，不动其他未提交内容与 S1 代码。

### 10.4 不宣称

- 不宣称 `.underWindowBackground` 的真实观感、对比度或灰感已通过验证；
  只保证「无色调时不再硬编码白字」这一代码路径成立。

### 10.5 结果（2026-11-30 回填）

**状态：** `done（代码 + 一次必要编译；真实观感未验证）`。

#### 实际改动（仅 1 个源码文件）

`App/SnapGlass/Sources/FogMenu/FogMenuView.swift` — `foregroundColor`：

```swift
guard model.effects.usesTranslucentSurface else { return Color(nsColor: .labelColor) }
if tintColor != nil, let tint = model.backgroundTint {
    return tint.prefersDarkForeground ? Color.black.opacity(0.92) : .white
}
return model.material == .hudWindow ? .white : Color(nsColor: .labelColor)
```

- 删除了「无采样色调即返回 `.white`」的硬编码分支，改为按 `model.material` 分流。
- 注释同步：HUD 材质按约定深色、`underWindowBackground` 跟随系统外观，需要语义标签色。
- `glowColor` 仍等于 `foregroundColor`，高亮光晕随前景变化。
- 未改采样、默认材质、布局、文案、四语言、状态条、S1 服务。

#### 编译（唯一一次）

```bash
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' build
→ EXIT 0, ** BUILD SUCCEEDED **
```

- 日志：`/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/fog-s2d-app-build.log`。
- `FogMenuView.swift` 有实际 `SwiftCompile` 记录；本轮文件 `warning:` / `error:` 为 0。
- 全日志 2 条 warning，均为既有无关文件（`UpdaterManager.swift`、`LibraryQuickLookCoordinator.swift`）。
- 未运行测试、lint、格式、本地化脚本、GUI 或抓屏。

#### 仍未验证

1. `.underWindowBackground` 在浅色/深色外观、浅色/彩色壁纸下，`labelColor` 前景的真实
   对比度与观感——没有启动 App、没有视觉比较。
2. 该材质下黑 scrim（`0.18`）与语义前景叠加后的实际可读性。
3. 高对比 + `.underWindowBackground` + 有色调时回落到语义前景的观感。
4. 任何自动化测试或辅助功能实测。

#### 回滚

将 `foregroundColor` 恢复为「无色调返回 `.white`」的上一版分支并同步注释；不动其他文件。
