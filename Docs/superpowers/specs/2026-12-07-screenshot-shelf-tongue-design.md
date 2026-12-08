# SnapGlass「截图架 · 边缘舌」设计规格

- 状态：**已实施（顶部锚点）**；两侧锚点待定，见 §13
- 日期：2026-12-07
- 范围：`Packages/CaptureCore/Sources/ScreenshotShelfGeometry.swift`、`Packages/SharedKit/Sources/PreferenceKeys.swift`、
  `App/SnapGlass/Sources/ScreenshotShelf/*`、`App/SnapGlass/Sources/Windows/ShelfPositionPicker.swift`、
  `App/SnapGlass/Sources/Launch/TutorialHints.swift`、`Packages/CaptureCore/Tests/CaptureCoreTests/`
- 证据边界：几何数值来自用户提供的 `悬浮截图架 demo.figcraft` 解包结果（`document.json` 节点 16 / 27 / 32 / 33 / 21 / 22–24 / 11 / 13 / 14 / 34）；
  现状代码判断来自当前工作树的静态阅读（文件与行号见正文）。**未运行构建、未跑测试、未做 GUI 验收。**

---

## 0. 一页结论

待机态不是「横线 + 吊环」，也不是「向下鼓的胶囊」，而是一条**舌（Edge Tongue）**：
上缘与所依附的表面（菜单栏底边 / 屏幕边缘）**完全齐平**，上两角是**凹圆角**（fillet，半径 R），
下两角是普通凸圆角（同半径 R），中间只剩 `H − 2R` 的直边。
凹圆角的圆心落在 `(0, R)` 与 `(W, R)`，与依附边**相切**——所以轮廓在接缝处既没有折角、也没有端点，
读作「从这条边上长出来的一块」，而不是「贴上去的一块」。

同一个形状家族贯穿三态：`209×32`（待机）→ 同尺寸只改光影（按压）→ `320×113`（展开）。
展开态**仍然保留上两角外翻**（R=10，来源：figcraft 节点 32 / 33 两块 10×10 Exclude），
所以展开不是「变出一个独立面板」，而是**舌向下生长**。

核心不变式（可写进单元测试）：

1. `H = R_top + gap + R_bottom`，`gap ≥ 0`；figcraft：`32 = 14 + 4 + 14`。
2. 上缘 `y = 0` 处整条宽度 = `W`；`y = R_top` 处宽度 = `W − 2R_top`。
3. 上圆角在 `(0,0)` 与 `(R,R)` 处分别与「水平边」「竖直边」相切。
4. 折叠与展开共用同一 `midX` 与同一 `maxY`（贴边不变）。
5. 可见形状之外，窗口像素一律 `hitTest → nil`；窗口内被切掉的四角合计 `896 pt²`（窗口 `7106 pt²`，舌占 `81.5%`）。

---

## 1. 上一版错在哪

| 版本 | 做法 | 为什么错 |
|---|---|---|
| v1–v3 | 待机是横线 + 吊环；展开是窗口换内容 | 待机形态与屏幕边缘无关，不像控件；展开是「换了一屏」而不是连续形变 |
| v3 补充 | 在菜单栏上挖凹槽 | 凹 + 顶暗底亮 + 硬边 = 在栏上开了个口 |
| v4–v5 | 向下鼓出的椭圆 / 胶囊 / 弧 | 四个角全软、侧边是曲线，读作「贴了一条胶布」；**没有接缝关系** |
| v6 初稿 | 方向对了（凹圆角），但把展开态画成四角内圆 | 与 figcraft 不符：展开态上角也是外翻的（节点 32/33） |

一句话：**错在「凸」与「软边」。正确做法是直边 + 只在接缝处做凹圆角。**

---

## 2. 精确几何

### 2.1 figcraft 原始值（可直接核对）

| 节点 | 内容 | 数值 |
|---|---|---|
| `16` | 折叠舌 | `209 × 32`，位于 `(250.5, 142)`；上圆角 r=14（圆心 `(0,14)` / `(209,14)`），下圆角 r=14；填充 `gray 0.694 @ 0.7`；投影 `0 / 4 / blur 4 / 20%` |
| `27` | 展开面板 | `320 × 113`，`corners.radii = [0, 0, 10, 10]`（上 0、下 10）；填充同 `0.694 @ 0.7` |
| `32` / `33` | 展开态上角外翻 | 两块 `10 × 10` Exclude 矢量，位于 `(0,0)` 与 `(330,10)`（旋转 −90°）；圆弧圆心 `(0,10)` / `(W,10)` |
| `21`–`24` | 展开卡片 | `100 × 90`，圆角 5，间距 4 → 整组 `308 × 90`；卡片组距面板顶 16（`panelTop + 16`），面板底留 7 |
| `11` / `13` / `14` | 折叠卡片 | `214 × 104`，圆角 9，旋转 **16.4°**；横向步进 ≈ 40.4，纵向步进 ≈ 3.6–4.0 |
| `34` / `35` | 展开态深色槽 | `49 × 3`，`gray 0.263`，位于接缝下 5，水平居中（偏右 11）；**仅在展开帧出现** |
| `2` / `18` | 两帧 | `708 × 402`；「边界」矩形 `706 × 141`，舌顶 `y = 142` = 边界底边，**误差 0** |

### 2.2 参数化

```
W            宽度
H            高度
R_top        上角外翻半径（凹角）
R_bottom     下角半径（凸角）
gap = H − R_top − R_bottom  ≥ 0      直边高度
```

路径（y 向下，原点在舌的左上角，`y = 0` 即依附边）：

八段，顺序与方向如下（`y` 向下，从左上角起顺时针）：

| # | 段 | 起 → 止 | 圆心 / 说明 |
|---|---|---|---|
| 1 | 直线 | `(0,0) → (W,0)` | 上缘，整条贴边 |
| 2 | 圆弧 90° | `(W,0) → (W−R_top, R_top)` | 圆心 `(W, R_top)`，**上右外翻**，在 `(W,0)` 与上缘相切 |
| 3 | 直线 | `(W−R_top, R_top) → (W−R_top, H−R_bottom)` | 右直边，长 `gap` |
| 4 | 圆弧 90° | `(W−R_top, H−R_bottom) → (W−R_top−R_bottom, H)` | 圆心 `(W−R_top−R_bottom, H−R_bottom)`，下右圆角 |
| 5 | 直线 | `(W−R_top−R_bottom, H) → (R_top+R_bottom, H)` | 下缘 |
| 6 | 圆弧 90° | `(R_top+R_bottom, H) → (R_top, H−R_bottom)` | 圆心 `(R_top+R_bottom, H−R_bottom)`，下左圆角 |
| 7 | 直线 | `(R_top, H−R_bottom) → (R_top, R_top)` | 左直边 |
| 8 | 圆弧 90° | `(R_top, R_top) → (0,0)` | 圆心 `(0, R_top)`，**上左外翻**，在 `(0,0)` 与上缘相切 |

第 4、6 段的圆心写作 `(R_top + R_bottom, …)` 而不是 `(R_bottom, …)`，因为下缘的可用宽度是 `W − 2R_top`，
不是 `W`：`gap` 段的 x 范围是 `[R_top, W − R_top]`，下圆角必须落在这个区间内，否则直边会反向。
校验：`R_top = 14, R_bottom = 14, W = 209, H = 32` → 右直边 `x = 195`，`y ∈ [14, 18]`（长 4）；
下缘 `x ∈ [28, 181]`；与 figcraft 节点 16 的顶点 `(14,0)(195,0)(195,18)(181,32)(28,32)(14,18)` 完全一致。

两段上圆角必须**与上缘相切**，这是「看不出起点」的唯一原因。写成 `addQuadCurve`、
或用手算控制点近似（v4 的做法）都会破坏相切，轮廓会在接缝处留下一个可测的折角。

### 2.3 三态尺寸

| 态 | W | H | R_top | R_bottom | gap | 备注 |
|---|---|---|---|---|---|---|
| 待机 | 209 | 32 | 14 | 14 | 4 | figcraft 值；直边只有 4pt，所以读作「一整块圆角板」 |
| 按压 | 209 | 32 | 14 | 14 | 4 | 不变形，只改填充与投影（见 §4） |
| 展开 | 320 | 113 | 10 | 10 | 93 | 上角仍外翻；卡片 `100×90` 起于面板顶 +16 |

变体（若选更小占位）：`160 × 28 / R 12`（gap 4）、`240 × 36 / R 16`（gap 4）。任何变体都保持 `gap = 4 ± 1`，
因为 gap 决定了「这块东西有多厚」，与 R 无关。

### 2.4 脚本核验（2026-12-07，`W=209 H=32 R=14`）

用 400 段/圆弧把 §2.2 的八段离散成多边形，逐项测量：

| 检查项 | 测量值 | 期望 | 结论 |
|---|---|---|---|
| 包围盒 | `(0,0)-(209,32)` | 同 | ✓ |
| 上缘宽度（`y=0`） | 207.94 | 209 | ✓（端点采样误差） |
| `y=1` 宽度 | 198.61 | ≈198.6 | ✓ 起手就收，说明外翻生效 |
| `y=7` 宽度 | 184.75 | — | 中段收窄，非直线 |
| `y=14` 宽度 | 181.00 | `W − 2R` = 181 | ✓ 不变式 2 |
| `y=18` 宽度 | 181.00 | 181 | ✓ `gap` 段 |
| `y=32` 宽度 | 154.06 | 153 | ✓（采样误差） |
| 切线 @ `(0,0)` | 0.0° | 水平 | ✓ 与上缘相切 |
| 切线 @ `(14,14)` | 89.77° | 竖直 | ✓ 与侧边相切 |
| 切线 @ `(209,0)` | 179.77° | 水平 | ✓ |
| 切线 @ `(195,14)` | 90.0° | 竖直 | ✓ |
| 面积 | 5792.0 pt² | — | 基准值 |
| 占窗口比（`209×34`） | 81.5% | — | 死区 896 pt² |

---

## 3. 状态与过渡

- 待机：舌 `209×32`，上缘贴菜单栏底边（或屏幕边缘）。
- 悬停鼓起：**不改尺寸**。`fill.opacity 0.70 → 0.78`、`shadow offset 4 → 2`、`shadow opacity 0.20 → 0.14`。
  即「指腹按下去、影子收紧」，不动形状——尺寸一动就会变成「东西在跳」。
- 展开：舌**生长**成面板。`W: 209 → 320`、`H: 32 → 113`、`R_top: 14 → 10` 同时插值，
  `spring(response: 0.34, dampingFraction: 0.82)`。贴边不变（`maxY`、`midX` 锁死）。
- 收起：反向，先卡片回位（0.22s），再形状缩回（0.26s，起手延迟 0.06s），避免「框没了卡还在」。
- 减少动态：`reduceMotion` 时直接跳目标值，不做插值。

**窗口与形状的关系**（关键实现约束）：
窗口框只能整体设置、不能中途变形。展开时先 `setFrame(expandedFrame, display: false)` 把窗口放大到位，
再在窗口内把形状从 `209×32` 动画到 `320×113`；收起时形状先缩回，动画结束再 `setFrame(collapsedFrame)`。
中间约 300ms 窗口大于可见形状，属于可接受的瞬时吞点击。

---

## 4. 材质、描边、投影

figcraft 只用三样东西，没有描边、没有高光唇：

1. **填充**：`gray 0.694 @ 70%`，比「边界」的 `0.851` 暗一档——所以它是「玻璃控件压在栏上」，不是「栏本身」。
   落到 App：浅色用 `NSVisualEffectView(.menu)` + `Color.black.opacity(0.14)` 叠色；深色用 `.hudWindow` + `Color.white.opacity(0.10)`。
   **不要**做成与菜单栏完全同色（v4 的假设），那会让舌消失。
2. **投影**：`0 / 4 / blur 4 / 20%`。这是唯一的高度线索，不能省。
3. **无描边**。上缘尤其不能有 1px 亮线，否则立刻出现「一条边」。

---

## 5. 命中区与「不吃点击」

现状（`ScreenshotShelfPanel.swift:141–150`）：折叠态 `hitTest` 对**整个 bounds** 返回 `super.hitTest`，即整窗吞点击。
现状折叠窗口 `56 × 14`，新方案变成 `209 × 34`，**面积约 9 倍**。这是该设计的真实代价，必须明写。

新口径：

- 折叠窗口尺寸 = `W × (H + 2)`：多出的 2pt 是**向上溢进菜单栏**的贴合带（被菜单栏窗口覆盖，指针到不了）。
- `hitTest` 用形状判定：`TongueShape.path(in: tongueRect).contains(point)`，
  再并上 `path.strokedPath(StrokeStyle(lineWidth: 3))` 作为 3pt 容差；其余返回 `nil`。
- 唯一死区 = 窗口矩形减去舌形：**`896 pt²`**（四个角被切掉的月牙，`209×32` 盒子的 13.4%），
  再加上顶部 2pt 贴合带 `418 pt²`（在菜单栏窗口之后，指针到不了）。
  这是窗口矩形与可见形状的差集，无法再靠 `hitTest` 消除（窗口服务器在 AppKit 之前就路由了事件）。
- 展开态命中区 = 舌矩形 ∪ 卡片带 ∪ 末尾菜单环，仍用矩形并集（此时面板本身就是可见的）。
- 顶部贴边时：`maxY = visibleFrame.maxY + 2`。菜单栏自动隐藏时 `visibleFrame.maxY` 可能等于屏幕顶，
  改用屏幕顶 `+ 2`；此时 2pt 溢出在屏幕外，无副作用。
- 两侧贴边时：`x = visibleFrame.minX − 2`（左）/ `maxX + 2`（右），形状旋转 90°，
  压在系统边框上，本来就不在应用内容区，吞点击问题不存在。

**顶部仍有一个无法回避的取舍**：`209×32` 的舌悬在菜单栏下方，正好落在浏览器标签栏的上沿。
它不是隐形死区——它是可见按钮，用户点它就是要展开——但这 209×32 确实会挡住下方同位置的标签。
缓解手段只有三种，需在 §10 里选：缩窄舌 / 只挂两侧 / 展开后立即上移让位。

---

## 6. 位置：上 / 左 / 右

- 现状 `ScreenshotShelfAnchor` 只有 `topLeading / top / topTrailing`（`PreferenceKeys.swift:682`），
  且 `horizontalPlacement` 只影响水平位置，垂直永远贴顶部。
- 新方案需要新增 `edge: .top / .leading / .trailing` 一维，与现有三档水平位置**正交**：
  顶部仍可选左/中/右；左右两侧改为垂直居中（或记住上次的纵向位置）。
- `panelFrame` 的 `panelTop = visibleFrame.maxY − screenMargin + topInset`（`ScreenshotShelfGeometry.swift:216`）
  必须改为 `visibleFrame.maxY + tongueTopOverlap`，即**去掉 16pt 屏边距与 8pt 顶内距**。
  这是本次最大的一处行为改动：面板从「悬在栏下 8pt」变成「长在栏上」。
- `metrics.topInset / railZone / railGap`（合计 30pt 的吊环空间）作废，改为 `panelTopPad = R_top + 6`。
- `ThreadHangerView`（`ScreenshotShelfCardView.swift:237`，用于 `:68–69`）移除。
- **但 `hangerHeight` / `ringCenterAboveCard` 不能删**：`ScreenshotShelfDragOverlayPanel.swift:59–173`（拖出预览窗口的留白与缩放锚点）
  与 `ShowcaseImageExporter.swift:182` 仍在引用。最小改法是保留常量、只停掉卡片上的吊环绘制；
  拖出预览是否也去掉吊环，单列为后续项，不在本次范围。

---

## 7. 摊卡（保留）

用户明确要求保留。figcraft 的折叠态是**斜叠**，不是侧立：

- 卡片 `214 × 104`，圆角 9，旋转 **16.4°**，三张沿 `(+40.4, +3.8)` 递进；
  组右缘对齐舌右缘（组右 452 vs 舌右 459.5），只露各自**下缘一角**，压在舌上。
- 展开时卡片**从 16.4° 转回 0°、同时重排成一行**
  （`100×90`，间距 4，起于面板顶 +16），`spring(response: 0.34, damping: 0.82)`，错峰 40ms。
- 收起时反向，卡片斜叠回舌后。
- 卡片数 > 3 时：折叠态只叠前 3 张，其余计数角标；展开态全部摊开（沿用现有 `fittedCardWidths` 收缩逻辑）。

这比「侧立成缝」更容易实现（不需要卡片厚度拼出缝），也更贴近用户给的 demo；
代价是待机态右侧会露出 2–3 个斜角，属于设计选择，不是缺陷。

---

## 8. 代码落点

### 8.1 新增：形状（纯几何，可测）

`Packages/CaptureCore/Sources/ScreenshotShelfTongue.swift`

```swift
public struct ScreenshotShelfTongue: Equatable, Sendable {
    public var width: CGFloat
    public var height: CGFloat
    public var topRadius: CGFloat
    public var bottomRadius: CGFloat

    public var path: CGPath { get }
    /// 可见形状 + tolerance 的命中判定，供 NSPanel.hitTest 使用。
    public func contains(_ point: CGPoint, tolerance: CGFloat = 3) -> Bool
    /// 约束修正：topRadius + bottomRadius ≤ height，且半径不超过 width / 2。
    public func normalized() -> Self
}
```

不依赖 SwiftUI / AppKit，直接进现有 `CaptureCoreTests`。按 `Docs/AGENTS.md`：所有 `public` 成员需 DocC 注释；
本轮只写文档，因此不更新 `CHANGELOG.md`，实施提交时才补。

### 8.2 修改：几何

`ScreenshotShelfGeometry.swift`

- `ScreenshotShelfMetrics`：删 `topInset / railZone / railGap`（`hanger*` 保留，理由见 §6），加
  `tongueWidth = 209`、`tongueHeight = 32`、`tongueTopRadius = 14`、`tongueBottomRadius = 14`、
  `panelTopRadius = 10`、`tongueTopOverlap = 2`、`panelTopPad = 16`。
- `panelFrame`：`panelTop` 改为贴边（见 §6）；`panelHeight` 改为 `panelTopPad + cardHeight + bottomPad`。
- `collapsedFrame` → `tongueFrame(for:)`：`maxY = panelFrame.maxY + tongueTopOverlap`，`midX` 不变。
- 新增 `tongueFrame(edge:verticalCenter:)` 覆盖左右两侧。

### 8.3 修改：视图

`ScreenshotShelfView.swift`

- 删 `collapsedRail`、`collapsedCountBadge`、`rail`（`:119–180`）。
- 新增 `TongueSurface`：`ScreenshotShelfTongue.path` + 材质 + 投影 + `.contentShape(TongueShape())`。
- `collapsedView` 改为「舌 + 斜叠卡片 + 计数角标」，角标落在舌内右下。
- `expandedView` 的 `ZStack` 背景改为同一 `TongueSurface`（`R_top = 10`），卡片带 `padding(.top, 16)`。
- 展开/收起改用 `.animation(.spring(response: 0.34, dampingFraction: 0.82), value: layout.mode)` 驱动尺寸插值。

`ScreenshotShelfCardView.swift`：删 `ThreadHangerView`（`:237`）与卡片上的吊环/吊线挂载点（`:68–69`），
保留 `hangerHeight` / `ringCenterAboveCard` 常量（拖出预览与 Showcase 导出仍在用，见 §6）。

### 8.4 修改：命中

`ScreenshotShelfPanel.swift:141–150`

```swift
if layout.mode == .collapsed {
    guard layout.tongueRect.contains(localPoint) else { return nil }
    guard layout.tongue.contains(localPoint, tolerance: 3) else { return nil }
    return super.hitTest(point)
}
```

`interactiveRect` 改为舌 ∪ 卡片带 ∪ 菜单环。

### 8.5 修改：位置与提示

- `ShelfPositionPicker.swift`：三档 → 五档（上左/上中/上右/左/右），或「边」+「横向档」两组。
- `PreferenceKeys.swift`：`ScreenshotShelfAnchor` 增 `leading / trailing`，保留旧 raw value 以兼容已存偏好。
- `TutorialHints.swift`：提示条改为从舌下方淡入，不再指向 rail。

### 8.6 测试

`Packages/CaptureCore/Tests/CaptureCoreTests/ScreenshotShelfTongueTests.swift`

- 上缘宽度 = `W`；`y = R_top` 处宽度 = `W − 2R_top`。
- 路径包围盒 = `(0,0,W,H)`；`gap < 0` 时 `normalized()` 收缩半径。
- 相切检查：`(0,0)` 与 `(R,R)` 处的切线方向分别水平/竖直（用三点差分近似，容差 0.5°）。
- 命中：被切掉的角区内一点（如 `(2,2)`）返回 `false`；`(W/2, H/2)` 返回 `true`。
- `tongueFrame` / `panelFrame` 的贴边不变式：`midX` 相等、`maxY` 差 = `tongueTopOverlap`。
- 现有 `ScreenshotShelfGeometryTests.swift` 会因 `topInset` 删除而失败，需同步改写（不是新增，是替换断言）。

---

## 9. 风险与代价

1. **吞点击面积 ×9**：折叠窗口从 `56×14` 变为 `209×34`。缓解见 §5，最终仍需在 §10 决策。
2. **接缝依赖窗口层级**：2pt 上溢必须被菜单栏窗口覆盖。若菜单栏自动隐藏且鼠标在顶部唤起菜单栏，会出现 2pt 双影。需实机验证。
3. **全屏应用**：菜单栏隐藏时舌无依附面，只能退化为「贴屏幕顶」或隐藏（两侧不受影响）。
4. **多显示器 / 刘海**：刘海屏顶部中央不可用，顶部舌必须默认避让到刘海右侧或改用两侧。
5. **展开态 113pt 高**会覆盖应用内容，这是功能性的（展开就是要看卡），但需要 300ms 的窗口先放大，期间会短暂多吞点击。
6. **现有测试与设置项**：`ScreenshotShelfGeometryTests` 与四语言 `Localizable.strings` 的「顶部左/中/右」文案都要跟着改。
   其中 `:217` 断言 `railLineY == cardTopOffset − ringCenterAboveCard`，`railLineY` 一删就直接编译失败。
7. **`hangerHeight` 仍有 3 处外部依赖**（拖出预览窗口、Showcase 导出、拖出预览的缩放锚点），
   所以「去掉吊环」这次只能做到「卡片不画吊环」，预览与导出仍保留留白；两处视觉会短暂不一致。

---

## 10. 待定（4 项决策 + 1 项确认，定完即可进入实施）

1. **舌的尺寸**：`209×32`（figcraft）/ `160×28`（少吃点击，R=12）/ `240×36`（更明显，R=16）。
2. **填充**：figcraft 的「半透明灰，比栏暗一档」（`0.694 @ 0.7`）/ 与栏同材质、只靠投影（最隐形，但可能「看不见」）。
3. **展开面板**：固定 `320×113` / 由内容自适应（`W = 卡片总宽 + 2×16`，`H = 16 + 卡高 + 7`，R 不变）。
4. **范围**：上 + 两侧 / 只上 / 只两侧。
5. **（确认题，非选项）** figcraft 展开帧里那条 `49×3` 的深色槽（节点 34/35，接缝下 5pt，居中偏右 11）——
   它是「卡片取出的槽」，还是「拖动把手」？我按「槽」理解并保留；若它是把手，需要单独交互。

---

## 11. 验收标准

- 折叠态上缘与菜单栏底边在 1x / 2x 缩放下都看不出接缝（截图放大 8 倍，接缝处无 1px 异色线）。
- 上圆角在 `(0,0)`、`(R,R)` 的切线连续，视觉上无折角。
- 鼠标移到四个被切掉的角区（如 `(2,2)`、`(207,2)`）时不触发展开、光标不变手型、点击穿透到下方应用。
- 展开/收起全程 `maxY` 与 `midX` 不动（录屏逐帧核对）。
- 减少动态开启时无弹簧、无错峰，直接跳目标值。
- `swift test --package-path Packages/CaptureCore` 全绿；新增形状测试覆盖 §2.2 的 5 条不变式。

---

## 12. 证据边界

本文的几何数值全部来自 `.figcraft` 文件解包，不是目测；现状代码行号来自当前工作树。
**未做**：构建、单元测试、真机/模拟器截图、菜单栏层级验证、多显示器验证。
§9 的第 2、3、4 条风险在实施前应各做一次实机确认，尤其是「2pt 上溢是否真的被菜单栏覆盖」。


---

## 13. 落地记录（2026-12-07）

### 13.1 与 §10 的差异

| 项 | 规格 | 落地 | 原因 |
|---|---|---|---|
| 展开宽度 | 348 × 113（含 28 菜单带） | **320 × 113** | 用户要求去掉「⋯」；3 张卡 `3×100 + 2×4 + 12` 正好 320，与 figcraft 原值一致 |
| 面板内菜单 | 28pt 菜单带 | **改为右键上下文菜单** | 同上；三个动作（键盘模式 / 清空 / 隐藏）原样保留 |
| 卡片间距 | 4 | 4 | — |
| 侧边内边距 | 16 | **6** | 16 会让 3 张卡变成 340，对不上 320 |
| 底部内边距 | 7 | 7 | — |
| 折叠穿透 | 设计假设 | **已实现** | `ignoresMouseEvents = true` + 全局/本地 `mouseMoved` 监视器 |
| 卡片错峰 | 40ms | **未实现** | 卡片以 `spring(response:0.34, dampingFraction:0.82)` 整体入场，没有逐张延迟 |
| 两侧锚点 | 上 + 左 + 右 | **仅顶部** | 见 §13.3 |

### 13.2 代码落点（实际）

- 新增 `Packages/CaptureCore/Sources/ScreenshotShelfTongue.swift`：8 段路径（贝塞尔近似 90° 弧，k=0.5523），`normalized` 半径收敛，`contains(_:tolerance:)` 用描边路径做容差命中。
- `ScreenshotShelfGeometry.swift`：`panelTopPad 16 / shadowInset 6 / shadowBottomInset 7 / cardSpacing 4 / endMenuWidth 0`；`panelFrame` 顶边贴 `visibleFrame.maxY + 0.5`；`panelWidth` 保底 209；`collapsedFrame` 改为舌框。
- `ScreenshotShelfView.swift`：删除 rail / 吊环 / ⋯ 菜单 / 折叠态迷你 rail；新增 `TongueShape`（InsettableShape）、`TongueSurface`（`.ultraThinMaterial` + `primary` 叠色 + 下沿单条高光）、`TongueEdgeHighlight`（只描下沿 U，避免横切边）。
- `ScreenshotShelfPanel.swift`：`hitTest` 改为 `layout.surfaceShape.contains(point, tolerance: 3)`；新增 `setClickThrough`、`shelfPoint(fromScreen:)`；删除 `interactiveRect`。
- `ScreenshotShelfManager+Presentation.swift`：`applyFrame` 允许窗口动画改尺寸（形状随 bounds 重绘＝生长动画）；新增 `syncTongueHoverMonitor` / `updateTongueHover`；展开态窗口尺寸变化改为 `animate: true`。
- `ScreenshotShelfCardView.swift`：删除 `ThreadHangerView` 与 `showsHanger` / `railEmphasis`；悬停旋转轴改为卡片自身顶部。
- `ScreenshotShelfViewModel.swift`：新增 `surfaceShape`（折叠/展开同一个形状家族）。

### 13.3 两侧锚点为什么停在这里

舌的 209pt 是「沿边长度」。贴到左/右边缘后它变成 **209pt 高**，展开面板就必须至少 209pt 高、113pt 宽——而卡片是 100×90 的横向一排，塞不进 113pt 宽。

所以两侧不是「转 90°」就完事，它要求**纵向卡片布局**（卡片上下堆叠，或横向溢出到应用区）。figcraft 只画了顶部，这个方向没有被定义过。
按「不猜」处理：先交顶部，两侧等一个明确的布局决定。

### 13.4 验收证据

- `swift test --package-path Packages/CaptureCore`：698 tests / 70 suites **全绿**，其中新增 `ScreenshotShelfTongueTests` 8 条、改写 `ScreenshotShelfGeometryTests` 15 条。
- `xcodebuild -scheme SnapGlass -configuration Debug`（arm64）：**BUILD SUCCEEDED**。
- `xcrun swift-format lint`：改动文件 **0 warning**。
- `bash scripts/check-localization.sh`：**passed**（没有新增文案键；三个动作沿用既有键）。
- **未做**：真机 / 模拟器 GUI 验收、菜单栏层级实机验证、多显示器验证。§9 的风险 2/3/4 仍未实测。
