# 截图架拖拽管线

> 面向维护者。拖拽的“手感”由三件事共同决定：本地幽灵的每事件成本、出架瞬间的 native hand-off、以及 artifact 的写入时机。本文记录三者的边界与不变量，改拖拽相关代码前先读这里。

## 1. 两种拖拽阶段

| 阶段 | 触发 | 视觉载体 | 每事件工作 |
|---|---|---|---|
| 本地拖拽 | 卡片内按下并移动 ≥ 3 pt | `ScreenshotShelfDragOverlayPanel` 里的静态卡片快照 | 窗口 origin + 像素对齐；无 SwiftUI body、无材质合成、无旋转 |
| Native 拖拽 | 指针离开面板且 artifact 就绪 | 同一个 `NSImage` 作为 `NSDraggingItem` contents | 系统拖拽会话；本地幽灵已隐藏 |

本地与 native 必须使用同一张图。否则 hand-off 时会出现尺寸、挂架、深浅外观的跳变。快照由 `ScreenshotShelfDragGhostRenderer.makeGhost` 生成，native hand-off 通过 `ScreenshotShelfDragOverlayController.ghost(for:)` 复用。

## 2. 本地幽灵

- 入口：`ScreenshotShelfViewModel.beginDrag` 设置 `dragPreview` / `dragGhostCardID`，同步调用 `onDragPreviewChanged`。
- 渲染：`ScreenshotShelfDragGhostRenderer` 用 `ImageRenderer` 渲染 `ScreenshotShelfCardView`（`isDragging: true`, `isInteractive: false`），四周留 `padding = 24 pt`，上方按 `ScreenshotShelfDragOverlayChrome` 预留挂架。
- 窗口：`ScreenshotShelfDragOverlayPanel` 是 shelf panel 的 borderless child，内容只有一个 `NSImageView`。`setFrameOrigin` 只在尺寸不变时使用；origin 按 backing scale 对齐到设备像素。
- 外观/多屏：`GhostKey` 包含 content、decoded thumbnail 身份、backing scale、color scheme。任一变化会在下一次 pointer event 重新烘焙；拖拽中不轮询、不额外观察。
- Reduce Motion：幽灵本身没有旋转、缩放、入场动画，只有窗口跟随；因此无需单独分支。
- 旋转已移除：native drag image 不支持旋转，本地加倾斜会在 hand-off 时跳变。

### 不变量

1. 舌形（`usesTongueSurface == true`）：`showsHanger = false`，`hangerHeight = 0`，窗口高度不预留挂架。
2. Rail（`usesTongueSurface == false`）：挂架随快照烘焙，窗口高度为 `cardHeight + hangerHeight + 2 * padding`。
3. 快照内卡片左上角 = `(padding, padding + hangerHeight)`；`ScreenshotShelfDragGhost.cardOrigin` 是唯一来源。
4. 源卡片在本地和 native 阶段都保持隐藏（`dragGhostCardID ?? nativeDragCardID`）。
5. 拖拽期间 `pointerLocation` 不发布；`hoveredCardID` 在 `ghostCardID != nil` 时直接返回 nil。

## 3. Artifact 与 hand-off

- 拖拽一开始（第一个 `leftMouseDragged`）就调用 `ScreenshotShelfDragOutController.prepareIfNeeded`。数据读取、ImageIO 类型识别、写入都在主线程之外完成；失败后 1.5 s 重试。
- 指针在面板内时，`artifact(for:)` 只查内存字典，不 stat 文件。
- 指针离开且内存 artifact 存在时，`beginSession` 用 `verifiedArtifact(for:)` 做一次 `fileExists`；文件消失则 `invalidate` 并重新准备，不启动 native session。
- native `draggingFrame` 基于 `ghost.cardOrigin` 和 `ghost.size`，保证指针落在卡片上的同一点；不再按当前布局重算尺寸。
- 两个 watchdog：
  - 100 ms mouse-up watchdog：`dragPreview != nil`、`nativeDragCardID == nil`、`pressedMouseButtons == 0` 时结束本地拖拽并隐藏幽灵。
  - 800 ms hand-off watchdog：`beginDraggingSession` 后 source 未真正开始，则回滚 native 状态。

## 4. 回退链

1. `ImageRenderer` 快照失败 → `ScreenshotShelfDragImageRenderer`（AppKit 绘制；支持 rail 挂架）作为 fallback，并记录 error 日志。
2. fallback 也失败（尺寸非法）→ 隐藏幽灵并取消本地拖拽；不会留下不可操作的透明窗口。
3. artifact 不可用 → 下一次事件重新准备；本地幽灵继续跟随。

## 5. 观测

Signpost category：`com.snapglass.app` / `ShelfDrag`。区间名：

- `GhostUpdate`：每次本地 pointer event 的 overlay update。
- `GhostRender`：一次拖拽的快照烘焙。
- `FrameSet`：窗口 origin/size 更新。
- `Handoff`：native session 启动路径。
- `PrepareStart` / `PrepareEnd`：artifact 准备。

采集：

```bash
log stream --predicate 'subsystem == "com.snapglass.app" AND category == "ShelfDrag"'
```

或 Instruments 的 Points of Interest。没有录制时 signpost 开销可忽略。

## 6. 测试

- `ScreenshotShelfDragGhostRendererTests`：快照几何、rail/tongue 挂架像素、缩略图内容、2× 像素、fallback 几何。
- `ScreenshotShelfDragImageRendererTests`：fallback 尺寸、挂架高度、舌形顶部无挂架像素。
- `ScreenshotShelfDragPreviewTests`：drag 状态发布次数、pointer 抑制、hand-off 状态。
- `ScreenshotShelfDragLifecycleTests`：chrome 契约与 mouse-up watchdog 判定。
- `ScreenshotShelfDragExportStoreTests`：内存快速路径与 verified artifact。
- `ScreenshotShelfManagerTests`：拖拽期间全屏抑制延迟、结束后重放。

定向命令：

```bash
xcodegen generate
xcodebuild test -project SnapGlass.xcodeproj -scheme EditorInteractionTests \
  -configuration Debug -destination 'platform=macOS' \
  CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO \
  -only-testing:EditorInteractionTests/ScreenshotShelfDragGhostRendererTests \
  -only-testing:EditorInteractionTests/ScreenshotShelfDragImageRendererTests \
  -only-testing:EditorInteractionTests/ScreenshotShelfDragPreviewTests \
  -only-testing:EditorInteractionTests/ScreenshotShelfDragLifecycleTests \
  -only-testing:EditorInteractionTests/ScreenshotShelfDragExportStoreTests \
  -only-testing:EditorInteractionTests/ScreenshotShelfManagerTests
```

改卡片视觉时：幽灵复用了 `ScreenshotShelfCardView`，所以卡片会自动跟随；如果新增的是只属于 shelf 的交互（hover 按钮、上下文菜单），不要加进幽灵。新增每事件 modifier 前先确认 native drag image 是否能承载，不能就烘焙进快照。
