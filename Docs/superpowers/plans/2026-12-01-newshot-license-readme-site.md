# NewShot：协议、README、官网与改名执行方案

- 状态：方案已落版，**未执行**
- 日期：2026-12-01
- 基线：`origin/main` @ `4af94e0`（`release: v1.11.0 (#66)`，tag `v1.11.0` 已存在）
- 依赖：会话 `背景透明与高斯模糊`（`ses_dd424d7d6ffee7AlW5t5cFqeau`）完成后才开始
- 品牌来源：`~/Downloads/NewShot-Brand-Kit-v1.0.zip`（`brand/copywriting.md`、`brand/implementation.md`）

---

## 0. 一页结论

本轮三件事，一个分支，六阶段：

1. **协议**：MIT → Apache-2.0 + `NOTICE` + `TRADEMARK.md`，并补 DCO/简版 CLA。
2. **README**：删掉整节版本更新说明（产品介绍不写更新日志），补快捷菜单，全部版本号退出正文。
3. **官网**：修掉截图非等比拉伸；把图片墙改成横向滚动 showcase，每张图按功能定制；补快捷菜单；下载链接不再写死版本。

**改名 NewShot：本轮不做。** 用户 2026-12-01 决定单独排期。`LICENSE`、`NOTICE` 中的版权名先写 `SnapGlass Contributors`，改名前不预留 NewShot 字样，避免半改名状态。

原 P6 改写方案留在第 9 节，作为独立排期的输入，不进入本轮范围。

---

## 1. 现状核对（证据）

| 事实 | 证据 |
|---|---|
| v1.11.0 已并入 main 并打 tag | `origin/main` `4af94e0`；`git tag` 含 `v1.11.0` |
| README 有一整节版本更新说明，且停留在 v1.9 | `README.md:81-94`「这次更新了什么 / v1.9」；`README.en.md:81`「What's new in v1.9」 |
| README 完全没有快捷菜单 | `README.md` 功能 9 节无该项；快捷键表 `README.md:230` 无 ⌃⌥Space |
| 官网同样没有快捷菜单 | `grep 快捷菜单 site/*.html` 无命中 |
| 官网截图被非等比拉伸 | `.shot-card img{width:100%}`（`site/assets/styles.css:804`）+ HTML 固定 `height="221"`（`site/index.html:355`）→ 宽度撑满列宽、高度锁死 |
| 四张图内在比例差异极大 | action-bar 1015×221（4.6:1）、ocr-actions 652×216（3:1）、share-appearance 1600×1000（1.6:1）、recording-hud 1600×1013（1.58:1）；等宽两列必然一张放大、一张缩小 |
| 官网下载链接写死 v1.9.4 | `site/index.html:203,415,424`；`site/en/index.html:192,404,413` |
| 官网有独立的版本宣传带 | `site/index.html:374-405`「kicker v1.9」 |
| 图片可由脚本离屏导出 | `scripts/export-showcase.sh` + `App/SnapGlass/Sources/ShowcaseImageExporter.swift`（8 个 case，无快捷菜单） |
| 改名范围 | 220 个文件含 `SnapGlass`；四语言 strings 各 30 处；站点 29/30 处 |
| 身份常量 | `project.yml:79` `com.snapglass.app`、`project.yml:80` `PRODUCT_NAME: SnapGlass` |
| 品牌名称规范 | 品牌包：**NewShot**（非 NEW SHOT / Newshot / newShot）；主张「不止于截图。 / Beyond a screenshot.」；仓库建议 `newshot` |

---

## 2. 目标与非目标

### 目标

- 协议从「允许闭源、不强制署名」升级为「保留版权声明 + NOTICE 署名 + 专利条款」，仍是开源。
- README 成为**纯产品介绍**：无版本号、无更新日志、无「这次更新了什么」。
- 官网从图片墙变成可横向浏览的功能 showcase，图片不变形、每张按功能定制。
- 产品名保持 SnapGlass；NewShot 改名不在本轮（见第 9 节，单独排期）。

### 非目标（本轮明确不做）

- 不改 `PRODUCT_BUNDLE_IDENTIFIER`、App 支持目录、Keychain、Sparkle feed、签名证书名。
- 不重命名仓库、不改 GitHub Pages 域名（`blackkcold.github.io/snapocr`）。
- 不重命名代码目录 `App/SnapGlass`、target、Swift 包与模块。
- 不删旧 tag、不追溯已发布版本的 MIT。
- 不做 App Store 分发。

---

## 3. P0 · 等待与基线

1. 等 `ses_dd424d7d6ffee7AlW5t5cFqeau`（背景透明与高斯模糊）结束，读其结论：若快捷菜单的背景/透明度/尺寸再变，P3 的示意图参数与 P4 的文案以该结论为准。
2. 从 `origin/main` 新建工作分支 `feature/newshot-license-readme-site`；**不**沿用 `feature/fog-menu-appearance`。
3. 确认工作树干净、`version.txt` 为 `1.11.0`、`swift-format`/`SwiftLint` 基线为 0。

**验收**：`git log --oneline -1` 为 `4af94e0` 的后代；`git status` 干净。

---

## 4. P1 · 协议迁移

### 新增

| 文件 | 要点 |
|---|---|
| `LICENSE` | Apache-2.0 **逐字原文**，Appendix 填 `Copyright 2026 SnapGlass Contributors`（阶段 P6 再改为 NewShot Contributors）。不得加自定义段落，否则 GitHub 识别为 "Other" |
| `NOTICE` | 产品名、版权、署名要求、许可沿革（v1.11.0 及以前为 MIT）、第三方组件（KeyboardShortcuts MIT、Sparkle MIT） |
| `TRADEMARK.md` | 名称/图标/字标不随代码授权；衍生品不得用 NewShot 背书 |
| `Docs/CLA.md` | 简版 CLA：保留版权 + 授予永久/全球/非独占/免版税/可再许可的版权许可 + 专利许可 + 原创声明 + 无担保 |
| `.github/workflows/dco.yml` | PR 提交缺 `Signed-off-by` 即失败 |
| `.github/workflows/cla.yml` | 比对 PR 作者与 `.github/cla-signatures.txt`，未签则评论 + 打 `cla:required` |

### 修改

- `README.md` / `README.en.md` 许可证节与 badge `alt`。
- `site/index.html`、`site/en/index.html`、`site/og.html` 全部 MIT 字样。
- `App/SnapGlass/Sources/Windows/AboutPreferencesView.swift:77` + 四语言 `Localizable.strings:218`。
- `App/SnapGlass/Sources/Info.plist` 新增 `NSHumanReadableCopyright`。
- `scripts/build.sh`（或 `project.yml` 资源段）：把 `LICENSE`、`NOTICE`、`TRADEMARK.md` 复制进 `.app/Contents/Resources`。
- `.github/PULL_REQUEST_TEMPLATE.md`、`Docs/CONTRIBUTING.md`、`CHANGELOG.md`。

**验收**：`gh api repos/blackkcold/snapocr/license --jq .license.spdx_id` → `Apache-2.0`；构建产物 `Contents/Resources` 含三份文件。

---

## 5. P2 · 关于页重构

三张卡：

1. **身份**：图标 + 名称 + 品牌主张 + 官网 / GitHub / 更新日志。
2. **版本与更新**：App version、Build、macOS 版本、检查更新按钮 + 上次检查时间、版权行。
3. **许可与致谢**：许可证可点开内嵌详情、`NOTICE` 全文、第三方组件（KeyboardShortcuts / Sparkle）、隐私政策。

技术约束：

- 许可全文从包内 `Bundle.main.url(forResource:)` 读取，不在 Swift 里硬编码；读不到时降级为 GitHub 链接，不崩。
- 新增文案约 8–10 条，四语言同批。

**验收**：四语言切换无回退英文；断网点击检查更新有明确失败提示。

---

## 6. P3 · 示意图管线

### 扩展 `ShowcaseImageExporter`

新增 case，全部离屏渲染（不截屏、不需要屏幕录制权限）：

| 输出 | 用途 | 要求 |
|---|---|---|
| `quick-menu.png` / `.en.png` | README 快捷菜单、官网 showcase | 8 槽环形内容层 + 焦点高亮 + 退灰 + 中心死区；底板为合成桌面，图注注明「示意」 |
| `action-bar-detail.png` | 官网动作栏定制图 | 局部放大 + 投影，不塞进等宽卡片 |
| `ocr-compare.png` | 官网 OCR 定制图 | 原文与识别结果左右对照 |
| `share-slider-a.png` / `share-slider-b.png` | 官网分享外观前后对比 | 同一画面两种外观，供滑块切换 |
| `recording-frame.png` | 官网录屏定制图 | 全屏范围框 + 胶囊控制条 |

- 统一 2x 导出；每张记录像素尺寸，写进 HTML 的 `width`/`height`（防 CLS），CSS 一律 `height:auto`。
- 若 `NSPanel` 无法挂进离屏宿主，就用同一 `FogMenuVisualStyle` 参数重建静态视图，源码注释写明「渲染物，非运行中面板」。

**验收**：`./scripts/export-showcase.sh --build Docs/images/readme` 退出码 0，逐张 `sips` 核对尺寸与比例。

---

## 7. P4 · README 重构

1. **删除整节「这次更新了什么 / What's new in v1.9」**（`README.md:81-94`、`README.en.md:81-95`）。README 不承载版本更新，历史指向 `CHANGELOG.md`。
2. 清理正文残留版本号：`README.md:269`、`README.en.md:268` 的下载示例改为不绑定版本的写法（或指向 release 页）。
3. **新增「快捷菜单」功能节**，置于「截图与滚动截图」之前（入口级功能）：触发方式、4–8 槽可配、方向高亮与死区、动作前离屏、实时窗后模糊与回退、尺寸三档与模糊强度、键盘与 VoiceOver。
4. 快捷键表首行加 `快捷菜单 | ⌃⌥Space`。
5. 顶部 tagline 与简介改为品牌主张「不止于截图 / Beyond a screenshot」（P6 一并改名）。
6. 许可证节与 badge 随 P1。
7. 中英双版同步，图用各自语言变体。

**验收**：`grep -n "v1\.[0-9]" README.md README.en.md` 只允许出现在 CHANGELOG 链接上下文；`Docs/AGENTS.md` 的 README 规则如有冲突一并更新。

---

## 8. P5 · 官网重构

### 8.1 修变形

- `.shot-card img` 增加 `height:auto`；所有 `<img>` 保留 `width`/`height` 属性但 CSS 不得固定高度。
- 每张图给出显式 `aspect-ratio`，容器用 `object-fit: contain`。

### 8.2 图片墙 → 横向滚动 showcase

- `#interface` 改为 `#showcase`：单轨横向 `scroll-snap`，每屏一张功能卡（占宽约 86%），带左右箭头、进度点、键盘 ←/→ 与触控滚动。
- 每张卡：左侧标题 + 一句价值 + 3 条要点；右侧 P3 的定制图。
- 覆盖顺序：快捷菜单 → 截图架 → 动作栏 → OCR → 分享外观（前后对比滑块）→ 录制 HUD。
- 无 JS 时降级为纵向堆叠，不出现横向溢出。

### 8.3 去版本叙事

- 删除 `kicker v1.9` 版本带（`site/index.html:374-405`、`site/en/index.html:363-394`）。
- 顶部 hero 的 `v1.9.4` 改为「最新版」。
- 下载区文案不再写死版本；SHA-256 链接指向 release 页（`releases/latest`），不直连某一版本文件。
- `site/index.html:304` 的 `v1.7 分享外观` 标签改为功能标签。

### 8.4 其它

- 补快捷菜单（站点目前零提及）。
- JSON-LD `license` 指向 LICENSE；`operatingSystem`、`name` 随 P6 改名。
- `site/og.html` 同步。

**验收**：本地 `python3 -m http.server` 打开中英两页，1440/1024/390 三档宽度无变形、无横向溢出；键盘可切换 showcase。

---

## 9. P6 · 改名 NewShot（本轮不做）

> **状态：本轮不做。** 用户 2026-12-01 决定改名单独排期。以下内容作为那一轮的输入保留，本轮不执行任何一项。

### 范围（显示层）

- 用户可见名称：`CFBundleDisplayName`、关于页、菜单、窗口标题、DMG 卷名、Release 标题、README、站点、OG 卡、社交预览图。
- 四语言 strings 中的 `SnapGlass`（各 30 处）只改用户可见文案，不改键名。
- 品牌主张与描述按品牌包：主标题「不止于截图。」/「Beyond a screenshot.」；核心描述「截取、处理、分享，让信息即刻可用。」/「Capture, create, and share.」
- 字标使用品牌包 `assets/logos/02-orbit-wordmark.svg`（Orbit 已在用）；小尺寸用 `newshot-mono.svg`；不拉伸、不改比例。
- 文件名与文档标题：README 标题、站点 `<title>`、`Docs/*` 中面向用户的名称。
- 构建产物名：`SnapGlass-vX.Y.Z.dmg` → `NewShot-vX.Y.Z.dmg`（`release.yml:87` 与 `package-dmg.sh` 同步；旧文件名保留兼容逻辑或明确不兼容）。

### 明确不改

| 项 | 值 | 原因 |
|---|---|---|
| Bundle ID | `com.snapglass.app` | 改动会重置 TCC 权限、Sparkle 更新链与用户数据关联 |
| 数据/支持目录 | 现有路径 | 与 Bundle ID 同理 |
| 签名证书名 | `SnapGlass Code Signing` | 换名需重新签发并重新建立信任 |
| Sparkle feed | `.../snapocr/releases/latest/download/appcast.xml` | 依赖仓库名 |
| 仓库与域名 | `blackkcold/snapocr` | 改名会改变 Pages 域名，需单独决策 |

> 若要做「连身份一起改」，是独立迁移项目：需要 TCC 重授权引导、数据目录迁移、更新 feed 双轨、旧版本兼容期。不在本轮。

### 收尾

- 重新跑 P3 导出（含名截图会变），替换站点与 README 图。
- 重生成社交预览图与 favicon 引用（`scripts/generate-social-images.swift`）。
- 全仓 `grep -i snapglass` 复核，只允许出现在：Bundle ID、签名身份、路径常量、历史 CHANGELOG、旧 tag 说明。

**验收**：`grep -rn "SnapGlass" --include=*.strings --include=*.html --include=*.md` 的用户可见命中为 0（白名单文件除外）。

---

## 10. P7 · 验证

```bash
gh api repos/blackkcold/snapocr/license --jq .license.spdx_id        # Apache-2.0
./scripts/export-showcase.sh --build Docs/images/readme              # 全部图导出成功
./scripts/check-localization.sh                                      # 四语言 0 失败
bash scripts/build.sh --dmg --no-sign                                # 本地打包
ls <NewShot.app>/Contents/Resources | grep -E "LICENSE|NOTICE|TRADEMARK"
swift-format lint --recursive . && swiftlint lint --strict           # 0 诊断
grep -rn "v1\.[0-9]" README.md README.en.md site/*.html              # 仅允许 release 链接上下文
```

人工项：关于页三卡、四语言切换、站点 1440/1024/390 三档、showcase 键盘与触控、DMG 安装后名称与图标。

---

## 11. 风险

| 风险 | 处理 |
|---|---|
| 与「背景透明与高斯模糊」会话冲突 | P0 硬依赖；其结论优先于本方案中的视觉参数 |
| 改显示名不动 Bundle ID 导致「名字与身份不一致」 | 已在 NOTICE/README 说明身份沿用；长期迁移另立项 |
| `LICENSE` 加自定义段落被识别为 Other | 边界说明只进 `NOTICE` |
| 站点图仍变形 | CSS `height:auto` + 显式 `aspect-ratio` + 三档宽度实测 |
| 四语言 key 漏改 | 同批修改 + `check-localization.sh` |
| 改名后截图仍是旧名 | 图全部脚本导出，P6 重跑；人工抽查三张 |
| 版本号又写回 README/站点 | 验收命令写进 CI 或 PR 检查清单 |

---

## 12. 执行记录（2026-12-01）

分支 `feature/site-readme-license`，基线 `origin/main` `4af94e0`。改名按用户决定移出本轮。

### 已落地

| 范围 | 内容 |
|---|---|
| 协议 | `LICENSE` 换为 Apache-2.0 原文；新增 `NOTICE`、`TRADEMARK.md`、`Docs/CLA.md`、`DCO` 与 `CLA` workflow、`.github/cla-signatures.txt`；`build.sh` 把三份法律文件复制进 `Contents/Resources`；`Info.plist` 加 `NSHumanReadableCopyright` |
| 关于页 | 三卡重构：身份 / 版本（含 macOS 版本与 Release Notes）/ 许可与致谢；许可全文从包内读取，缺失时降级为 GitHub 链接 |
| 四语言 | 新增 6 个键（Licenses、macOS version、版权行等），`check-localization.sh` 通过 |
| 示意图 | `ShowcaseImageExporter` 新增 `quick-menu` 导出：用 `FogMenuView` 与 `FogMenuVisualStyle.standard` 离屏渲染，底板为合成桌面经 `CIGaussianBlur` 加径向暗化，产出 1320×920 双倍图 |
| README | 中英双版删除版本更新节、新增快捷菜单章、清掉写死版本号、许可证节改写 |
| 官网 | `#interface` 图片墙改为 `#showcase` 横向 scroll-snap 轨道（6 张定制卡 + 箭头 + 进度点 + 键盘 ←/→），删除 v1.9 版本带，下载区去版本号，SHA-256 指向 `releases/latest`，英文页资源路径修正为 `../assets/` |

### 验证

| 检查 | 结果 |
|---|---|
| `check-swift-format.sh` | 0 diagnostics |
| `swiftlint lint --strict` | 0 violations / 663 files |
| `check-localization.sh` | 通过（四语言键与占位符一致） |
| Debug 构建 + showcase 导出 | `BUILD SUCCEEDED`，产出 `quick-menu.png` 1320×920 |
| Release universal + DMG | `BUILD SUCCEEDED`；`SnapGlass.app/Contents/Resources` 含 `LICENSE` / `NOTICE` / `TRADEMARK.md`，`Info.plist` 有 `NSHumanReadableCopyright`；DMG 内同样带这三份文件 |
| 官网 1440 / 1024 / 390 三档 | 无横向溢出，图片保持原始比例，showcase 键盘与箭头可用 |
| 英文页图片 | 全部 `naturalWidth > 0`，无 404 |

### 未做

- 改名 NewShot（本轮按决定移出）。
- 未提交、未推送、未合并、未发版。

