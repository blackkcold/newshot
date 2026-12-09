# SurfaceKit 表面渲染指南

本文是 NewShot 里“表面/材质/层级”渲染的快速索引。它先服务截图架，但 API 的轴是为后续 FogMenu、HUD、浮层和 Glass / Liquid Glass 统一预留的。

## 1. 边界

SurfaceKit 是**表面合成核心**，不是通用 UI 框架。它只负责：

- 一个 surface 的轮廓、壁纸/材质、mask、fade、接缝、阴影契约；
- live 视图与离屏图像的同一份 scene；
- 可缓存的 blur / mask / 输出；
- 对 macOS 材质与窗口层级的 preset 说明。

它不负责：截图、权限、窗口生命周期、卡片布局、拖拽、菜单栏状态项、编辑器/画布 UI。

依赖方向：

```text
App ──> SurfaceKit ──> CaptureCore ──> SharedKit
```

`CaptureCore` 保持纯值/纯函数；SurfaceKit 才引入 AppKit、SwiftUI、Core Image。

## 2. 核心类型

| 类型 | 作用 |
|---|---|
| `SurfaceScene` | 唯一渲染输入：style/material/shape/edge/mode/wallpaper/fade/blur/shadow/surfaceRect/scale/appearance/reduceTransparency/seam |
| `SurfaceBackend` | 一个 style 的 live view + 可选的离屏 image |
| `SurfaceRenderer` | 按 style 选择 backend；`makeView` / `makeImage` |
| `SurfaceHostView` | App 唯一需要的 SwiftUI 包装；`updateNSView` 把新 scene 交给 backend |
| `SurfaceCatalog` | macOS 材质/层级配方表（只增真实 consumer） |
| `SurfaceViewFactoryBackend` | 为现有 Glass / Liquid Glass 预留的 live-only 适配器 |
| `SurfaceRenderer.makeImage` | 输出 preview / showcase 图像；与 live 使用同一个 backend |

## 3. 配方表

| id | backdrop | live | offscreen | 当前用户 |
|---|---|---|---|---|
| `wallpaperBlur` | `ShelfWallpaperSnapshot` | 是 | 是 | `.menuBar` |
| `desktopGlass` | 桌面 `behindWindow` | 是 | 否 | `.glass` 的自定义引擎 |
| `windowGlass` | 窗口内 `withinWindow` | 是 | 近似 | `.glass` showcase |
| `liquidGlass` | 系统 `glassEffect` | 是 | 近似 | `.glass` 的系统引擎；`.liquidGlass` 仅作 legacy raw value |
| `solidHUD` | 纯色/材质 | 是 | 是 | 预留 HUD |
| `rail` | 透明 chrome | 是 | 是 | 截图架 Rail |

新增 surface 时先更新 `SurfaceCatalog.presets` 和本表；feature 代码禁止直接 `new NSVisualEffectView`。

## 4. 层级规则

| 场景 | 推荐 | 说明 |
|---|---|---|
| 菜单栏融合 | `wallpaperBlur` | 只消费壁纸快照；绝不采样窗口层；固定 blur=16、无阴影 |
| 截图架 Glass（系统引擎） | `liquidGlass` | macOS 26；系统拥有 rim/highlight；材质 regular/clear 可调，Frost 不可调，投影走 SwiftUI |
| 截图架 Glass（自定义引擎） | `desktopGlass` | 材质三档、Frost 0–32、投影；私有 `gaussianBlur`，失败时回退 `.titlebar` |
| FogMenu / HUD | `solidHUD` 或 `windowGlass` | 按是否需要真实桌面决定；不要把 `.behindWindow` 用在 clear 宿主窗 |
| 设置预览 | 同一 `ScreenshotShelfSurfacePlan` | `.menuBar` 像素同源；玻璃只能按 plan 近似，真实 vibrancy 会采样设置窗口 |
| showcase | 同 live 的 backend | 优先 `makeImage`；需要合成桌面时用合成壁纸 |

窗口级别不是渲染引擎自己决定的：shelf 是 `.floating`，菜单栏是 WindowServer layer 24；`wallpaperBlur` 只消费 `ShelfWallpaperSnapshot`，Core Image 不读取窗口层，因此不可能看到应用窗口。`windowGlass` 是唯一使用 `.withinWindow` 的配方。

## 5. Menu Bar 固定契约

- blur：`SurfaceMetrics.menuBarBlurRadius = 16`，不读 Frost。
- shadow：`.none`，不读 Shadow / Shadow strength。
- 接缝：`SurfaceSeamStyle.menuBar(tint:)`，1.5pt bridge + 4pt tint；tint 从快照顶部条采样（壁纸在菜单栏下的颜色），不采样菜单栏窗口。
- 边缘：mask 在非接缝边做 1.5pt 羽化；内缘保留 shipping fade（`innerAlpha = 0.35`），由羽化与中性 fallback 一起避免白边。
- fallback：无快照时用中性半透明底，不再用近白 `windowBackgroundColor`；有 fade 时 fallback 也走同一接缝→内缘渐变。
- 预览/导出：与 live 共用 `ScreenshotShelfSurfaceScene.scene` + `SurfaceRenderer`；预览在 433.3×173.3 设计画布上构建、1.2× 渲染，再显示到 0.6 缩略画布，材质常量与 live 同物理尺寸。
- Reduce Transparency：live 由 `TongueSurface` 的实色分支负责；Core Image backend 不声明支持 RT；预览未建模，属于已知限制。

## 6. 性能与缓存

- blur 每个 snapshot key + capturedAt + radius 只算一次。
- mask 在 shape/fade/edge/scale 变化时重建；morph 不重算 blur。
- live 视图在窗口 move/resize/backing 变化时重绘；wallpaper 必须钉在桌面。
- cache 必须有上限；不要无限保留 morph 过程的每一帧 mask。
- Core Image context 共享；不要每帧创建 `CIContext`。

## 7. 颜色与坐标

- `SurfaceScene.surfaceRect` 与 `wallpaper.screenRect` 必须使用同一坐标空间；live 用 AppKit global，preview/showcase 用合成 canvas。
- CI 使用左下原点；mask/输出最终通过 `respectFlipped` 绘制到 flipped NSView。
- 预览/导出使用 sRGB 工作空间；live 保留快照的 color space，避免 sharp 与 blur 在 fade 处色差。
- 像素测试用容差断言，不做逐位 RGB 相等（窗口/显示色彩管理会影响结果）。

## 8. 测试门槛

- `Packages/SurfaceKit`: scene/capabilities/catalog/backend 协议、shape/mask 几何、Core Image 像素探针（接缝、边缘、fallback）。
- `CaptureCore`: settings 策略、shadow/fade 纯值、wallpaper geometry。
- `EditorInteractionTests`: shelf hit/geometry、PreferencesSearch、OverlayCapturePolicy。
- 新增 surface 必须至少有一条像素/几何断言；没有离屏能力的 backend 必须让 `capabilities` 不含 `.offscreen`，并在预览/导出里标明“近似”。

## 9. 迁移状态

- `.menuBar`：已走 SurfaceKit（Core Image）。
- `.glass` / `.liquidGlass`：统一由 `ScreenshotShelfSurfacePlan` 选择引擎。系统引擎走 SwiftUI `glassEffect(in:)`；自定义引擎走 `NSVisualEffectView` + 私有 blur。`.liquidGlass` 只保留 raw value，读取时按 Glass 处理。
- 引擎由 `ScreenshotShelfGlassEngine` 决定：`auto` 在系统可绘制且材质/模糊不需要自定义时用系统，否则降级自定义；`custom` 始终自定义。
- FogMenu / HUD / overlay：只写规则，不迁移；先有真实需求再增加 backend preset。

## 10. 新增一个 Surface 的步骤

1. 在 `SurfaceCatalog` 里加 preset，明确 backdrop、capabilities、适用 style。
2. 在 `SurfaceKit` 中加 scene 需要的字段（如果能用现有字段就不要加）。
3. 实现 backend：live view + 可选 `makeImage`；私有 API 只能出现在 system-material backend。
4. 在 App 里用 `SurfaceScene` 构建输入；view 不读 `UserDefaults`。
5. 预览/导出走同一 `SurfaceRenderer`；不能同源的要在 UI/文档标明“近似”。
6. 加纯值/像素测试，更新本指南。
