# Orbit 品牌升级进度记录

最后更新：2026-11-30

## 当前状态

- 阶段计划已写入：[`2026-11-28-orbit-brand-upgrade.md`](./2026-11-28-orbit-brand-upgrade.md)
- 产品实现：阶段 1–5 代码、网站与资源已完成。
- 阶段 1 的网格缩略图勾选图标仍保留系统强调色以维持对比度。
- 阶段 4 的网站与社交图只做静态资源检查，未启动浏览器或做视觉/GUI 验收。
- 阶段 5 的 DMG 背景执行了改动前后脚本类型检查、实际生成、像素采样、对比度计算与生成 PNG 目视检查；其中改动前类型检查、像素采样、对比度计算与目视检查超出用户“只保留改动后必要编译/类型检查”的边界（均为只读验证，未改产品代码）；未打包、签名、挂载 DMG，也未做 Finder/GUI 视觉验收。
- 当前工作树：`feature/orbit-brand-upgrade`。
- `dev` 长期用于测试开发并保持独立；本轮不将其合并到 `main`。

## 已确认决策

- 采用 Orbit 作为默认品牌方向；浅色主色 `#5145AE`，深色主色 `#AAA0FF`，界面按语义色使用。
- 产品名称继续为 SnapGlass；不直接使用含 “NewShot” 字样的字标或用户可见品牌名称。
- 保留 `com.snapglass.app`、签名身份、Sparkle feed / 公钥和现有数据路径。
- 菜单栏采用小尺寸单色标识，同时保留远程 scene 的静态布局与录制状态约束。
- 各实现阶段由 subagent 执行，主代理管理方向并验收；每阶段开工前先锁定细化计划。
- 准备阶段计划期间未改产品代码/资源；阶段实施按各阶段锁定范围执行，不做全项目基线/专项评测、测试套件或 GUI 自动化，不提交或发布。阶段 5 例外执行的改动前类型检查、像素采样、对比度计算与 PNG 目视检查已在该阶段记录中单独披露。

## 阶段进度

| 阶段 | 内容 | 状态 | 备注 |
|---|---|---|---|
| 1 | Orbit 语义色基础 | 完成 | 6 个 Swift 文件与 CHANGELOG 已按锁定范围修改；最终 Debug build 成功，详见验证记录 |
| 2 | 应用图标与菜单栏标识 | 完成 | 已更新 Orbit 应用图标与空闲态菜单栏模板标识；必要 Debug build 成功，详见阶段 2 验证记录 |
| 3 | 设置、关于与引导界面 | 完成 | 已复用 Orbit 应用图标/菜单栏标识并同步四语言图标描述；验收后修正回退符号与文案一致性，必要 Debug build 成功，详见阶段 3 记录 |
| 4 | 官网、favicon 与社交分享图 | 完成 | 中英文页面、favicon、404、OG 与仓库社交图已统一到 Orbit；新增本地导出脚本并完成尺寸/引用/静态检查，详见阶段 4 记录 |
| 5 | DMG 背景 | 完成 | 已按锁定清单重绘 Orbit 夜色背景；类型检查、生成、像素采样与对比度计算通过，其中数项超出最小检查边界，详见阶段 5 记录 |

## 阶段 1 实施记录

- 在 `DesignTokens.swift` 增加不透明的浅/深色自适应 `DS.Semantic.orbitAccent`（浅色 `#5145AE`，深色 `#AAA0FF`）。
- 只迁移偏好设置侧栏、资料库导航/条目选择、编辑器当前标签与工具选择状态；叠在任意截图缩略图上的网格勾选图标保留系统强调色以维持对比度。
- 保留清单外系统强调色、画布选框、标注颜色、录制/错误/成功/警告/更新状态，以及现有玻璃材质和降低透明度回退。
- 改动文件：`DesignTokens.swift`、`PreferencesView.swift`、`LibrarySidebar.swift`、`LibraryRows.swift`、`EditorWorkspaceView.swift`、`ToolPickerView.swift`、`CHANGELOG.md`。
- 验证：最终 SnapGlass Debug 编译与 `git diff --check` 均成功；测试套件、基线/专项评测及 GUI 均未运行。

## 阶段 1 验证记录

- `xcodegen generate` — 退出码 0；生成本地忽略的 `SnapGlass.xcodeproj/project.pbxproj`。输出含 “No base/debug/release/macOS settings found” 提示，随后报告 “Created project”。
- 首次构建命令 `xcodebuild -project SnapGlass.xcodeproj -target SnapGlass -configuration Debug -destination 'platform=macOS' -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/orbit-stage1-derived-data -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build` — 退出码 64；编译前被拒绝，错误要求使用 `-scheme`、`-testProductsPath` 或 `-xctestrun`。
- 诊断命令 `xcodebuild -project SnapGlass.xcodeproj -disableAutomaticPackageResolution -list` — 退出码 0；确认存在 `SnapGlass` scheme。输出显示外部依赖从 `(cached)` 获取并创建 working copy；未出现网络请求。
- 成功构建命令 `xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug -destination 'platform=macOS' -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/orbit-stage1-derived-data -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build` — 最终代码运行退出码 0，输出 `** BUILD SUCCEEDED **`。有一条非阻塞提示：未链接 `AppIntents.framework`，跳过 metadata extraction。项目配置的 SwiftLint build phase 随构建执行；未单独运行 lint。
- `git diff --check` — 退出码 0，无空白错误。
- 两份未跟踪阶段文档各通过 `git diff --no-index --check /dev/null <文件>`；无空白诊断，退出码 1 是因文件内容不同于 `/dev/null` 的预期差异状态。
- 最终复核（2026-11-29）：再次运行上述完整 Debug build，输出 `** BUILD SUCCEEDED **`、退出码 0；`git diff --check` 退出码 0，两份未跟踪文档空白检查均无诊断。
- 未运行测试套件、基线、专项评测、GUI/截图、签名/发行流程；未新增依赖、提交或推送。

## 阶段 2 实施记录

- 使用授权品牌包 `assets/logos/02-orbit.svg` 的批准 Orbit 图形更新 `AppIcon.svg`；保留 1:1 viewBox 比例，SVG 标题使用 SnapGlass，不引入品牌包中的 NewShot 字标。
- 新增 `scripts/generate-app-icons.swift`：以 `AppIcon.svg` 为唯一源，使用系统 AppKit 导出 iconset 的 16–1024px 十个 PNG，再调用 `/usr/bin/iconutil` 生成 `AppIcon.icns`，无第三方依赖。
- 新增简化的单色 `MenuBarOrbitMark.svg`（取景角框 + 叠层卡片）并加入 App bundle resources。`MenuBarStatusLabel` 只在 `.camera` 空闲态以 template rendering、16×16pt 显示；缺失/解码失败回退原 SF Symbol。其他状态符号、录制/更新点、无障碍 label/value、28pt 最小宽度、18pt 高度和静态布局未改。
- `Info.plist` 中 `CFBundleIconFile = AppIcon.icns` 未改；未改 CaptureCore 与其公共契约。
- 阶段 2 改动路径：`App/SnapGlass/Resources/AppIcon.svg`、`App/SnapGlass/Resources/AppIcon.iconset/`（现有 10 张 PNG）、`App/SnapGlass/Resources/AppIcon.icns`、`App/SnapGlass/Resources/MenuBarOrbitMark.svg`、`App/SnapGlass/Sources/MenuBar/MenuBarStatusLabel.swift`、`project.yml`、`scripts/generate-app-icons.swift`、`CHANGELOG.md`、本阶段计划与本进度文档。

## 阶段 2 验证记录

- `swift scripts/generate-app-icons.swift` — 退出码 0；依次生成 16、32、32、64、128、256、256、512、512、1024px PNG，并生成 `AppIcon.icns`。
- `sips -g pixelWidth -g pixelHeight App/SnapGlass/Resources/AppIcon.iconset/*.png` — 退出码 0；十张 PNG 的宽高均符合 iconset 文件名对应尺寸，最大图为 1024×1024。
- `file App/SnapGlass/Resources/AppIcon.icns` — 退出码 0；输出 `Mac OS X icon, 1127739 bytes, "ic12" type`。
- `swift -e 'import AppKit; let image = NSImage(contentsOfFile: "App/SnapGlass/Resources/MenuBarOrbitMark.svg"); print(image.map { "SVG loaded, size=\($0.size)" } ?? "SVG load unavailable")'` — 退出码 0；输出 `SVG loaded, size=(24.0, 24.0)`。
- `xcodegen generate` — 退出码 0；输出 `Created project at .../SnapGlass.xcodeproj`。有既存设置提示 `No "base"/"debug config"/"release config"/"macOS" settings found`；生成工程并用于后续成功编译。
- `grep -n 'MenuBarOrbitMark.svg' SnapGlass.xcodeproj/project.pbxproj project.yml` — 退出码 0；生成工程中存在资源引用、file reference 及 Resources build phase 条目。
- `grep -n -A1 'CFBundleIconFile' App/SnapGlass/Sources/Info.plist` — 退出码 0；仍为 `AppIcon.icns`。
- `xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug -destination 'platform=macOS' -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/orbit-stage1-derived-data -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build` — 退出码 0，输出 `** BUILD SUCCEEDED **`。非阻塞提示：未链接 `AppIntents.framework` 因此跳过 metadata extraction；未签名构建没有对已签 Sparkle 二进制 strip。
- `git diff --check` — 退出码 0，无空白错误。
- `git diff --no-index --check /dev/null <文件>` 分别检查 `MenuBarOrbitMark.svg`、`scripts/generate-app-icons.swift`、阶段计划和本进度文档 — 均无空白诊断；退出码 1 是未跟踪文件与 `/dev/null` 存在内容差异的预期结果。
- `python3 -c ...` 检查 `AppIcon.svg` 与 `MenuBarOrbitMark.svg` — 退出码 0，输出 `No NewShot text in Orbit SVG resources`。
- 未运行测试套件、基线/专项评测、App 启动、GUI/截图或独立评审；未执行签名/发行流程、未联网解析依赖，未提交/推送。
- 局限/剩余风险：未做视觉检查，16pt 下的实际像素辨识度与 ControlCenter 远程 scene 的 template 呈现未通过 GUI 验证；资源缺失回退已由代码分支与成功编译确认，但未在运行时模拟缺失资源。菜单栏资源打包路径已由 XcodeGen 生成工程条目确认，未启动 App。

## 阶段 3 实施记录

- 新增 `App/SnapGlass/Sources/DesignSystem/AppIdentityMarks.swift`：`AppIdentityMark` 读取 `NSApplication.shared.applicationIconImage`（阶段 2 生成的 bundle `AppIcon.icns`）用于应用身份入口；`MenuBarOrbitMarkView` 读取 bundle 内的 `MenuBarOrbitMark.svg`，设为模板图并缓存一次，用 Orbit 强调色渲染。资源缺失或解码失败时初版回退 `camera.fill`，验收后已修正为与菜单栏空闲态一致的 `camera.viewfinder`（见下节）；两者均为装饰性图标并对 VoiceOver 隐藏，不使用强制解包。
- 身份图标入口：关于卡片顶部由 `camera.viewfinder` 换为 bundle 应用图标；权限引导卡片顶部同样换为应用图标；偏好设置侧栏 `logoView` 由相机图标换为应用图标；关于页 `Website` 主按钮加 Orbit tint。更新卡片（`UpdatesPreferencesView`）未改。
- 菜单栏身份入口：欢迎引导的菜单栏示意图、截图流程示意图的强调色改为 `DS.Semantic.orbitAccent`，示意图中的相机换成菜单栏 Orbit 标识；菜单栏 coach 的 full/compact 布局使用同一标识，location 副标题改为不依赖图形形状的位置/身份描述（验收修正后为「SnapGlass 图标」）。
- 语义色入口：外观设置选项的图标、选中底色、描边与 `Selected` 标签，欢迎引导页脚当前页指示点，以及引导中的品牌图形高亮改用 `DS.Semantic.orbitAccent`；系统按钮、焦点、权限锁图标、录制红色与更新状态色保持原样。
- 功能类符号保留：`camera.viewfinder` 仍用于偏好设置“截图”分区、截图设置卡片标题、`Try a capture` 按钮；`viewfinder` 等截图/选区符号未替换。录制示意图未改。
- 本地化：四语言同步替换两条键，键名、行号与占位符保持一致；文案用位置与产品身份描述菜单栏入口，不绑定图形形状，不引入 “Orbit” 或 “NewShot” 用户可见名称。
- 改动路径：`App/SnapGlass/Sources/DesignSystem/AppIdentityMarks.swift`、`App/SnapGlass/Sources/Windows/AboutPreferencesView.swift`、`AppearancePreferencesView.swift`、`PreferencesNavigation.swift`、`WelcomeView.swift`、`GuidePages/GuidePages.swift`、`GuidePages/WelcomeGuideGraphics.swift`、`MenuBarCoachPanel.swift`、`App/SnapGlass/Sources/Permissions/PermissionGuideView.swift`、四份 `Localizable.strings`、`CHANGELOG.md`、本阶段计划与本进度文档。
- 未改 `project.yml`、`Info.plist`、Bundle ID、签名/DR、Sparkle、数据路径、权限逻辑或任何持久化键。

## 阶段 3 验证记录

- `xcodegen generate` — 退出码 0；输出 `Created project at .../SnapGlass.xcodeproj`，既有 “No base/debug/release/macOS settings found” 提示不变。生成工程后 `grep -n 'AppIdentityMarks.swift' SnapGlass.xcodeproj/project.pbxproj` 可见 Sources 条目。
- 首次 `xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug -destination 'platform=macOS' -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/orbit-stage1-derived-data -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build` — 退出码 0，输出 `** BUILD SUCCEEDED **`；用于验证主体改动。
- 将侧栏 `logoView` 纳入身份入口后再次运行同一构建命令 — 退出码 0，输出 `** BUILD SUCCEEDED **`。非阻塞提示仍为：未链接 `AppIntents.framework` 跳过 metadata extraction；未签名构建不 strip 已签名的 Sparkle 二进制。
- `bash scripts/check-localization.sh` — 退出码 0；四张表 `plutil` 解析通过，键集与占位符一致，源码引用的键均存在，无视图层 `String(localized:)`。
- `xcrun swift-format lint -p <8 个改动 Swift 文件> --configuration .swift-format` — 退出码 0。
- `git diff --check` — 退出码 0，无空白错误。
- `ls -l <DerivedData>/Build/Products/Debug/SnapGlass.app/Contents/Resources/{MenuBarOrbitMark.svg,AppIcon.icns}` — 退出码 0；两份资源均进入构建产物。
- `grep -rn -i 'camera icon|カメラアイコン|카메라 아이콘|相机图标' App/SnapGlass/Resources App/SnapGlass/Sources --include=*.strings --include=*.swift`（排除 `Routing/`）— 无输出、退出码 1；确认引导/coach 文案不再称菜单栏图标为相机。
- 未运行测试套件、基线、专项评测、GUI/截图或独立评审；App 未启动，未执行签名/发行流程，未联网解析依赖，未提交/推送。
- 局限/未验证：未做视觉检查；16pt/11pt 下的模板标识实际辨识度、coach 在深色/降低透明度/多屏下的渲染、较长副标题的自动换行高度、运行时资源缺失回退均未通过 GUI 验证。回退分支由代码路径与成功编译确认，未在运行时模拟缺失资源。

## 阶段 3 验收修正（2026-11-30）

- 问题：`MenuBarOrbitMarkView` 资源缺失时回退 `camera.fill`，而 `MenuBarStatusLabel` 的空闲态走 `RecordingMenuBarIndicator.camera.systemImage`，实际是 `camera.viewfinder`；两者不一致。同时「层叠窗口图标」依赖资源成功加载，回退时文案会误导。
- 修正 1：`MenuBarOrbitMarkView` 的回退符号改为 `camera.viewfinder`（regular），与菜单栏真实空闲态一致；视图文档注释同步说明符号来源。
- 修正 2：两条引导/coach 文案改为不绑定形状的位置与身份描述——`Look for the SnapGlass icon on the right, near the clock.` 与 `The SnapGlass icon in the menu bar opens everything.`；中/英/日/韩同步，键名、行号与占位符保持不变。
- 范围：仅 `AppIdentityMarks.swift`、`GuidePages.swift`、`MenuBarCoachPanel.swift`、四份 `Localizable.strings`、阶段计划与本进度文档；未改其他阶段代码、资源或配置。
- 验证：`bash scripts/check-localization.sh` — 退出码 0；`xcrun swift-format lint` 检查三个 Swift 文件 — 退出码 0；`xcodebuild -project SnapGlass.xcodeproj -scheme SnapGlass -configuration Debug -destination 'platform=macOS' -derivedDataPath /private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/orbit-stage1-derived-data -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build` — 退出码 0，输出 `** BUILD SUCCEEDED **`；`git diff --check` — 退出码 0。
- `grep -rn 'layered-window|层叠窗口|重なったウィンドウ|겹쳐진 창|camera.fill|camera icon'`（排除 `Routing/`）— 无输出、退出码 1，确认旧形状文案与旧回退符号已清除。
- 未运行测试套件、基线/专项评测、GUI/截图或独立评审；回退分支与文案仍未经 GUI 视觉验证，运行时缺失资源未模拟。

## 阶段 4 实施记录

- 只读复用 `App/SnapGlass/Resources/AppIcon.svg` 作为唯一图形源；未修改应用图标、菜单栏标识、Bundle ID、签名、Sparkle 或数据路径。
- `site/assets/favicon.svg` 重绘为 64×64 Orbit 标识：浅色瓦片、`#5145AE` 取景角框、`#AAA0FF` / 白色叠层卡片；保留 `role="img"`、`aria-label="SnapGlass"`，不含文字与版本号。
- 中英文站点 `site/index.html`、`site/en/index.html` 的头尾 `.logo-mark` 由旧内联太阳图标改为引用同一 `favicon.svg`，图片使用空 `alt` 并由相邻 SnapGlass 文本承担名称；补充 `og:image:alt` 与 `twitter:image:alt`。页面文案、导航、下载链接、主题脚本、响应式结构未改。
- `site/assets/styles.css` 将浅色强调色改为 `#5145AE`、深色改为 `#AAA0FF`，深色主按钮前景改为 `#0B0A14`；移除文字渐变，主按钮改纯色；下载卡片与背景微光收敛到 Orbit；`.logo-mark` 改为显示 favicon；新增 `:focus-visible` Orbit 焦点环。绿色可用状态、录制红色、现有布局、动效和 `prefers-reduced-motion` 保留。
- `site/og.html` 作为 1200×630 社交卡设计参考同步为 Orbit 配色与同一图形方向，标题/正文保持纯色，不含版本号。
- `site/404.html` 仅将浅/深色强调色更新为 `#5145AE` / `#AAA0FF`，并补充焦点轮廓；文案、链接和布局未改。
- 新增 `scripts/generate-social-images.swift`：无第三方依赖，读取 AppIcon.svg，用系统 AppKit/CoreGraphics 绘制同一套品牌卡片，输出 `site/assets/og.png`（1200×630）与 `Docs/images/social-preview.png`（1280×640）。脚本按高度缩放并居中，两张图均不含版本号；运行入口为 `swift scripts/generate-social-images.swift`。
- `Docs/RELEASE.md` 补充上述生成命令，并保留“两个文件仍需分别上传/部署”的现有说明；`CHANGELOG.md` 在 `[Unreleased] / Changed` 追加阶段 4 条目。
- 阶段 4 改动路径：`site/assets/favicon.svg`、`site/assets/styles.css`、`site/index.html`、`site/en/index.html`、`site/404.html`、`site/og.html`、`site/assets/og.png`、`Docs/images/social-preview.png`、`scripts/generate-social-images.swift`、`Docs/RELEASE.md`、`CHANGELOG.md`、本阶段计划与本进度文档。

## 阶段 4 验证记录

- `swift scripts/generate-social-images.swift` — 退出码 0；输出 `Wrote site/assets/og.png (1200x630)` 与 `Wrote Docs/images/social-preview.png (1280x640)`。生成脚本先经 `xcrun swift-format format -i` 格式化，再运行成功。
- `xcrun swift-format lint -p scripts/generate-social-images.swift --configuration .swift-format` — 退出码 0，无警告。
- `sips -g pixelWidth -g pixelHeight -g format site/assets/og.png Docs/images/social-preview.png` — 退出码 0；分别为 1200×630 与 1280×640，格式均为 PNG。
- `file site/assets/og.png Docs/images/social-preview.png` — 退出码 0；均为 8-bit/color RGBA、non-interlaced PNG。
- Python 静态检查 — 退出码 0；favicon SVG 可解析；中英页面各保留 2 处 favicon logo 引用与 favicon link；OG/Twitter 图片路径为 `assets/og.png`，尺寸 meta 为 1200×630 且 alt 存在；站点文件无 “NewShot” 与旧蓝紫强调色；CSS 含 `#5145AE`、`#AAA0FF`、深色前景 `#0B0A14` 与 `:focus-visible`。
- 对比度静态计算：浅色强调色对浅背景 6.86:1，白字对 `#5145AE` 7.47:1；深色强调色对深背景 8.75:1，`#0B0A14` 对 `#AAA0FF` 8.60:1；浅色 muted 正文 5.83:1，深色 muted 正文 7.78:1。
- `git diff --check` — 退出码 0，无空白错误。
- 三个未跟踪文件（生成脚本、阶段计划、本进度文档）分别执行 `git diff --no-index --check /dev/null <文件>` — 均无空白诊断；退出码 1 是文件内容不同于 `/dev/null` 的预期差异状态。
- 生成后人工查看两张 PNG 的构图与裁切，未见文字溢出或素材错位；未做浏览器渲染、浅/深色页面截图、favicon 标签页实看或社交平台抓取验收。
- 本阶段未改 Swift App 源码，因此未运行 SnapGlass Debug 编译；生成脚本通过实际执行完成编译/运行检查。
- 未运行测试套件、基线、专项评测、GUI/截图或独立评审；未上传社交图、未提交/推送/合并；未联网或新增依赖。
- 局限/未验证：网站浅/深色实际渲染、键盘焦点在浏览器中的最终外观、favicon 在 16px 标签页的辨识度、OG/Twitter 与 GitHub Social Preview 的抓取缓存和上传结果均未验证；社交图生成脚本的字体渲染依赖当前 macOS 系统字体，跨系统版本可能有细微字距差异。

## 阶段 5 实施记录

- 改动前只读核对 `scripts/dmg-settings.py` 与 `scripts/generate-dmg-background.swift`：窗口 800×500pt、`icon_size = 128`、`icon_locations` 为 `SnapGlass.app (180, 255)` / `Applications (620, 255)`（Finder 顶左坐标）；背景坐标系原点在左下，故图标中心 y = 500 − 255 = 245，与现有箭头 y=245 对齐。
- 只改生成脚本；`scripts/dmg-settings.py` 与 `scripts/package-dmg.sh` 保持原样，未改窗口、图标坐标、Applications symlink、格式、卷标、打包流程、版本号或发布配置。
- 背景仍为 800×500pt @2x（1600×1000px）；标题 `(160, 408, 480, 52)`、副标题 `(160, 376, 480, 28)`、箭头 310→490 @ y=245、提示 `(240, 116, 320, 28)` 与三句文案全部保持原位。
- 视觉改为克制的 Orbit 夜色：底色 `#08080A → #141128 → #1E1840`、angle 18；移除旧散点；顶部光晕中心 `(400, 520)`、半径 210pt（底缘 y=310，不进入图标区）；三条椭圆轨道 720×260 / 600×210 / 480×160，中心 `(400, 500)`，`#AAA0FF` alpha 0.05 / 0.07 / 0.09；标题块外四角取景角标矩形 `(148, 366, 504, 104)`、16pt 臂长、1.5pt、alpha 0.18；箭头改 `#C9C4FF` alpha 0.90。轨道弧线与角标位于 y ≥ 366；光晕底缘 y=310（边缘 alpha 为 0），采样确认图标带亮度未受影响，全部装饰未进入图标占位、Finder 文件名标签区或提示文字区。
- 文案字体、字号、颜色不变；未新增或修改用户可见文案，因此未改本地化。
- 改动路径：`scripts/generate-dmg-background.swift`、`CHANGELOG.md`、本阶段计划与本进度文档；未改签名身份、Bundle ID、安装路径、Sparkle、数据路径或升级身份。

## 阶段 5 验证记录

- `xcrun swiftc -typecheck scripts/generate-dmg-background.swift`（改动前基线；超出用户只要求改动后检查的边界）— 退出码 0。
- 改动后同一类型检查命令 — 退出码 0。
- `xcrun swift-format lint -p scripts/generate-dmg-background.swift --configuration .swift-format` 首轮 — 退出码 0，但报告 `NSGradient(colorsAndLocations:)` 两处换行警告；执行 `xcrun swift-format format -i` 修正（退出码 0），再次 lint — 退出码 0、无警告。
- `xcrun swift scripts/generate-dmg-background.swift <临时路径>` — 退出码 0；生成 `/private/var/folders/ks/flqyrh0j5wvf2t7v4s7lcnz0b5tfzv/T/opencode/orbit-stage5-background.png`。
- `sips -g pixelWidth -g pixelHeight -g format <临时 PNG>` — 退出码 0；`1600×1000`、`png`。
- `file <临时 PNG>` — 退出码 0；`PNG image data, 1600 x 1000, 8-bit/color RGBA, non-interlaced`。

以下生成后像素采样、对比度静态计算与 PNG 目视检查同样超出用户“只保留改动后必要编译/类型检查”的边界；均为只读验证，未改产品代码：

- 用系统 AppKit 采样生成图（临时脚本，未入库）— 退出码 0，输出 `SAMPLE_OK`：图标与 Finder 标签区最大相对亮度左 0.0085、右 0.0187（阈值 < 0.06）；箭头区 0.5618（> 0.5）；装饰区 0.0425（< 0.5，确认装饰未压过文字）。
- 对比度静态计算 — 白色标题对最亮底色/光晕峰值最低 11.92:1；白 72% 副标题最低 6.97:1；白 78% 提示最低 7.92:1；箭头 `#C9C4FF` 90% 对最亮底色 8.49:1；均高于 4.5:1，标题高于 7:1。
- 人工查看生成的 PNG：标题、箭头、拖放提示位置正常，轨道弧线与角标保持在标题区，未见文字溢出或装饰进入空白图标带。
- `git diff --stat -- scripts/generate-dmg-background.swift scripts/dmg-settings.py scripts/package-dmg.sh` — 只有生成脚本发生变化（68 插入 / 19 删除）；`git diff -- scripts/dmg-settings.py scripts/package-dmg.sh` 无输出、退出码 0。
- `git diff --check` — 退出码 0；两份未跟踪文档分别执行 `git diff --no-index --check /dev/null <文件>`，无空白诊断，退出码 1 是文件内容不同于 `/dev/null` 的预期差异状态。
- 未打包、签名、挂载或安装 DMG；未启动 Finder/GUI，未做浅/深色 Finder 外观与真实图标叠加的视觉检查；未运行全项目测试套件、全项目基线评测、项目既定专项评测或独立评审。阶段 5 实际额外执行了改动前脚本类型检查、生成后像素采样、对比度静态计算与 PNG 目视检查，超出用户“只保留改动后必要编译/类型检查”的边界；这些检查均为只读，未改产品代码。未联网、未新增依赖、未提交/推送/合并。
- 局限/未验证：Finder 在浅/深色系统外观下如何绘制文件名标签、128px 实际图标与角标/箭头的叠加观感、Retina 缩放与 dmgbuild 写入 DMG 后的最终呈现均未验证；背景沿用旧深色画布极性，未新增浅/深色自适应变体。上述额外的采样与对比度检查只覆盖本次背景输出，不构成全项目基线或独立评审。

## 基线与环境记录

- 写入文档前工作树干净，当前分支为 `feature/orbit-brand-upgrade`。
- 当时 HEAD、`main` 与 `dev` 均为 `eac8c0a5881dc3bd95a43bd1ccb96c6804d8782d`；`main...dev` ahead/behind 为 `0 0`。
- 已核对品牌包、App / 网站 / DMG 入口与项目文档惯例；没有改动应用、网站或品牌资源。
- 写入初始计划时 `SnapGlass.xcodeproj/project.pbxproj` 不存在、`xcodegen` 可用；本阶段已按计划生成本地忽略的工程文件。
- 初始计划准备轮次未运行构建、测试、基线评测、GUI 自动化或发布流程；阶段 1 的实际验证见上节。

## 初始计划落盘验收

- [x] 初始写入后两份文档内容回读完成。
- [x] 初始写入的两份新增文件分别通过 `git diff --no-index --check /dev/null <文件>` 空白检查。
