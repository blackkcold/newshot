# SnapGlass Security Policy

> 安全策略与边界核查

---

## 安全边界

### 权限管理

| 边界 | 状态 | 说明 |
|------|------|------|
| 屏幕录制权限 | ✅ 已设计 | 权限状态机 + 降级 UI + 系统设置引导 |
| 语音识别权限 | 🧪 已实现，未验收 | 只在显式打开本机语音开关后请求；仅设备端识别；关闭开关不撤销系统权限 |
| Apple Events 权限 (Finder 集成) | 🔄 延后 | P1 功能，首版不涉及 |
| 沙盒限制 (App Store) | ❌ 不适用 | 首版只做 GitHub 直装版，不启用 sandbox |

### 权限状态机

```
                 ┌──────────┐
      启动 ─────▶ │ Unknown  │
                 └────┬─────┘
                      │ checkPermission()
                      ▼
            ┌─────────────────┐
            │   Authorized?   │
            └────┬────────┬───┘
                 │ yes    │ no
                 ▼        ▼
           ┌─────────┐  ┌──────────────┐
           │ Granted │  │ 功能触发时    │
           └────┬────┘  │ requestPerm() │
                │       └──────┬───────┘
                │              │
                │       ┌──────▼──────┐
                │       │ 用户选择?    │
                │       └──┬───────┬──┘
                │          │ allow │ deny
                │          ▼       ▼
                │    ┌─────────┐  ┌──────────┐
                │    │ Granted │  │  Denied  │
                │    └────┬────┘  └────┬─────┘
                │         │            │
                ▼         ▼            ▼
           ┌──────────────────────────────────┐
           │        Degraded Mode             │
           │  ┌──────────────────────────────┐│
           │  │ PermissionCard               ││
           │  │ "SnapGlass 需要屏幕录制权限   ││
           │  │  才能截图和 OCR 识别"         ││
           │  │ [打开系统设置] [稍后再说]     ││
           │  └──────────────────────────────┘│
           │  仅禁用对应能力，其他功能正常     │
           └──────────────────────────────────┘
```

### 权限检查 (macOS 15+)

```swift
// 双重验证：CGPreflight + ScreenCaptureKit 实际验证
func checkScreenCapturePermission() async -> Bool {
    // 步骤1: 快速检查
    guard CGPreflightScreenCaptureAccess() else { return false }

    // 步骤2: 用 ScreenCaptureKit 实际验证
    do {
        let content = try await SCShareableContent.current
        _ = content.displays
        return true
    } catch {
        return false
    }
}

// 系统设置跳转
func openScreenCaptureSettings() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
        NSWorkspace.shared.open(url)
    }
}
```

---

## 数据加密

### 存储加密方案

| 数据 | 存储位置 | 加密方式 | 生命周期 |
|------|----------|----------|----------|
| 截图原图 | `~/Library/Application Support/SnapGlass/History/v2/images/` | CryptoKit AES-256-GCM | 7天 / 100条 |
| OCR 文本 | `~/Library/Application Support/SnapGlass/History/v2/entries/` | CryptoKit AES-256-GCM | 30天 / 500条 |
| 缩略图 | `~/Library/Application Support/SnapGlass/History/v2/thumbs/` | 无加密 | 90天 / 1000条 |
| 历史密钥 | `~/Library/Application Support/SnapGlass/Security/history-v2.key` | 256-bit 随机密钥；目录 0700、文件 0600 | 持久 |
| 崩溃日志 | `~/Library/Logs/SnapGlass/` | 无加密 | 30天 |
| DevMode 日志 | `~/Library/Logs/SnapGlass/devmode/` | 无加密 (可选导出) | 手动管理 |
| 临时文件 | `NSTemporaryDirectory()` | 无加密 | 会话结束 |

### 加密实现

```swift
import CryptoKit

public struct CryptoService {
    private let key: SymmetricKey

    public init(keyURL: URL) throws {
        self.key = try LocalKeyStore.loadOrCreateKey(at: keyURL)
    }

    public func encrypt(_ data: Data) throws -> Data {
        let sealedBox = try AES.GCM.seal(data, using: key)
        return sealedBox.combined!
    }

    public func decrypt(_ data: Data) throws -> Data {
        let sealedBox = try AES.GCM.SealedBox(combined: data)
        return try AES.GCM.open(sealedBox, using: key)
    }
}
```

> **注意**: CryptoService 使用 `struct` 而非 `actor`，避免 actor 嵌套导致的死锁风险。密钥操作同步执行。
>
> SnapGlass 不调用系统 Keychain。旧版 `History/entries|images|thumbs` 数据保持原样，v2 不读取或迁移。由于本地密钥与数据属于同一 macOS 用户安全域，本方案可防止直接查看加密文件，但不能抵御已控制当前用户账户的攻击者。

---

## 本机智能（Intelligence，开发中，未发布）

> 本节说明本公开核心中的本机智能边界；不代表已完成真机、权限或运行期验收。

### 边界

| 边界 | 现状 | 说明 |
|------|------|------|
| 默认授权 | 12 个选择默认关闭，11 个由本版提供 | 不因屏幕录制权限、订阅、自动 OCR、更新或旧安装自动开启；父开关关闭会级联关闭子项。截图快捷操作独立于 Lift，只对当前框选/确认截图在本机识别并按结果展示可用操作；无结果显示任何额外选项；按画面查找相似图片仍为不可开启占位 |
| 表格自动化门控 | 单一授权门控、默认 fail-closed | 公开构建默认锁定/不可用；捕获动作携带锁定元数据并保留免费 Copy Text；锁定不建核对板模型、不扫描、不写偏好，已识别内容只读保留并禁止编辑/复制/导出/拖拽；其他本机能力不设订阅门控 |
| 临时取图 | 独立分流 | `lift` / `collect` 在 `performAreaSelection` 入口分流，返回后不再进入旧的 `performCapture`；一次确认最多安装一张，迟到代次被票号与内容版本拒绝 |
| 私密表面 | 常规模式隐藏并验证截图架与私密表面 | 快照预截、区域实时、全屏、窗口、所有显示器、滚动与扫码重截共用同一租约和截图架准入策略：常规模式同时验证截图架逻辑状态与实际窗口离屏（含淡出），并严格验证临时卡、核对板、拖动替身等私密表面，无法确认就放弃取图；仅开发者模式且开启「在截图中显示 NewShot 窗口」两个开关时截图架允许留在画面中，Showcase 或单个开关不放行，私密表面仍不可放行。静态快照预截失败会给出可重试提示，实时模式下预截失败仅缺少取色样本 |
| 派生存储 | AES-256-GCM | 仅标题、检索片段、定位、覆盖与体积等派生元数据；条目名与分片名为加盐摘要；记录解密后复核自身标识，换件即拒绝 |
| 派生密钥 | 独立本地密钥 | `Security/derived-v1.key`，`0600`；与历史密钥分开，首次需要加密读写时才创建 |
| 录制证据 | 已验证发布段 + 租约 | 只接受已发布、非恢复、范围已验证的段；解析角色、容器轨道、时基与文件签名；不向调用方暴露可长期保存的 URL，部分结果按失败处理 |
| 撤回 | 同意纪元 + 墓碑 | 关闭索引/文本会清除对应派生内容；删除来源先墓碑化再移动原件；迟到查询在返回前复核范围 |
| 语音 | 设备端 | 请求强制 `requiresOnDeviceRecognition`；模型或语言不可用时关闭路径，不后台下载、不切系统云端；不在启动或停止录制时弹权限 |
| 云端服务 | 不包含在本公开核心中 | 无 endpoint、账号、网关或购买/扣费路径；不会发生数据出境 |

### 加密范围（不是整库）

使用 CryptoKit AES-256-GCM 的只有：`History/v2/images/`、`History/v2/entries/`、取色历史、`Intelligence/Derived/v1/` 派生记录，以及它们各自的本地密钥文件。

以下**不是**加密存储：`History/v2/thumbs/` 缩略图、录屏/录音成品、恢复材料、截图架拖出所需的明文缓存（按当前用户可读、随卡片移除或下次启动清理）、崩溃日志、DevMode 日志与 `UserDefaults` 偏好。不要用「整库已加密」或「源文件已加密」概括本应用。

### 威胁模型与限制

- 本地密钥与数据同属当前 macOS 用户安全域：能阻止直接查看文件，不能抵御已控制该账户的攻击者，也不能抵御系统级恶意软件。
- 临时摘取只保证「不写入资料库」，不保证绝不进入系统换页或崩溃转储；已经复制或拖出的副本由目标应用或剪贴板保留，应用无法召回。
- 索引片段、标题与证据原话会显示在资料库和核对板中；锁屏或共享屏幕前应自行关闭相关窗口。
- 本公开核心没有第三方审计、渗透测试或真实云服务；云端计费路径不在本仓范围内。

### 验证缺口

- 仓库当前没有 Intelligence 测试 target；上述边界没有对应的自动化回归。
- 未完成真机 TCC 撤销、设备端语音模型缺失、长时录制、真实目标 App 拖放、四语言、VoiceOver 与性能验收。
- 本分支没有附带的构建、测试、lint 或 `scripts/check-localization.sh` 通过记录；不能据代码存在推定这些行为已经通过。

---

## 网络安全

| 边界 | 策略 |
|------|------|
| 网络请求范围 | 仅允许 Tesseract 官方 GitHub 语言数据域名 |
| Tesseract 语言包下载 | 白名单: `raw.githubusercontent.com/tesseract-ocr/tessdata_best` |
| 用户控制 | 所有网络请求需用户显式触发 |
| 本机智能 | 不新增网络请求；标题、检索与语音均在本机 |
| 云端服务 | 无 endpoint / 账号 / 网关，无法启用，无数据出境 |

---

## 敏感文本保护

- 默认不持久化完整 OCR 文本到历史记录
- 导出支持脱敏选项（通过 `TextAnonymizer`）
- 提供"敏感文本不持久化"模式
- `PrivacyInfo.xcprivacy` 声明屏幕录制使用（文件待创建）

```swift
// HistoryCore/Sources/TextAnonymizer.swift
public struct TextAnonymizer {
    /// 对文本进行脱敏处理，替换敏感信息
    public static func anonymize(_ text: String) -> String {
        // 替换邮箱、电话、身份证号等模式
    }
}
```

---

## 内存安全

- 内存中敏感数据使用后清零（`Data.zeroize()` 扩展）
- OCR 完成立即释放原始 `CGImage`，只保留结果
- 大图片（> 4K）自动降采样至 2048px 宽

---

## 崩溃与日志

- 崩溃日志本地存储，不自动上传
- 用户可通过 UI 手动导出日志
- DevMode 日志包含引擎对比信息，仅开发者模式启用

---

## 代码签名

| 要求 | 说明 |
|------|------|
| 签名类型 | 固定自签名证书 `SnapGlass Code Signing`（无 Developer ID） |
| 签名身份 | Bundle ID `com.snapglass.app` + 证书根哈希；DR 固化在 `scripts/signing/identity.requirement.txt` |
| 运行时 | 未启用 Hardened Runtime（自签路线下开启会导致 Sparkle 无法加载） |
| 公证 | 未公证；首次安装需在「系统设置 → 隐私与安全性」中允许打开 |
| 升级信任 | Sparkle 2 + EdDSA；更新包与 feed 均签名，私钥离线保存 |
| 升级注意 | 从 ad-hoc 版本升到首个签名版会重置一次屏幕录制授权；之后的版本保持不变 |
| macOS 15+ | ScreenCaptureKit 需要屏幕录制权限，由系统按代码身份记录 |
| 细节 | 证书、密钥托管与恢复流程见 `Docs/SIGNING.md` |

---

## 依赖安全

- SPM 依赖固定版本
- `KeyboardShortcuts` 固定在特定版本；提供 `HotKey` 作为备选
- 未来（Phase 4）将实施 SPM 依赖审计 + 签名验证

---

## 敏感性信息保护 (R9 风险缓解)

OCR 文本历史可能包含敏感信息（密码、身份证号等），缓解措施：

1. 历史数据使用 CryptoKit AES-GCM 加密存储
2. 提供"敏感文本不持久化"模式
3. 导出支持脱敏选项
4. `PrivacyInfo.xcprivacy` 声明屏幕录制使用（文件待创建）

---

## 安全事件响应

如发现安全漏洞，请通过 GitHub Issues 报告，不要公开发布未修复的安全问题。
