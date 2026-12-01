# 深雾快捷菜单优化 — 执行台账（2026-11-30）

> 本文件是**本次优化任务**的唯一台账，与 `2026-11-30-fog-quick-menu.md`（初版实施计划）分开维护。
> 只记录真实执行过的命令与原始结果；未运行项写 `not-run: <原因>`，不写“通过”。
> 不提交、不推送、不建 PR、不建工作树、不改依赖/CI/权限/用户偏好。

**Repo:** `/Users/11169285/Documents/Opencode project/snapocr-fog-menu`
**Branch:** `release/v1.10.0`（开工时工作树 clean，无未提交改动）
**Goal:** 在不动已有功能边界的前提下，让快捷菜单的动作只执行一次、关闭状态可验证、
截图/录屏与菜单互斥，并且失败时明确拒绝而不是捕获不安全的画面。

**本轮验证边界：** P0–P2 只在改动后跑必要编译（`xcodebuild ... build`）；P3 只跑
`swift build --build-tests --package-path Packages/SharedKit`（编译测试代码，不执行）。
全程不跑单元/集成/专项/基线测试，不跑 lint/本地化脚本，不启动 App、不截图、不做 GUI 自动化。

---

## Phase Map

| Phase | 范围 | 入口条件 | 状态 |
|---|---|---|---|
| P0 | 动作正确性（history 单次呈现）、关闭状态机（可见性校验/防重入/失败不执行）、截图与录屏互斥（真实入口同步关闭） | 本台账落版 | done（含 2026-11-30 关闭失败安全修正；真实行为待人工验收） |
| P1 | 鼠标命中一致性、键盘焦点、无障碍（本切片）；toggle closing 语义保持现状、菜单栏/热键同步与 VoiceOver 实机播报顺序留待后续 | P0 验收完成 + 用户确认 | done（含 2026-11-30 复核修正：焦点门禁改为正向判定、不可用项加 disabled 语义；真实键盘/VoiceOver 待人工验收） |
| P2 | 多屏几何与外观：负坐标/接缝/小屏夹取、Retina 缩放、浅色外观、降动效/降透明度、提高对比度、材质降级、预览一致性 | P1 验收完成 + 用户确认 | done（代码 + 编译；视觉/辅助功能实机观感待人工验收） |
| P3 | 可维护性收口：把 P0–P2 已实现的功能契约固化为 SharedKit 回归测试代码（只编译、不运行），同步 TESTING/ARCHITECTURE/CHANGELOG，记录 App 侧测试缺口；原「关闭失败 toast / 诊断日志 / 发布验收矩阵」继续留待后续，不在本切片 | P2 验收完成 + 用户确认（本切片范围已由本次任务明确收敛） | done（测试代码 + 文档；测试未运行） |

**后续阶段硬规则：** 每个阶段动代码之前，必须先在本文件追加该阶段的
「实施细节」（目标、允许文件、锁定接口、步骤、验证命令、回滚），并把状态改为 `in_progress`。
未写实施细节不得改代码；实现中若需新增文件或改接口，先在本文件记录范围变更。

---

## P0 开工前的文件与顺序（先锁定，再动手）

1. `App/SnapGlass/Sources/FogMenu/FogMenuController.swift`
   — 关闭序列 token、`isVisible` 校验、失败不执行、同步立即关闭 API。
2. `App/SnapGlass/Sources/FogMenu/FogMenuPanel.swift`
   — 呈现 token，取消“延迟一帧显示”在关闭后重新点亮面板的竞态。
3. `App/SnapGlass/Sources/MenuBar/CaptureViewModel.swift`
   — 把 `lazy var` 改为可查询是否已加载的存储，避免每次截图都创建面板。
4. `App/SnapGlass/Sources/MenuBar/CaptureViewModel+FogMenu.swift`
   — `history` 只调用一次呈现入口；新增截图前的关闭门禁。
5. `App/SnapGlass/Sources/MenuBar/CaptureViewModel+Capture.swift`
   — 在区域/窗口/全屏截图的真实公有入口调用关闭门禁。
6. `App/SnapGlass/Sources/MenuBar/CaptureViewModel+Recording.swift`
   — 在 `startRecording()` 的真实入口调用关闭门禁。
7. 编译（`xcodebuild ... build`），回填本文件 Evidence。

**实现中追加（自查发现，已先记录于「P0 范围内的接口补充」）：**
`App/SnapGlass/Sources/FogMenu/FogMenuSurface.swift` —— 内部协议补 `cancelPendingReveal()`，
顺序在控制器/面板改动之内，不改变上面的调用方顺序。

**顺序理由：** 先有控制器 API，再改调用方；先改状态机，再改入口，避免中间状态无法编译。

---

## P0 — 已核实的根因与改动设计

### 根因 1：history 双重呈现

- `App/SnapGlass/Sources/App.swift:262-266`：`viewModel.openWindow` 已经是
  `AppWindowPresenter.present(id:) { openWindow(id:) }` 的包装。
- `App/SnapGlass/Sources/MenuBar/CaptureViewModel+FogMenu.swift:52-54`：又包了一层
  `AppWindowPresenter.present(id: "history") { self?.openWindow?("history") }`。
- `WindowPresentationCoordinator.present` 对同一 id 的第二次调用会走 `present.wait`
  （`open-in-flight`），内层不再打开；这与 `App.swift:268-273` 已记录的欢迎页问题同型。
- **修复：** `.history` 只调用 `openWindow?("history")`，呈现包装只保留在 App.swift 一处。

### 根因 2：关闭状态机没有验证离屏

- `FogMenuController.dismiss` 在 `orderOut()` 后直接 `sleep(settle)` 并执行 completion，
  从不读取 `FogMenuSurface.isVisible`；窗口若没有真正离屏，动作仍会执行。
- `FogMenuPanel.present` 用 `Task { isPresented = true }` 延迟一帧显示；若同一轮
  runloop 内先 dismiss，延迟任务仍会把面板重新点亮（淡出期间闪回）。
- **修复：**
  - `dismiss` 增加关闭序列 token；`orderOut` 后校验 `isVisible`，失败则重试一次
    `orderOut`，仍可见则记录 error 并**不执行** completion（不取不安全画面）。
  - 新增同步 `closeImmediatelyForCapture()`：取消在途关闭/派发、立即 orderOut 并返回
    是否确认离屏；截图/录屏入口据此决定是否继续。
  - 面板增加呈现 token；`dismiss` 开始时调用 `cancelPendingReveal()`，`orderOut` 再次作废，
    关闭期间不会重新点亮。

### 根因 3：全局快捷键绕过本地监听

- `HotKeyManager` 使用 Carbon 注册（`KeyboardShortcuts`），热键在窗口服务器层被消费，
  不会进入 `NSEvent.addLocalMonitorForEvents(.keyDown)`；菜单无法在热键按下的瞬间自关。
- **修复原则：** 不试图拦截 Carbon，而是在**所有真实截图/录屏入口**先同步关闭菜单：
  `captureArea()`、`startWindowCapture(...)`（覆盖窗口截图与滚动截图入口）、
  `captureFullscreen()`、`captureFullscreenToClipboard()`、`startRecording()`。
  关闭失败则直接放弃本次截图/录屏。

### 允许文件（超出即停，先在本文件追加范围变更）

- `App/SnapGlass/Sources/FogMenu/FogMenuController.swift`
- `App/SnapGlass/Sources/FogMenu/FogMenuPanel.swift`
- `App/SnapGlass/Sources/FogMenu/FogMenuSurface.swift`（仅为内部协议补充 `cancelPendingReveal()`，见下节）
- `App/SnapGlass/Sources/MenuBar/CaptureViewModel.swift`
- `App/SnapGlass/Sources/MenuBar/CaptureViewModel+FogMenu.swift`
- `App/SnapGlass/Sources/MenuBar/CaptureViewModel+Capture.swift`
- `App/SnapGlass/Sources/MenuBar/CaptureViewModel+Recording.swift`
- 本台账文件

### P0 范围内的接口补充（实现中记录，2026-11-30）

自查发现：`dismiss` 在淡出期间调用 `orderOut` 之前，面板 `present(at:)` 安排的
“下一 runloop 显示”任务仍会执行，把已经在关闭的面板重新点亮。仅在 `orderOut` 里
作废 token 不够，关闭必须**在开始时**作废它。

- 在内部协议 `FogMenuSurface` 增加一个方法（不是 public API）：

```swift
/// Cancels a reveal scheduled by `present(at:)` without ordering the surface out.
func cancelPendingReveal()
```

- `FogMenuPanel` 实现为 `revealToken += 1`；`dismiss` 在 `model?.isPresented = false`
  之后立即调用。`orderOut()` 仍保留作废逻辑，覆盖“先离屏、后显示”的路径。
- 不改任何 public 签名、不新增文件。

### 明确不改

- `App.swift`（其 `openWindow` 包装是正确的一次性入口）
- `MenuBarView.swift`（其 `AppWindowPresenter.present` 只包一次）
- `RecordingWindowExclusionRegistry`、`FogMenuPanel` 的 `sharingType` 逻辑、
  `SCKAdapter`、权限、持久化键、快捷键默认值、`project.yml`、依赖、CI、测试 target。
- 不新增用户可见文案（关闭失败只记录日志；需要 toast 时另立 P3 范围）。

### 验证命令（唯一）

```bash
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' build
```

不运行 `xcodegen generate`（本轮不新增/删除文件，工程文件无需重生成）。

### 回滚

只回滚本轮 7 个 App 文件：`git checkout -- <上述路径>`；本台账保留记录。
不 `git reset`、不 `git clean`、不覆盖用户未提交内容。

---

## P0 验收状态

| 项 | 判据 | 状态 |
|---|---|---|
| history 单次呈现 | `performFogMenuAction(.history)` 只调用 `openWindow?("history")`；`git grep` 确认该文件不再出现 `AppWindowPresenter` | done（静态） |
| 关闭后校验离屏 | `dismiss` 在 `orderOut` + settle 后读 `surface.isVisible`，失败重试一次并**不执行** completion | done（静态） |
| 关闭竞态 | 关闭序列 token（控制器）+ 呈现 token（面板，`orderOut` 使延迟显示失效） | done（静态） |
| 截图/录屏互斥 | 5 个真实入口先同步关闭；关闭失败则放弃截图/录屏 | done（静态） |
| 防重复执行 | `didDispatch` + 关闭 token 使在途派发失效 | done（静态） |
| 编译 | 上述 xcodebuild exit=0 | done（`BUILD SUCCEEDED`） |
| 真实不入镜 | **未验证**（见风险 2/3） | not-run |
| 真实快捷键/多屏/VoiceOver | **未验证** | not-run |
| 测试/lint/本地化脚本 | 本轮明确禁止 | not-run |

---

## 已知风险（必须保留到后续阶段）

1. **Carbon 绕过本地监听：** 全局热键不会到达面板的 `keyDown` 监视器；P0 的互斥依赖
   “截图/录屏入口先关菜单”，不是在热键层拦截。
2. **截图排除不是零风险：** `Packages/CaptureCore/Sources/SCKAdapter.swift:480` 使用
   `SCContentFilter(display: excludingWindows: [])`；`sharingType = .none` 是本项目唯一的
   窗口级保护，本轮没有、也不能声称已经实测“菜单不入镜”。
3. **`isVisible == false` 的语义：** 只证明窗口已 `orderOut`，不证明屏幕抓取 API 一定
   取不到内容。P0 的安全承诺仅限“先离屏再取帧；离屏校验失败则不执行动作”。
4. **关闭时序：** close ≤180ms、settle ≤60ms 是经验上限，不保证每台机器都在一帧内离屏。
5. **录屏排除：** 面板仍由 `RecordingWindowExclusionRegistry` 注册/注销，机制未改；
   真实录屏排除仍待人工验收。
6. **关闭失败的用户反馈：** P0 只有 error 日志和“不执行动作”，没有 toast；
   用户可能只看到菜单消失但动作未执行。需要可见反馈时在 P3 统一加文案与四语言。
7. **多屏/负坐标/接缝/缩放/浅色外观/VoiceOver** 均未在本轮验证。

---

## P0 Evidence

- 实际改动（`git status --short`）：仅上述 7 个 App 文件 + 本台账（`?? Docs/.../2026-11-30-fog-quick-menu-optimization.md`）；
  无新增 App 文件，未改 `.xcodeproj`、`project.yml`、依赖、CI、权限、`App.swift`、`MenuBarView.swift`、
  `SCKAdapter`、`RecordingWindowExclusionRegistry`。
- `history`：`CaptureViewModel+FogMenu.swift` 的 `.history` 现在只有 `openWindow?("history")`；
  文件内已无 `AppWindowPresenter` 调用。App.swift 的 `viewModel.openWindow` 包装保持唯一一次。
- `FogMenuController`：
  - `closeSequence` 在 `dismiss` 与 `closeImmediatelyForCapture` 中递增；异步关闭在每次 `await` 后校验，
    过期即返回，不释放新 surface、不执行旧 completion。
  - `dismiss` 在 `orderOut` + `assertSharingType` + settle 后用 `confirmSurfaceIsOffScreen()` 读取
    `surface.isVisible`；不可见才 `completion?()`，否则 `logger.error("...action suppressed")`。
  - `closeImmediatelyForCapture()` 同步移除监视器/观察者、`orderOut`、断言共享类型、校验离屏并释放；
    返回 `false` 时调用方放弃截图/录屏。
  - `present()` 在 `surface.present(at:)` 后校验 `surface.isVisible`，失败则立即关闭，不安装监视器。
- `FogMenuPanel`：`revealToken` 使 `present` 的延迟一帧显示失效；`dismiss` 开始时调用
  `cancelPendingReveal()`，`orderOut()` 再次作废，避免关闭淡出期间面板重新点亮。
- `CaptureViewModel`：`lazy var fogMenuController` 改为显式存储 + 计算属性，并新增
  `fogMenuControllerIfLoaded`；截图入口不会因此创建面板窗口。
- 截图/录屏入口调用点（全部为同步、在创建 Task 之前）：
  - `CaptureViewModel+Capture.swift:30` `captureArea()`
  - `CaptureViewModel+Capture.swift:311` `startWindowCapture(...)`（覆盖窗口截图与滚动截图入口）
  - `CaptureViewModel+Capture.swift:350` `captureFullscreen()`
  - `CaptureViewModel+Capture.swift:358` `captureFullscreenToClipboard()`
  - `CaptureViewModel+Recording.swift:218` `startRecording()`
- 编译（仓库根；未运行 `xcodegen generate`）。实际跑了 4 次，均为同一命令：
  1. 首次实现后：exit=0，`** BUILD SUCCEEDED **`。
  2. 为 `cancelPendingReveal` 补丁后：exit=0，但 preBuild SwiftLint 报 1 条
     `FogMenuController.swift:132:5: warning: Function Body Length Violation: ... currently spans 79 lines (function_body_length)`。
     修法：把模型/动效/语言解析抽成私有 `makeModel(...)`，`present()` 回到 75 行以内。
  3. 修复后：exit=0，`** BUILD SUCCEEDED **`；改动文件 `warning:` / `error:` 计数 0。
  4. 仅修正 `dismiss` 文档中的顺序描述后，对最终源码复跑：exit=0，`** BUILD SUCCEEDED **`，
     改动文件 `warning:` / `error:` 计数 0（`grep -c` 返回 1 是“无匹配”的 grep 语义，不是构建失败）。

```bash
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' build
```

  最终原始结尾：`** BUILD SUCCEEDED **`；`EXIT_CODE=0`。
  构建日志：`/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-p0-build-final.log`（仅本机临时目录）。

- 未完成 / 未验证：
  - `not-run: 真实全局快捷键行为（Carbon 是否消费）、真实截图/录屏首帧是否入镜、多屏/负坐标/接缝`；
  - `not-run: VoiceOver 播报、关闭失败路径的用户可见反馈（当前只有 error 日志）`；
  - `not-run: 单元/集成/渲染/控制器测试、lint、本地化脚本、GUI、基线/专项评测`（本轮明确禁止）；
  - `isVisible == false` 只证明面板已离屏，不证明 ScreenCaptureKit 一定取不到内容；
  - `toggle()` 在 `.closing` 期间仍是 no-op（不排队重开），留待 P1 决定语义。
- 回滚：`git checkout --` 上述 7 个 App 文件即可；本台账保留。

---

## P1 — 实施细节（2026-11-30 落版，动代码前写入）

**状态：** `done（代码 + 编译；真实鼠标手感与 VoiceOver 未实测）`。
**本切片目标：** 让“看着哪个”等于“点中哪个”，并让键盘与辅助功能在正确焦点上有确定语义。
不新增功能、不改默认快捷键、不改 P0 的关闭/互斥契约。

### 已核实的现状（observed，基于当前工作树源码）

1. `FogMenuView.swift:33-36` 用整块 `Color.clear` 的 `onTapGesture(perform: onDismiss)` 承接
   背景点击；`FogMenuItemView.swift:29-34` 用 `hitSize` 的 `Circle` 命中。而高亮来自
   `FogMenuLayout.highlightedIndex`（最近角度 + `deadZoneRadius` 60 + `outerActivationRadius` 178）。
   三者不一致：落在环带上但不在按钮圆内的点击会直接关闭菜单，而中心标签正显示该动作；
   按钮命中也不校验 `highlightedIndex`，可能执行与高亮不同的项。
2. `FogMenuController.swift:391-405`：任何未被识别的 `control`/`option`/`command` 组合先
   `dismiss`。Control+Option 是 VoiceOver 修饰键，VO 导航会在读到菜单前先把菜单关掉。
3. 同一处键盘监视器只判断 `phase == .open`，不判断焦点是否属于菜单。若另一个 SnapGlass
   窗口在 `didResignKey` 观察者（异步 `Task`）生效前取得焦点，按键会被菜单消费。
4. `FogMenuItemView.swift:37-39` 无条件 `.accessibilityHint("Press Return to run")`，
   不可用项也提示“运行”；`FogMenuView.swift:44` 只把“可用”项标成高亮，指向不可用项时
   该项保持 `unavailableOpacity`（0.24），是所有项里最暗的，缺少“正指向它”的视觉。
5. `toggle()` 在 `.closing` 期间调用 `dismiss(then: nil)`，因 `isDismissing` 提前返回，
   即 no-op，不会排队重开。本切片不引入重开队列，保持该语义并记录为风险。

### 设计（最小改动）

- **点击与高亮同源。** 在 `FogMenuView` 最上层加一个透明的指针层
  （`SpatialTapGesture` + `onContinuousHover`，均为 `.local` 坐标，`accessibilityHidden`），
  由它独占鼠标命中；删除背景 `onTapGesture`。点击时用 `model.slotIndex(at: point)`
  按实际坐标重新求槽位——与悬停同一个 `FogMenuLayout.highlightedIndex`——不读旧高亮。
- **取消与防误触。** 点击落在 `deadZoneRadius` 内、`outerActivationRadius` 外，或指针尚未
  完成 4pt 防误触时：只 `onDismiss()`，不执行。4pt 语义固定为“面板打开后移动 ≤4pt 不产生
  高亮、也不产生点击动作”，用于抵消面板被夹取到屏幕边缘时初始指针恰好压在图标上的情况。
- **按钮只服务辅助功能。** `FogMenuItemView` 仍是 `Button`，保留 VO 元素与 `AXPress`；
  鼠标点击被上层指针层截获，因此 VO+Space 不经过 4pt/armed 闸门，不会被鼠标条件误挡。
- **指向 ≠ 可执行。** 视图层区分 `isFocused`（指向/键盘选中）与 `item.isAvailable`：
  指向不可用项也画光晕（更淡）、`opacity` 取 `max(unavailableOpacity, dimOpacity)`，
  不做放大；中心标签显示原因；确认时仍只播报原因、不执行。
- **无障碍信息诚实。** 不可用项 `accessibilityValue` = 原因，`accessibilityHint` 为空；
  只有可用项提示“Press Return to run”。不新增字符串，四语言无需改动。
- **键盘只在正确焦点消费。** `handleKeyDown` 增加焦点守卫：若事件窗口或
  `NSApp.keyWindow` 明确指向另一个 SnapGlass 窗口则放行；非激活 App 下非激活面板可能
  报告无 key window，此时本地监视器收到的键仍属于本菜单，继续处理。Control+Option
  组合永不触发关闭，原样放行给 VoiceOver；Command、Control（不含 Option）、
  Option（不含 Control）保持原有“先关菜单”行为。Esc / 方向 / Tab / Shift+Tab /
  Return / 小键盘 Enter / Space / 1…8 的解码不变。
- **不改 P0。** 关闭 token、离屏校验、截图/录屏互斥、history 单次呈现、`FogMenuPanel`、
  `FogMenuSurface`、SharedKit、快捷键注册与默认值全部保持原样。

### 不变量（实现必须保持）

- 执行动作的索引只能由“点击坐标 + 当前 `armed` 状态”重新计算；`highlightedIndex` 只用于
  显示与键盘确认。
- 中心/范围外/未 armed 的点击只关闭菜单，不执行任何动作。
- 键盘事件只在菜单拥有焦点时被消费；Control+Option 不得导致关闭。
- VO 激活不经过鼠标 armed 条件；不可用项不得提示执行，也不得执行。
- 不改 `FogMenuView` 对外参数（`model` / `onSelect` / `onDismiss`），预览面板无需改动。

### 允许文件（超出即停，先在本文件记录范围变更）

- `App/SnapGlass/Sources/FogMenu/FogMenuView.swift`
- `App/SnapGlass/Sources/FogMenu/FogMenuItemView.swift`
- `App/SnapGlass/Sources/FogMenu/FogMenuModel.swift`
- `App/SnapGlass/Sources/FogMenu/FogMenuController.swift`
- 本台账

### 锁定接口

- `FogMenuModel` 新增 `slotIndex(at: CGPoint) -> Int?`；`highlight(at:armed:)` 复用该函数。
  `highlightedIndex` 语义保持“当前指向/键盘选中的槽位”，允许指向不可用项。
- `FogMenuItemView.isHighlighted` 改名为 `isFocused`，调用点同步；其余属性不变。
- 控制器、surface、panel 的既有签名不变。

### 实施步骤

1. `FogMenuModel`：抽出 `slotIndex(at:)`，`highlight(at:armed:)` 复用。
2. `FogMenuItemView`：`isFocused` + 不可用项焦点视觉 + 诚实的 value/hint。
3. `FogMenuView`：指针层（点击按坐标重算、4pt/中心/范围外语义）、移除背景 dismiss 手势。
4. `FogMenuController`：焦点守卫 + Control+Option 豁免；其余状态机不动。
5. 只跑一次最终 Debug build（修复时允许重跑），回填 Evidence。

### 失败处理

- 编辑前已把将被修改的 4 个文件复制到
  `/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-p1-backup/`。
- 构建失败先读原始错误并单点修复；连续 3 次失败即停止，用 `cp` 把备份复制回 4 个文件，
  恢复到 P1 前状态。**不使用 `git checkout`**（这些文件里含 P0 未提交改动，会被一起回滚）。
- 不用删代码/放宽 lint 的方式让构建变绿。

### 验证命令（唯一）

```bash
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' build
```

不跑单元/集成/专项/基线测试、不跑 lint/本地化脚本、不启动 App、不截图、不做 GUI/VoiceOver 实测。

### 回滚

`cp` 备份回上述 4 个文件；台账保留记录。不 `git reset`、不 `git clean`、不覆盖用户未提交内容。

### 本切片明确不做（留待后续，不冒充完成）

- `toggle()` 在 `.closing` 期间排队重开（当前保持 no-op）。
- 菜单栏入口与热键状态同步、`⌃⌥Space` 默认值冲突核查（不改用户快捷键/默认配置）。
- VoiceOver 实机播报顺序、真实鼠标手感、真实键盘焦点切换的人工验收。

---

## P1 实施回填与验证（2026-11-30）

### 实际改动（4 个 App 文件，未新增/删除文件）

1. `FogMenuModel.swift`
   - 新增 `slotIndex(at:) -> Int?`，内部只调用 `FogMenuLayout.highlightedIndex`
     （dead zone / outer radius / 最近角度仍由 SharedKit 的唯一实现决定）。
   - `highlight(at:armed:)` 改为复用 `slotIndex(at:)`，悬停与点击不再有两套几何。
2. `FogMenuView.swift`
   - 删除整块 `Color.clear.onTapGesture(perform: onDismiss)`。
   - 新增整块透明的 `pointerLayer`（`Color.clear` + `contentShape(Rectangle())` +
     `onContinuousHover(coordinateSpace: .local)` +
     `SpatialTapGesture(coordinateSpace: .local)` + `accessibilityHidden(true)`），
     作为 `.overlay` 盖在图标之上，独占鼠标命中。
   - `handleClick(at:)` 用 `isPointerArmed` 与 `model.slotIndex(at:)` 按**实际点击坐标**
     重新判定：未 armed / 中心 dead zone / 环外 → `onDismiss()`；否则 `onSelect(index)`。
   - 悬停仍先过 4pt arming，再 `model.highlight(at:armed:)`。
3. `FogMenuItemView.swift`
   - `isHighlighted` 改名 `isFocused`，语义为“指向/键盘选中”，不再要求 `isAvailable`。
   - 指向不可用项：光晕 `0.10`（可用项 `0.18`），不透明度取
     `max(unavailableOpacity, dimOpacity)`，饱和度 `0.45`，不放大。
   - 无障碍：`accessibilityValue` 仍为不可用原因；`accessibilityHint` 仅在可用时
     为 “Press Return to run”，不可用时为空（不承诺执行）。
4. `FogMenuController.swift`
   - `handleKeyDown` 增加焦点守卫：用 `event.window ?? NSApp.keyWindow` 与当前 surface
     比较，只有明确属于另一个窗口时才放行；后台 App 的非激活面板可能没有 key window，
     此时仍按本菜单处理。
   - 未识别组合键的关闭逻辑保留，但 `control + option`（VoiceOver 修饰键）豁免：
     不再先关菜单，事件原样放行。
   - `FogMenuKeyCommand` 未改：Esc(53) / 方向(123–126) / Tab(48, Shift 反向) /
     Return(36/76) / Space / 1…8 的解码与消费行为不变。

### 验证台账

| # | 检查 | 命令 / 方法 | 原始结果 | Exit | 状态 |
|---|---|---|---|---|---|
| 1 | 第一轮 Debug build（4 文件改完、键盘守卫细化前） | 下方 xcodebuild | `** BUILD SUCCEEDED **`，改动文件 warning/error 0 条 | 0 | ran/pass（已被 #2 取代） |
| 2 | 最终 Debug build（全部 P1 源码定稿） | 下方 xcodebuild | `** BUILD SUCCEEDED **`；`grep` 改动文件 `warning:`/`error:` 计数 0；SwiftLint 无 FogMenu 相关告警 | 0 | ran/pass |
| 3 | 真实鼠标点击/4pt 手感/边缘夹取 | — | 未启动 App | — | not-run: 本轮禁止 GUI |
| 4 | VoiceOver（Ctrl+Option 导航、不可用项播报、非激活窗口 VO 选择） | — | 未启动 App | — | not-run: 本轮禁止 GUI |
| 5 | 真实键盘焦点（另一个 SnapGlass 窗口抢焦点时按键归属） | — | 未启动 App | — | not-run: 本轮禁止 GUI |
| 6 | 单元/集成/渲染测试、lint 全量、本地化脚本、基线/专项评测 | — | — | — | not-run: 本轮明确禁止 |

```bash
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' build
```

最终日志（仅本机临时目录）：
`/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-p1-build-final.log`

### 未覆盖的用户可见文案

本切片没有新增用户可见字符串：不可用项复用了既有原因键，可用项的 hint 复用
“Press Return to run”。四个 `.lproj` 未改动。

### 未验证风险（不得当作已通过）

1. **鼠标命中**：指针层盖在 SwiftUI `Button` 之上、由它独占点击，是静态推理；
   未实机确认点击不会同时触发下层按钮。若出现双触发，需要把 item 的 `allowsHitTesting`
   或命中层级再收紧。
2. **4pt 语义**：打开后不移动指针直接点击只会关闭菜单；这是刻意行为，但是否符合手感
   需人工验收，尤其是面板被夹取到屏幕边缘时。
3. **键盘焦点守卫**：2026-11-30 复核已改为“`surface.isKeyWindow` 为必要条件 + 冲突否决”，
   两者都为 nil 时放行；非激活 App 下非激活面板是否报告 key 无法静态保证，需真机验收。
4. **Control+Option**：只豁免“同时含 control 与 option”的组合；单独 Control、单独
   Option、Command 组合仍会先关菜单。VoiceOver 若改过修饰键或使用快速导航，需实测。
5. **辅助功能**：不可用项的 value/hint 与 2026-11-30 复核新增的 disabled 状态、VO+Space
   是否绕过 armed 闸门、非激活窗口的可访问性焦点均未在 VoiceOver 下实测。
6. **P0 契约未变**：关闭 token、离屏校验、截图/录屏互斥、history 单次呈现未在本切片改动；
   P0 的真实不入镜/快捷键风险仍按 P0 章节保留。
7. **toggle 语义未变**：`.closing` 期间仍 no-op；菜单栏/热键状态同步未做。

### 回滚

备份目录：
`/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-p1-backup/`
（保存的是 P1 动工前、含 P0 改动的 4 个文件）。

```bash
cp <备份目录>/{FogMenuView,FogMenuItemView,FogMenuModel,FogMenuController}.swift \
  App/SnapGlass/Sources/FogMenu/
```

不 `git checkout`（会把 P0 的未提交改动一起回滚）、不 `git reset`、不 `git clean`。

---

## P1 复核修正 — 键盘焦点门禁与不可用项无障碍（2026-11-30 落版，动代码前写入）

**状态：** `done（代码 + 编译；真实非激活面板焦点与 VoiceOver 未实测）`。
**触发：** 最终复核指出 P1 的焦点门禁在 `event.window` 与 `NSApp.keyWindow` **同时为 nil** 时
仍会落入按键解码，等于“未确认也消费”，与 P1 不变量“键盘事件只在菜单拥有焦点时被消费”冲突。

### 已核实的现状（observed，基于当前工作树）

1. `FogMenuController.swift:451-461`：
   `if let targetWindow = event.window ?? NSApp.keyWindow, ...` —— 两者都为 nil 时条件不成立，
   继续往下解码并 `return true`，会吞掉本不属于菜单的 Esc / Tab / 数字 / 方向键。
2. `FogMenuSurface.swift:10-27` 只暴露可见性等状态，没有“是否 key window”的信息。
   `FogMenuPanel` 是 `NSPanel`，`canBecomeKey` 在 `model != nil` 时为 true
   （`FogMenuPanel.swift:53`），`present(at:)` 会调用 `makeKey()`（`FogMenuPanel.swift:78`）；
   但“非激活 App 下的非激活面板是否报告 `isKeyWindow == true`”无法只靠静态源码保证。
3. `FogMenuItemView.swift:35-47`：可用与不可用项都是普通可激活 `Button`；不可用项只用
   `accessibilityValue`（原因）+ 空 hint 表达，缺少平台的 disabled 状态语义，
   VoiceOver 仍会把它当作可执行按钮。

### 设计（最小、正向、可回滚）

- **焦点门禁改为正向判定。** 在内部协议 `FogMenuSurface` 增加
  `var isKeyWindow: Bool { get }`（`NSWindow` 原生已实现，`FogMenuPanel` 无需改）。
  `handleKeyDown` 先要求 `surface.isKeyWindow == true`；若 `event.window` 存在且不是该
  surface，则放行；若 `NSApp.keyWindow` 存在且不是该 surface，也放行。只有“面板自称 key
  且没有冲突证据”时才进入解码。`event.window` 与 `NSApp.keyWindow` 同时为 nil 时，
  不再默认消费——必须以 `isKeyWindow` 为准。
- **未确认时放行。** 若 AppKit 在后台非激活场景不报告 key，Esc/方向等将不生效，菜单仍可
  用鼠标关闭；这是“宁可放行、不误吞”的安全方向，记入人工验收风险，不宣称键盘/VO 可用。
- **保留 Control+Option 保护。** 未识别组合键的关闭逻辑与 `isVoiceOverChord` 豁免原样保留。
- **不可用项加平台 disabled 语义。** `FogMenuItemView` 增加 `.disabled(!item.isAvailable)`：
  VoiceOver 得到 disabled/dimmed 状态，`AXPress` 不再触发；原因仍由 `accessibilityValue`
  在聚焦时读出，hint 仍为空。控制器 `activate(index:)` 的 `isAvailable` 守卫保留，
  鼠标/键盘指向不可用项时的原因播报路径不变。
- **不碰其他阶段。** P0 `restoreAfterFailedClose` / `closeFailure` toast、P2 视觉、P3 测试、
  四语言文件、`CaptureViewModel` 全部保持当前工作树内容。

### 不变量（实现必须保持）

- 只有 `surface.isKeyWindow == true` 且事件/App key window 不指向别处时，菜单才消费按键。
- `event.window` 与 `NSApp.keyWindow` 都为 nil 且无法正向确认时：放行，不消费。
- Control+Option 永不触发关闭；其他应用与其他 SnapGlass 窗口的输入不受影响。
- 不可用项：可被读出原因、明确呈现不可用状态、绝不执行；可用项路径不变。
- 不 `git checkout`、不重写整个文件、不覆盖 P0/P2/P3 与用户未提交内容。

### 允许文件（超出即停）

- `App/SnapGlass/Sources/FogMenu/FogMenuController.swift`
- `App/SnapGlass/Sources/FogMenu/FogMenuSurface.swift`
- `App/SnapGlass/Sources/FogMenu/FogMenuItemView.swift`
- 本台账

### 锁定接口

- `FogMenuSurface` 只新增 `isKeyWindow` 只读要求；`FogMenuPanel` 依靠 `NSWindow` 既有实现。
- `handleKeyDown` 签名、`FogMenuKeyCommand` 解码、`activate(index:)`、表面/面板 API 不变。
- `FogMenuItemView` 对外参数不变，只在 body 链上增加 `.disabled`。

### 失败处理

- 动工前已备份 3 个源码文件到
  `/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-p1-focus-backup/`
  （含 P0/P1/P2 当前改动）。
- 连续 3 次构建失败即停止，用 `cp` 从该备份恢复这 3 个文件；不 `git checkout`
  （会连同其他阶段的未提交改动一起回滚）。

### 验证命令（唯一）

```bash
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' build
```

只跑改后必要 App Debug build；不跑测试、lint、本地化脚本、GUI、截图、VoiceOver 实测。

### 回滚

`cp` 备份回上述 3 个文件；台账保留。不 `git reset`、不 `git clean`。

### 复核订正 — 两个窗口引用都为空时不得默认放行（2026-11-30，短计划）

**已核实缺陷（observed）：** `FogMenuController.swift:449-458` 的
`surfaceIsKeyboardFocus(for:)` 在两个 `if let` 都不成立（`event.window == nil` 且
`NSApp.keyWindow == nil`）时直接落到 `return true`。这与该函数注释、上一轮报告和
任务要求（“两者都为 nil 必须返回 false”）不一致，是一个确定性逻辑缺陷。

**最小修正：**

- 保持 `surface.isKeyWindow == true` 为必要条件。
- 任何存在的引用只要不是当前 surface，立即返回 `false`。
- 至少有一个引用（`event.window` 或 `NSApp.keyWindow`）**正向等于**当前 surface，
  才返回 `true`；两者都为 nil 时返回 `false`。
- 同步函数注释，使“正向匹配 + 无冲突引用”与实际实现一致。

**不变量：** 不改 `handleKeyDown` 的解码、Control+Option 豁免、`activate(index:)`、
P0 `restoreAfterFailedClose`/`closeFailure`、P2/P3、四语言与用户偏好。

**允许文件：** `App/SnapGlass/Sources/FogMenu/FogMenuController.swift` + 本台账。

**失败处理 / 回滚：** 动工前已备份控制器到
`/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-p1-focus2-backup/`；
连续 3 次构建失败即停止并用 `cp` 恢复该文件，不 `git checkout`。

**验证（唯一）：** 本节验证命令中的同一条 App Debug `xcodebuild`；不跑测试/GUI/评测。

**结果（2026-11-30）：** 已按上述修正。当前语义：`isKeyWindow == false` → `false`；
存在任一不是当前 surface 的引用 → `false`；`event.window` 与 `NSApp.keyWindow`
**同时为 nil → `false`**；两者至少一个正向等于 surface 且无冲突 → `true`。
唯一一次 App Debug build：`EXIT_CODE=0`、`** BUILD SUCCEEDED **`；
`FogMenuController.swift` warning/error 计数 0。
日志：`/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-p1-focus2-build.log`。
未实机验证非激活面板的 key 状态与键盘归属，不宣称键盘/VoiceOver 已通过。

### Evidence

- 实际改动（3 个源码文件 + 本台账；未改 P0 `closeFailure`/`restoreAfterFailedClose`、
  P2 视觉、P3 测试、四语言、`CaptureViewModel`）：
  - `FogMenuSurface.swift:12-18`：内部协议新增只读 `isKeyWindow`；`NSWindow` 已实现，
    `FogMenuPanel` 未改。
  - `FogMenuController.swift:436-473`：
    - 新增 `surfaceIsKeyboardFocus(for:)`：`surface.isKeyWindow` 是必要条件；
      `event.window` 或 `NSApp.keyWindow` 只要存在且不是当前 surface 就否决；
      两者都为 nil 时返回 `false`，不再默认消费。
    - `handleKeyDown` 以 `guard phase == .open, surfaceIsKeyboardFocus(for: event)`
      开头；未识别组合键的关闭与 Control+Option 豁免原样保留。
  - `FogMenuItemView.swift:39-47`：`Button` 增加 `.disabled(!item.isAvailable)`；
    `accessibilityValue` 仍为原因、不可用时 hint 仍为空；既有 opacity/饱和度/高对比度
    视觉逻辑未动。控制器 `activate(index:)` 的 `isAvailable` 守卫未动。
- 编译（唯一一次，仓库根；未运行 `xcodegen generate`）：

```bash
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' build
```

  原始结尾：`** BUILD SUCCEEDED **`；`EXIT_CODE=0`；改动 3 文件 `warning:` / `error:`
  计数 0；SwiftLint 无 FogMenu 相关告警。
  日志：`/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-p1-focus-build.log`

- 未验证 / 无法静态保证（不得当作已通过）：
  1. 非激活 App 下 `NSPanel.isKeyWindow` 是否恒为 true 无法静态证明。若为 false，菜单将
     不消费任何键（安全方向：不误吞），Esc/方向/数字/Tab 会失效，鼠标关闭仍可用；
     需真机非激活场景验收。
  2. `.disabled` 的实际视觉结果（是否与既有 opacity 叠加变暗）与 VoiceOver 播报
     （是否读作 disabled/dimmed、是否仍读 value 原因、`AXPress` 是否被阻止）未实测。
  3. Control+Option 仍只做“不关闭”豁免；VO 导航、VO+Space、非激活窗口可访问性焦点未实测。
  4. 未运行测试/lint/本地化脚本/GUI；P0、P2、P3 的既有风险仍按各自章节保留。

---

## P2 — 实施细节（2026-11-30 落版，动代码前写入）

**状态：** `done（代码 + 编译；视觉结果待人工验收）`。
**本切片目标：** 在 P0/P1 契约不变的前提下，把「深雾」从发灰的暗块收敛为清晰、轻盈的径向雾感；
补齐「提高对比度」的明确降级；统一材质与 tint 的 fade 几何；修掉小屏字号/命中下限与长原因文本的
可读性边界。不新增功能、不改四语言、不动设置与快捷键。

### 已核实的现状（observed，基于当前工作树源码）

1. `FogMenuSurface.swift:46-58`：材质是 `NSVisualEffectView`、`blendingMode = .behindWindow`、
   `material = .hudWindow`、`state = .active`；用 `FogMenuMask.radialAlphaImage` 作径向 alpha mask。
2. `FogMenuSurface.swift:140-146`：mask 的淡出终点是 `radius = pixelSize / 2 * fadeEnd`，
   `startLocation = fadeStart / fadeEnd`——**几何按 fadeEnd 收缩**。
3. `FogMenuView.swift:85-105`：中心黑罩用 SwiftUI `RadialGradient`，`endRadius = panelDiameter / 2`、
   stop 用 `surfaceFadeStart` 原值——**没有按 fadeEnd 收缩**。`fadeEnd < 1` 时 mask 与 tint 的
   淡出位置不一致（当前标准值 `fadeEnd = 1.0`，所以线上尚未暴露）。
4. `FogMenuVisualStyle.swift:86-91`：`surfaceFadeStart 0.74`、`surfaceFadeEnd 1.0`、
   `centerTintOpacity 0.22`、`restOpacity 0.82`、`dimOpacity 0.34`、`unavailableOpacity 0.24`。
5. `FogMenuVisualStyle.swift:145-158`：小屏 `fitted` 只把整体 scale 下限压到 `0.72`，
   `labelFontSize` 会到 `9.36pt`、`hitSize` 到 `46pt`；没有独立下限。
6. `FogMenuView.swift:143-149`：不可用原因 `lineLimit(2)`，字号 `max(9, labelFontSize - 2)`，
   小屏长原因可能提前截断。
7. `FogMenuView.swift:122-129`：半透明档固定白色前景；实色档用 `labelColor`。
8. `FogMenuItemView.swift:78-99`：光晕透明度硬编码 `0.18 / 0.10`；图标透明度/饱和度由
   style token 决定，没有高对比分支。
9. `FogMenuController.swift:93-98`、`:233-237`：只解析 reduce motion / reduce transparency；
   **没有 increase contrast**。
10. `FogMenuLayout.swift:204-235` 与 `ScreenshotShelfDisplayFollowPolicy.swift:59-80`：
    夹取与选屏都用绝对屏幕坐标、逐轴 clamp，负坐标与多屏接缝在数学上一致（observed，静态阅读）。

### 决策（克制、可回滚）

1. **材质基线不动。** 继续用 `.hudWindow + .behindWindow`。`.thinMaterial` /
   `.underWindowBackground` 等候选**不落地**：本轮不能实机比对，写入风险清单，交人工验收决定。
2. **几何单源。** 新增内部 `FogMenuFadeGeometry`（App 目标内，非 public API），mask 与 tint
   共用同一组 `fadeStart / fadeEnd / endRadius / startLocation`；`fadeEnd < 1` 时两者同时收缩。
3. **黑罩克制减弱。** `centerTintOpacity` 从 `0.22` 降到 `0.18`；提高对比度时 `+0.12`（≈`0.30`）。
   实色降级档**不再叠加黑罩**：不透明表面本身已提供承托，避免 reduce transparency 下更发灰。
4. **图标层次。** `restOpacity 0.82 → 0.86`、`dimOpacity 0.34 → 0.38`、
   `unavailableOpacity 0.24 → 0.26`；指向项仍为 `1.0`，层次靠「亮/暗」而非「有无」。
5. **提高对比度降级（明确行为）。** 新增 `FogMenuResolvedEffects.isHighContrast`：
   - 中心黑罩加深（见 3）；
   - 图标不透明度提升：rest ≥ `0.96`、dim ≥ `0.62`、unavailable ≥ `0.45`；
   - 非指向项饱和度下限 `0.85`，不可用项 `0.5`；
   - 光晕更强更收（opacity `0.28`、blur `4`），指向项额外一圈细描边（焦点指示，不是底板）。
   不改变命中几何、不改动画时长。
6. **小屏边界。** `fitted` 缩放后加硬下限：`labelFontSize ≥ 11`、`iconPointSize ≥ 14`、
   `hitSize ≥ 44`；长原因 `lineLimit(2 → 3)`，不引入 `minimumScaleFactor`（不无限缩小文本）。
7. **深浅外观。** 半透明档保留白 icon + 黑罩（hudWindow 基线，未实测不换前景）；实色档继续
   `windowBackgroundColor + labelColor` 自适应。浅色外观的真实观感列入未验证点。
8. **动画不变。** open/close/hover 时长与 `highlightScale` 原样；scale 只影响绘制，不参与命中计算；
   减少动态仍走既有分支。

### 不变量（实现必须保持）

- P0：关闭 token、离屏校验、截图/录屏互斥、history 单次呈现、`FogMenuPanel` sharingType 逻辑不动。
- P1：鼠标点击只按坐标重算槽位、4pt arming、control+option 豁免、焦点守卫、不可用项不执行——全部不动。
- `FogMenuView` 对外参数（`model` / `onSelect` / `onDismiss`）不变；`FogMenuSurface` 协议不变。
- 不降低对比来换通透；不为透明去掉中心承托；不新增用户可见文本；四语言与设置不变。

### 允许文件（超出即停，先在本文件记录范围变更）

- `Packages/SharedKit/Sources/FogMenu/FogMenuVisualStyle.swift`
- `App/SnapGlass/Sources/FogMenu/FogMenuView.swift`
- `App/SnapGlass/Sources/FogMenu/FogMenuItemView.swift`
- `App/SnapGlass/Sources/FogMenu/FogMenuSurface.swift`（仅新增内部 fade 几何 helper 并复用）
- `App/SnapGlass/Sources/FogMenu/FogMenuController.swift`（仅注入 increase contrast）
- 本台账

明确不改：`FogMenuModel`、`FogMenuPanel`、`FogMenuKeyCommand`、`FogMenuPreviewPanel`
（`resolve` 新参数带默认值，预览无需改）、`FogMenuLayout`、`App.swift`、`MenuBar/*`、
`project.yml`、`.xcodeproj`、依赖、CI、权限、`*.lproj`。

### 锁定接口

- `FogMenuResolvedEffects` 新增 `isHighContrast: Bool`；`init` 同步新增参数。
- `FogMenuEffectPolicy.resolve(style:reduceMotion:reduceTransparency:increaseContrast:)`，
  `increaseContrast` 默认 `false`（预览与既有调用点无需改）。
- `FogMenuFadeGeometry` 为 App 内 `enum`，只服务 mask/view；不进入 SharedKit public API。
- `FogMenuController.init` 新增 `increaseContrast` 依赖，默认读
  `NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast`（macOS 10.10+，已核 SDK 头文件）。

### 实施步骤

1. 备份将被修改的 5 个源码文件。
2. `FogMenuVisualStyle`：token 调整、`fitted` 硬下限、`isHighContrast`、resolve 新参数。
3. `FogMenuSurface`：抽 `FogMenuFadeGeometry`，mask 改用它。
4. `FogMenuView`：tint 与 mask 同源、只作用于半透明档、高对比加深、原因 3 行。
5. `FogMenuItemView`：高对比透明度/饱和度/光晕/焦点圈。
6. `FogMenuController`：注入并传递 increase contrast。
7. 只跑一次必要 Debug build（修复允许重跑，最多 3 次），回填 Evidence。

### 失败处理

- 编辑前把 5 个源码文件复制到
  `/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-p2-backup/`。
- 构建失败先读原始错误单点修复；连续 3 次失败停止，用 `cp` 恢复这 5 个文件（保留 P0/P1 未提交改动），
  不用 `git checkout`、不 `git reset`、不 `git clean`。
- 不通过删代码/放宽 lint 让构建变绿。

### 验证命令（唯一）

```bash
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' build
```

不跑单元/集成/专项/基线测试、不跑 lint/本地化脚本、不启动 App、不截图、不做 GUI/对比度实测。

### 回滚

`cp` 备份回 5 个源码文件；台账保留记录。不覆盖用户未提交内容。

### 本切片明确不做 / 待人工验收

- 真实视觉观感（雾感是否轻盈、0.18 黑罩是否仍够白 icon 对比、浅色外观）——未启动 App。
- 其他材质候选（thin / underWindowBackground / 自定义）——未实测，不落地、不宣称更好。
- 高对比度在真实系统开关下的观感与焦点圈是否过重——未实测。
- 多屏负坐标/接缝/Retina 的真实呈现——只做静态一致性核对。
- 不新增 toast / 伴生窗口 / 大面积阴影；窗口命中、录屏排除、层级与生命周期保持 P0 现状。

---

## P2 实施回填与验证（2026-11-30）

**状态：** `done（代码 + 编译；视觉/辅助功能实机观感未验证）`。

### 实际改动（5 个源码文件，未新增/删除文件）

1. `Packages/SharedKit/Sources/FogMenu/FogMenuVisualStyle.swift`
   - token：`centerTintOpacity 0.22 → 0.18`、`restOpacity 0.82 → 0.86`、
     `dimOpacity 0.34 → 0.38`、`unavailableOpacity 0.24 → 0.26`。
   - `fitted(in:margin:)` 缩放后加硬下限（`:155`、`:165-170`）：`hitSize ≥ 44`、
     `iconPointSize ≥ 14`、`labelFontSize ≥ 11`；其余尺寸仍按 `0.72...1` 缩放。
   - `FogMenuResolvedEffects` 新增 `isHighContrast`（`:237`），`init` 同步新增参数（仓库内唯一
     调用点是 `resolve`，已用 `grep` 核对）。
   - `FogMenuEffectPolicy.resolve(..., increaseContrast: Bool = false)`（`:291`）：默认值使
     `FogMenuPreviewPanel` 无需改动；`settleDelay` 仍不受任何开关影响。

2. `App/SnapGlass/Sources/FogMenu/FogMenuSurface.swift`
   - 新增内部 `FogMenuFadeGeometry`（`:86`）：`resolved(fadeStart:fadeEnd:)`、
     `endRadius(diameter:fade:)`、`startLocation(fade:)`。
   - `FogMenuMask.render` 改用该 helper（`:185-187`），mask 的 alpha 渐变数值与之前等价
     （`pixelSize/2 * fadeEnd`、`fadeStart/fadeEnd`），只是不再有第二份公式。

3. `App/SnapGlass/Sources/FogMenu/FogMenuView.swift`
   - 黑罩只在半透明档绘制（`:78-83`）；实色降级档改为纯 `windowBackgroundColor` 圆，
     不再叠黑罩。
   - `centerTintOpacity`（`:95-99`）：半透明档取 style 值，高对比 `+0.12`（上限 0.45）；
     实色档为 0。
   - `wideFadeMask`（`:105`）改用 `FogMenuFadeGeometry`：`endRadius = diameter/2 * fadeEnd`、
     起点 location 为 `fadeStart/fadeEnd`，与材质 mask 几何一致；`fadeEnd < 1` 时不再错位。
   - 不可用原因：`lineLimit(2 → 3)`，字号下限 `max(9 → 10, labelFontSize - 2)`，
     高对比时文字不透明度 `0.85 → 1`。
   - 悬停/点击/4pt arming/键盘焦点逻辑未改。

4. `App/SnapGlass/Sources/FogMenu/FogMenuItemView.swift`
   - 光晕改为 token 化计算（`:90-102`）：普通档 opacity `0.18 / 0.10`、blur `10`、
     直径 `1.45×`；高对比档 `0.28 / 0.16`、blur `4`、`1.30×`（更亮更收）。
   - 高对比额外焦点圈（`:71-74`）：可用项 `0.65`、不可用项 `0.40`，`1.5pt` 描边，
     作为键盘/指向指示，不是底板；普通档不绘制。
   - `iconOpacity` / `iconSaturation`：高对比下限 `rest ≥ 0.96`、`dim ≥ 0.62`、
     `unavailable ≥ 0.45`（聚焦时仍不低于 dim），饱和度 `0.85`（有高亮时）/ 不可用 `0.5`。
   - `iconScale` 仍只对可用且聚焦项生效；动画与命中几何未改。

5. `App/SnapGlass/Sources/FogMenu/FogMenuController.swift`
   - 新增可注入 `increaseContrast`（`:53`、`:101-103`），默认读
     `NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast`（macOS 10.10+，已核 SDK
     `NSAccessibility.h` 头文件）；`makeModel` 传给 `resolve`（`:243`）。

6. 本台账。

未改：`FogMenuModel`、`FogMenuPanel`、`FogMenuKeyCommand`、`FogMenuPreviewPanel`、`FogMenuLayout`、
`App.swift`、`MenuBar/*`、`project.yml`、`.xcodeproj`、依赖、CI、权限、`*.lproj`。
**没有新增用户可见文案，四语言保持不变。**

### 验证台账

| # | 检查 | 命令 / 方法 | 原始结果 | Exit | 状态 |
|---|---|---|---|---|---|
| 1 | 首次 Debug build（P2 源码全部落地） | 下方 xcodebuild | `** BUILD SUCCEEDED **`；5 个改动文件 `warning:`/`error:` 0 条；日志含 5 个文件的 Swift 编译 | 0 | ran/pass |
| 2 | 终稿 Debug build（随后仅整理 `FogMenuItemView` 注释与一处三元表达式换行） | 同一命令 | `** BUILD SUCCEEDED **`；改动文件诊断 0 条 | 0 | ran/pass（最终源码） |
| 3 | 雾感/黑罩/浅色外观/图标层次的真实观感 | — | 未启动 App | — | not-run: 本轮禁止 GUI/截图 |
| 4 | 系统「提高对比度」开关下的实际渲染与焦点圈 | — | 未启动 App | — | not-run: 本轮禁止 GUI |
| 5 | 减少透明度 / 减少动态的真实切换 | — | 未改逻辑，未启动 App | — | not-run: 本轮禁止 GUI |
| 6 | 小屏字号/命中区域/长原因换行 | — | 仅静态核对 token 与 `lineLimit` | — | not-run: 无实机 |
| 7 | 负坐标/多屏接缝/Retina | — | 仅静态阅读 `FogMenuLayout.clampedOrigin`、`nearestDisplayIndex`、`effectiveVisibleFrame` | — | not-run: 无实机 |
| 8 | 单元/集成/渲染测试、lint、本地化脚本、基线/专项评测 | — | — | — | not-run: 本轮明确禁止 |

```bash
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' build
```

- 构建日志（仅本机临时目录）：
  `/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-p2-build.log`、
  `/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-p2-build-final.log`。
- 两次均为 `EXIT_CODE=0`；最终日志结尾 `** BUILD SUCCEEDED **`。
- 日志中仍有仓库既有的其他文件告警（`LibraryCore` unused import、`UpdaterManager` 近似协议方法、
  Sparkle 签名提示等），不属于本切片改动文件。

### 已知风险 / 未验证点（不得当作已通过）

1. **视觉结论未验证**：0.18 黑罩是否仍能让白 icon 在亮壁纸上清晰、径向雾感是否更轻盈，全部待人工
   验收；本轮没有截图，也没有启动 App。
2. **浅色外观**：半透明档仍是 hudWindow + 白 icon + 黑罩；hudWindow 在浅色外观下的实际明度未测，
   因此没有改用 `labelColor`（可能在某些壁纸下更差）。实色档继续用 `labelColor` 自适应。
3. **提高对比度**：新增分支只保证「更深的罩 + 更高的 icon 不透明度/饱和度 + 细焦点圈」；
   系统开关下的真实对比度、焦点圈是否过重，未实测。开关在菜单打开时只读取一次。
4. **材质候选**：未尝试 `thin` / `underWindowBackground` / 自定义材质；不宣称任何候选更好。
5. **小屏**：只加了下限（44 / 14 / 11）与 3 行原因；未在真实小屏或大字号辅助设置下验证是否与
   icon 环重叠。
6. **多屏/负坐标**：静态核对显示夹取与选屏都用绝对坐标，未发现需要修补的缺陷；真实接缝、负坐标
   与 Retina 呈现仍未验证。
7. **公开 API 变化**：`FogMenuResolvedEffects.init` 新增必填参数；仓库内唯一调用点是
   `FogMenuEffectPolicy.resolve`，不影响预览与设置。若未来有外部调用方，需要同步。
8. **P0/P1 契约未变**：关闭 token、离屏校验、截图/录屏互斥、鼠标按坐标重算、4pt arming、
   control+option 豁免、焦点守卫均未改动；相关真实行为仍按 P0/P1 的未验证项保留。

### 回滚

备份目录：
`/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-p2-backup/`
（保存的是 P2 动工前、含 P0/P1 改动的 5 个源码文件）。

```bash
cp <备份目录>/{FogMenuVisualStyle,FogMenuSurface,FogMenuView,FogMenuItemView,FogMenuController}.swift \
  <对应目录>
```

（`FogMenuVisualStyle.swift` 在 `Packages/SharedKit/Sources/FogMenu/`，其余在
`App/SnapGlass/Sources/FogMenu/`。）不 `git checkout`、不 `git reset`、不 `git clean`。

---

## P3 — 实施细节（2026-11-30 落版，动代码前写入）

**状态：** `done（测试代码 + 文档；测试未运行）`。实施回填见本节之后。
**本切片目标：** 不新增功能、不改产品源码，把 P0–P2 已经存在、且不依赖 GUI/用户偏好的功能契约
固化为可维护的回归测试**代码**：SharedKit 的几何（4–8 槽位、dead zone、边界、方向、夹取/负坐标）、
配置清洗与持久化（4–8、去重、补齐、默认/重置）、效果策略（降动态、降透明度、提高对比度、
settle 保留）与可用性/打开守卫。测试只编译，不运行。

**与旧占位的差异（范围变更，先记录）：** 本文件原先给 P3 预留的是「关闭失败 toast、诊断日志、
真实快捷键/截图/录屏验收矩阵」。本次任务明确要求 P3 只做回归测试代码与文档同步，且
**明确禁止运行测试与 GUI**，因此：
- 本切片**不新增用户可见文案**（四项 toast 文案与四语言同步不做），旧占位项继续 deferred；
- 本切片**不改产品源码**，也不改 `project.yml` / `.xcodeproj` / 依赖 / CI / 权限 / `*.lproj`；
- 测试运行、真实行为验收仍为 `not-run`，不得用「编译成功」替代。

### 已核实的现状（observed）

1. `Packages/SharedKit/Tests` 使用 Swift Testing（`import Testing`、`@Test`、`#expect`），
   无 XCTest；新用例沿用同一风格，测试 target 为 `SharedKitTests`（已在 `Package.swift` 中）。
2. SharedKit 内与深雾相关的纯逻辑：
   - `FogMenuLayout`（`angles` / `slots` / `highlightedIndex` / `nextIndex` /
     `directionIndex` / `clampedOrigin`）；
   - `FogMenuConfiguration` + `FogMenuPreferences`（清洗、加载、保存、重置）；
   - `FogMenuVisualStyle`（`fitted` / `validated`）、`FogMenuEffectPolicy.resolve`、
     `FogMenuResolvedEffects.isHighContrast`；
   - `FogMenuAvailabilityPolicy` / `FogMenuPresentationPolicy`。
3. App 侧 `FogMenuModel.slotIndex(at:)` 只是转调 `FogMenuLayout.highlightedIndex`；
   `FogMenuKeyCommand` / `FogMenuController` 属于 App target，现有测试 target
   （`WindowLifecycleStateTests` 等）没有包含 `App/SnapGlass/Sources/FogMenu`。
   把它们纳入需要改 `project.yml` 并重新生成工程——本切片不做，如实记为待补。

### 锁定接口（测试只读，不改签名）

- `FogMenuLayout.highlightedIndex` 的边界语义：`distance >= deadZoneRadius` 且
  `distance <= outerActivationRadius` 才可能命中；最近角度、无扇区边界。
- `FogMenuConfiguration.sanitized()`：`itemCount` 夹到 `4...8`；重复动作保留首次出现；
  缺失动作按 `allCases` 顺序补到 8 个；`visibleActions` 是 `order` 的前 `itemCount` 项。
- `FogMenuPreferences`：缺失键回退默认值；损坏/未知条目丢弃；`save` 先清洗；`reset` 清三键。
- `FogMenuVisualStyle.fitted`：小屏缩放下限 `0.72`，且 `hitSize ≥ 44`、`iconPointSize ≥ 14`、
  `labelFontSize ≥ 11`；时长/淡出比例/透明度不变；非法输入返回原值。
- `FogMenuEffectPolicy.resolve`：降动态把三个时长归零、`highlightScale = 1`；
  降透明度只关材质；提高对比度只置 `isHighContrast`；`settleDelay` 在任何开关下原样保留。
- `FogMenuAvailabilityPolicy`：不可用项保留槽位；截图类在 capture/scroll 时不可用；
  录屏类看 `canStartRecording`；剪贴板 OCR 与历史始终可开；截图架原因优先级
  `shelfDisabled > editorOpen > shelfUnavailable`。
- `FogMenuPresentationPolicy.canOpen`：`isEnabled == false`、正在截图/滚动截图、可见项不足 4 项时拒绝。

### 允许文件（超出即停，先在本文件记录范围变更）

- `Docs/superpowers/plans/2026-11-30-fog-quick-menu-optimization.md`（本台账）
- `Packages/SharedKit/Tests/FogMenuLayoutTests.swift`（新增）
- `Packages/SharedKit/Tests/FogMenuConfigurationTests.swift`（新增）
- `Packages/SharedKit/Tests/FogMenuAvailabilityTests.swift`（新增）
- `Packages/SharedKit/Tests/FogMenuVisualStyleTests.swift`（新增）
- `Docs/TESTING.md`、`Docs/ARCHITECTURE.md`（只改说明文字）
- `CHANGELOG.md`（`[Unreleased]` 追加测试与文档条目）

明确不改：所有产品源码（`App/`、`Packages/*/Sources`）、`Package.swift`、`project.yml`、
`.xcodeproj`、依赖、CI、权限、`*.lproj`、用户设置与数据。

### 实施步骤

1. 本台账落版 P3 范围与允许文件（本步骤）。
2. 新增 4 个 SharedKit 测试文件，覆盖上面「锁定接口」；全部使用既有 Swift Testing 风格，
   不读写 `.standard` 用户偏好（配置用例使用独立 `UserDefaults` suite 并在结束时清理）。
3. 同步 `Docs/TESTING.md`（把「未新增测试」改为「已新增、未运行」并列出缺口）、
   `Docs/ARCHITECTURE.md`（一句话指向测试与 App 侧缺口）、`CHANGELOG.md`。
4. 只构建测试，不运行：

```bash
swift build --build-tests --package-path Packages/SharedKit
```

不跑 `swift test`、`xcodebuild test`、`scripts/test.sh`、lint、本地化脚本、GUI、
基线/专项评测；不构建 App（本切片没有产品源码改动，除非构建暴露测试 target 问题才按需构建）。

### 失败处理

- 只编译测试。编译失败先读原始错误单点修复；连续 3 次失败停止，删除本切片新增的 4 个测试文件，
  把 3 个文档恢复为本切片之前的内容（用编辑反向还原），台账保留记录并标记 P3 blocked。
- 不使用 `git checkout` / `git reset` / `git clean`；不修改 P0–P2 已落地的源码与台账内容。
- 不通过删除断言/放宽用例让编译变绿。

### 回滚

- 删除本切片新增的 4 个 `Packages/SharedKit/Tests/FogMenu*Tests.swift`；
- 反向编辑 3 个文档；台账保留。
- P0–P2 的产品源码与已有台账内容不动。

### 本切片明确不做 / 未覆盖

- **不运行任何测试**；不宣称测试通过。
- App 侧 `FogMenuController` 关闭顺序、`FogMenuPanel` 呈现 token、`FogMenuModel` 槽位映射、
  `FogMenuKeyCommand` 解码、`CaptureViewModel` 历史单次呈现与截图/录屏互斥：现有 App 测试 target
  无法无副作用接入，记为待补；没有新增工程/CI 变动。
- 真实快捷键、真实截图/录屏「不入镜」、VoiceOver、材质/对比度/浅色外观、多屏/负坐标/接缝/Retina、
  小屏实机手感：继续 `not-run`，由人工验收。
- 关闭失败 toast、诊断日志、发布验收矩阵（旧 P3 占位）：deferred。

---


## P3 实施回填与验证（2026-11-30）

**状态：** `done（测试代码 + 文档；测试未运行）`。

### 实际改动（4 个新增测试文件 + 3 个文档 + 本台账；未改产品源码）

1. `Packages/SharedKit/Tests/FogMenuLayoutTests.swift`（新增）
   - 4–8 槽位：数量/索引/环半径/帧居中/槽位 0 在正上方/角度递增；
   - 每个槽位中心回投 `highlightedIndex` 必须命中自身；
   - 死区（含精确边界 `distance == deadZoneRadius`）、外半径（内/边界/外 ±0.5）、
     非法坐标与 `count == 0`；
   - 4/8 槽位方向精确映射，5–7 槽位只要求落在最近槽位且不超过半个步长；
   - 45° 中间点只落在最近两个槽位之一（无扇区边界）；
   - `nextIndex` 双向环绕与大 delta；`clampedOrigin` 的居中、四边夹取、面板大于屏、
     负坐标/接缝、非法输入。
2. `Packages/SharedKit/Tests/FogMenuConfigurationTests.swift`（新增）
   - `itemCount` 夹取到 4–8；重复动作保留首次、缺失按 `allCases` 补齐；空顺序修复；
     `visibleActions` 只取前缀；默认配置已规范化；动作目录 raw/localization key 唯一且含 history；
   - 独立 `UserDefaults` suite（结束时 `removePersistentDomain`）：缺失键不写入、往返、
     保存前清洗、损坏顺序/数量修复、`reset` 回默认。
3. `Packages/SharedKit/Tests/FogMenuVisualStyleTests.swift`（新增）
   - 产品 token 自洽（fade、透明度层次、外半径、settle > 0）；
   - `fitted`：宽屏不变；500×400 时缩放 + 标签 11pt 下限；200×200 时 0.72 下限与
     44/14/11 硬下限，时长/淡出/透明度不变；非法输入返回原值；
   - `validated`：透明度夹取、非有限回退、fade 窗口修复、外半径修复、scale 回退；
   - `resolve`：基线、降动态、降透明度、提高对比度、三者叠加时 settle 均保留。
4. `Packages/SharedKit/Tests/FogMenuAvailabilityTests.swift`（新增）
   - 空闲全可用；全阻塞下 8 项仍齐全且只有剪贴板 OCR/历史可用；
   - capture / scrollCapture 原因与优先级；录屏双动作；截图架三级原因优先级；
   - 不可用项保留槽位与顺序；打开守卫（禁用/截图/滚动截图）与清洗后的可见数量；
     原因本地化键唯一。
5. `Docs/TESTING.md`：把「未新增自动化测试」改为「已新增、仅编译未运行」，列出 4 个文件、
   App 侧待补与仍需人工验收项；更新「最后更新」为 2026-11-30。
6. `Docs/ARCHITECTURE.md`：深雾章节补一条测试落点与 App 侧缺口说明。
7. `CHANGELOG.md`：`[Unreleased] / Added` 记录回归测试代码，明确「只编译、未运行」。
8. 本台账。

**未改：** 所有 `App/` 与 `Packages/*/Sources` 产品源码、`Package.swift`、`project.yml`、
`.xcodeproj`、依赖、CI、权限、`*.lproj`、用户设置与数据。**没有新增用户可见文案，四语言未动。**

### 验证台账

| # | 检查 | 命令 / 方法 | 原始结果 | Exit | 状态 |
|---|---|---|---|---|---|
| 1 | 第 1 次测试 target 构建 | `swift build --build-tests --package-path Packages/SharedKit` | 6 处编译错误：`allSatisfy(\.isAvailable)` 宏展开要求 `try`；2 处 `CGFloat` 字面量 `.nan`/`.infinity` 歧义；1 处 `CGPoint` 表达式类型检查超时 | 1 | ran/fail（已修） |
| 2 | 第 2 次构建（拆分表达式、显式 `CGFloat.nan`、改闭包） | 同一命令 | `Build complete! (3.22s)`；`error:` 计数 0 | 0 | ran/pass |
| 3 | 第 3 次构建（修正可用性用例中「全阻塞仍应保留剪贴板/历史」的断言） | 同一命令 | `Build complete! (1.82s)`；`error:` 计数 0；编译了 4 个新测试文件与 `SharedKitPackageTests` | 0 | ran/pass（最终代码） |
| 4 | 运行单元/集成测试 | — | 明确禁止 | — | not-run |
| 5 | App Debug 构建 | — | 本切片无产品源码改动，未运行 | — | not-run: 无源码变化 |
| 6 | lint / swift-format / 本地化脚本 / `scripts/test.sh` | — | 明确禁止 | — | not-run |
| 7 | GUI、VoiceOver、材质/对比度/浅色外观、多屏/负坐标/接缝/Retina、小屏实机、真实快捷键与「不入镜」 | — | 未启动 App | — | not-run |

```bash
swift build --build-tests --package-path Packages/SharedKit
```

- 构建日志（仅本机临时目录）：
  - `/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-p3-build-tests.log`（失败）
  - `/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-p3-build-tests-2.log`
  - `/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-p3-build-tests-3.log`（最终）
- **编译成功只证明测试代码与 SharedKit 可构建，不代表用例会通过，也不代表功能已验证。**

### 未覆盖 / 待补（不得当作已通过）

1. **测试从未运行**：所有用例的正确性、是否存在逻辑/断言错误均未经执行验证；
   本轮没有 `swift test`、没有 `xcodebuild test`。
2. **App 侧无测试 target 接入**：`FogMenuController` 的关闭 token/离屏校验/失败不执行、
   `FogMenuPanel` 的 `revealToken`、`FogMenuModel.slotIndex`、`FogMenuKeyCommand` 解码、
   `CaptureViewModel.performFogMenuAction(.history)` 单次 `openWindow`、截图/录屏入口互斥，
   都没有自动化回归；接入需改 `project.yml` 并重新生成工程，本切片按约束未做。
3. **历史动作**只覆盖了 SharedKit 层（`.history` 在清洗后唯一且不会丢），
   App 层「只调用一次 `openWindow`」仍只有 P0 的静态证据。
4. **关闭契约**只有 P0 的静态证据；本轮没有控制器 fake，也没有运行任何状态机用例。
5. **真实行为**：快捷键（Carbon）、截图/录屏首帧是否入镜、VoiceOver、材质与对比度、
   浅色外观、多屏/接缝/Retina、小屏手感，全部 `not-run`，由用户人工验收。
6. **旧 P3 占位项**（关闭失败 toast、诊断日志、发布验收矩阵）仍 deferred；
   本切片没有新增四语言键。

### 回滚

```bash
rm Packages/SharedKit/Tests/FogMenu{Layout,Configuration,VisualStyle,Availability}Tests.swift
```

（或移到废纸篓）；再用编辑反向还原 `Docs/TESTING.md`、`Docs/ARCHITECTURE.md`、`CHANGELOG.md`
的对应段落。P0–P2 的未提交源码与本台账其余内容保持不动；不 `git reset`、不 `git clean`。

---

## P0 复核修正 — 关闭失败安全缺口（2026-11-30 落版，动代码前写入）

**触发：** 最终复核发现：`FogMenuController.dismiss` 与 `closeImmediatelyForCapture`
在 `confirmSurfaceIsOffScreen()` 返回 `false` 时仍然执行 `releaseSurface()`，把 `phase`
置为 `.closed` 并丢弃 `surface`。于是下一次截图入口的
`guard phase != .closed` 直接通过，可能仍在屏幕上的面板再也无人负责关闭与验证。

### 已核实的现状（observed）

- `dismiss`（`FogMenuController.swift:322-330`）：先记录 error，随后无条件
  `releaseSurface()`；completion 虽被跳过，但 phase 已 closed、surface 引用已丢失。
- `closeImmediatelyForCapture`（`:355-360`）：error 后同样无条件
  `releaseSurface()` 并返回 `false`；调用方虽然放弃本次截图，但下一次请求会因
  `phase == .closed` 而直接放行。
- `present()` 只允许 `phase == .closed` 时打开；失败后若 phase 仍是 `.open`，
  不会叠加第二个面板。

### 设计（最小、可重试、不重复 dispatch）

1. **失败不释放**：两条路径在离屏校验失败时都保留 `surface` / `model` 引用，
   不把 `phase` 置 `.closed`，并清除 `isDismissing`，使后续 `dismiss` /
   `closeImmediatelyForCapture` 能再次尝试。
2. **恢复可见与输入**：失败说明窗口仍被 AppKit 认为可见；若保持
   `model.isPresented == false`，会留下一个透明但仍接收点击的面板。因此把
   `isPresented` 恢复为 `true`，重新安装输入监视器与生命周期观察者，phase 恢复
   `.open`。菜单重新可见本身就是“没有关掉”的直接反馈。
3. **不重复 dispatch**：失败时原 completion 绝不执行；`didDispatch` 复位为
   `false` 是安全的，因为动作只在成功离屏后才执行，失败路径上从未执行过。
   旧异步关闭仍由 `closeSequence` 保证过期即返回。
4. **再次关闭重试**：`toggle()` / Esc / 点击空白再次调用 `dismiss`，重新走
   fade → `orderOut` → settle → 离屏校验；只有成功才 release 并恢复 `.closed`。
5. **用户可理解反馈**：复用现有 toast 基础设施（`CaptureViewModel.showToast`，
   已有去重），并同时发一次 VoiceOver 公告。新增一个四语言键，不写未本地化文字：
   `"The quick menu could not close. Try again."`（en / zh-Hans / ja / ko）。
   注意：toast 只在 SnapGlass 的 Preferences/History/Editor/Permission 窗口可见时
   真正显示；菜单恢复可见与 VoiceOver 公告是主要反馈，此限制写入未验证项。
6. **后续截图保护**：`closeImmediatelyForCapture` 的入口守卫改为
   `phase != .closed || surface != nil`，即使 phase 已 closed 但仍有 surface
   引用也会继续尝试关闭并验证，不会绕过。

### 锁定接口

- `FogMenuController.init` 新增内部参数：
  `closeFailure: @escaping @MainActor (String) -> Void = { _ in }`。
  仅由 `CaptureViewModel` 传入 toast；不新增 public API，不改
  `FogMenuActionDispatching`。
- 不新增控制器状态枚举值；失败态复用 `.open`，避免影响 P1/P2 已有的键盘/焦点逻辑。

### 允许文件（只改这些，超出即停）

- `App/SnapGlass/Sources/FogMenu/FogMenuController.swift`
- `App/SnapGlass/Sources/MenuBar/CaptureViewModel.swift`（只改控制器构造参数）
- `App/SnapGlass/Resources/{en,zh-Hans,ja,ko}.lproj/Localizable.strings`（各加 1 个键）
- 本台账文件

**不动：** P1/P2/P3 的其他源码、测试文件、`project.yml`、`.xcodeproj`、CI、依赖、权限、
`App.swift`、`MenuBarView.swift`、`SCKAdapter`、录屏排除注册表、用户偏好与数据。

### 实施步骤

1. 控制器加 `reportCloseFailure` 存储与 init 参数。
2. 抽 `restoreAfterFailedClose(log:)`：error 日志、`isDismissing = false`、
   `didDispatch = false`、phase 恢复 `.open`、`isPresented = true`、重装
   monitors/observers、公告 + toast；`surface == nil` 时只回到 `.closed`。
3. `dismiss` 失败分支改为调用它并 `return`，不执行原 completion、不 release。
4. `closeImmediatelyForCapture` 失败分支同样调用它并返回 `false`；入口守卫改为
   `phase != .closed || surface != nil`。
5. `CaptureViewModel` 构造控制器时传入 `closeFailure` → `showToast(type: .error)`。
6. 四个 `.lproj` 在 Quick Menu 段追加同一键与本地化文案。
7. 只跑一次最终 App Debug 编译。

### 验证命令（唯一）

```bash
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' build
```

不跑测试、不跑 lint/本地化脚本、不启动 App、不截图。

### 回滚

只反向编辑上述 7 个文件；不 `git reset`、不 `git clean`，不触碰 P1/P2/P3 未提交内容。

### Evidence

- 实际改动（本轮新增；未修改 P1/P2/P3 的其他文件与测试；对 `FogMenuController.swift` 的编辑保留其中已有的 P1 键盘逻辑）：
  - `App/SnapGlass/Sources/FogMenu/FogMenuController.swift`
  - `App/SnapGlass/Sources/MenuBar/CaptureViewModel.swift`（只加 `closeFailure` 构造参数）
  - `App/SnapGlass/Resources/{en,zh-Hans,ja,ko}.lproj/Localizable.strings`（各 1 个键）
  - 本台账
- `dismiss` 失败分支：`guard confirmSurfaceIsOffScreen() else { restoreAfterFailedClose(...); return }`；
  不再 `releaseSurface()`，不执行原 `completion`。
- `closeImmediatelyForCapture`：入口守卫改为 `phase != .closed || surface != nil`；失败时同样
  `restoreAfterFailedClose(...)` 并返回 `false`。
- `restoreAfterFailedClose(log:)`：
  - `isDismissing = false`、`didDispatch = false`；
  - `surface != nil` 时 `phase = .open`、`model.isPresented = true`、重装输入监视器与生命周期观察者；
  - `surface == nil` 时只回到 `.closed`（无窗口可跟踪）；
  - 发一次 VoiceOver 公告，并调用 `reportCloseFailure(localizedMessage)` → `CaptureViewModel.showToast(type: .error)`。
  - 原动作 completion 已在失败分支前被丢弃；动作从未执行，因此复位 `didDispatch` 不会造成重复 dispatch。
- 四语言键（键与占位符一致，无占位符）：
  `"The quick menu could not close. Try again."`，位于四份文件的 Quick Menu 段第 257 行。
- 编译（唯一一次，仓库根；未运行 `xcodegen generate`）：

```bash
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug \
  -destination 'platform=macOS' build
```

  原始结尾：`** BUILD SUCCEEDED **`；`EXIT_CODE=0`；
  改动文件（`FogMenuController.swift` / `CaptureViewModel.swift`）`warning:` / `error:` 计数为 0。
  构建日志：`/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/snapglass-p0-closefail-build.log`。

- `.strings` 文件语法检查（只读，不是 `check-localization.sh`）：
  `plutil -lint App/SnapGlass/Resources/{en,zh-Hans,ja,ko}.lproj/Localizable.strings` → 四份均 `OK`。

- 静态自查（不是运行验证）：
  - 失败后 `phase` 不再是 `.closed`（有 surface 时为 `.open`），下一次
    `closeImmediatelyForCapture` 不会走 `phase == .closed` 的提前返回；
  - 防御性入口守卫同时覆盖“phase 已 closed 但仍有 surface”的不一致状态；
  - 失败路径重装的 monitors/observers 在下次 `dismiss` 开始时先移除，重复失败不会累积；
  - `closeSequence` 仍使更早的异步关闭过期返回，旧 completion 不会补跑。

- 未验证 / 未运行（不得当作已通过）：
  - `not-run: 真实关闭失败场景`——没有在 GUI 中制造 `orderOut` 后仍 `isVisible` 的状态；
    AppKit 的 `isVisible` 仍只是窗口状态，不是屏幕抓取的视觉证据。
  - `not-run: toast 实际可见性`——`showToast` 只在 Preferences/History/Editor/Permission
    窗口可见时渲染；菜单恢复可见与 VoiceOver 公告是主要反馈，此项待人工验收。
  - `not-run: VoiceOver 公告`、真实快捷键、真实截图/录屏入镜、多屏/接缝。
  - `not-run: 单元/集成/渲染/控制器测试、lint、check-localization.sh、scripts/test.sh、GUI`。
- 回滚：只反向编辑上述 7 个文件；不 `git reset` / `git clean`，不触碰 P1/P2/P3 未提交内容。

---

## 文档收尾 — 总复核后的 CHANGELOG 更正（2026-11-30 落版，动文档前写入）

**状态：** `done（仅文档；未运行测试/构建/GUI）`。
**触发：** 总复核发现两处文档问题，本次只改文档，不动任何代码、测试与配置。

1. `CHANGELOG.md` 的 `[Unreleased]` 目前只有 P3 的测试条目，缺少本轮真正的产品变更
   （history 单次呈现、截图/录屏互斥与失败保护、命中一致性、焦点/无障碍、视觉降级），
   读者无法从中看出 1.10.0 之后实际改了什么。
2. `[1.10.0]` 段落写着“执行动作前面板先 `orderOut` 并重设 `sharingType = .none`，
   再沉降一帧后调用原入口，**因此不会进入 SnapGlass 自己的截图或录屏**”。
   这是绝对保证，但手上只有代码路径与 `isVisible` 静态证据，没有真实捕获样本；
   与本台账 P0「已知风险 2/3」明确冲突，必须改为“实现机制 + 仍待验证”。

### 总复核同时确认的边界（写文档时必须保留，不得写成完成）

- 控制器、面板、键盘解码、`CaptureViewModel` 历史分发与截图/录屏入口的自动化测试
  **没有接入现有测试 target，也从未运行**；SharedKit 的 4 个测试文件只编译过。
- App Debug 与 SharedKit 测试 target 的构建成功都只是**编译证据**，不是行为通过。
- 真实 VoiceOver 播报与焦点、背景材质/雾感/提高对比度/浅色外观、截图与录屏是否真的
  不入镜、多屏/负坐标/接缝/Retina、超小屏实机手感：全部**未验证**。
- 复核中提到但**未落地**的建议（例如呈现前保存屏幕 frame 快照用于事后核对、
  超小屏的额外 fallback 布局）不得写成已完成；本次也不实现。

### 允许文件（超出即停）

- `CHANGELOG.md`
- `Docs/superpowers/plans/2026-11-30-fog-quick-menu-optimization.md`（本台账）

明确不改：所有源码、测试、`Package.swift`、`project.yml`、`.xcodeproj`、`*.lproj`、
依赖、CI、权限、用户数据与设置；不提交、不推送。

### 步骤

1. 在本节落版收尾范围与边界（本步骤）。
2. `[Unreleased]` 保留既有测试条目，新增简洁的 `Changed` / `Fixed`，覆盖六类产品变更，
   每类只写“做了什么 + 证据到哪一层”，不写“已通过/已验证”。
3. 只改 `[1.10.0]` 中“因此不会进入……”这一句为实际机制与未验证声明，段落其余内容、
   其他版本段落、所有历史条目原样保留。
4. 只读检查：`git diff --check`（空白/冲突标记），并人工核对 diff 只含上述两文件。
5. 回填本节「结果与剩余项」。

### 验证命令（唯一）

```bash
git diff --check
```

不跑测试、不构建、不启动 App、不截图、不做 GUI/VoiceOver 实测、不做专项评测。

### 回滚

反向编辑 `CHANGELOG.md` 的两个段落；本台账保留记录。不 `git reset` / `git clean`。

### 结果与剩余项（2026-11-30 回填）

**状态：** `done（仅文档；未运行测试/构建/GUI）`。

**实际改动（只动 2 个文档）**

1. `CHANGELOG.md`
   - `[Unreleased]` 保留原有测试条目，新增：
     - `Changed`：命中收口（点击/悬停同源、死区/外半径/4pt 只关闭、不可用项可指向但不执行、44/14/11 硬下限、原因 3 行）；
       键盘与辅助功能（正向 key window 门禁、无法确认时放行、Control+Option 豁免、不可用项 disabled）；
       外观降级（fade 几何单源、黑罩 0.18、提高对比度分支、降透明度不叠黑罩、降动态保留沉降）。
     - `Fixed`：history 单次 `openWindow("history")`；截图/录屏入口先同步关闭并校验离屏、失败则放弃；
       关闭失败保留面板并可重试、给出错误提示与 VoiceOver 公告、动作不补执行。
     - 段末增加一句边界说明：以上仅为代码实现与编译层面记录，所有自动化测试未运行，真实快捷键/不入镜/
       关闭失败/VoiceOver/多屏仍待人工验收。
   - `[1.10.0]` 只改“因此不会进入……”一句：改为实际机制（先 `orderOut`、重设 `sharingType`、沉降至少一帧，
     截图/录屏入口先关闭并校验），并明确 `isVisible` 只说明窗口已离屏、真实首帧是否入镜仍需采集样本验证。
     段落其他内容与其他版本条目原样保留。
2. 本台账：本节（收尾计划 + 结果与剩余项）。

**没有改：** 任何源码、测试、`Package.swift`、`project.yml`、`.xcodeproj`、`*.lproj`、依赖、CI、权限、
用户设置与数据；没有提交/推送。

**验证台账**

| # | 检查 | 命令 / 方法 | 原始结果 | Exit | 状态 |
|---|---|---|---|---|---|
| 1 | 空白/冲突标记检查 | `git diff --check` | 无输出 | 0 | ran/pass |
| 2 | 改动范围人工核对 | `git status --short` / `git diff -- CHANGELOG.md` | 本次仅 `CHANGELOG.md` 变化（本台账为新文件）；其余 M/?? 均为 P0–P3 既有未提交内容 | — | observed |
| 3 | 运行单元/集成/控制器/截图路径测试 | — | 明确禁止 | — | not-run |
| 4 | 构建 App / SharedKit | — | 本次只改文档，未构建 | — | not-run: 无代码改动 |
| 5 | GUI、VoiceOver、截图/录屏入镜、多屏、材质/对比度/浅色外观、小屏实机 | — | 未启动 App | — | not-run |
| 6 | `check-localization.sh` / lint / `scripts/test.sh` | — | 明确禁止 | — | not-run |

**明确剩余项（不得写成完成或已通过）**

1. **自动化测试从未运行。** P3 的 4 个 SharedKit 测试文件只编译过；App Debug 构建、P0 关闭失败修正的
   构建、P1 焦点修正的构建也都只是编译证据。
2. **控制器与截图路径没有自动化回归。** `FogMenuController`（关闭 token/离屏校验/失败恢复与重试）、
   `FogMenuPanel`（`revealToken`）、`FogMenuModel.slotIndex`、`FogMenuKeyCommand` 解码、
   `CaptureViewModel.performFogMenuAction(.history)` 与截图/录屏入口的 `closeFogMenuForCapture`
   都未接入现有测试 target，也未运行；接入需改 `project.yml` 并重新生成工程，本轮不做。
3. **真实体验未验收：** 快捷键（Carbon）、真实截图/录屏首帧是否入镜、关闭失败的真实场景与 toast 可见性、
   VoiceOver 播报与焦点（含 `.disabled` 表现、Control+Option 导航、后台非激活面板）、
   背景材质/雾感/提高对比度/浅色外观、多屏/负坐标/接缝/Retina、超小屏实机手感，全部未知。
4. **复核建议但未落地：** 呈现前保存屏幕 frame 快照用于事后核对、超小屏的额外 fallback 布局等建议
   没有实现，也不在本轮范围；不得写成已完成。
5. **本地化：** P0 关闭失败新增的四语言键已存在，但 `check-localization.sh` 未运行；
   台账只记录过 `plutil -lint` 四份 `.strings` 为 `OK`（语法检查，不是本地化完整性验证）。
6. **结论边界：** 代码与文档到达“可编译 + 静态记录”层面；没有“全部体验通过”“测试通过”的结论。

**回滚：** 反向编辑 `CHANGELOG.md` 的 `[Unreleased]` 与 `[1.10.0]` 两处；本台账保留。不 `git reset` / `git clean`。
