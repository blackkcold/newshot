# 录音音量 UX Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把音频录制 HUD 的线性小条升级为“动态量程 + 绝对阈值 + 峰值/限幅反馈”的电平表，并加入麦克风输入增益、限幅防爆音与偏好页实时试音。

**Architecture:** 纯逻辑（dB 映射、动态量程、峰值保持、迟滞、限幅、试音增益）放进 `CaptureCore` 并可单测；采集链路在 `AudioMixPump` 的 per-role `Pipeline` 内做增益 + 限幅并把 peak/limiting 透传到 `RecordingProgress`；App 层用一个共享的 `AudioLevelMeterView` 同时渲染 HUD 与偏好页试音表。

**Tech Stack:** Swift 6（strict concurrency）、macOS 13 最低部署、SwiftUI/AppKit、AVAudioEngine、Swift Testing、XcodeGen。

**Spec:** `Docs/superpowers/specs/2026-12-07-audio-volume-ux-design.md`

## Global Constraints

- 最低 macOS 13：不得使用 macOS 14+ API（`phaseAnimator`、`@Observable` 等）而不加 `#available`。
- 所有 `public` API 必须有 `///` DocC 注释；跨模块依赖走 `protocol`。
- 视图内文案用 `LocalizedStringKey`/字面量；视图外（控制器、AppKit）用 `AppLocalization.string`；禁止 `NSLocalizedString` / `String(localized:)`。
- 新增文案必须同步 `App/SnapGlass/Resources/{en,zh-Hans,ja,ko}.lproj/Localizable.strings`；跑 `bash scripts/check-localization.sh`。
- 不手工编辑 `SnapGlass.xcodeproj`；新增 App 源文件后跑 `xcodegen generate`。
- 格式化 `xcrun swift-format`（配置 `.swift-format`，预算 0）；`swiftlint --strict`；行宽 120，函数体 75 行。
- HUD 高度固定 44 pt；电平值绝不进入 `RecordingHUDLayoutSignature`。
- `AudioMixPolicy` 的限幅行为必须与现有测试逐样本等价。
- **不提交**：用户未要求 commit；保留工作区改动供 review。

## Review Focus

1. **10 Hz 双节流导致 tick 间隔不均/延迟**：表必须用 `progress.elapsedSeconds` 驱动、对 dt 做夹取；测试覆盖 irregular/backwards time。
2. **设备/路由切换**：pump 重建 `Pipeline` 时增益/限幅状态重置；试音引擎遇 `AVAudioEngineConfigurationChange` 必须停止；测试或人工覆盖。
3. **+24 dB 大声输入**：`.mixed` 与 `.separateTracks` 都不得出现样本 > 1；per-role 限幅 release 跨 tick 保持，mixed master limiter 兜底；pump 测试覆盖。
4. **未活动/曾启用角色**：`separateTracks` 的 everEnabled 路径必须输出 peak 0 / limiting false，绝不泄漏上一 tick 的红色状态；pump 测试覆盖。
5. **本地化与布局同步**：4 语言键齐全；HUD live 与 measure 的 40×5/2 几何共用常量；44 pt 不裁剪；测量测试继续通过。

---

### Task 1: `AudioLevelMeter` 纯模型

**Files:**
- Create: `Packages/CaptureCore/Sources/Audio/AudioLevelMeter.swift`
- Test: `Packages/CaptureCore/Tests/CaptureCoreTests/AudioLevelMeterTests.swift`（`@testable import CaptureCore`）

**Interfaces:**
- Produces:

```swift
public struct AudioLevelMeter: Sendable, Equatable {
    public struct Reading: Sendable, Equatable {
        public let level: Float        // 0...1
        public let peak: Float         // 0...1
        public let rangeStart: Float   // 0...1
        public let rangeEnd: Float     // 0...1
        public let threshold: Float    // 0...1
        public let hot: Float          // 0...1
        public let isTooQuiet: Bool
        public let isHot: Bool
        public let isLimiting: Bool
        public static let empty: Reading
    }
    public init()
    public private(set) var reading: Reading
    public mutating func update(rms: Float, peak: Float, limiting: Bool, at time: TimeInterval) -> Reading
    public mutating func reset()
}
```

- 内部测试可见：`private(set) var scaleLowDB: Float`、`scaleHighDB: Float`（internal，供 `@testable` 断言）。

- [ ] **Step 1: 写失败测试**，覆盖：
  - `initialReadingIsCentered`：`.empty` 的 `threshold == 0.5`、`level == 0`、scale −52/−28。
  - `quietInputStaysLeftOfThresholdAndFlagsTooQuiet`：以 0.1 s 间隔喂 −55 dBFS RMS 3 s → `isTooQuiet == true`、`level < threshold`、`threshold ∈ 0.25...0.6`。
  - `normalSpeechMovementIsVisible`：依次喂 −50/−30/−45/−25 dBFS，每档 0.5 s → `max(level) − min(level) > 0.2`。
  - `thresholdStaysInReadableBand`：200 个随机 dB 值（−80...0），从第 10 tick 起 `threshold ∈ 0.25...0.6`。
  - `minimumScaleSpanIsTwentyFourDecibels`：从第 10 tick 起 `scaleHighDB − scaleLowDB >= 24 − 0.01`。
  - `loudPeakExpandsTheCeiling`：RMS −40、peak −3 持续 4 s 后 `scaleHighDB > −10`。
  - `tooQuietUsesHysteresis`：−50 dBFS 1.5 s 仍 false；到 2.1 s true；−38 dBFS 0.2 s 仍 true；再 0.5 s false。
  - `peakHoldHoldsThenDecays`：t=0 喂 peak −6，之后 1 s 内 peak −60；t=0.5 的 `peak` 仍高；t=3 已明显回落。
  - `limitingHoldLastsEightHundredMilliseconds`：t=0 limiting true，之后 false；t=0.5 仍 `isLimiting`，t=0.9 为 false。
  - `hotZoneTracksAbsoluteHeadroom`：高量程（+3）时 `hot` 约 0.89；低量程（−16）时 `hot == 1`。
  - `nonFiniteInputsStayFinite`：NaN/∞/负数 rms 不产生 NaN，所有读数 finite。
  - `resetRestoresEmpty`；`backwardsTimeDoesNotCrash`（t=5 后 t=1）。

- [ ] **Step 2: 跑测试确认失败**：`swift test --package-path Packages/CaptureCore --filter AudioLevelMeterTests`。
- [ ] **Step 3: 实现模型**，严格按 spec §4：
  - 常量：阈值 −40、进入 2 s / 退出 0.4 s / 迟滞 3 dB、窗口 4 s、最小跨度 24 dB、量程限速 25 dB/s、下落 30 dB/s、峰值保持 1.2 s / 回落 24 dB/s、限幅保持 0.8 s、初始 −52/−28。
  - dB：`20*log10(max(rms,1e-6))`，下限 −120；所有位置 clamp 0...1。
  - 窗口记录 `(time, rmsDB, peakDB)`；`time < lastTime - 0.5` 视为新会话，清窗口与保持状态；dt 夹取 `0...0.5`。
  - 目标：`high = max(windowPeak+3, T+12)` 上限 +3；`low = max(T−18, min(windowMin−6, T−12, (4T−high)/3))`。
  - 平滑：low/high 按 25 dB/s 向目标；之后 `high = max(high, T+12)`、`low = min(low, T−12)`、`low = max(low, T−18)`、`low = min(low, (4T−high)/3)`。
  - 电平：上升即时，下降 ≤30 dB/s；太小迟滞用平滑后电平；热 = 窗口峰值 > −3 dB；限幅保持 0.8 s。
  - 峰值：1.2 s 保持后按 24 dB/s 回落，且不低于当前 peak。
- [ ] **Step 4: 跑测试确认通过**：同一命令；再跑 `swift test --package-path Packages/CaptureCore --filter RecordingHUDLayoutTests` 确认无回归。
- [ ] **Step 5: 不提交**。

---

### Task 2: `AudioPeakLimiter` 提取 + `AudioMixPolicy` 复用

**Files:**
- Create: `Packages/CaptureCore/Sources/Audio/AudioPeakLimiter.swift`
- Modify: `Packages/CaptureCore/Sources/Audio/AudioMixPolicy.swift`（把 `limiterGain`/`limiterReleaseStep`/`updateLimiter` 换成该类型）
- Test: `Packages/CaptureCore/Tests/CaptureCoreTests/AudioPeakLimiterTests.swift`

**Interfaces:**
- Produces:

```swift
public struct AudioPeakLimiter: Sendable, Equatable {
    public init(sampleRate: Int, releaseSeconds: Double = 0.25)
    public private(set) var gain: Float
    public var isAttenuating: Bool
    public mutating func update(peak: Float) -> Float
    public static func clamp(_ value: Float) -> Float
}
```

- [ ] **Step 1: 写失败测试**：
  - `initialGainIsUnity`。
  - `overRangePeakAttacksInstantly`：peak 1.5 → gain ≈ 2/3，输出 < 1。
  - `releaseRecoversOverQuarterSecond`：48 kHz 下 0.25 s 后 gain 回到 1。
  - `attenuationPersistsAcrossChunks`：过载后下一块小信号仍被压低。
  - `nonFinitePeakIsIgnored`；`invalidSampleRateDoesNotDivideByZero`。
  - `clampBoundsToUnity`：±2 → ±1。
- [ ] **Step 2: 跑测试确认失败**：`swift test --package-path Packages/CaptureCore --filter AudioPeakLimiterTests`。
- [ ] **Step 3: 实现 limiter**：`releaseSeconds` 夹取 0.01...1，`sampleRate` 夹取 1...768000，step = 1/(release*sampleRate)；`peak = abs(peak)`，非有限视为 0；>1 时 `gain = min(gain, 1/peak)`，否则 `gain = min(1, gain+step)`；`clamp` 与现有 `AudioMixPolicy.clamped` 完全一致。
- [ ] **Step 4: 重构 `AudioMixPolicy`**：保留 `clipped` 的“每帧每通道限幅前 >1 计数”和原有乘法/夹取顺序；用 `limiter.update(peak:)` 替换 `updateLimiter`；不改任何公开签名。
- [ ] **Step 5: 跑测试**：`AudioPeakLimiterTests` + `AudioMixPolicyTests` 全绿。
- [ ] **Step 6: 不提交**。

---

### Task 3: 试音增益纯逻辑

**Files:**
- Create: `Packages/CaptureCore/Sources/Audio/MicrophoneTestLevelProcessor.swift`
- Test: `Packages/CaptureCore/Tests/CaptureCoreTests/MicrophoneTestLevelProcessorTests.swift`

**Interfaces:**
- Produces:

```swift
public struct MicrophoneTestLevelProcessor: Sendable {
    public struct Output: Sendable, Equatable {
        public let rms: Float
        public let peak: Float
        public let isLimiting: Bool
    }
    public init()
    public func process(rms: Float, peak: Float, gainDB: Float) -> Output
}
```

- [ ] **Step 1: 写失败测试**：
  - `zeroGainPassesThrough`。
  - `sixDecibelsDoublesAmplitude`：rms 0.1 → ≈0.199。
  - `twelveDecibelsQuadruples`：0.1 → ≈0.398。
  - `negativeGainAttenuates`：−12 dB → 0.05。
  - `peakOverUnityFlagsLimitingAndClamps`：0.6 +12 dB → peak 1、`isLimiting == true`。
  - `gainIsClampedToMinus24Plus24`：−100/100 dB 不越界。
  - `nonFiniteInputsBecomeZero`。
- [ ] **Step 2: 跑失败**：`swift test --package-path Packages/CaptureCore --filter MicrophoneTestLevelProcessorTests`。
- [ ] **Step 3: 实现**：`linear = pow(10, clamp(gainDB,-24,24)/20)`；rms/peak 乘后 clamp 0...1；`isLimiting = peak * linear > 1`；非有限输入归零。
- [ ] **Step 4: 跑通过**；不提交。

---

### Task 4: `AudioMixPump` 增益/限幅/峰值

**Files:**
- Modify: `Packages/CaptureCore/Sources/Audio/AudioMixPump.swift`
- Test: `Packages/CaptureCore/Tests/CaptureCoreTests/AudioMixPumpTests.swift`（扩展 `makePump` 可选 `microphoneGainDB`）

**Interfaces:**
- `AudioMixPump.init(..., microphoneGainDB: Float = 0)`；内部夹取 −24...24。
- `AudioPumpTick` 新增 `systemPeak: Float = 0`、`micPeak: Float = 0`、`systemLimiting: Bool = false`、`micLimiting: Bool = false`；peak 非有限归零并 clamp 0...1。
- `Pipeline` 新增：`var gainCurrent: Float = 1`、`let gainTarget: Float`、`let gainStep: Float`、`var limiter: AudioPeakLimiter`；`Pipeline(...)` 构造时 `.microphone` 用 `microphoneGainDB`，其余 0；`gainStep = (target−1)/384`。
- `SourceBlockResult` 新增 `peak: Float`、`limiting: Bool`。
- 内部 `InputLevel { level, peak, limiting }` 取代 `[RecordingTrackRole: Float]`。

- [ ] **Step 1: 写失败测试**（先扩 `makePump(layout:microphoneGainDB:)`）：
  - `microphoneGainRaisesSecondTickLevel`：0.1 幅度、+12 dB，写 960 帧，tick1 只验证有限，tick2 `micLevel ≈ 0.398`、`micPeak ≈ 0.398`、`micLimiting == false`（±0.01）。
  - `gainOverUnityEngagesLimiterAndReportsIt`：0.6 幅度、+12 dB，tick2 `micPeak == 1`、`micLimiting == true`，所有样本 `abs <= 1`。
  - `limiterReleasePersistsAcrossTicks`：+12 dB，tick1 1.5 幅度（过载），tick2 0.5 幅度；tick2 峰值 < 0.5（release 未恢复）。
  - `gainAppliesToMicrophoneOnly`：separateTracks，system 0.1、mic 0.1、+12 dB；tick2 system ≈0.1、mic ≈0.398。
  - `inactiveMicrophoneReportsZeroPeakAndNoLimiting`：先 active 双角色，再只 active system（everEnabled 仍含 mic）；separateTracks tick 中 mic block 存在但 `micPeak == 0`、`micLimiting == false`。
  - `mixedLayoutNeverExceedsUnity`：system 0.9、mic 0.9、+12 dB；mixed block 所有样本 `abs <= 1`，`micLimiting == true`。
  - `peaksAreFiniteAndClamped`：输入 ±∞/NaN 不产生非有限 tick 字段。
- [ ] **Step 2: 跑失败**：`swift test --package-path Packages/CaptureCore --filter AudioMixPumpTests`。
- [ ] **Step 3: 实现**：
  - `sourceBlockLocked` 在 `popFramesLocked` 后按帧：推进增益斜坡 → 乘增益 → 求该帧峰值 → `limiter.update(peak:)` → 乘限幅增益 → clamp；记录 `didLimit`（帧峰值 >1 或 `limiter.isAttenuating`）；把处理后的 channels 写回 pipeline 后 `pipelines[role] = pipeline`。
  - 用**限幅后、映射后**的 channels 计算 `level` 与 `peak`（`rmsLevel` + `peakLevel` 新 helper，均 sanitize）。
  - 早退/静音路径返回 `peak 0 / limiting false`；`makeMixedTickLocked` 与 `makeSeparateTickLocked` 都填 `InputLevel`；`makeTickLocked` 映射到 tick 的四个新字段，缺键用默认值。
  - `.mixed` 的 `policy.mix` 仍传 0/0/0 dB。
- [ ] **Step 4: 跑通过** + `AudioMixPolicyTests`；不提交。

---

### Task 5: 引擎/进度/管线/工厂透传

**Files:**
- Modify: `Packages/CaptureCore/Sources/Recording/RecordingDomain.swift`（`AudioRecordingConfiguration.microphoneGainDB: Float = 0`；`RecordingProgress` 四个新字段 + 默认值 + sanitize）
- Modify: `Packages/CaptureCore/Sources/Audio/AudioRecordingEngine.swift`（State 四字段；两处 reset；`appendTickLocked` 复制；`publishProgress` 传参）
- Modify: `Packages/CaptureCore/Sources/Recording/RecordingSessionPipeline.swift`（转发四字段）
- Modify: `Packages/CaptureCore/Sources/Recording/RecordingAudioPipelineFactory.swift`（`microphoneGainDB: configuration.microphoneGainDB`）
- Modify: `Packages/SharedKit/Sources/PreferenceKeys.swift`（`recordingMicrophoneGainDB = "recording_microphoneGainDB"`，默认 `0.0`；Task 7 复用）
- Modify: `App/SnapGlass/Sources/MenuBar/CaptureViewModel+Recording.swift`（`microphoneGainRange = -12.0...24.0`、`microphoneGainDB(in:)`、`audioConfiguration` 两处传入）
- Test: `Packages/CaptureCore/Tests/CaptureCoreTests/AudioRecordingEngineTests.swift`（扩展 `pump(layout:microphoneGainDB:)` 与配置 helper）

**Interfaces:**
- Consumes: Task 4 的 tick 字段；Task 2 的 limiter。
- Produces: `RecordingProgress.systemPeak/micPeak/systemLimiting/micLimiting`；`AudioRecordingConfiguration.microphoneGainDB`。

- [ ] **Step 1: 写失败测试**：`progressForwardsMicPeakAndLimiting`——gain +12、0.6 幅度源，驱动到第二个 tick 后 `stop()`，收集最终 `RecordingProgress`，断言 `micPeak > 0.9`、`micLimiting == true`、`systemPeak == 0`。若 final progress 的收集受双节流影响，改为订阅 `makeProgressStream()` 并在 stop 后取最后一条。
- [ ] **Step 2: 跑失败**：`swift test --package-path Packages/CaptureCore --filter AudioRecordingEngineTests`。
- [ ] **Step 3: 实现透传 + 两处 reset**（首次会话 410-411、后续会话 437-438；漏一处会让红色状态跨会话泄漏）。
- [ ] **Step 4: 跑通过** + `RecordingPipelineIntegrationTests` + `RecordingHUDLayoutTests`；不提交。

---

### Task 6: HUD 视觉、测量同步、控制器接线

**Files:**
- Create: `App/SnapGlass/Sources/Recording/AudioLevelMeterView.swift`
- Modify: `Packages/CaptureCore/Sources/RecordingHUDLayout.swift`（`audioMeterWidth=40`、`audioMeterHeight=5`、`audioMeterSpacing=2`，DocC）
- Modify: `App/SnapGlass/Sources/Recording/RecordingHUDPresentation.swift`（`systemMeter`/`micMeter` 默认 `.empty`；`resolvingAccessibility` 透传）
- Modify: `App/SnapGlass/Sources/Recording/RecordingSessionController.swift`（两个 `AudioLevelMeter` 存储属性）
- Modify: `App/SnapGlass/Sources/Recording/RecordingSessionController+Audio.swift`（reset 区重置两个模型）
- Modify: `App/SnapGlass/Sources/Recording/RecordingSessionController+HUD.swift`（每次 progress 更新两个模型；presentation 传 readings；accessibility 提示）
- Modify: `App/SnapGlass/Sources/Recording/RecordingControlPanel+Audio.swift`（用 `AudioLevelMeterView` 替换 `audioMeter`；提取子视图保证函数体 <75 行；accessibilityValue 追加电平提示）
- Modify: `App/SnapGlass/Sources/Recording/RecordingControlPanel+MeasureView.swift`（`meterBar` 用共享常量；spacing 2）
- Test: `Packages/CaptureCore/Tests/CaptureCoreTests/RecordingHUDLayoutTests.swift`（新增常量断言：40/5/2，表区 12 < 44）
- Test: `App/SnapGlass/Tests/RecordingHUDMeasurementTests.swift`（新增 `accessibilityResolutionPreservesMeterReadings`，构造非空 Reading，断言 `resolvingAccessibility` 后相等）

**Interfaces:**
- Consumes: `AudioLevelMeter.Reading`（Task 1）、`RecordingProgress` 新字段（Task 5）。
- Produces: `AudioLevelMeterView.init(reading:color:isActive:width:height:)`；`RecordingHUDPresentation.systemMeter/micMeter`。

- [ ] **Step 1: 写/改测试**：常量断言 + reading 透传断言；`signatureIgnoresLiveValues` 仍用默认 reading，必须继续通过。
- [ ] **Step 2: 跑失败/编译失败**：`swift test --package-path Packages/CaptureCore --filter RecordingHUDLayoutTests` 与 app 测试（`xcodebuild test ... -scheme WindowLifecycleStateTests`）预期失败。
- [ ] **Step 3: 实现 `AudioLevelMeterView`**：
  - 40×5（可传 width/height 给偏好页 220×8），轨道 16% primary、band 14%、整宽 absolute `LinearGradient`（threshold 左 yellow→orange，threshold 右基色，hot→red）按 `level` mask。
  - 1 pt 竖向虚线于 `threshold`；太小 `opacity 1` 并用 `repeatForever` 呼吸（`reduceMotion` 时关闭）；1.5 pt 峰值线；右端 4 pt 红点（`isLimiting`）；非活动只画淡轨道。
  - `.animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: reading)`。
- [ ] **Step 4: 接线 HUD**：控制器 reset/更新；presentation 传 readings；view 用共享常量；measure 同步；accessibilityValue 追加 `"Input level: low/normal/high/clipping"`（按 active mode 取最差状态）。
- [ ] **Step 5: 跑测试 + 构建**：CaptureCore + `WindowLifecycleStateTests`；`xcodegen generate`（若新增文件后）并 `xcodebuild build -scheme SnapGlass -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO`。
- [ ] **Step 6: 不提交**。

---

### Task 7: 增益偏好、麦克风试音、本地化

**Files:**
- Modify: `App/SnapGlass/Sources/MenuBar/CaptureViewModel+Recording.swift`（若 Task 5 未完成增益读取，在此补齐）
- Create: `App/SnapGlass/Sources/Windows/MicrophoneTestController.swift`
- Create: `App/SnapGlass/Sources/Windows/MicrophoneTestCard.swift`
- Modify: `App/SnapGlass/Sources/Recording/AudioRecordingPreferencesView.swift`（卡片加入 grid）
- Modify: `Packages/SharedKit/Sources/Permissions/PermissionService.swift`（`openMicrophoneSettings()`，URL `x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone`，DocC）
- Modify: `App/SnapGlass/Resources/{en,zh-Hans,ja,ko}.lproj/Localizable.strings`（新增下列键，四语言同顺序）：
  - HUD：`Input level: low`、`Input level: normal`、`Input level: high`、`Input level: clipping`
  - 试音卡片：`Microphone Check`、`Microphone input gain`、`Applied to new audio recordings. Raise it when the level meter stays in the warning zone.`、`Test Microphone`、`Stop Test`、`Listening…`、`Test finished.`、`The microphone is unavailable. Check your input device and try again.`、`The input device changed. Test stopped.`、`Microphone access is needed to test your microphone.`、`Stop the current recording to test the microphone.`、`Input is too low. Raise the gain or move closer.`、`Input is too high. Lower the gain.`、`Input level looks good.`、`Could not start the microphone test.`
  - 复用现有键：`Open System Settings`、`Microphone access is denied. Enable it in System Settings, or use system audio instead.`
- Modify: `App/SnapGlass/Resources/{en,zh-Hans,ja,ko}.lproj/InfoPlist.strings` + `App/SnapGlass/Sources/Info.plist`（麦克风用途说明加入“或测试麦克风”）
- Modify: `CHANGELOG.md`

**Interfaces:**
- Consumes: `AudioLevelMeter`、`AudioLevelMeterView`、`MicrophoneTestLevelProcessor`、`AVAudioEngineMicrophoneCaptureEngine`、`AVMicrophoneAuthorizer`、`MicrophonePermission.guidance`。
- Produces: `MicrophoneTestCard`（无参数 View，自带 `@AppStorage` 与 `@StateObject`）；`MicrophoneTestController.start()/stop(reason:)/toggle()/refreshPermission()/gainDB/reading/state/isRunning`。

- [ ] **Step 1: 写卡片/控制器**（先让编译通过再补行为也可，但保持小步）：
  - 控制器 `@MainActor final class ...: ObservableObject`；状态 `.idle/.requestingPermission/.running/.finished/.permissionDenied/.unavailable/.deviceChanged/.failed`；`start()` 用 `AVMicrophoneAuthorizer` 检查/请求，`engine.currentFormat` 校验，`installTap(format:)` 提取 RMS/peak，`Task { @MainActor in accept(...) }`，`start()` 失败即 stop 并置 `.failed`；`setConfigurationChangeHandler` 设备变更 → `stop(.deviceChanged)`；10 s 自动 stop；`stop` 移除 tap/stop engine/取消 task；`deinit` 只做 engine stop 兜底。
  - 卡片：`PreferencesCard` + header `"Microphone Check"`；增益滑杆（`-12...24`，step 1，右侧 `+N dB`）；测试按钮；`AudioLevelMeterView`（220×8）；固定高度状态行；录音中禁用 + 原因；`.onChange(of: viewModel.recordingStatus)` 停止试音；`.onReceive(NSApplication.didBecomeActiveNotification)` 刷新权限；`.onDisappear` 停止。
  - 状态文案：太低/合适/过高/试听中/结束/设备变更/不可用/权限拒绝。
- [ ] **Step 2: 偏好接入与增益读取**：`PreferenceKeys`/`PreferenceDefaults`；`RecordingAudioPreferenceStore` 的 range/clamp 已由 Task 5 完成则复用；卡片 `@AppStorage` 用同一 range；`audioConfiguration` 传增益。
- [ ] **Step 3: 本地化**：按 `en:866-884` 与 `en:820-846` 附近追加上述键（HUD 键跟音频 HUD 段，试音键跟音频偏好段），四语言同顺序、同占位符；zh-Hans 用自然产品中文，ja/ko 跟随现有语气。`bash scripts/check-localization.sh` 与 `bash scripts/test-library-cli.sh` 的 `l10n-check` 通过。
- [ ] **Step 4: 构建**：`xcodegen generate`；`xcodebuild build -scheme SnapGlass -configuration Debug ...`；权限文案改动后人工确认 TCC 提示（用户验收项）。
- [ ] **Step 5: 更新 CHANGELOG**；不提交。

---

### Task 8: 全量验证与独立复核

- [ ] **Step 1:** `swift test --package-path Packages/CaptureCore --no-parallel`（新增 + 既有全绿）。
- [ ] **Step 2:** `./scripts/test.sh`（全部 Package + App schemes + CLI l10n/bench/selftest + format 预算）。
- [ ] **Step 3:** `bash scripts/check-localization.sh`；`swiftlint lint --strict --config .swiftlint.yml`；`xcrun swift-format lint` 对改动文件。
- [ ] **Step 4:** `xcodegen generate` + `xcodebuild build -scheme SnapGlass -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO`。
- [ ] **Step 5:** 派 fresh reviewer subagent 读取 spec + `git diff`，按 Review Focus 5 条逐条检查；修复所有 P0/P1；必要时补测试；复跑受影响的测试。
- [ ] **Step 6:** 输出验收报告：改动清单、自动化证据、需用户人工验收的项（真实麦克风试音、TCC 提示、44 pt 视觉、减少动态效果、双源）、已知限制。

## Self-Review

- **Spec coverage:** 动态量程 / 阈值 / 增益 / 限幅 / 试音 / HUD / 本地化 / 测量 / 防泄漏 均有 task；导出页限幅明确不在范围。
- **Type consistency:** `AudioLevelMeter.Reading` 字段在 Task 1/6/7 一致；`MicrophoneTestLevelProcessor.Output` 在 3/7 一致；`AudioPumpTick` 四字段在 4/5 一致；`microphoneGainDB` 在 5/7 一致。
- **Review Focus tests:** 1 → Task 1 irregular time + Task 5 progress；2 → Task 4 route/inactive + Task 7 device-change manual；3 → Task 4 limiter/mixed；4 → Task 4 inactive everEnabled；5 → Task 6 constants + Task 7 l10n。
- **Proportion:** 计划只钉接口、常量、测试断言与文件边界；算法细节由 spec §4 提供。
