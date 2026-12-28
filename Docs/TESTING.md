# SnapGlass 测试指南

> 自动化测试是发版门槛；手动 GUI 检查是可选项，不是发版前置条件。

## 测试分层

| 层级 | 覆盖内容 | 命令 | 是否隔离运行实例 |
|---|---|---|---|
| Package 测试 | 图像、OCR、标注、历史、录制管线等纯逻辑 | `swift test --package-path Packages/<Name>` | 不需要 App |
| App Scheme 测试 | 编辑器状态、画布几何、离屏渲染、窗口生命周期、条码面板 | `xcodebuild test -project SnapGlass.xcodeproj -scheme <Scheme> -destination 'platform=macOS'` | 测试进程内，不触碰运行中的 App |
| 离屏画布渲染 | 真实 `EditableAnnotationCanvasNSView` 绘制、画布与导出对齐、透明棋盘格、描边 | `EditorInteractionTests/CanvasShareRenderTests` | 不启动 App、不需要屏幕/麦克风权限 |
| CLI 合同 | `snapglass-library` 的 scan/export/merge/delete/selftest/bench/l10n-check，JSON 契约与隔离根 | `bash scripts/test-library-cli.sh` | 不启动 App |
| Intelligence 无头回归 | 捕获 Dock/指针策略、快速标注、内联表格投影与复制、真实表格 OCR、摘取/核对板/标题/检索/媒体与本地授权状态 | `SnapGlassFlowCLI --group all --json`（`scripts/test.sh` 自动构建并运行） | 独立进程，只用合成数据 |
| 键盘命令矩阵 | `LibraryCommandRouter` 的按键映射与可用性；真实按键投递仍由人工验收 | `swift test --package-path Packages/LibraryCore --filter LibraryCommandRouterTests` | 不启动 App |
| 基准（nightly） | 1000 截图 / 200 录制会话 / 真实媒体合并、RSS 与预算闸门 | `snapglass-library bench --root <tmp> --assert --json` | 不启动 App、不触碰用户库 |
| Showcase 图片导出 | 真实 SwiftUI/AppKit 视图离屏托管：截图架、编辑器分享外观、录制 HUD、窗口美化 | `scripts/export-showcase.sh` | DEBUG 独立进程，不截图屏幕 |
| Agent 场景 | 真实录制/录屏/恢复/卡死路径，独立进程与独立数据根 | `scripts/agent-test.sh <scenario>` | `open -n` 第二实例，不触碰用户库 |

## 自动化边界（CUA）

- **默认拒绝**任何接管电脑的自动化：鼠标/键盘注入、操作其他 App、桌面截图、XCUITest、AppleScript/System Events、未经明确授权的 cua-driver。
- 允许：CLI、Shell 脚本、隔离根、单元/集成测试、测试进程内的离屏渲染（`ImageRenderer` / `NSHostingView`）。
- 项目测试永久禁止 GUI 自动化；真实屏幕/麦克风权限、外置盘、长录制、VoiceOver、母语语气、真实窗口材质/FPS 由用户人工验收。
- 详见 [AUTOMATION_POLICY.md](./AUTOMATION_POLICY.md)。

## 全量自动化

```bash
./scripts/test.sh
```

包含脚本列出的 Package 测试、四个 App scheme（`EditorInteractionTests`、`WindowLifecycleStateTests`、`BarcodePanelTests`、`MenuBarCoachPanelTests`）、`SnapGlassFlowCLI --group all`、资料库 CLI 合同与格式检查。`SnapGlassFlowCLI` 不再需要单独执行；下文的手动命令保留用于定向调试与 JSON 回执。

## Intelligence 无头回归

`SnapGlassFlowCLI` 是 `project.yml` 中独立的 macOS 工具目标，App 不编入 `Sources/FlowCLI`。它直接编译所测生产逻辑（含捕获界面布局/指针策略、快速标注几何、表格展示投影与列表复制载荷），不启动 NewShot，不依赖真实资料库、系统剪贴板（私有命名粘贴板回读）、录屏或付费模型。需要 Xcode、XcodeGen、项目锁定的 Swift 包缓存和本机 Vision OCR。以下命令从仓库根目录运行，`SPM_CACHE` 指向已经准备好的 `SourcePackages`（含 checkouts 和 artifacts）；缺缓存先停，不自动更新依赖。

```bash
set -euo pipefail
umask 077
: "${SPM_CACHE:?请指定已有的 SourcePackages 绝对路径}"
test -d "$SPM_CACHE/checkouts" && test -d "$SPM_CACHE/artifacts" || exit 1
mkdir -p .context
run="$(mktemp -d "$PWD/.context/flow.XXXXXXXX")"
mkdir "$run/home" "$run/tmp"
xcodegen generate
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlassFlowCLI \
  -configuration Debug -destination 'platform=macOS' -derivedDataPath "$run/dd" \
  -clonedSourcePackagesDirPath "$SPM_CACHE" -disableAutomaticPackageResolution \
  -skipPackageUpdates CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
bin="$run/dd/Build/Products/Debug/SnapGlassFlowCLI"
echo "回执：$run/flow.json"
env HOME="$run/home" CFFIXED_USER_HOME="$run/home" TMPDIR="$run/tmp/" \
  "$bin" --group all --json --temp-root "$run/tmp" > "$run/flow.json"
```

`--temp-root` 指向已存在的测试父目录。每次调用只使用自己创建的 `0700` UUID 子目录，默认结束时移除该子目录；`--keep-temp` 会留下合成材料及测试密钥，仅用于本机排错，勿分享。`--json` 将成功或失败的断言写入标准输出，查看 `summary` 与 `groups[].checks[]`；错误信息走标准错误。退出码 `0` 表示所选组通过，`1` 表示断言、夹具或运行失败，`2` 表示用法错误或请求帮助。不要只检查文件是否生成。

| `--group` | 检查范围 |
|---|---|
| `a` | 冻结裁切、选区票号与重试、动作栏布局、卡片 PNG/OCR、主体蒙版、多块摘取、遮挡失败阻断 |
| `b` | 最近确认框、撤销、容量预留与归还、缩略图回收、空闲与硬期限 |
| `c` | 合成表格 OCR、列模板和修订号、手动修正、单位换算、严格与宽松 TSV；表格自动化默认锁定、解锁、扫描中锁定取消与隔离假授权 provider |
| `d` | 标题证据、授权与范围、缓存失效、加密分片重读、任务让位与取消 |
| `e` | 48 kHz 时间映射、缺口、音轨角色、抽帧与语音采样计划、缺语音用途说明时拒绝 |
| `g` | 测试密钥权限、加密往返、错钥拒绝 |
| `h` | 截图快捷操作规则（含锁定表格元数据与免费 Copy Text、纯布尔表格存在性）、同意开关默认/独立/级联、直达核对板默认锁定与隔离授权路径 |
| `i` | 捕获 Dock 布局与指针策略、快速标注渲染与缩放、内联表格展示/复制载荷、锁定态免费复制文字、真实表格 OCR 精确矩阵（隔离授权 provider）、编辑器检查器规则与自动二维码识别 |
| `j` | 真实渲染表格截图（合并 4 行、多行文本、长 URL、空单元格、绿色选中框、底部截断）、有线网格结构引擎、核对板跨度/多行投影与复制载荷、默认锁定不扫描不导出、无框旧夹具回归、引擎偏好解析与锁定态偏好不写入 |

配套定向测试：`swift test --package-path Packages/<包> --filter <套件> --no-parallel --disable-automatic-resolution`，分别使用 `SharedKit/PreferenceKeysIntelligenceTests`、`HistoryCore/DerivedInvalidationDoorTests`、`CaptureCore/EvidenceLeaseTests`、`LibraryCore/PublishedSegmentAccessTests`。设置搜索用 `EditorInteractionTests` scheme 加 `-only-testing:EditorInteractionTests/PreferencesSearchTests`。该目标中的 `LiftWorkspaceTestDouble` 只满足截图架编译依赖，不作为摘取行为的通过证据。

**边界**：每组返回的是断言数，不是独立端到端用例数。`dropPassages()` 保留标题的测试不同于资料库的整库 `clear()`。合成图、临时密钥和假网关无法证明真实窗口离屏、目标 App 接受拖放、实景分割准确率、系统语音授权、播放器跳转、全库重建、商店交易或服务端结算。不要用真实用户数据或 `scripts/agent-test.sh` 替代本通道。

## 画布离屏渲染

`App/SnapGlass/EditorTests/CanvasShareRenderTests.swift` 直接创建真实的 `EditableAnnotationCanvasNSView`，通过 AppKit 的 display 路径渲染到 bitmap，并与 `MockupRenderer.render` 的导出结果对照：

- padding 区是模板背景色，内容区是图片；
- 透明背景在 padding 区显示棋盘格，而不是工作区深色；
- 描边画在内容边缘内侧；
- 画布与导出的 padding 颜色、内容位置一致。

这些测试不需要启动 App，也不会干扰用户正在运行的实例。

## Showcase 图片导出

`ShowcaseImageExporter` 是 DEBUG-only 的离屏导出器：真实托管 `ScreenshotShelfView`、`EditorView`、`RecordingControlPanelView` 与窗口美化管线，写出 README/官网用的 PNG。它不截图屏幕，不触碰运行中的 App，也不需要屏幕/麦克风权限。

```bash
# 构建 Debug 并导出到指定目录
./scripts/export-showcase.sh --build Docs/images/readme/exported
```

`SNAPGLASS_SHOWCASE=1` 放宽浮窗的 `sharingType`；`SNAPGLASS_SHOWCASE_OUT` 指定输出目录。Release 构建不包含这些代码。

## Agent 后台临时测试

Agent 通道用于需要真实进程/真实录制管线的场景。它通过 `open -n` 启动第二个实例，使用独立的录制根与输出目录，正常启动路径完全不进入该通道。正常启动路径启用了同 bundle ID 单实例守卫：已有同 bundle ID 的 App 运行时，新进程只激活已有实例并退出，不会终止已有进程；`AgentMode` 在守卫之前分流，因此 `open -n` 隔离通道与 TestLab（不同 bundle ID）不受影响。

```bash
# 场景文件见 scripts/agent-scenarios/
scripts/agent-test.sh scripts/agent-scenarios/audio-smoke.json --timeout 120
```

隔离与安全：

- `--agent-root <dir>`：录制根、会话索引、导出全部落在临时目录；
- `--agent-out <dir>`：`agent.pid`、`report.json`、失败取证；
- 不注册菜单栏、热键、登录项或 Sparkle；
- 不写用户 `UserDefaults`，不触碰 `~/Movies/SnapGlass`；
- 启动前比较测试构建与已安装应用（`/Applications/NewShot.app`，可用 `SNAPGLASS_AGENT_REFERENCE_APP` 指定其他路径）的 bundle id 与 designated requirement；不一致会拒绝运行，避免触发第二次 TCC 授权；
- 脚本在运行前后对用户录制目录、应用支持目录和 `defaults` 做快照，失败时输出差异。

常用场景：

| 场景 | 用途 |
|---|---|
| `audio-smoke.json` | 3 秒录音冒烟，HUD 首现、发布、产物可播 |
| `audio-10s.json` | 10 秒录音稳定性 |
| `screen-10s.json` | 真实屏幕录制 |
| `stall-main.json` | 注入 6s 主线程阻塞，验证仍能落盘；HUD 首现断言在 warmup 之后测量（<300ms） |
| `recover-orphan.json` | 收编中断录制并导出 |

`report.json` 的 `mainThread.maxStallMs` 由独立探针测量：探针在自带队列上用 `DispatchSourceTimer`
持续向主队列投递带时间戳的空操作，主线程被阻塞时该操作无法执行，其排队时长即为卡顿；
探针不读 UI 状态、不在主线程做计算，也不依赖主线程推进来投递下一次。`probeSamples` 是成功回收的
采样数，健康时约每 50ms 一个。

Agent 场景依赖真实屏幕/音频权限与已安装 App 的签名身份，因此**不放进** `scripts/test.sh`，在录制相关改动或发版前按需运行。失败时保留 `.build/agent-runs/<timestamp>/`，其中包含 `report.json`、`sample`、`spindump`、signpost 与用户目录差异。

## 菜单栏约束（远程 scene）

`MenuBarStatusLabel`（标签）与 `MenuBarView`（菜单内容）由 ControlCenter 的远程 scene 渲染，不是 App 自己的窗口。**标签必须保持静态**：禁止 `TimelineView`、定时器，禁止在录制开始时改变状态项宽度。实时计时器会让主线程卡在远程 scene 的 fence 上（2026-11-24 的 1.7.1 首秒卡死即此）。动态内容（录制时长等）放在菜单弹层里，打开菜单时按当前时间格式化。

`AgentMode` 不构造 SwiftUI scene（无 `MenuBarExtra`、无状态栏远程 scene），因此 agent 场景**覆盖不到**这条路径；涉及菜单栏的改版必须做一次真实入口冒烟。

## 卡死取证协议（beachball / 主线程冻结）

复现彩色转圈时**先不要强退**，按顺序取证，再终止进程：

```bash
# 1. 采样（5 秒，足以看出主线程栈）
sample SnapGlass 5 -file /tmp/snapglass-hang-$(date +%H%M%S).txt

# 2. 同窗口日志：把 --start / --end 换成卡死前 30 秒与卡死后 30 秒
log show --start '2026-11-24 14:40:55' --end '2026-11-24 14:42:00' \
  --predicate 'process == "SnapGlass" OR process == "ControlCenter"' \
  --info --debug > /tmp/snapglass-hang-window.log

# 3. 进程与会话现场（之后才强退）
ps -o pid,stat,%cpu,etime -p $(pgrep -x SnapGlass)
ls -l ~/Movies/SnapGlass/Recordings/.SnapGlassSessions/
```

| 栈顶特征 | 结论 |
|---|---|
| `NSHostingView.layout` / SwiftUI / `CA::Transaction::commit` / `_NSWindowTransformAnimation` | HUD 渲染或合成 |
| `NSHostingController.sizeThatFits` | HUD 测量 |
| `NSSceneFenceAction` / FrontBoard / `_waitForSceneUpdate` / `__waitForFence` | ControlCenter 远程 scene fence |
| `xpc_connection_send_message_with_reply_sync` / `mach_msg` 同步等待 | 同步 XPC 或框架调用 |
| `NSLock` / `os_unfair_lock` / `DispatchSemaphore`（非主线程持有） | 锁反转 |
| `mach_msg2_trap` 且上层是 `NSApplication` run loop | 只是空闲，需重抓并同时 spindump |

录制中主线程冻结超过 10 秒时，结算 supervisor 会自行停止并保存（见 `RecordingReadiness.recordingLivenessDeadline`）；因此取证时如果界面恢复，录制可能已经按“界面停止响应”文案结束，这是预期行为，不是二次故障。

## 发版门槛

1. `./scripts/test.sh` 全绿；
2. `./scripts/build.sh --sign` 成功（或由 release 流程完成）；
3. 如本次改动涉及录制/权限/**菜单栏**，额外跑相关 agent 场景，并做一次真实菜单栏冒烟：从 `MenuBarExtra` 开始一次录音，确认 1 秒内进入录音态、菜单栏与 HUD 均无卡死；
4. 本地化校验 `./scripts/check-localization.sh` 通过。

手动 GUI 检查（真实视觉、VoiceOver、透明 JPEG 导出、6K 缩放清晰度）保留为可选项：建议在发版后或用户验收时执行，不作为自动化发版的阻塞条件。

## 新增测试的落点

- 纯逻辑/算法：对应 `Packages/<Name>/Tests`；
- 编辑器状态/几何：`App/SnapGlass/EditorTests`；
- 真实 AppKit 绘制：`App/SnapGlass/EditorTests` 的离屏渲染用例；
- 真实录制路径/权限/主线程：新增 `scripts/agent-scenarios/*.json`，必要时扩展 `AgentScenario` 与 `AgentRunner`。

深雾快捷菜单的纯逻辑回归测试位于 `Packages/SharedKit/Tests/FogMenu*Tests.swift`（Swift Testing）：`FogMenuLayoutTests`（4–8 槽位、死区/外半径边界、方向与最近角度、换向、夹取/负坐标/接缝/非法输入）、`FogMenuConfigurationTests`（4–8 夹取、去重补齐、默认/损坏存储/重置、保存往返、尺寸预设往返/损坏回退、模糊半径默认/夹取/非有限值、Reset 保留模糊同意键）、`FogMenuVisualStyleTests`（小屏硬下限、`validated` 修复、三档尺寸缩放后的命中/标签不变量、`scaled(by:)` 非法输入、降动态/降透明度/提高对比度与 settle 保留）、`FogMenuAvailabilityTests`（逐动作规则、原因优先级、保留槽位、打开守卫）。当前 SharedKit 全量 168 个用例、其中 FogMenu 60 个已运行通过；App 侧仍无覆盖 `FogMenuController` / `FogMenuPanel` / 设置卡的测试 target，真实快捷键、截图/录屏“不入镜”、VoiceOver、材质/对比度/浅色外观、多屏/负坐标/接缝/Retina 与小屏实机手感仍由用户人工验收。

快捷菜单的实时背景模糊与材质回退没有自动化测试：私有层树只能在已上屏的窗口里探测。本轮用隔离 spike 在 macOS 26.4.1 上验证了 `Backdrop` + `gaussianBlur`、`inputRadius` 读回 10/30/50、tint 均值差 <2%、移动背景两帧有差异；产品内仍由 `onCapability` 回退。默认关闭的同意键、关闭时随面板释放、降透明度不建模糊层都做了静态核对。该功能不再需要屏幕录制权限，因此“授权/拒绝/撤销”路径已不适用；实时模糊的真实观感、菜单自身是否入镜（录制排除仍由 `sharingType` 负责）、多显示器切换与两种回退材质在浅色/深色/彩色壁纸下的表现仍由用户人工验收。

最后更新：2026-12-14
