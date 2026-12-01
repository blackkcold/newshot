# 深雾快捷菜单 — 透明表面 + 高斯模糊重构计划（2026-11-30）

> 本文件是本次「透明表面 / 模糊背景」重构的唯一计划与台账。
> 只记录真实执行过的命令与原始结果；未运行项写 `not-run: <原因>`，不写“通过”。
> 不提交、不推送、不建 PR、不建工作树、不改依赖/CI/权限/用户偏好/本地化文案。
> 旧取色管线已在 S3 删除；不跑测试/GUI/截图/取色/基线/专项评测。
> S1/S2/S3 均已完成并编译通过。

**Repo:** `/Users/11169285/Documents/Opencode project/snapocr-fog-menu`
**Branch:** `release/v1.10.0`（工作树含大量未提交改动，本任务不得覆盖）
**用户目标（原话要点）：** 面板必须透明，圆环像直接出现在屏幕上，没有明显边界，不能以“面板”形式破坏体验；保留现有设计，不重构布局；系统材质若不够透明，就换成直接抓取区域 + 模糊，但要考虑性能。

---

## 一、总体计划（S1 → S2 → S3）

| 阶段 | 目标 | 关键改动 | 出口条件 |
|---|---|---|---|
| **S1 材质根层** | 把“材质”从 SwiftUI 子树提升到 `NSPanel` 根背景层；去掉黑罩与平均色 tint；“面板感”的主要来源（材质随内容一起淡入/缩放、黑罩、平均色 wash）消失 | `FogMenuPanel.rebuildContent()` 建透明容器 + 全尺寸 `NSVisualEffectView`（`behindWindow` + 径向 mask）+ 全尺寸透明 hosting；`FogMenuView` 只保留前景内容与降透明度实色分支；控制器停止启动取色 | 本文件 S1 段落落版 → 代码落地 → 一次 App Debug 编译通过 |
| **S2 单帧 SCK 模糊** | 系统材质在浅色壁纸/大面积纯色上仍会显得“有块玻璃”。用 **单帧** ScreenCaptureKit 抓取菜单区域 → 高斯模糊 → 作为背景图，替换系统材质；保留系统材质作为抓取失败/无权限/降透明度回退 | 新增单帧抓取与降采样模糊（一次性、非连续流，避免持续 GPU/CPU 开销）；缓存键为 menuFrame+display+appearance；失败走 S1 系统材质 | 单帧路径有明确超时与失败回退；不引入常驻采集 |
| **S3 删除无用取色管线 / 文档收口** | S2 落地后，`FogBackgroundSampler` / `FogBackgroundTint` / `FogMenuBackgroundSampling` 的“平均色 tint”语义已无用，删除并收口文档与测试 | 删除取色相关类型、模型 `backgroundTint`、`isUsingSystemMaterialFallback` 或改为模糊路径状态；同步 ARCHITECTURE / TESTING / CHANGELOG | 无死代码；文档与实现一致 |

**阶段硬规则：** 每个阶段动代码前，先在本文件追加该阶段「实施细节」（目标、允许文件、锁定接口、步骤、失败处理、验证命令、回滚），状态置 `in_progress`；实现中若需新增文件或改接口，先在此记录范围变更。连续 3 次编译修复失败则停止，仅回滚本阶段改动。

**性能约束（供 S2 使用）：** 单帧抓取只在面板呈现时执行一次；模糊在降采样图上做（目标 ≤ 1/2 分辨率）；不做连续帧流；不做每帧重算；缓存命中直接复用；超时（建议 ≤ 150ms）即回退系统材质。

---

## 二、S1 现状（observed，基于当前工作树源码）

| 位置 | 现状 | 问题 |
|---|---|---|
| `FogMenuPanel.swift:147-166` | `contentView = FogMenuHostingView`，材质在 SwiftUI 树内 | 材质与内容同层，窗口根层没有任何背景 |
| `FogMenuSurface.swift:67-116` | `FogMenuBackdropView`（`NSViewRepresentable` → `NSVisualEffectView`，`behindWindow` + 径向 `maskImage`） | 只作为 SwiftUI 子视图存在 |
| `FogMenuView.swift:34-36, 58-60` | 根 `ZStack` 含 `surfaceLayer`，整棵树施加 `.opacity/.scaleEffect/.animation` | 材质随内容淡入并缩放 0.94，产生“面板弹出”感 |
| `FogMenuView.swift:72-100` | 材质上叠 `Circle().fill(.black.opacity(centerTintOpacity))` 黑罩 + `Circle().fill(tintColor.opacity(backgroundTintOpacity))` 平均色 tint，均用径向 mask | 黑罩让中心发灰、边缘出现可见浓淡边界；平均色 wash 抹掉壁纸细节，正是“独立面板感”的主要来源 |
| `FogMenuController.swift:229, 451-463` | 呈现后启动 `FogMenuBackgroundSampling` 取平均色 | S1 已不用 tint，继续采集是纯浪费 |

**根因判断（S1）：** 材质被放进会被动画的 SwiftUI 子树，并且上面压了两层遮罩。要让圆环“像直接出现在屏幕上”，材质必须在窗口根层、独立于内容动画，且不再被黑罩/平均色覆盖。

**证伪尝试：** 若问题只是“材质透明度不够”，仅调低 `centerTintOpacity` 即可；但 `FogMenuView.swift:58-60` 的 `.opacity/.scaleEffect` 同样作用于材质，材质仍会整体淡入+缩小，无法做到“立即出现”。因此需要结构上移，而不是调参。

---

## 三、S1 实施细节（动代码前落版）

**状态：** `done（代码 + 一次 App Debug 编译；视觉观感未验证）`

### 3.1 目标（S1 只做这些）

1. 材质移到 `NSPanel` 根背景层，全尺寸、径向 mask、`behindWindow`、`state = .active`。
2. hosting 视图作为全尺寸**透明**子视图叠在材质上；材质不参与 SwiftUI 的 opacity/scale/animation。
3. 删除 `FogMenuView` 的 `surfaceLayer`（backdrop、黑罩、平均色 tint），只保留：图标、中心标签、采样回退提示、指针层。
4. 根 `.opacity/.scaleEffect/.animation` 保留，只影响前景内容。
5. 前景色按材质决定：`hudWindow` → 白；`underWindowBackground` → `NSColor.labelColor`；不强制 `darkAqua`，面板外观继续跟随系统/应用。
6. 降透明度（`usesTranslucentSurface == false`）保留**不透明实色圆盘**分支，保证可读性。
7. 控制器停止启动取色（保留取色文件与编译所需引用）。
8. DEBUG 预览补一个合成材质底，材质上移后预览不再静默失去背景。

### 3.2 允许文件（超出即停，先在本文件追加范围变更）

- `App/SnapGlass/Sources/FogMenu/FogMenuPanel.swift` — 根层材质 + 透明容器 + 透明 hosting
- `App/SnapGlass/Sources/FogMenu/FogMenuSurface.swift` — 移除仅服务于 SwiftUI 子树的 `FogMenuBackdropView`
- `App/SnapGlass/Sources/FogMenu/FogMenuView.swift` — 删除 `surfaceLayer` / 黑罩 / tint，保留实色回退分支与前景内容
- `App/SnapGlass/Sources/FogMenu/FogMenuController.swift` — 停止启动取色（仅改调用与偏好变更分支）
- `App/SnapGlass/Sources/FogMenu/FogMenuPreviewPanel.swift` — DEBUG 预览合成材质底
- 本计划文件

**不改：** 圆环布局 / 图标 / 命中 / 键盘 / 无障碍 / 截图排除 / `FogMenuMask` 与 `FogMenuFadeGeometry` 几何 / `FogMenuVisualStyle` token / 本地化 / 依赖 / 工程配置 / 取色实现文件（`FogBackgroundSampler`、`FogMenuBackgroundSampling`、`FogMenuBackgroundTint`）。

### 3.3 锁定接口与结构

```swift
// FogMenuPanel
private var hostingView: FogMenuHostingView?
private var materialView: NSVisualEffectView?   // 仅用于释放/诊断，不参与动画

private func rebuildContent() {
    // 1) 透明容器（contentView 先赋值，拿到非零 bounds）
    // 2) NSVisualEffectView: blendingMode .behindWindow, material, state .active,
    //    wantsLayer, maskImage = FogMenuMask.radialAlphaImage(diameter:fadeStart:fadeEnd:),
    //    autoresizingMask [.width, .height], isHidden = !usesTranslucentSurface
    // 3) FogMenuHostingView 全尺寸 + autoresizingMask [.width, .height]，
    //    layer 背景 clear，sizingOptions = []，focusRingType = .none
}
```

- 复用已有 `FogMenuMaterial.visualEffectMaterial` 与 `FogMenuMask.radialAlphaImage`，不新增材质映射。
- `FogMenuSurface` 协议、控制器状态机、面板 present/orderOut 时序**不动**。
- `FogMenuView` 的 `foregroundColor` 只依赖 `effects.usesTranslucentSurface` 与 `material`：

```swift
guard model.effects.usesTranslucentSurface else { return Color(nsColor: .labelColor) }
return model.material == .hudWindow ? .white : Color(nsColor: .labelColor)
```

### 3.4 失败处理

| 风险 | 处理 |
|---|---|
| `maskImage` 为 `nil`（尺寸非法） | 材质视图仍存在但不遮罩会露出方形边界 → 这种情况**隐藏材质**并让 SwiftUI 实色分支接管（`materialView.isHidden = true`），绝不放行方形材质 |
| 容器 `bounds` 为 0（contentView 赋值前加子视图） | 先 `contentView = container`，再设 frame 并 addSubview；同时 `autoresizingMask` 兜底 |
| 降透明度 | `effects.usesTranslucentSurface == false` → 根层材质 `isHidden = true`，SwiftUI 实色圆盘分支负责背景 |
| 取色仍在跑 | 控制器删掉 `startBackgroundSamplingIfNeeded()` 调用；偏好变更只 `stop`；`stopBackgroundSampling()` 在关闭路径保留 |
| 预览失去材质 | 预览在 `FogMenuView` 下方叠一个径向 mask 的合成材质底（`.ultraThinMaterial` / 实色），仅 DEBUG |
| 编译失败 | 按根因修；连续 3 次修复失败 → 停止，仅 `git checkout --` 上述 S1 文件，保留计划文件与用户未提交内容 |

### 3.5 验证（仅必要编译）

每次源码定稿后跑一次下述命令；不为同一份源码重复编译。编译通过只证明类型与链接，
**不证明视觉观感**。

```bash
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-s1-derived-data \
  -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build
```

- 不运行 `xcodegen generate`（S1 不新增/删除 Swift 文件）。
- 不跑测试、lint、本地化脚本、GUI、截图、取色、基线/专项评测。
- **编译成功只证明类型与链接通过，不证明视觉观感**。

### 3.6 回滚

```bash
git checkout -- App/SnapGlass/Sources/FogMenu/FogMenuPanel.swift \
  App/SnapGlass/Sources/FogMenu/FogMenuSurface.swift \
  App/SnapGlass/Sources/FogMenu/FogMenuView.swift \
  App/SnapGlass/Sources/FogMenu/FogMenuController.swift \
  App/SnapGlass/Sources/FogMenu/FogMenuPreviewPanel.swift
```

不 `git reset`、不 `git clean`、不触碰其他未提交文件；本计划文件保留记录。

---

## 四、S1 Evidence（2026-11-30 实施回填）

**状态：** `done（代码 + 一次 App Debug 编译；视觉观感未验证）`

### 4.1 实际改动（仅 5 个 App 文件 + 本计划）

| 文件 | 改动 |
|---|---|
| `App/SnapGlass/Sources/FogMenu/FogMenuPanel.swift` | `rebuildContent()` 先建透明 `NSView` 容器并赋给 `contentView`，再添加（a）全尺寸 `NSVisualEffectView`：`behindWindow` + `material.visualEffectMaterial` + `state = .active` + `maskImage = FogMenuMask.radialAlphaImage(...)` + `autoresizingMask [.width,.height]`；（b）全尺寸透明 `FogMenuHostingView`（`sizingOptions = []`、clear layer、autoresizing）。材质在窗口根层，不在 SwiftUI 动画组。新增 `makeMaterialView` / `makeOpaqueFallbackView`；mask 无法生成时用不透明圆盘兜底，绝不放行方形材质 |
| `App/SnapGlass/Sources/FogMenu/FogMenuSurface.swift` | 删除 `FogMenuBackdropView`（`NSViewRepresentable`）；移除不再使用的 `import SwiftUI`；`FogMenuMaterial.visualEffectMaterial`、`FogMenuMask.radialAlphaImage`、`FogMenuFadeGeometry` 全部保留（材质根层复用同一几何）；更新两处过期注释 |
| `App/SnapGlass/Sources/FogMenu/FogMenuView.swift` | 删除 `surfaceLayer`、黑罩 `scrimOpacity`、平均色 `tintColor/tintOpacity/tintAnimation`、`wideFadeMask`；只保留“降透明度时的实色圆盘”分支（`opaqueSurface` + `narrowFadeMask`）、图标、中心标签、采样回退提示、指针层。根 `.opacity/.scaleEffect/.animation` 保留，只影响前景内容。`foregroundColor` 简化为：非透明 → `labelColor`；透明 → `hudWindow` 白 / `underWindowBackground` `labelColor` |
| `App/SnapGlass/Sources/FogMenu/FogMenuController.swift` | 移除 `present()` 中的 `startBackgroundSamplingIfNeeded()` 调用；删除该启动方法与仅服务于它的 fallback 播报方法；`backgroundSamplingPreferenceDidChange()` 只 `stop`。保留 `backgroundSampling` 属性、`stopBackgroundSampling()`、`revalidatePermission()` 调用与取色文件，编译引用完整 |
| `App/SnapGlass/Sources/FogMenu/FogMenuPreviewPanel.swift` | 新增 DEBUG-only `FogMenuPreviewSurface`：与产品同几何的径向 mask 上叠 `.ultraThinMaterial`（`hudWindow` 加 18% 黑近似）/ 降透明度时 `windowBackgroundColor`，同时插入 `stage` 与 `exportContent`，避免预览静默失去背景 |

**未改：** 圆环布局/图标/命中/键盘/无障碍/截图排除/`sharingType`/present·orderOut 时序/`FogMenuMask` 与 `FogMenuFadeGeometry` 几何/`FogMenuVisualStyle` token/本地化/依赖/工程配置/取色实现文件。

### 4.2 编译（仓库根）

```bash
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-s1-derived-data \
  -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build
```

| # | 时点 | 结果 | 退出码 | 日志 |
|---|---|---|---|---|
| 1 | S1 全部源码落地后 | `** BUILD SUCCEEDED **`，改动文件 0 warning / 0 error | 0 | `/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-s1-build.log` |
| 2 | 追加一行“重建时释放旧 `materialView` 引用”后再编译 | `** BUILD SUCCEEDED **`，改动文件 0 warning / 0 error | 0 | `/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-s1-build-final.log` |

- 5 个改动文件在日志中出现 12 次（编译/依赖记录）。
- 改动文件的 `warning:` / `error:`：0 条（`grep` 无匹配）；日志中的 `error:` 命中是 Swift 源码片段（`_ error: Error,`），不是诊断。
- 历史告警（首次构建 64 条）均在本改动之外；`grep FogMenu` 无告警。
- 构建内 `SwiftLint` 阶段正常执行（297 个文件），无 FogMenu 相关告警。
- 未运行 `xcodegen generate`（S1 无新增/删除 Swift 文件）。

### 4.3 未验证 / 已知限制

- `not-run: 视觉观感`——没有启动 App、没有截图、没有 GUI/取色；无法声称“圆环已像直接出现在屏幕上”“没有明显边界”。
- `not-run: behindWindow + maskImage 的实际合成效果`——`NSVisualEffectView` 的 mask 在 layer-backed 根容器内的真实渲染未实测；若 mask 未生效，会看到方形材质（代码只对“mask 生成失败”兜底，不覆盖“mask 被系统忽略”）。
- `not-run: 降透明度全流程`——实色分支代码路径存在且编译通过，但 `NSWorkspace.accessibilityDisplayShouldReduceTransparency` 的真实切换未实测。
- `not-run: 提高对比度`——黑罩删除后，高对比度只剩图标透明度提升；白色前景直接压在 `hudWindow` 材质上，对比度可能低于改动前，需 S2 的模糊/暗化或后续补丁评估。
- `not-run: 预览`——合成材质底只是近似，`ImageRenderer` 导出对 `.ultraThinMaterial` 可能仍为平面；未截图核对。
- **设置开关暂时失效（预期内）：** `QuickMenuPreferencesCard` 的“采样背景色”开关仍可见，但 S1 不再采集，开关在 S2 前不产生可见效果；相关文案与开关行为留待 S2/S3 收口。
- 关闭动画语义变化：材质不再随内容淡出，面板 `orderOut` 时材质才消失；内容先淡出。这是“材质立即出现”的预期结果，但真实观感未验收。
- 编译通过只证明类型与链接正确，不证明行为或视觉正确。

### 4.4 回滚

```bash
git checkout -- App/SnapGlass/Sources/FogMenu/FogMenuPanel.swift \
  App/SnapGlass/Sources/FogMenu/FogMenuSurface.swift \
  App/SnapGlass/Sources/FogMenu/FogMenuView.swift \
  App/SnapGlass/Sources/FogMenu/FogMenuController.swift \
  App/SnapGlass/Sources/FogMenu/FogMenuPreviewPanel.swift
```

注意：这 5 个文件在本次任务开始前已有未提交改动（同一重构线的既有工作），`git checkout --` 会连带丢弃那些改动。若需要只撤销 S1，应按本文件 4.1 的反向补丁处理，或先由验收方确认基线。本计划文件不受影响。

---

## 五、S2 实施细节（动代码前落版，2026-11-30）

**状态：** `done（代码 + 一次成功 App Debug 编译；视觉与真实抓取未验证）`

### 5.1 目标（S2 只做这些）

1. 菜单打开后**单帧**抓取“菜单区域 + 外扩 padding”，用 `CIGaussianBlur` 模糊，按面板矩形裁切，作为面板背景图。
2. 系统材质（S1 根层 `NSVisualEffectView`）保留为**始终在底层**的回退：图未到/失败/降透明度时仍然可见。
3. 抓取失败、无权限、几何不符、无法保证自我排除、存在会被应用级排除挖洞的本应用窗口 → 回退系统材质。
4. 按模糊背景亮度切换前景色；无模糊时沿用 S1 的材质规则。
5. 不改圆环布局、图标、命中、键盘、无障碍、截图排除、present/orderOut 时序。

### 5.2 允许文件（超出即停，先在本文件追加范围变更）

**CaptureCore（新增 2 个文件，SPM 路径包，无需改 Package.swift）**

- `Packages/CaptureCore/Sources/FogMenu/FogBackdropTypes.swift`
- `Packages/CaptureCore/Sources/FogMenu/FogBackdropSampler.swift`

**App（新增 1 个文件 + 修改 5 个）**

- `App/SnapGlass/Sources/FogMenu/FogMenuBackdropSampling.swift`（新增，需 `xcodegen generate`）
- `App/SnapGlass/Sources/FogMenu/FogMenuSurface.swift` — 协议加 `setBackdropImage(_:)`
- `App/SnapGlass/Sources/FogMenu/FogMenuPanel.swift` — `blurView` + mask + 淡入/回退
- `App/SnapGlass/Sources/FogMenu/FogMenuModel.swift` — `backdropLuminance`
- `App/SnapGlass/Sources/FogMenu/FogMenuView.swift` — `foregroundColor` 优先用亮度
- `App/SnapGlass/Sources/FogMenu/FogMenuController.swift` — start/stop 接线

**不改：** 旧取色文件（`FogBackgroundSampler` / `FogMenuBackgroundSampling` / `FogBackgroundTint`）、`FogMenuVisualStyle`、`FogMenuLayout`、`FogMenuItemView`、无障碍、截图排除、权限流程、本地化、依赖、CI、`project.yml`。

### 5.3 几何与坐标（锁定）

输入全部是 AppKit 全局点（左下原点）：

```
paddedMenu   = menuFrame.insetBy(dx: -padding, dy: -padding)
captureRect  = paddedMenu ∩ displayFrame            // 仍为 AppKit 左下坐标
sourceRect   = (x: captureRect.minX - displayFrame.minX,
                y: displayFrame.maxY - captureRect.maxY,
                w: captureRect.width, h: captureRect.height)   // SCK 显示内、左上原点
```

像素与缩放：

```
effectiveScale = displayScale × min(1, maximumPixelDimension / (max(captureRect.w, captureRect.h) × displayScale))
pixelSize      = (round(captureRect.w × effectiveScale), round(captureRect.h × effectiveScale))
blurRadiusPx   = blurRadius × effectiveScale
```

裁切（面板在抓取图中的位置，AppKit 左下坐标直接当作 CI 的 y-up 坐标）：

```
panelInCapture = (menuFrame.minX - captureRect.minX, menuFrame.minY - captureRect.minY)
renderScale    = (captured.width / captureRect.width, captured.height / captureRect.height)
cropRect       = (panelInCapture.x × renderScale.x, panelInCapture.y × renderScale.y,
                  menuFrame.width × renderScale.x, menuFrame.height × renderScale.y)
```

> `renderScale` 用**实际返回图**的像素宽高而不是请求的 `effectiveScale`：SCK 会对像素尺寸取整，
> 用请求值会让裁切偏移最多 1px。模糊半径仍按 `blurRadius × effectiveScale`（规格值）。
> `padding` 是硬约束：外扩不足会让 `clampedToExtent + blur` 的边缘发暗，因此抓取矩形必须外扩。

### 5.4 接口

```swift
// CaptureCore
public struct FogBackdropIntent: Sendable, Equatable {
    public let isUserEnabled: Bool
    public let isMenuPresented: Bool
}

public struct FogBackdropRequest: Sendable, Equatable {
    public let intent: FogBackdropIntent
    public let displayID: CGDirectDisplayID
    public let displayFrame: CGRect
    public let displayScale: CGFloat
    public let menuFrame: CGRect
    public let menuWindowNumber: Int
    public let padding: CGFloat                  // default 54
    public let blurRadius: CGFloat               // default 36
    public let maximumPixelDimension: Int        // default 1600
    public static let defaultPadding: CGFloat = 54
    public static let defaultBlurRadius: CGFloat = 36
    public static let defaultMaximumPixelDimension = 1600
}

public struct FogBackdropImage: @unchecked Sendable {
    public let image: CGImage
    public let pixelSize: CGSize
    public let scale: CGFloat
    public let capturedAt: TimeInterval
}

public enum FogBackdropError: Error, Sendable, Equatable {
    case userDisabled, menuNotPresented, permissionNotGranted, invalidRequest,
         displayUnavailable, geometryMismatch, selfExclusionUnavailable,
         contentUnavailable, captureFailed, blurFailed, cancelled
}

public actor FogBackdropSampler {
    public init(preflightPermission: @escaping @Sendable () -> Bool = { CGPreflightScreenCaptureAccess() })
    public func captureOnce(_ request: FogBackdropRequest) async -> Result<FogBackdropImage, FogBackdropError>
}

// App
@MainActor final class FogMenuBackdropSampling {
    func start(target: FogMenuSamplingTarget, surface: any FogMenuSurface, model: FogMenuModel)
    func stop()
}

protocol FogMenuSurface: AnyObject {          // 追加
    func setBackdropImage(_ image: CGImage?)
}
```

- `FogBackdropImage` 标 `@unchecked Sendable`：`CGImage` 不可变且线程安全，作为跨 actor 的一次性值传递。
- 采样器只做单帧；不持有流、不注册回调、不落盘、不打印图像内容。
- 权限只做 `CGPreflightScreenCaptureAccess` 预检，**不调用** `CGRequestScreenCaptureAccess`，不打开系统设置。

### 5.5 失败矩阵（全部 fail-closed 回退系统材质）

| 条件 | 错误 | App 行为 |
|---|---|---|
| 用户开关关闭 / 菜单不可见 | `userDisabled` / `menuNotPresented` | 不发起采集；静默保留系统材质（这是正常状态，不显示“不可用”提示） |
| 无屏幕录制权限 | `permissionNotGranted` | 回退 + `isUsingSystemMaterialFallback = true` |
| 请求字段非有限/越界 | `invalidRequest` | 回退 + 提示 |
| 显示器不存在 | `displayUnavailable` | 回退 + 提示 |
| AppKit 显示器尺寸与 SCK 不符 / 抓取矩形与显示器无交集 | `geometryMismatch` | 回退 + 提示 |
| `SCShareableContent` 枚举失败 | `contentUnavailable` | 回退 + 提示 |
| 找不到本进程的 `SCRunningApplication` | `selfExclusionUnavailable` | 回退 + 提示。**绝不**退回 `excludingWindows`，避免抓到上一帧菜单形成递归模糊 |
| 抓取超时/抛错 | `captureFailed` | 回退 + 提示 |
| CIImage/CIContext/`createCGImage` 失败 | `blurFailed` | 回退 + 提示 |
| Task 被新一次 start/stop 取消 | `cancelled` | 静默，不改状态（新一代负责） |
| 本应用其他窗口与“外扩后的菜单矩形”相交 | （协调器本地判定，不进采样器） | 回退 + 提示。应用级排除会把那些窗口挖成洞 |
| 降透明度 | （协调器本地判定） | 不发起采集，保留 S1 实色圆盘 |
| mask 生成失败 | （面板本地判定） | 不显示 blurView，保留系统材质 |

### 5.6 性能约束与偏差

- 每次呈现**最多一次**抓取 + 一次模糊；不建 `SCStream`、不定时器、不重试循环。
- 抓取超时 1200ms（首次 SCK 调用可能需要数百 ms；系统材质立即可见，因此不阻塞 UI）。
  超时/失败只影响背景层。
- 抓取像素长边上限 1600，模糊在降采样图上做；`padding` 保证模糊边缘不发暗。
- 模糊同步执行在采样器 actor 上，不在主线程。
- **与 S1 计划的偏差（已记录）：** 不实现“缓存键 = menuFrame+display+appearance”。两次打开之间
  桌面内容会变，缓存会显示过期画面；单帧本身就是一次性成本。若后续实测开启延迟明显，
  再引入带过期时间的缓存（S3 再评估）。
- **产品后果（需验收确认）：** 现有偏好 `fogMenuBackgroundSamplingEnabled` 默认 `false`
  （历史“平均色采样”的显式 opt-in）。S2 沿用同一开关，因此默认用户仍看到系统材质，
  需在设置里开启后才出现真实模糊。是否改为默认开启属于产品/权限决定，本阶段不动。

### 5.7 失败处理 / 验证 / 回滚

| 风险 | 处理 |
|---|---|
| 应用级排除挖洞 | 采集前扫描 `NSApp.windows`：除菜单面板外，`isVisible`、`alphaValue > 0`、level 不是 `.popUpMenu`/`.statusBar`，且 frame 与“外扩矩形”相交 → 直接回退 |
| 抓到自己上一帧 | 只接受 `excludingApplications: [ownProcess]`；拿不到本进程应用就 `selfExclusionUnavailable`，不降级 |
| 模糊边缘发暗 | 抓取矩形外扩 padding + `clampedToExtent()` 后再 blur |
| 图像未到时闪烁 | 系统材质始终在底层；blurView 0.12s 淡入完成后才隐藏材质；失败时直接保留材质 |
| 前景色误判 | 8×8 降采样后取线性相对亮度；`>= 0.58` 用深色前景，否则白色；无模糊时走 S1 规则 |
| 编译失败 | 按根因修；连续 3 次失败即停止，仅回滚本阶段文件 |

**验证（每次源码定稿后一次，仓库根）：**

```bash
xcodegen generate
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-s2-derived-data \
  -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build
```

`xcodegen generate` 只因为 App 侧新增 1 个 Swift 文件；不新增 SPM 依赖、不改 `project.yml`。
不跑测试、lint、本地化脚本、GUI、截图、取色、基线/专项评测。

**回滚：** 删除两个新增 CaptureCore 文件、`FogMenuBackdropSampling.swift`，并对 5 个 App 文件按本文件
5.2 的反向补丁撤销；不 `git reset`、不 `git clean`、不触碰其他未提交内容。注意这 5 个文件含
S1 与更早的未提交改动，`git checkout --` 会一并丢弃。

---

## 六、S2 Evidence（2026-11-30 实施回填）

### 6.1 实际改动

**新增（CaptureCore）**

| 文件 | 内容 |
|---|---|
| `Packages/CaptureCore/Sources/FogMenu/FogBackdropTypes.swift` | `FogBackdropIntent`、`FogBackdropRequest`（含 `defaultPadding 54` / `defaultBlurRadius 36` / `defaultMaximumPixelDimension 1600`，数值 clamp）、`FogBackdropImage`（`@unchecked Sendable`，一次性跨 actor 值）、`FogBackdropError`（11 个 case，与失败矩阵一一对应） |
| `Packages/CaptureCore/Sources/FogMenu/FogBackdropSampler.swift` | `public actor`，`captureOnce`：intent → 字段校验 → `CGPreflightScreenCaptureAccess` → `SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)` → 按 `displayID` 找 `SCDisplay` 并校验尺寸 → 只接受 `SCContentFilter(display:excludingApplications:[own], exceptingWindows:[])` → 计算 `captureRect`/`sourceRect`/`effectiveScale`/`pixelSize` → `SCScreenshotManager`（14+）/`SingleFrameCapture`（13，带 1200ms 超时）→ `clampedToExtent + CIGaussianBlur + cropped` → `CIContext` 用捕获图色彩空间导出面板尺寸 CGImage |

**新增（App）**

| 文件 | 内容 |
|---|---|
| `App/SnapGlass/Sources/FogMenu/FogMenuBackdropSampling.swift` | `@MainActor` 协调器：`start(target:surface:model:)` / `stop()`；generation + `Task` 取消；本地门禁（降透明度、用户开关、preflight、`surface.isVisible`、本应用窗口是否落在外扩矩形内）；成功写入 `setBackdropImage`、8×8 降采样算相对亮度；失败回退并置 `isUsingSystemMaterialFallback` |

**修改（App）**

| 文件 | 改动 |
|---|---|
| `FogMenuSurface.swift` | 协议追加 `setBackdropImage(_ image: CGImage?)` |
| `FogMenuPanel.swift` | 新增 `FogMenuBackdropView`（layer-backed，`layout()` 同步 mask frame/contentsScale）、`backdropView`/`backdropGeneration`；`rebuildContent()` 只生成一次径向 mask，材质与 blur 共用；层级为 material → backdrop → hosting；`setBackdropImage` 做 0.12s 淡入、淡入后再隐藏材质、`nil` 时恢复材质；mask 无法转 CGImage 时不建 blurView |
| `FogMenuModel.swift` | `@Published var backdropLuminance: Double?`，初始 `nil` |
| `FogMenuView.swift` | `foregroundColor`：有 `backdropLuminance` 时 `>= 0.58` 用 `black.opacity(0.92)`，否则白色；无模糊时退回 S1 材质规则 |
| `FogMenuController.swift` | 注入 `backdropSampling`；`present()` 与 `restoreAfterFailedClose()` 调 `startBackdropSamplingIfNeeded()`；`dismiss()`、`closeImmediatelyForCapture()` 调 `stop()`；旧 `backgroundSampling` 保留且仍未启动 |

**未改：** 圆环/图标/命中/键盘/无障碍/截图排除/`sharingType`/present·orderOut 时序/取色实现文件/本地化/依赖/`project.yml`/CI。

### 6.2 关键设计决定

1. **单帧、无流、无缓存。** 每次呈现至多一次抓取；没有 `SCStream`、定时器、重试循环。
2. **只接受应用级排除。** 找不到本进程的 `SCRunningApplication` 直接 `selfExclusionUnavailable`，绝不退回窗口列表，避免抓到菜单上一帧形成递归模糊。
3. **外扩是硬约束。** `captureRect = (menuFrame ± padding) ∩ displayFrame`；模糊前 `clampedToExtent()`，因此面板边缘有真实像素可采样。
4. **裁切用实际返回图的缩放。** 请求的 `effectiveScale` 只用于模糊半径；裁切用 `captured.width / captureRect.width`，吸收 SCK 的像素取整。
5. **始终有底。** 系统材质先出现；blur 淡入完成后才隐藏材质；任何失败恢复材质，菜单不会出现“没有背景”的空档。
6. **本地挖洞检测。** 应用级排除会把本应用其它可见窗口（置顶图、HUD、编辑器）从抓取里挖掉，故采集前用 `NSApp.windows` 检查与外扩矩形是否相交，命中即回退。
7. **亮度只留一个数。** 8×8 降采样后按 sRGB→线性→Rec.709 权重求相对亮度，避免把整张图或颜色细节带进视图层。

### 6.3 与规格的偏差（已记录）

- **不实现“缓存键 = menuFrame+display+appearance”。** 单帧已是一次性成本，桌面在两次打开之间会变，缓存会显示过期画面。
- **用户主动关闭 / 菜单不可见不弹“不可用”提示。** 这两种是正常 gate，不是故障；只有真实失败才把 `isUsingSystemMaterialFallback` 置真（协调器在开关关闭时根本不发起采集）。
- **清除背景用“隐藏 + 清空 contents”而不是从父视图移除。** 面板每次打开都会重建整棵内容树，保留视图避免反复增删；可见结果等价。
- **产品默认仍是不采集。** `PreferenceDefaults.fogMenuBackgroundSamplingEnabled == false`，S2 未改默认值；默认用户看到的是 S1 系统材质。是否默认开启需产品/权限确认。

### 6.4 编译（仓库根）

```bash
xcodegen generate      # App 侧新增 1 个 Swift 文件
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-s2-derived-data \
  -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build
```

| # | 时点 | 结果 | 退出码 |
|---|---|---|---|
| 1 | S2 全部源码落地后 | `** BUILD FAILED **`；唯一根因：`FogMenuPanel.swift:288/326 cannot find 'window' in scope`（`NSWindow` 没有 `window` 属性） | 65 |
| 2 | 改为 `NSWindow.backingScaleFactor` 后 | `** BUILD SUCCEEDED **`；6 个 App 改动文件 + 2 个新增 CaptureCore 文件 0 warning / 0 error | 0 |
| 3 | 仅改一处文档注释后复核 | `** BUILD SUCCEEDED **`；改动文件 0 warning / 0 error | 0 |

- 最终构建日志：`/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-s2-build-final.log`（第 3 轮；第 2 轮为 `snapglass-s2-build.log`）。
- 日志共 11 条 `warning:`，全部位于本改动之外（`MenuBarCoachPanel`、`LibraryQuickLookCoordinator`、`UpdaterManager`、`appintents` 等）；`grep -i "fogmenu\|fogbackdrop"` 无告警。
- 构建内 SwiftLint 阶段正常执行，无 FogMenu / FogBackdrop 告警。
- `xcodegen generate` 退出 0，只重写本地 `SnapGlass.xcodeproj`（gitignored）；未改 `project.yml`。

### 6.5 未验证 / 已知限制

- `not-run: 真实抓取与视觉`——没有启动 App、没有屏幕录制、没有截图/GUI；不能声称模糊背景已正确显示、边界已消失或前景色选择正确。
- `not-run: 权限链路`——未在“已授权 / 未授权 / 授权被撤销”三种真实状态下验证；`CGPreflightScreenCaptureAccess` 只做只读判断。
- `not-run: 多屏/负坐标/接缝/Retina/非 sRGB 显示器`——公式按既有约定实现并编译通过，未实测。
- `not-run: 本应用窗口挖洞检测`——逻辑静态成立，真实置顶图/HUD/编辑器叠加场景未测。
- `not-run: CIGaussianBlur 观感与性能`——未测模糊强度（默认 36pt）、淡入 0.12s、首次抓取耗时（超时上限 1200ms）。
- `not-run: 降透明度 + 模糊组合`——协调器在非透明时直接不采集，路径存在但未实测。
- **递归模糊风险只能靠过滤器契约**：应用级排除在 API 层保证本进程窗口不入镜；真实“菜单不进入自己的背景”未验证。
- 编译通过只证明类型与链接正确，不证明抓取、模糊或视觉正确。

### 6.6 回滚

- 删除：两个 CaptureCore 新文件、`App/SnapGlass/Sources/FogMenu/FogMenuBackdropSampling.swift`。
- 撤销 5 个 App 文件的 S2 增量（协议方法、panel 的 backdrop 层、model 的字段、view 的亮度分支、controller 的 start/stop）。
- 重跑 `xcodegen generate` 让工程回到无新增文件的状态。
- 注意：这些文件同时含 S1/更早的未提交改动，`git checkout --` 会一并丢弃。

---

## 七、S3 实施细节（动代码前落版，2026-11-30）

**状态：** `done（代码 + 编译 + 静态本地化检查；视觉与真实抓取未验证）`

### 7.1 目标

1. 删除已被单帧模糊取代的持续取色管线（6 个文件），清理所有引用。
2. 把设置里的开关/说明/材质 caption 改成「单帧背景模糊」语义，四语言键集合一致，不留孤儿键。
3. 同步 PRIVACY / ARCHITECTURE / TESTING / CHANGELOG；旧取色计划顶部标注已被取代。
4. 保留：`FogMenuMaterial` 与材质选择器、`FogMenuSamplingTarget`、`FogMenuBackdropSampling`、
   `FogBackdropSampler` / `FogBackdropTypes`、截图/录屏排除、`sharingType`、present/orderOut 时序、
   圆环布局/交互/无障碍。

### 7.2 删除清单（先确认无引用，再移入废纸篓）

| 文件 | 引用审计（本轮 `grep` 结果） |
|---|---|
| `Packages/CaptureCore/Sources/FogMenu/FogBackgroundSampler.swift` | 仅被 `App/.../FogMenuBackgroundSampling.swift` 使用，该文件同批删除 |
| `Packages/CaptureCore/Sources/FogMenu/FogBackgroundSampleOutput.swift` | 仅被 `FogBackgroundSampler.swift` 使用 |
| `Packages/CaptureCore/Sources/FogMenu/FogBackgroundColorMath.swift` | 仅被 `FogBackgroundSampleOutput.swift` 使用 |
| `Packages/CaptureCore/Sources/FogMenu/FogBackgroundSamplingTypes.swift` | 仅被上述三个文件使用 |
| `Packages/SharedKit/Sources/FogMenu/FogMenuBackgroundTint.swift` | 仅被 `FogMenuModel.swift`、`FogMenuBackgroundSampling.swift` 使用；两处引用同批清理 |
| `App/SnapGlass/Sources/FogMenu/FogMenuBackgroundSampling.swift` | 仅被 `FogMenuController.swift` 引用；控制器同批清理 |

删除方式：`/usr/bin/trash <paths>`（全局规则禁止 `rm`；可恢复）。不删除任何与取色无关的文件。

### 7.3 引用清理

- `FogMenuController.swift`：删除 `backgroundSampling` 属性、init 参数与赋值；删除
  `stopBackgroundSampling()`、`backgroundSamplingPreferenceDidChange()`、
  `announceBackgroundSamplingFallback()`（S1 已删过，确认现状）、`didBecomeActive` 观察者中
  `revalidatePermission()` 整段、`fogMenuSamplingPreferenceDidChange` 观察者、
  `model?.backgroundTint = nil`；保留 `backdropSampling.start/stop` 与既有状态机。
- `FogMenuModel.swift`：删除 `@Published var backgroundTint` 与 init 赋值。
- `FogMenuVisualStyle.swift`：删除 `centerTintOpacity`、`tintedCenterTintOpacity`、
  `backgroundTintOpacity`、`softOpacity`、init 参数/赋值/校验与相关文档。
- `Packages/SharedKit/Tests/FogMenuVisualStyleTests.swift`：把三处 tint 断言改为仍存在的
  token（`highlightScale`、`labelMaxWidth`、`rest/dim/unavailableOpacity`），保持
  validated 的高/低/NaN 覆盖，不留死引用。
- `FogMenuPreviewPanel.swift`：删除诊断 JSON 的 `centerTintOpacity`；无 tint/scrim 滑杆
  （S1 已移除），保留 material 选择器与合成预览表面。
- `FogMenuView.swift`：兜底提示键改为 `Blur unavailable. Using the system material.`。
- `FogMenuBackdropSampling.swift`：改用 `isBackdropBlurEnabled()`。
- `QuickMenuPreferencesCard.swift`：状态/方法改名 `blursDesktop` / `applyBackdropBlurPreference`；
  删除 `.fogMenuSamplingPreferenceDidChange` 通知发送（观察者与通知名随旧管线删除）。

### 7.4 偏好 API 与迁移

- `PreferenceKeys.fogMenuBackgroundSamplingEnabled` 改名为 `fogMenuBackdropBlurEnabled`，
  **字符串值保持 `"fogMenu_backgroundSamplingEnabled"`**；`PreferenceDefaults` 同步改名，
  值仍为 `false`。已写入的用户选择继续被读取，不需要迁移代码。
- `FogMenuPreferences.isBackgroundSamplingEnabled/setBackgroundSamplingEnabled` 改名为
  `isBackdropBlurEnabled/setBackdropBlurEnabled`，行为与默认值不变；文档改为“背景模糊”。

### 7.5 文案（四语言，键集合一致）

| 操作 | 键 |
|---|---|
| 删除 | `Sample background colors while the quick menu is open` |
| 删除 | `Colors are read on this Mac only while the menu is open. They stay in memory and are never saved or uploaded.` |
| 删除 | `Both choices are system materials. Compare them while the menu is open.` |
| 删除 | `Sampling unavailable. Using the system material.` |
| 删除（旧管线孤儿键） | `Background colors are unavailable. Using the system material.` |
| 新增 | `Blur the desktop behind the quick menu` |
| 新增 | `One frame of the desktop behind the menu is captured in memory and blurred each time it opens. It is never saved or uploaded.` |
| 新增 | `Fallback material when desktop blur is unavailable.` |
| 新增 | `Blur unavailable. Using the system material.` |
| 保留不动 | `Screen recording access is not granted. The menu keeps the system material until access is allowed.`、`Open Screen Recording Settings`、`Material`、`HUD material`、`Under window background` |

验证：`plutil -lint` 四份表 + `bash scripts/check-localization.sh`（键集合、占位符、
源码引用键、重复键）。`check-localization.sh` 会同时验证 Swift 中 `AppLocalization.string`
引用的键都存在。

### 7.6 文档

- `Docs/PRIVACY.md`：「快捷菜单背景取色」整节改为「快捷菜单背景模糊（可选，默认关闭）」：
  复用屏幕录制权限、只 preflight、不弹窗、单帧、内存处理、关闭即丢弃、失败回退系统材质；
  权限表与末段同步。
- `Docs/ARCHITECTURE.md`：呈现层清单与深雾小节改为单帧模糊路径（`FogMenuBackdropSampling`
  → `FogBackdropSampler`），删除 `FogBackgroundSampler`/tint 描述。
- `Docs/TESTING.md`：把“可选背景取色”段改为“单帧背景模糊”，明确未运行测试/未视觉验收。
- `CHANGELOG.md`：Unreleased 中把取色条目改写为单帧模糊，新增 Removed 条目记录管线删除；
  注明只有编译证据、未视觉验收。
- `Docs/superpowers/plans/2026-11-30-fog-background-sampling.md`：顶部加一行“已被
  `2026-11-30-fog-blur-backdrop.md` 取代”，保留历史不删。

### 7.7 验证（仅必要编译与静态本地化检查）

```bash
xcodegen generate   # 删除/新增 App Swift 文件后重生成工程
plutil -lint App/SnapGlass/Resources/{en,zh-Hans,ja,ko}.lproj/Localizable.strings
bash scripts/check-localization.sh
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-s3-derived-data \
  -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build
swift build --build-tests --package-path Packages/SharedKit   # 只编译测试代码，不执行
```

不跑测试、lint、GUI、截图、取色、基线/专项评测。编译与本地化检查通过不等于视觉已验证。

### 7.8 回滚

- 从废纸篓恢复 6 个被删文件（`/usr/bin/trash` 不覆盖用户已有未提交内容）。
- App/SharedKit 改动按本文件 7.3–7.5 反向撤销；`xcodegen generate` 重新纳入恢复的文件。
- 不 `git reset`、不 `git clean`、不触碰前两阶段与本轮之外的未提交改动。

---

## 八、S3 Evidence（2026-11-30 实施回填）

### 8.1 实际删除（移入废纸篓，可恢复）

`/usr/bin/trash` 一次处理 6 个文件，退出码 0：

1. `Packages/CaptureCore/Sources/FogMenu/FogBackgroundSampler.swift`
2. `Packages/CaptureCore/Sources/FogMenu/FogBackgroundSampleOutput.swift`
3. `Packages/CaptureCore/Sources/FogMenu/FogBackgroundColorMath.swift`
4. `Packages/CaptureCore/Sources/FogMenu/FogBackgroundSamplingTypes.swift`
5. `Packages/SharedKit/Sources/FogMenu/FogMenuBackgroundTint.swift`
6. `App/SnapGlass/Sources/FogMenu/FogMenuBackgroundSampling.swift`

删除后 `Packages/CaptureCore/Sources/FogMenu/` 只剩 `FogBackdropSampler.swift` / `FogBackdropTypes.swift`；
App `FogMenu/` 不再有 `FogMenuBackgroundSampling.swift`。全仓 `grep` 上述类型名在 Swift 代码中 0 命中。

### 8.2 引用清理与修改（10 个文件）

| 文件 | 改动 |
|---|---|
| `App/SnapGlass/Sources/FogMenu/FogMenuController.swift` | 删除 `backgroundSampling` 属性/init 参数/赋值、`stopBackgroundSampling()`、`backgroundSamplingPreferenceDidChange()`、`didBecomeActive` 的 `revalidatePermission()` 观察者、`fogMenuSamplingPreferenceDidChange` 观察者与全部 `backgroundTint` 清理；关闭路径只留 `backdropSampling.stop()`，启动只留 `startBackdropSamplingIfNeeded()` |
| `App/SnapGlass/Sources/FogMenu/FogMenuModel.swift` | 删除 `backgroundTint` 与其 init 赋值；`isUsingSystemMaterialFallback` 文档改为模糊语义 |
| `App/SnapGlass/Sources/FogMenu/FogMenuView.swift` | 兜底文案改为 `Blur unavailable. Using the system material.`；小节与文档改为 blur fallback |
| `App/SnapGlass/Sources/FogMenu/FogMenuPreviewPanel.swift` | 诊断 JSON 删除 `centerTintOpacity`；material 选择器与 `FogMenuPreviewSurface` 保留 |
| `App/SnapGlass/Sources/FogMenu/FogMenuBackdropSampling.swift` | 改读 `FogMenuPreferences.isBackdropBlurEnabled()` |
| `App/SnapGlass/Sources/Windows/QuickMenuPreferencesCard.swift` | `blursDesktop` / `applyBackdropBlurPreference`；开关文案、说明、材质 caption 更新；删除 `.fogMenuSamplingPreferenceDidChange` 通知发送；权限说明保留 |
| `Packages/SharedKit/Sources/FogMenu/FogMenuVisualStyle.swift` | 删除 `centerTintOpacity`、`tintedCenterTintOpacity`、`backgroundTintOpacity`、`softOpacity` 及 init 参数/赋值/校验/文档 |
| `Packages/SharedKit/Tests/FogMenuVisualStyleTests.swift` | tint 断言改为 `labelMaxWidth` / `highlightScale` / `restOpacity` / `dimOpacity` / `unavailableOpacity`；保留高/低/NaN 覆盖 |
| `Packages/SharedKit/Sources/PreferenceKeys.swift` | `fogMenuBackdropBlurEnabled`（值仍是 `"fogMenu_backgroundSamplingEnabled"`）、默认 `false`；注释改为 backdrop blur |
| `Packages/SharedKit/Sources/FogMenu/FogMenuConfiguration.swift` | `isBackdropBlurEnabled` / `setBackdropBlurEnabled`；键字符串与默认值不变；reset 文档改为 desktop-blur |

### 8.3 文案与四语言

删除 5 个键、新增 4 个键（见 7.5），`Screen recording access is not granted…` 等保留键未改。
四份 `.strings` 结果一致：无孤儿键、无缺失键、占位符一致。

### 8.4 文档

- `Docs/PRIVACY.md`：取色小节改为「快捷菜单背景模糊（可选，默认关闭）」；权限表与末段同步。
- `Docs/ARCHITECTURE.md`：呈现层清单、深雾小节、材质回退描述改为单帧抓取 + `CIGaussianBlur`。
- `Docs/TESTING.md`：改为单帧模糊，明确测试未运行、未视觉验收。
- `CHANGELOG.md`：Unreleased 的取色条目改写为单帧模糊；新增 `### Removed`；外观条目改为根层材质/去黑罩；
  末尾待验收项改为背景模糊。
- `Docs/superpowers/plans/2026-11-30-fog-background-sampling.md`：顶部加“已被取代”，保留历史。

### 8.5 验证（原始结果）

| # | 命令 | 结果 | 退出码 |
|---|---|---|---|
| 1 | `xcodegen generate` | 重写本地 `SnapGlass.xcodeproj`（gitignored），未改 `project.yml` | 0 |
| 2 | `plutil -lint` × 4 | 四份表均 `OK` | 0 |
| 3 | `bash scripts/check-localization.sh` | 表语法、重复键、键集合、占位符、源码引用键、视图语言全部 ✅ | 0 |
| 4 | `xcodebuild … Debug … build`（`snapglass-s3-derived-data`） | `** BUILD SUCCEEDED **`；改动文件 0 warning / 0 error；构建内无被删文件引用；SwiftLint 无 FogMenu 告警 | 0 |
| 5 | `swift build --build-tests --package-path Packages/SharedKit` | `Build complete! (4.24s)`，仅编译测试代码 | 0 |

- 构建日志：`/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-s3-build.log`
  （64 条 warning 全部位于本改动之外）。
- SharedKit 测试编译日志：`…/T/opencode/snapglass-s3-sharedkit-tests.log`。
- 未运行任何测试、lint 脚本、GUI、截图、取色、基线/专项评测。

### 8.6 未验证 / 已知限制

- `not-run: 视觉与真实抓取`——未启动 App、未截图、未取色；模糊观感、无边界效果、前景色切换均未验证。
- `not-run: 设置页真实交互`——开关、权限提示、材质选择器只做了编译与静态检查。
- `not-run: 迁移兼容`——键字符串未变，旧选择理论上继续生效；未用真实 UserDefaults 数据验证。
- `not-run: 四语言实机排版`——只验证键集合/占位符/解析，未在界面上看长文案换行。
- 编译与本地化检查通过只证明类型、链接与键集合正确，不证明行为或视觉正确。

### 8.7 回滚

- 从废纸篓恢复 6 个文件，`xcodegen generate` 重新纳入工程。
- App/SharedKit 改动按 7.3–7.5 反向撤销；`plutil`/`check-localization` 复跑。
- 不 `git reset`、不 `git clean`、不触碰前两阶段与本轮之外的未提交改动。

---

## 九、最终复核修正：关闭淡出不得闪回系统材质（2026-11-30）

**状态：** `done（代码 + 一次 App Debug 编译；淡出观感未验证）`

### 9.1 症状与根因（observed）

- `FogMenuBackdropSampling.stop()` 无条件执行 `surface.setBackdropImage(nil)` 与
  `model.backdropLuminance = nil`。
- `FogMenuController.dismiss()` 在等待关闭动画（`isPresented = false` 之后、`orderOut` 之前）
  的第一步就调用 `stop()`，于是模糊图立刻消失，底层 `NSVisualEffectView` 系统材质在淡出
  过程中重新出现。
- 结果是“模糊背景在关闭时闪回系统材质”，与“透明、无边界、不以面板感破坏体验”的目标相反。

### 9.2 最小修正

- `stop(preservingImage: Bool = false)`：
  - `preservingImage == true`：只 `cancelRunningTask()` 并清空弱引用；**不动**面板上的模糊图
    与模型亮度，让最后一帧陪内容一起淡出。
  - `preservingImage == false`（默认）：保持原行为，清图 + 清亮度。
- `FogMenuController.dismiss()` → `stop(preservingImage: true)`。
- `FogMenuController.closeImmediatelyForCapture()` → `stop()`（立即清空，避免旧帧进入截图）。
- 采集失败路径（`apply` 的 `.failure`）不变，仍清图并回退材质；设置关闭仍在下一次打开生效，
  不涉及保留帧。
- 关闭失败恢复菜单时，保留的模糊图仍在面板图层上，可直接继续显示；下一次 `start` 会用新的
  抓取替换它，失败则按原逻辑清空回退。
- 不改 `FogMenuPanel` 的图层/时序、不改 present/orderOut、不改布局/权限/依赖。

### 9.3 允许文件

- `App/SnapGlass/Sources/FogMenu/FogMenuBackdropSampling.swift`
- `App/SnapGlass/Sources/FogMenu/FogMenuController.swift`
- 本计划文件

### 9.4 验证与回滚

```bash
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-s3-derived-data \
  -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build
```

只跑一次必要编译；不跑测试/GUI/截图/取色。编译通过不证明淡出观感已验证。
回滚：撤销上述两个 Swift 方法/调用点，保留计划记录。

### 9.5 实施结果

- `FogMenuBackdropSampling.stop(preservingImage: Bool = false)`：保留时只
  `cancelRunningTask()` + 清弱引用；不保留时清图与亮度。
- `start` 的本地门禁失败（开关关闭、preflight 缺失、面板不可见）现在会清掉可能被保留的旧帧，
  避免一次失败的关闭恢复后仍显示过期模糊。
- `FogMenuController.dismiss()` 用 `stop(preservingImage: true)`；
  `closeImmediatelyForCapture()` 保持 `stop()` 立即清空。
- 采集失败路径（`apply(.failure)`）未改，仍清图并回退材质。

编译（一次）：`xcodebuild … Debug … build` → `** BUILD SUCCEEDED **`，退出码 0；
改动文件 0 warning / 0 error。日志：
`/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-s3-closefix-build.log`。

未验证：淡出期间的真实观感、关闭失败恢复后旧帧复用、立即截图路径的旧帧清除——均未启动
App、未截图、未取色。编译成功不等于视觉已通过。




