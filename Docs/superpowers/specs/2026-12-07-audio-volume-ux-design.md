# 录音音量 UX 升级设计：动态电平表、过低引导、增益与防爆音

- 日期：2026-12-07
- 状态：已批准（2026-12-07）
- 增益入口：B（偏好设置滑杆 + 麦克风试音预览）
- 范围：仅音频录制（audio-only）HUD 与音频录制偏好；屏幕录制 HUD 不带电平表，不在本次范围
- 分支：`feat/audio-volume-ux`

## 1. 背景

用户反馈：音频录制时 HUD 上的音量条变化太小，无法判断音量是否合适，也没有增益与防爆音手段。

现状（已核实）：

- 电平表是 `App/SnapGlass/Sources/Recording/RecordingControlPanel+Audio.swift:87-99`：
  `30 × 3 pt` 胶囊，填充宽度 = 线性 RMS × 30 pt。语音 RMS 约 0.02–0.1，填充只有
  0.6–3 pt，所以“几乎不动”是线性映射的必然结果。
- 电平值来自 `AudioMixPump.rmsLevel`（`Packages/CaptureCore/Sources/Audio/AudioMixPump.swift:810-824`），
  单 tick 480 帧（10 ms），线性 0…1，无 dB、无平滑、无峰值、无保持。
  以 10 Hz 节流经 `AudioRecordingEngine` → `RecordingSessionPipeline` → `RecordingHUDPresentation`
  到达 HUD；UI 只有 0.08 s 的宽度动画。
- “太低”的唯一判断是连续 30 秒精确为 0 的静音警告
  （`RecordingSessionController+HUD.swift:277-303`，`level > 0`），任何非零底噪都会让它永不触发。
- 录制链路增益恒为 0 dB：`AudioMixPump.swift:721-727` 调 `AudioMixPolicy.mix(..., 0, 0, 0)`，
  已有的 8 ms 增益斜坡 + 瞬时 attack / 250 ms release 限幅器在生产路径上从未启用；
  `separateTracks` 路径（屏幕录制强制使用，音频录制也可选）完全不经过 `AudioMixPolicy`。
- 音频录制偏好已有来源、音轨布局、码率、输出目录、快捷键，没有输入增益、没有试音。

## 2. 目标 / 非目标

目标：

1. 表在正常说话时明显运动，同时仍能一眼判断“太小 / 合适 / 过热”。
2. 用颜色渐变 + 虚线阈值（建议节点）表达“太小”，不使用弹窗或打断式提示。
3. 麦克风输入增益可调，并保证增益后不削波（防爆音），两种音轨布局都生效。
4. 纯逻辑可单测；HUD 尺寸契约（44 pt 高、电平不参与布局签名）不破坏。

非目标：

- 不做自动增益（AGC）或自动降噪：会改写用户录音，且与“引导用户自己设置”冲突。
- 不改屏幕录制 HUD 的信息架构（后续可复用同一电平表模型）。
- 本次不改导出页的增益/削波（`RecordingCompositionExporter` 的硬切）——记录为后续项。
- 不新增麦克风设备选择器。

反目标：表看起来“满格”但实际过小；增益后出现数字削波；动态量程导致读数抖动或泵动。

## 3. 核心设计原则

**运动看相对，判断看绝对。**

- 条的位置由“近期上下限”动态归一化 → 说话时总有可见运动（需求 1）。
- 颜色与虚线由绝对 dBFS 决定 → 不会因为自动放大而把过小信号看成“满格”（需求 2）。

## 4. 电平表模型

新增纯类型 `AudioLevelMeter`（`Packages/CaptureCore/Sources/Audio/AudioLevelMeter.swift`），
输入 10 Hz 的每 tick 值，输出可直接绘制的 0…1 读数。

### 4.1 输入

- `rms: Float`：本 tick 的线性 RMS（0…1，增益后、限幅后）。
- `peak: Float`：本 tick 的线性峰值（0…1，限幅后）。
- `limiting: Bool`：限幅器本 tick 是否介入（防爆音指示）。
- `at time: TimeInterval`：会话已录秒数（用真实时间，不假设固定 100 ms）。

### 4.2 常量

| 常量 | 值 | 说明 |
|---|---|---|
| `quietThresholdDB` | −40 dBFS | 建议下限（虚线），按 RMS |
| `quietEnterSeconds` | 2.0 s | 低于阈值持续多久进入“太小” |
| `quietExitSeconds` | 0.4 s | 高出阈值 3 dB 持续多久退出（迟滞） |
| `windowSeconds` | 4.0 s | 近期上下限窗口 |
| `minSpanDB` | 24 dB | 显示量程最小跨度 |
| `belowThresholdRangeDB` | 8…18 dB | 虚线左侧固定可读区间 |
| `scaleSlewDBPerSecond` | 25 dB/s | 量程上下限平滑 |
| `levelFallDBPerSecond` | 30 dB/s | 电平下落平滑（上升即时） |
| `peakHoldSeconds` | 1.2 s | 峰值保持 |
| `peakDecayDBPerSecond` | 24 dB/s | 峰值保持后的回落 |
| `clipHoldSeconds` | 0.8 s | 限幅红点保持 |

### 4.3 算法

1. `dB = 20 * log10(max(rms, 1e-6))`，下限 −120 dB。
2. 4 秒窗口记录 RMS 最小/最大值与峰值最大值（按 `time` 淘汰）。
3. 动态量程：
   - `highTarget = max(windowPeakDB + 3, quietThresholdDB + 12)`，上限 +3 dB；
   - `lowTarget = max(T − 18, min(windowMinDB − 6, T − 12, (4T − highTarget) / 3))`，
     其中 `T = quietThresholdDB`；最后一项保证虚线位置不低于 25%；
   - `lowTarget` 的夹取范围是 `[T − 18, T − 8]`；
   - 由上式必得 `high − low ≥ 24 dB`，且虚线位置落在 25%–60%；
   - 上下限按 25 dB/s 向目标滑动，避免量程跳变。
4. 显示位置：`p(db) = clamp((db − low) / (high − low), 0, 1)`。
5. 电平在 dB 域平滑：上升即时，下降 ≤ 30 dB/s。
6. “太小”：平滑后电平 < −40 dBFS 持续 2 s 进入；> −37 dBFS 持续 0.4 s 退出。
7. 峰值保持：1.2 s 内取窗口峰值，之后按 24 dB/s 回落。
8. “过热”：窗口峰值 > −3 dBFS。
9. “限幅中”：最近 0.8 s 内 `limiting == true`。

初始状态（尚无样本）：`low = −52 dB`，`high = −28 dB`，虚线在 50%。

### 4.4 输出

```swift
public struct AudioLevelMeter: Sendable, Equatable {
    public struct Reading: Sendable, Equatable {
        public let level: Float        // 当前电平位置，0...1
        public let peak: Float         // 峰值保持位置，0...1
        public let rangeStart: Float   // 近期 RMS 下限位置，0...1
        public let rangeEnd: Float     // 近期 RMS 上限位置，0...1
        public let threshold: Float    // 建议节点（虚线）位置，0...1
        public let hot: Float          // −3 dBFS 过热区起点位置，0...1
        public let isTooQuiet: Bool
        public let isHot: Bool
        public let isLimiting: Bool
    }
    public init(...)
    public mutating func update(rms: Float, peak: Float, limiting: Bool, at time: TimeInterval) -> Reading
    public mutating func reset()
}
```

虚线的位置约束：`low ≤ threshold−8`、`high ≥ threshold+12`，因此虚线始终在
轨道 25%–60% 之间，太小/合适两个区间都清晰可读。

### 4.5 视觉

| 元素 | 画法 |
|---|---|
| 轨道 | 40 × 5 pt 胶囊，颜色 16% 不透明度（原 30 × 3） |
| 近期范围底纹 | `rangeStart…rangeEnd` 区间，颜色 26% 不透明度 |
| 当前电平 | 从 0 填充到 `level`；整条轨道铺绝对渐变，再按宽度裁剪 |
| 渐变 | 虚线左侧：warning→orange；虚线右侧：绿色/强调色；接近 0 dB：destructive |
| 建议节点 | 1 pt 竖向虚线于 `threshold`；平时 55% 不透明度，“太小”时 100% 并 1.2 s 呼吸 |
| 峰值 | 1 pt 竖线于 `peak`，保持 1.2 s 后回落 |
| 限幅 | 轨道右端 2.5 pt 红点，`isLimiting` 时亮起并保持 0.8 s |
| 太小状态 | 虚线与橙色渐变即提示，不新增文字；虚线 100% 不透明度并 1.2 s 呼吸 |

实现中虚线左侧为 warning→orange，`destructive` 只保留给接近 0 dB 的热区（红色不得表示“太小”），与已批准的 mockup 一致。

两条表（系统/麦克风）各自独立运行一个 `AudioLevelMeter`，保持现有颜色区分
（系统=强调色，麦克风=绿色）。单源模式下非活动的那条只画淡轨道，不画虚线、底纹、
峰值与红点，避免“未启用”被误读成“太小”。

表仍为装饰性，VoiceOver 通过 HUD 行的 `accessibilityValue` 获得
“麦克风电平偏低 / 正常 / 过高”描述；不新增可见文字，因此
`RecordingHUDLayoutSignature` 的宽度语义不变（仅 `mode` 与 `expanded` 已有）。

布局：表区从 9 pt 高变为 12 pt（5+2+5），44 pt 胶囊不变；
`RecordingControlPanel+MeasureView.swift` 的 `meterBar` 同步改为 40 × 5 并保持占位。
电平值仍不进入 `RecordingHUDLayoutSignature`，现有测量测试语义不变。

## 5. 增益与防爆音

### 5.1 偏好

- 新键 `recording_microphoneGainDB`，默认 `0.0`，范围 −12…+24 dB，步长 1。
- 位置：音频录制偏好「Source & Quality」卡片，码率选择器之后：
  `Microphone input gain  [−12 … +24 dB]  (+6 dB)`，下方 caption 说明“作用于新录音；
  电平表一直落在警示区时调高”。
- 校验：`RecordingAudioPreferenceStore.microphoneGainDB(in:)` 夹取并处理非有限值。
- 录音开始时读取，下一次录音生效（沿用现有 `Default for Next Recording` 模式）。

### 5.2 信号链

在 `AudioMixPump.sourceBlockLocked` 中，`popFramesLocked` 之后、`rmsLevel` 之前插入：

1. 角色增益（仅麦克风；8 ms 线性斜坡，固定值，每会话一次）；
2. 峰值限幅（新 `AudioPeakLimiter`，瞬时 attack / 250 ms release / ±1 硬夹）；
3. 再用限幅后的块计算 RMS 与峰值（表显示的就是写入文件的电平）；
4. 峰值前值 > 1 或限幅衰减 < 1 → `limiting = true` 随 tick 发布。

`AudioPeakLimiter` 从 `AudioMixPolicy` 的限幅数学中提取为独立纯类型，两处复用；
`AudioMixPolicy` 行为与既有测试不变。混合布局在逐角色增益/限幅后仍走原 `mix`（0 dB），
其 master limiter 继续兜底两路求和，因此 `.mixed` 与 `.separateTracks` 都不会削波。

实现语义（已拍板）：

- 表读数取**限幅后、通道映射后**的 RMS 与峰值，即写入文件的同一份样本；
  麦克风通常 1→1，映射不改变幅度。
- `rmsLevel` 现有的 0…1 clamp 保留：限幅后样本天然 ≤ 1，表不会丢信息；
  增益测试用 0.1 幅度验证 ×4，避免撞到边界。
- 每角色的增益/限幅状态存放在 `Pipeline` 内；设备或路由切换重建 pipeline 时重置，
  这与“每会话固定增益、首帧 8 ms 淡入”的语义一致。
- 下溢补的静音帧也推进增益斜坡；若首个 tick 无真实样本，淡入在静音上完成，
  恢复时直接满增益，无爆音风险（限幅仍在）。
- `limiting = true` 的条件：本 tick 限幅前峰值 > 1，或限幅增益尚未恢复到 1（release 期间）。

### 5.3 数据流

`AudioPumpTick` / `AudioRecordingEngine` / `RecordingProgress` / `RecordingHUDPresentation`
各增加：

- `systemPeak: Float`、`micPeak: Float`（默认 0）
- `systemLimiting: Bool`、`micLimiting: Bool`（默认 false）

`RecordingHUDPresentation` 改为携带两个 `AudioLevelMeter.Reading`（由控制器内的
两个模型按 `elapsedSeconds` 更新），视图不再自己做映射。

### 5.4 麦克风试音（入口 B）

目标：在偏好页边看表边调增益，形成“调好再录”的闭环。

- 位置：音频录制偏好新增「Microphone Check」卡片，放在 Source & Quality 之后。
  卡片包含：增益滑杆（−12…+24 dB，步长 1，右侧实时显示 `+6 dB`）、
  `Test Microphone` / `Stop Test` 按钮、复用 HUD 的 `AudioLevelMeterView`
  （约 220 × 8 pt）、一行状态文案。
- 权限：启动时检查并请求麦克风权限；拒绝时复用现有提示文案，并提供打开系统设置的入口。
- 采集：短生命周期 `AVAudioEngine` 输入 tap（4096 帧），在 tap 回调内计算 RMS 与峰值，
  节流 10 Hz 投递到主线程；不落盘、不创建录制会话。
- 增益预览：滑杆值实时乘到 RMS/峰值上，并用与录制相同的限幅阈值判断 `isLimiting`；
  预览表与正式录制的视觉完全一致。
- 生命周期：视图消失、切换偏好页、音频设备变更、10 秒自动停止；`deinit` 兜底停止；
  不在任何全局状态里留下运行中的引擎。
- 与录音互斥：有活动录音时禁用试音按钮并显示原因，录音结束自动恢复。
  复用现有录音活动状态（具体类型在实现时确认），不新增第二套状态。
- 稳定性：试音引擎独立于录制引擎；启动失败、无输入设备、格式非法都以本地化文案收尾，
  不崩溃、不留下运行中的引擎。
- 可测：纯逻辑 `MicrophoneTestLevelProcessor`（增益、峰值、限幅判定）单测；
  控制器状态机用假采样源单测；真实麦克风手感由人工验收。

## 6. 文件清单

新增：

- `Packages/CaptureCore/Sources/Audio/AudioLevelMeter.swift`
- `Packages/CaptureCore/Sources/Audio/AudioPeakLimiter.swift`
- `Packages/CaptureCore/Tests/CaptureCoreTests/AudioLevelMeterTests.swift`
- `Packages/CaptureCore/Tests/CaptureCoreTests/AudioPeakLimiterTests.swift`

修改：

- `Packages/CaptureCore/Sources/Audio/AudioMixPump.swift`（tick 字段、增益/限幅、峰值）
- `Packages/CaptureCore/Sources/Audio/AudioRecordingEngine.swift`（状态与进度转发）
- `Packages/CaptureCore/Sources/Recording/RecordingDomain.swift`（配置增益、进度字段）
- `Packages/CaptureCore/Sources/Recording/RecordingSessionPipeline.swift`（字段透传）
- `Packages/CaptureCore/Sources/Recording/RecordingAudioPipelineFactory.swift`（传入增益）
- `Packages/CaptureCore/Sources/Recording/AudioMixPolicy.swift`（限幅提取复用，行为不变）
- `Packages/SharedKit/Sources/PreferenceKeys.swift`（新键与默认值）
- `App/SnapGlass/Sources/MenuBar/CaptureViewModel+Recording.swift`（读取增益）
- `App/SnapGlass/Sources/Windows/AudioRecordingPreferencesView.swift`（增益滑杆）
- `App/SnapGlass/Sources/Recording/RecordingSessionController+HUD.swift`（两个模型 + 提示）
- `App/SnapGlass/Sources/Recording/RecordingHUDPresentation.swift`（读数与字段）
- `App/SnapGlass/Sources/Recording/RecordingControlPanel+Audio.swift`（新表与提示）
- `App/SnapGlass/Sources/Recording/RecordingControlPanel+MeasureView.swift`（占位同步）
- `App/SnapGlass/Resources/{en,zh-Hans,ja,ko}.lproj/Localizable.strings`（4 语言）
- 相关既有测试的默认值更新

## 7. 测试与验收

自动化：

- `swift test --package-path Packages/CaptureCore`：新增电平模型与限幅器测试，
  现有 `AudioMixPumpTests` / `AudioMixPolicyTests` 全绿。
- `./scripts/test.sh`：全量 Package + App 三个 scheme。
- 电平模型用例：dB 映射、动态量程最小跨度、虚线位置约束、太小迟滞、
  峰值保持与回落、限幅保持、静音/满幅边界、随机序列不产生 NaN。
- 增益用例：+12 dB 输入使 tick 电平约 ×4（或 +12 dB），且峰值 ≤ 1、`limiting` 为真。
- 测量用例：电平变化仍不改变布局签名；表几何变化后 44 pt 高不裁剪。

人工（用户验收）：

1. 正常说话 10 s：表明显运动，虚线在条中间偏左，颜色正常。
2. 小声说话：条停在虚线左侧，橙色渐变，虚线加亮并呼吸。
3. 增益 +18 dB 后大声说话：条进入右侧，无削波，红点短暂亮起。
4. 系统音频 + 麦克风：两条表独立运动，互不串扰。
5. VoiceOver 读出电平状态；减少动态效果时无呼吸/位移动画。

## 8. 待定：增益入口

- **A（推荐）**：仅偏好设置滑杆。改动最小，符合现有设置模式；缺点是“录音→看到过低→停下改设置→再录”一次往返。
- **B**：A + 偏好页“测试麦克风”实时电平（点击开始 5 秒试音），增益边看边调。闭环最好，但新增麦克风生命周期、权限提示与偏好页实时表。
- **C**：录音 HUD 内调节（右键菜单/展开）。HUD 44 pt 固定高度，交互空间差，不推荐。

批准时选定；设计默认按 A 落地，B 作为可选增量。

## 9. 风险

- 动态量程可能“泵动”：用 25 dB/s 限速、24 dB 最小跨度与峰值慢回落压制。
- 表与文件语义：表显示增益后、限幅后的电平，即写入文件的电平；文档与测试固定这一语义。
- 限幅器音质：瞬时 attack 可能产生轻微失真，但优先保证不削波；阈值只对超过 0 dBFS 的样本介入。
- 44 pt HUD 高度：表区 +3 pt，仍在胶囊内；测量视图同步，测量测试覆盖。
- 偏好只在下次录音生效，与现有“Default for Next Recording”一致，不新增实时重配复杂度。

## 10. 后续（不在本次）

- 导出页增益的限幅（当前 ±12 dB 后硬切）。
- 屏幕录制 HUD 复用同一电平表。
- 麦克风设备选择与系统级输入音量联动。
