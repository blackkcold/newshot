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

所以 job 数量本身是成本：**完整代码 PR** 保持 6 个 macOS job（`lint`、`build`、3 个 `packages` 分片、`app-tests`）；经过严格静态文档分类的 PR 则使用 Linux 校验，无需申请 macOS runner。`changes` 与 `unit-test` 跑在 `ubuntu-latest`，不占用 macOS 槽位。

同一个 PR 的新 push 会取消上一轮（`concurrency.cancel-in-progress`）；push 到 `main` 不取消，避免打断合并后的冒烟构建。

### changes
- 先执行工作流内固定、只读的 pre-classifier guard（Python 标准库）。要求默认 PR checkout 的 HEAD 等于 GitHub 记录的 merge SHA，其两个父提交依次为事件记录的 base/head SHA。分别检查 base→merge 与 merge-base→PR head 的完整 raw NUL diff，不相信候选分支自己的分类器/测试。
- 仅已有且仍为普通非执行文件（100644）的 `README.md`、`README.en.md`、`site/index.html`、`site/en/index.html` 修改可进入文档候选；重命名、增加/删除、mode 变化、其它路径（包括 CI、测试、脚本、各类 AGENTS、许可、CSS、JS）全部走完整路径。
- 从不可变 base commit 用 `git show` 导出已审查的分类器、合成测试和 workflow 至 runner 临时目录，执行 base 测试与分类。首次引入策略 base 未含脚本、无法确认 merge、base 文件读取失败或任何不确定时默认 `code=true`。只有明确的该结果才切到文档层级；候选测试脚本只在完整层级确定后运行。
- README 修改使用严格的 hunk 计数解析，保守检验链接、陌生标记与新增图片/资源（均不属于快速层级）；HTML 不泛化为可任意编辑的“静态内容”，而是仅允许 hero lead 与 CTA 间新增一个纯文本 `p.meta`，或 download 段前新增固定的 `section.feature#use-cases` 文案结构和本项目 GitHub 文档锚点；去掉新片段后 HTML 必须与 base 逐字节一致，原有交互 DOM、ID、class 和子元素顺序全部不变。已经存在的片段不能再次新增或修改；双语 base HTML、showcase JS/CSS 的 SHA-256 精确固定为经过审查的版本，未来站点交互或底层设计变化强制完整层级，今后扩大这些位置/结构需独立审查。新的脚本、事件处理器、DOM 改动、不明确或编码危险 URL 等全部完整 CI。
- 三个必需 job 名称不变，只有经固定 guard 与 base 分类器确证的 `code=false` 才使用 Ubuntu，并各自从 base 导出分类器，复核同一 immutable checkout 再运行真实静态校验（lint、页面/资源、入口链接/锚点）；分片仍明确跳过，`unit-test` 汇总逻辑不变，`changes` 失败/异常/缺少输出不会取绿。
- `main` push、任何混合或不明确修改一律保留原完整路径。策略、工作流或测试本身的修改 PR 必走真实 Mac，不调整分支保护。工作流本身仍与常规 pull_request CI 一样由 GitHub 处理，不能声称防御有权限恶意改写整个工作流的提交；此类策略变更必须独立审查并保留完整真实门禁。

### lint
- 完整路径执行全部 Swift 检查；已证明静态文档的 PR 用 Linux 执行 River boundary、git diff --check 与 UTF-8 校验。
- 下载 `.swiftlint-version` 固定的 `portable_swiftlint.zip`，并用 `scripts/check-swiftlint-version.sh` 校验版本
- 运行 `scripts/check-swift-format.sh`：先校验 `.swift-format-version`，再以 `--strict` 全仓 lint；`.swift-format-budget` 必须保持 0
- 运行 `swiftlint lint --strict`
- 运行 `scripts/check-localization.sh`

`swift-format lint`（非 strict）即使有诊断也返回 0，不能作为闸门。包装脚本用 `--strict` 把每条诊断变成 error，并核对诊断数：Phase 2 已把公开 API 文档债务从 698 清到 0，`.swift-format-budget` 锁定 0，任何诊断都会失败；给脚本传路径时同样是零容忍，用于本地迭代。`swift-format` 不通过 Homebrew 安装：runner 镜像自带的 Xcode 工具链就是本地使用的同一二进制，版本不符时失败而不是静默重排。SwiftLint 同理按 `.swiftlint-version` 固定，CI 不再使用 `brew install swiftlint`，避免 runner 解析到不同版本导致同一份代码忽红忽绿。

### build
- `xcodegen generate` + `xcodebuild -configuration Release build`（无签名）
- 同时跑 `scripts/test-library-cli.sh`：两者都要 checkout + xcodegen，分成两个 job 等于把同一段准备重复两遍
- 不再上传 `SnapGlass-app` 产物：没有 job 消费它，Release 由 `release.yml` 从源码重新构建
- 完整路径执行 Xcode 构建；静态文档 PR 用 Linux 解析中英文 HTML、canonical、hreflang、JSON-LD 与本地资源。

### packages
- 11 个 Package 分成 3 个分片，按实测时长配平（各约 5 分钟），而不是按目录字母序：

| 分片 | Package |
|---|---|
| `capture` | CaptureCore、AutomationCore |
| `recognize` | OCRCore、BarcodeCore、LibraryCore |
| `core` | SharedKit、PlusAPI、HistoryCore、ScrollCore、AnnotationCore、SurfaceKit |

- OCRCore 跳过依赖真实 Vision OCR 的集成测试（`VisionIntegrationTests` 与 `pipelineFallsBackToVisionWhenTesseractDataIsMissing`）：无头 CI runner 上 Vision 首次初始化可能挂起。本地仍完整运行这些测试（见 `scripts/test.sh`）
- OCRCore 用 `--no-parallel`：像素计算与计时用例并行时可能争用执行器，CI 曾出现多项简单用例同步延迟与超时计时断言失败；仅串行顶层测试，保留原超时断言、各用例内部显式并发和取消／恢复覆盖，不新增跳过项
- CaptureCore 用 `--no-parallel`：音频/环形缓冲测试使用私有 dispatch queue，在 3-core runner 上与 687 个测试并行可能死锁
- `PlusAPI` 契约测试（默认不可用、安装/移除 fake provider 与 refresh 发布）随 `core` 分片运行
- 任一 Package 测试失败则整个分片失败；只改文档/站点时整个 job 跳过

### app-tests
- 三个 App scheme 的 `xcodebuild test`（`EditorInteractionTests`、`WindowLifecycleStateTests`、`MenuBarCoachPanelTests`）
- 15 分钟 timeout：卡住的 runner 变成失败的检查，而不是让 PR 一直等
- 完整路径执行全部三个 App scheme；静态文档 PR 用 Linux 校验两站真实入口、局部与仓库文档锚点以及新增 Markdown 链接（不访问外部站点、不执行文档代码）。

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
| `lint` / `build` / `app-tests` | `macos-latest` / 经证明文档 PR 使用 `ubuntu-latest` | 必需检查保留同名，真实运行各自层级校验 |
| `packages` | `macos-latest` | 全代码 PR 实际跑各分片；文档 PR 跳过并由汇总验证 |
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

*最后更新: 2026-12-28*
