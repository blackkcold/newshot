# SnapGlass CI/CD

> GitHub Actions 工作流说明

---

## 工作流概览

| 工作流 | 文件 | 触发条件 | 用途 |
|--------|------|----------|------|
| CI | `.github/workflows/ci.yml` | push 到 main / PR 到 main | Lint + Build + Test |
| Release | `.github/workflows/release.yml` | tag `v*` push | 构建 Release + 创建 GitHub Release |
| Pages | `.github/workflows/pages.yml` | `site/**` 的 push 到 main | 部署官网 |
| DCO / CLA | `.github/workflows/dco.yml`、`cla.yml` | PR | 提交署名与贡献授权 |

> `cla.yml` 使用 `pull_request_target`。公共仓库默认阻止该事件；本仓库通过仓库级 Actions policy「Allow pull_request_target for CLA」显式放行，且只针对该文件。修改见 Settings → Actions → Policies。
>
> `Contributor signed the CLA` 是 `main` 的必需检查；在 PR 模板中勾选 CLA 项即通过，保存描述后会自动重跑。`.github/cla-signatures.txt` 仅作长期记录。
>
> 仓库需要存在 `cla:required` 标签；workflow 在未通过时添加，通过后移除。

---

## CI 工作流

`.github/workflows/ci.yml` 在每次 push 到 `main` 或 PR 时触发。

### 调度模型

GitHub 免费计划同时最多运行 **5 个 macOS job**。2026-12-01 的 run `46620210737` 有 13 个 macOS job、25.7 job-minutes，墙钟 12 分钟，`lint` 直到 run 开始 9 分钟后才拿到 runner——时间几乎都花在排队上。

所以 job 数量本身是成本：当前固定 **6 个 macOS job**（`lint`、`build`、3 个 `packages` 分片、`app-tests`），一个 PR 只占用一轮调度。`changes` 与 `unit-test` 跑在 `ubuntu-latest`，不占用 macOS 槽位。

同一个 PR 的新 push 会取消上一轮（`concurrency.cancel-in-progress`）；push 到 `main` 不取消，避免打断合并后的冒烟构建。

### changes
- 全量 checkout，用 `origin/<base>...HEAD` 三点 diff 判断改动类型
- `Docs/**`、`*.md`、`site/**` 之外只要有一个文件被改，`code=true`
- 只改文档/站点的 PR 输出 `code=false`：四个必需检查在 runner 启动后立即成功退出，**这类 PR 正常合并，不需要 admin merge**
- diff 失败或取不到 base 分支时按 `code=true` 处理（宁可多跑）

### lint
- 只在 `code=true` 时执行；仅文档改动时 job 立即成功退出
- 下载 `.swiftlint-version` 固定的 `portable_swiftlint.zip`，并用 `scripts/check-swiftlint-version.sh` 校验版本
- 运行 `scripts/check-swift-format.sh`：先校验 `.swift-format-version`，再以 `--strict` 全仓 lint；`.swift-format-budget` 必须保持 0
- 运行 `swiftlint lint --strict`
- 运行 `scripts/check-localization.sh`

`swift-format lint`（非 strict）即使有诊断也返回 0，不能作为闸门。包装脚本用 `--strict` 把每条诊断变成 error，并核对诊断数：Phase 2 已把公开 API 文档债务从 698 清到 0，`.swift-format-budget` 锁定 0，任何诊断都会失败；给脚本传路径时同样是零容忍，用于本地迭代。`swift-format` 不通过 Homebrew 安装：runner 镜像自带的 Xcode 工具链就是本地使用的同一二进制，版本不符时失败而不是静默重排。SwiftLint 同理按 `.swiftlint-version` 固定，CI 不再使用 `brew install swiftlint`，避免 runner 解析到不同版本导致同一份代码忽红忽绿。

### build
- `xcodegen generate` + `xcodebuild -configuration Release build`（无签名）
- 同时跑 `scripts/test-library-cli.sh`：两者都要 checkout + xcodegen，分成两个 job 等于把同一段准备重复两遍
- 不再上传 `SnapGlass-app` 产物：没有 job 消费它，Release 由 `release.yml` 从源码重新构建
- 只在 `code=true` 时执行

### packages
- 11 个 Package 分成 3 个分片，按实测时长配平（各约 5 分钟），而不是按目录字母序：

| 分片 | Package |
|---|---|
| `capture` | CaptureCore、AutomationCore |
| `recognize` | OCRCore、BarcodeCore、LibraryCore |
| `core` | SharedKit、PlusAPI、HistoryCore、ScrollCore、AnnotationCore、SurfaceKit |

- OCRCore 跳过依赖真实 Vision OCR 的集成测试（`VisionIntegrationTests` 与 `pipelineFallsBackToVisionWhenTesseractDataIsMissing`）：无头 CI runner 上 Vision 首次初始化可能挂起。本地仍完整运行这些测试（见 `scripts/test.sh`）
- CaptureCore 用 `--no-parallel`：音频/环形缓冲测试使用私有 dispatch queue，在 3-core runner 上与 687 个测试并行可能死锁
- `PlusAPI` 契约测试（默认不可用、安装/移除 fake provider 与 refresh 发布）随 `core` 分片运行
- 任一 Package 测试失败则整个分片失败；只改文档/站点时整个 job 跳过

### app-tests
- 三个 App scheme 的 `xcodebuild test`（`EditorInteractionTests`、`WindowLifecycleStateTests`、`MenuBarCoachPanelTests`）
- 15 分钟 timeout：卡住的 runner 变成失败的检查，而不是让 PR 一直等
- 只在 `code=true` 时执行

### unit-test
- `needs: [changes, packages]` + `if: always()`：自己不跑测试，只把分片结果转成分支保护认识的单一结论
- `code=true` 要求分片全部 success；`code=false` 要求分片确为 skipped；`changes` 自身失败则判失败

---

## Release 工作流

`.github/workflows/release.yml` 在推送 `v*` tag 时触发：

1. 检出代码（完整历史，用于校验构建号递增）
2. 从 tag 名提取版本号
3. 安装 XcodeGen、dmgbuild、cryptography
4. 从 secrets 导入签名证书与 EdDSA 私钥到临时目录（权限 `600`）
5. 本地化校验 + SharedKit 单测
6. `scripts/build.sh --sign`：双架构构建、lipo、按内层→外层用固定证书签名，并断言身份与构建号
7. 通过 `dmgbuild` 打包 `.app` → `.dmg`
8. 生成 `.sha256` 校验文件
9. 生成签名 `appcast.xml`，并用 App 内置 `SUPublicEDKey` 对 DMG 做 Ed25519 校验
10. 生成并校验 `SnapGlass-update.json`（1.4.x 兼容清单）
11. 创建 GitHub Release：
    - 标题：`vX.Y.Z`
    - Body：从 tag message 或 `CHANGELOG.md` 对应条目生成
    - 上传 `.dmg` + `.sha256` + `appcast.xml` + `release-notes.md` + `SnapGlass-update.json`
12. 发布后复核五个必需资产，缺少任意资产则工作流失败

### Release secrets

| Secret | 内容 |
|---|---|
| `SNAPGLASS_CERT_P12_BASE64` | 自签名证书 `.p12` 的 base64（单行） |
| `SNAPGLASS_CERT_P12_PASSWORD` | `.p12` 导出密码 |
| `SPARKLE_ED_PRIVATE_KEY` | Sparkle EdDSA seed 的 base64（单行） |

证书与密钥的生成、托管和恢复见 [`SIGNING.md`](SIGNING.md)。

### 触发方式

```bash
# 打 tag 并推送，自动触发 release workflow
git tag -a vX.Y.Z -m "vX.Y.Z — 简要描述"
git push origin vX.Y.Z
```

### 产物

GitHub Release 页面提供：

- `NewShot-vX.Y.Z.dmg` — 安装包
- `NewShot-vX.Y.Z.dmg.sha256` — SHA-256 校验文件
- `SnapGlass-update.json` — 1.4.x 旧版客户端使用的固定名称兼容清单

用户验证完整性：

```bash
shasum -a 256 NewShot-vX.Y.Z.dmg
# 对比 .sha256 文件内容
```

---

## Runner 要求

| Job | Runner | 说明 |
|-----|--------|------|
| `changes` / `unit-test` | `ubuntu-latest` | 只读 diff 与汇总结果，不碰 macOS |
| `lint` / `build` / `packages` / `app-tests` | `macos-latest` | GitHub 托管的 macOS runner |
| `release` | `macos-latest` | GitHub 托管 |

`macos-latest` 当前解析到 `macos-26-arm64`（Xcode 26.6）。镜像升级会同时改变工具链里的 `swift-format`，
届时 lint job 会因版本不符而失败——这是预期行为：先确认新版输出差异，再一次全量格式化并更新
`.swift-format-version`，不要直接放宽校验。若镜像不再提供该 Xcode 版本，可用 Homebrew 的等价构建：
`brew install swift-format` + `SNAPGLASS_SWIFT_FORMAT_BIN="$(brew --prefix)/bin/swift-format"`。

---

## 本地复现 CI

```bash
# 等效 lint（版本固定 + 诊断预算闸门）
bash scripts/check-swiftlint-version.sh
bash scripts/check-swift-format.sh
swiftlint lint --strict --config .swiftlint.yml
bash scripts/check-localization.sh

# 等效 build
xcodegen generate
xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Release build CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO

# 等效 unit-test
./scripts/test.sh
```

测试分层、离屏画布渲染与 Agent 后台场景见 [`TESTING.md`](TESTING.md)。Agent 场景需要真实权限与已安装 App 的签名身份，不进入 CI 的 unit-test job。

---

*最后更新: 2026-12-02*
