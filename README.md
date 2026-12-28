<h1 align="center">NewShot</h1>

<p align="center">
  <strong>不止于截图。截取、处理、分享。</strong><br>
  <sub>macOS 源码公开截图 · 滚动截图 · OCR · 条码 · 录屏与录音<br>离线优先 · 无遥测 · Apple Vision 本地识别</sub>
</p>

<p align="center">
  <a href="README.en.md">English</a> ·
  <a href="https://blackkcold.github.io/newshot/">官网</a> ·
  <a href="https://github.com/blackkcold/newshot/releases/latest">下载</a> ·
  <a href="CHANGELOG.md">更新日志</a> ·
  <a href="Docs/PRIVACY.md">隐私</a>
</p>

<p align="center">
  <a href="https://github.com/blackkcold/newshot/releases/latest">
    <img src="https://img.shields.io/github/v/release/blackkcold/newshot?style=flat-square&label=release" alt="最新版本">
  </a>
  <a href="https://github.com/blackkcold/newshot/releases">
    <img src="https://img.shields.io/github/downloads/blackkcold/newshot/total?style=flat-square&label=downloads" alt="下载量">
  </a>
  <a href="https://github.com/blackkcold/newshot/actions">
    <img src="https://img.shields.io/github/actions/workflow/status/blackkcold/newshot/ci.yml?style=flat-square&label=CI" alt="CI">
  </a>
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/license-MITNC--1.0-blue?style=flat-square" alt="MITNC-1.0 License">
  </a>
  <a href="https://www.apple.com/macos/">
    <img src="https://img.shields.io/badge/macOS-13.0%2B-blue?style=flat-square" alt="macOS 13.0+">
  </a>
  <a href="https://swift.org">
    <img src="https://img.shields.io/badge/Swift-6.0-orange?style=flat-square" alt="Swift 6">
  </a>
</p>

<p align="center">
  <a href="https://github.com/blackkcold/newshot/releases/latest">
    <img src="https://img.shields.io/badge/下载最新版-DMG%20%C2%B7%20Universal-blue?style=for-the-badge&logo=apple" alt="下载 NewShot">
  </a>
</p>

---

<p align="center">
  <img src="Docs/images/readme/shelf.png" alt="NewShot 截图架与选区动作栏：最近截图挂在屏幕边缘，拖出即成为文件" width="860">
</p>

<p align="center"><sub>截图完成 → 挂上<strong>截图架</strong>，选区旁出现动作栏 → 拖进聊天窗口或 Finder，整个过程不用打开文件夹。</sub></p>

---

NewShot 是本项目现名（原 SnapGlass），已有安装与更新路径见[改名记录](CHANGELOG.md)。在 Mac 上需要滚动网页截图、本机 OCR、标注或录屏时，可先体验[官网](https://blackkcold.github.io/newshot/)或查看下方的实际操作。

## 为什么是 NewShot

系统截图给你一张图片，NewShot 给你一条完成后的工作流：

- **截图架**：最近几张截图挂在屏幕边缘。拖动排序，拖出架体就是一个真实文件——直接落进 Finder、浏览器上传区、微信 / 飞书 / Slack，不用先保存到桌面。
- **识别完就能办事**：OCR 在本机跑。识别到验证码、链接或邮箱时，提示条直接给出「复制验证码 / 打开链接 / 发邮件」。
- **分享外观**：背景、留白、圆角、投影、描边在编辑器里实时预览；复制出去就是一张能直接发的图。
- **数据不离开本机**：Apple Vision 离线识别，历史记录 AES-256-GCM 加密，没有遥测，没有后台上传。

---

## 30 秒上手

1. 下载 DMG，把 **NewShot** 拖进「应用程序」。
2. 首次打开若被系统拦截：**系统设置 → 隐私与安全性 → 仍要打开**。
3. 授予「**屏幕录制**」权限——截图、滚动截图、录屏和系统声音都依赖它。
4. 按 <kbd>⌘</kbd>+<kbd>⇧</kbd>+<kbd>1</kbd> 框选；松开鼠标后，动作栏会给出复制、编辑、置顶、识别条码等去向。

> **试一试**：把 [`Docs/demo/ocr-sample.png`](Docs/demo/ocr-sample.png) 拖进 NewShot。图里有一个取件码、一个链接和一个邮箱，识别后应该直接出现「复制验证码」等动作。

<p align="center">
  <img src="Docs/images/readme/action-bar.png" alt="选区动作栏：复制图片、识别条码、编辑截图、置顶图片" width="760">
</p>

<p align="center"><sub>选区松手后出现的动作栏，四个常用去向都带快捷键。</sub></p>

---

## 功能

### 快捷菜单：指针旁边，八个动作

按一下 <kbd>⌃</kbd> + <kbd>⌥</kbd> + <kbd>Space</kbd>，菜单就在指针所在的屏幕上展开：

<p align="center">
  <img src="Docs/images/readme/quick-menu.png" alt="快捷菜单示意图：八个动作沿圆周排列，背景是实时窗后模糊" width="860">
</p>
<p align="center"><sub>示意图：八个动作沿圆周排列，中心是死区；实际背景是实时窗后模糊。</sub></p>

- **八个动作沿圆周排列**：区域、窗口、全屏、录屏、录音、剪贴板 OCR、截图架、历史，全部复用现有入口，旧快捷键不变。顺序与数量可配，最少 4 项。
- **方向高亮，中心死区**：指针指向哪一项，哪一项就亮起、其余退灰，中心显示动作名；指针停在中心圈里不选中任何项，避免误触。
- **动作先离屏，再执行**：确认后菜单先关闭并等一帧，然后才触发动作，所以区域、窗口、全屏截图与录屏都不会把菜单拍进画面。
- **实时窗后模糊**：背景直接模糊桌面本身，不截图、不申请屏幕录制权限；系统不支持时会回退到系统材质，并在中心显示一行提示。
- **尺寸与模糊可调**：紧凑 / 标准 / 大三档，模糊强度 10–36 连续可调；小屏上自动收敛到可用尺寸。
- **鼠标、键盘、VoiceOver 都能用**：方向键换向、Return 确认、数字键直达；Esc 或点击空白关闭且不执行。

### 截图与滚动截图

- 矩形区域、自由圈选、窗口、全屏、所有显示器、手动滚动截图，主路径基于 ScreenCaptureKit。
- 选区实时十字准线；松开鼠标即出动作栏，选区仍可拖动、八向缩放、方向键微调。
- 支持多显示器与混合缩放；默认 Retina 像素，可切换标准 1x。
- 输出 PNG / JPEG，JPEG 质量可调；透明内容强制 PNG。
- **滚动截图**：选窗口或区域后逐帧采集，滚动窗口再点「截取下一帧」；画面没变化会提示重试，达到尺寸上限时结束拼接会保留已采集部分。
- **所有显示器截图**：紧凑横向 / 纵向或按物理排列，间隙 0–64pt，可合并一张或每屏一张。

### 截图架：截图之后不用找文件

最近截图按完成顺序挂在屏幕边缘，随时取用：

- **拖动排序**：架内左右拖动即改变顺序，松手落位。
- **拖出成文件**：把卡片拖出架体，立刻变成系统文件拖拽，可直接落进 Finder、浏览器上传区、微信 / 飞书 / Slack 等聊天窗口。
- **键盘模式**：<kbd>←</kbd><kbd>→</kbd> 选择、<kbd>↵</kbd> 复制、<kbd>空格</kbd> 进编辑器、<kbd>⌘</kbd>+<kbd>S</kbd> 另存为、<kbd>⌫</kbd> 移除、<kbd>Esc</kbd> 退出。
- **跨屏跟随**：指针切到另一块显示器并短暂停留，截图架会淡出 / 淡入跟随。
- **不挡路**：空闲时缩成一条细把手，指针停留才展开；可调数量、卡片高度、透明度、贴边位置。
- <kbd>⌘</kbd>+<kbd>B</kbd> 打开分享外观面板，<kbd>⇧</kbd>+<kbd>B</kbd> 快速切换模板。

<p align="center">
  <img src="Docs/images/readme/shelf-drag.png" alt="截图架内拖动排序，圆角虚线标出排序区" width="760">
</p>

<p align="center"><sub>架内拖动：圆角虚线标出排序区，松手落位；拖出架体就变成系统文件拖拽。</sub></p>

<p align="center">
  <img src="Docs/images/readme/shelf-keyboard.png" alt="截图架键盘模式高亮当前选中的截图" width="760">
</p>

<p align="center"><sub>键盘模式：← → 选择、↵ 复制、空格进编辑器、⌘S 另存为。</sub></p>

### 标注编辑器与分享外观

- 8 种工具：箭头、矩形、文本、画笔、高亮、模糊、裁剪、取色器。
- 完整撤销 / 重做；矩形默认线框，可显式填充。
- 选择工具下能直接框选 OCR 文本，复制或转为标注。
- 裁剪支持移动、缩放、确认后执行。
- 取色器悬停显示 hex 与 RGB，单击复制单色，拖拽取区域平均色与主色；取色历史可在历史窗口的「颜色」分段网格浏览、按 hex 过滤。
- **分享外观**：背景模板、留白、圆角、投影、描边宽度与颜色；画布实时绘制，支持导出预览与大图预览；复制菜单区分「分享图」与「原图」。
- <kbd>⌘</kbd>+<kbd>1</kbd> 回到图片像素 1:1，缩放时保持光标下的图片点。

<p align="center">
  <img src="Docs/images/readme/share-appearance.png" alt="编辑器分享外观：背景、留白、圆角、投影与描边实时预览" width="860">
</p>

<p align="center"><sub>分享外观在画布上实时预览；背景、留白、圆角、投影与描边都能调。</sub></p>

### 窗口截图美化

窗口截图默认带**圆角与柔和投影**，粘贴到文档或聊天里就是一张能直接发的图，不用再进编辑器加工。

- 投影与圆角按屏幕倍率等比生成。
- 可在「设置 → 截图 → 图像」关闭。
- 只在窗口截图生效；区域、全屏、滚动截图保持原始像素。

<p align="center">
  <img src="Docs/images/readme/window-styled.png" alt="窗口截图自带圆角与柔和投影" width="620">
</p>

<p align="center"><sub>窗口截图默认带圆角与投影，粘贴到文档里就是一张能直接发的图。</sub></p>

### OCR 与智能动作

- Apple Vision 本地识别，完全离线；超大图自动分块并合并坐标。
- 开发者模式可对比 Vision 与 Tesseract 双引擎。
- 识别结果一键复制；开启「保存完整 OCR 文字」后可按全文搜索历史。
- **智能动作**：识别到链接、邮箱或六位验证码时，提示条直接给出「打开 / 发邮件 / 复制验证码」，不用手动选中再复制。

<p align="center">
  <img src="Docs/images/readme/ocr-actions.png" alt="识别到验证码时提示条直接给出复制按钮" width="560">
</p>

<p align="center"><sub>识别到验证码 / 链接 / 邮箱时，提示条直接给出对应动作。</sub></p>

### 条码与二维码

- QR / Code128 / EAN / PDF417 / Aztec / DataMatrix。
- 选区动作栏按 <kbd>S</kbd> 直接识别，不进编辑器、不落历史。
- 结果浮层可复制单条或全部，http(s) 链接一键打开；<kbd>R</kbd> 实时重截，能跟上动画码。
- 截图后自动检测，一键复制内容。

### 置顶

- 选区阶段按 <kbd>⌘</kbd>+<kbd>P</kbd>，或点动作栏「置顶图片」。
- 拖动移动；右下角等比缩放；滚轮 / 捏合缩放；<kbd>⌥</kbd>+滚轮调透明度。
- 悬停出现工具条：不透明度、对数缩放滑杆（10%–800%）、1:1 与「适应屏幕」。
- 右键可复制图片、复制文字（OCR）、适应屏幕、关闭全部。
- 双击、<kbd>Esc</kbd> 或 <kbd>⌘</kbd>+<kbd>W</kbd> 关闭；置顶内容不会出现在录屏或后续截图里。

### 录屏与录音

- **录屏**：单显示器、单窗口、显示器内区域三种来源；可选系统音频，输出 MP4。
- **录音**：系统声音、麦克风或两者组合；单轨混音与来源分轨，输出 M4A。
- **原子发布**：先写临时文件，成功后才落盘，不会覆盖同名旧文件。
- **录制 HUD**：倒计时、计时、保存、失败、「未收到画面」各自独立状态；可调不透明度、悬停恢复、录制范围红框、完成后在 Finder 显示。
- **可恢复**：每 10 秒 checkpoint，崩溃后最多丢失约 10 秒；单段上限 59 分钟；失败或取消的材料可登记恢复。
- **不会无限录**：首帧 / 首样本 / 音频存活租约与主线程看门狗，界面停止响应时会自行停止并保存。
- 录制中菜单栏显示静态状态；退出前会确认未保存的录制。

<p align="center">
  <img src="Docs/images/readme/recording-hud.png" alt="录屏 HUD：录制范围红框与胶囊控制条" width="860">
</p>

<p align="center"><sub>录制范围红框不进画面；胶囊 HUD 显示计时与停止。</sub></p>

> [!NOTE]
> 录制成品与恢复媒体**未加密**，请按内容敏感程度选择输出目录，并自行管理同步或备份。

### 历史与隐私

- 历史记录使用 **AES-256-GCM** 本地加密，密钥只存在本机（`0600` 权限文件）。
- 默认策略：截图 7 天 / 100 条；OCR 文本 30 天 / 500 条；缩略图 90 天 / 1000 条。
- 完整 OCR 文本默认**不保存**；导出历史时支持邮箱、电话、身份证号等脱敏。
- 没有后台网络请求；只有你主动检查更新、下载 Tesseract 语言包，或明确开启自动检查更新时才会联网。
- 不读取系统钥匙链；不采集遥测；置顶面板仅存在内存，并设置为不出现在录屏与后续截图中。

## 本机智能（Intelligence）

> [!IMPORTANT]
> 本节说明本公开核心中的本机智能实现。所有开关默认关闭，只有用户逐项开启才生效；真实屏幕、权限与长时运行验收由用户完成。

一句话：截图后可以「摘一下」临时带走，换页还能再摘；已保存的录音、录屏和截图可以在本机起标题、按内容找回。所有开关默认关闭，云端与订阅在 本公开核心中不存在。

**在哪里打开**

设置（<kbd>⌘</kbd> + <kbd>,</kbd>）→ 侧栏 **智能截图增强**。这一页按「本机增强 / 云端增强 / 实验功能」分组，默认关闭；每个功能都带示意图与简短说明，只有你自己打开才会生效，父开关关闭时依赖它的子项会一并关闭。**截图快捷操作**开启后会在截图时按本机识别结果（表格、二维码/条码、验证码、链接、邮箱或文字）动态显示可用操作，没有识别到内容时不显示任何额外选项；**按画面查找相似图片**仍是实验占位，仅在开发者模式/测试构建显示且不可开启。Cloud 两项需要配置托管服务（见下）。表格自动化识别在本公开构建中默认锁定/不可用，需要安装通用能力扩展并获得授权；其他本机增强保持免费可用。

| 打开这个 | 才能用 |
|---|---|
| Lift a capture without saving it | 摘取，以及依赖它的再摘同处、局部选择、收一组 |
| Search inside this library | 内容检索，以及保存可检索文本 |
| Name new recordings on this Mac | 本机自动标题 |
| Use speech recognition on this Mac | 本机语音识别（首次打开才弹系统权限） |

页底 **关闭全部增强功能** 一次关闭全部选择；它不删除文件、录屏或你写过的名字。关闭后，依赖这些授权的索引与自动标题会被清除；你手写或从建议里保留的名字不受影响。

**摘取（Lift）**

- 区域截图松手后，动作栏末端多一个 **Lift**。它只读取你刚确认的这块选区：不写截图架、不写历史、不写剪贴板、不跑自动 OCR。无法在原位右扩、会压到选区手柄时，按钮退到原下拉菜单里，不会挤坏旧按钮。
- 下拉里的 **Collect a Group** 会直接收下：还没有组时建立临时组，已有组时加入当前组。手边卡的主按钮在已有组时显示 **Add to Group**。
- 截图架卡片在足够大且悬停时出现 **Lift**，右键菜单也有；取的是卡片当前显示的版本。卡片被移除或重绘后，对应临时副本失效。
- 临时内容只在内存：关闭卡片、退出、锁屏、显示器睡眠都会清除；切换 Space 只隐藏表面，内容保留，可从菜单栏「当前摘取 / 当前收集」找回。空闲 15 分钟或从建立起 60 分钟也会到期。**没有恢复文件。**
- 一组最多 8 张；整组压缩内容 ≤64 MiB、缩略图 ≤8 MiB、单张解码 ≤16 Mpx。到上限会停止加入，不删除已有项。
- 拖出前必须等预览就绪。拖出的是重新编码的 PNG，文字内容则是纯文本；不附原图路径、EXIF 或隐藏文本。**已经交给其他 App 或系统剪贴板的副本无法撤回。**
- 录音或录屏期间不允许摘取。取图前（快照预截、区域实时、全屏、窗口、所有显示器、滚动、扫码重截）都会先隐藏截图架、临时卡与核对板，并确认确实离屏；拿不到租约就放弃，而不是「先拍一张再说」。此时快照模式显示「静态快照失败。请重试，或切换为实时画面」，实时模式只是没有取色样本。

**临时组与核对板**

- 收下第一张后出现本组条：`N 张 · 再摘同处 · 查看 · 更多`。它与截图架是独立会话：隐藏截图架不会清空组，清空组也不会删截图架。
- **再摘同处**只在同一显示器、屏幕几何未变、仍在可见范围内时复用上一张的框；不预截、不取色、不扫码，确认 **Add to Group** 才取图。跨屏或几何变化会要求重新框选，不自动重截。
- **查看**打开核对板：左侧来源、右侧列和值；先列疑点（缺项、单位不一致、待核对），点格子回到原行。默认只导出已核对内容；「只取已核对」保留空格，不填猜测值。
- **Ask About Selection** 在本公开核心中没有可用宿主，因此不显示入口。

**资料库内容检索**

- 资料库搜索框旁的菜单可在 **Titles**（原行为，默认）和 **Content** 之间切换。
- 先打开 **Content Search**，再切到 Content。索引只在本机、只匹配已授权范围，搜索时不会联网。
- 启用后只自动处理**新成品**；之前的截图和录屏要在 **Index status** 里选范围手动重建（整个资料库、选中项、最近 7 天、最近 30 天）。
- 截图正文来自历史里保存的 OCR 文本；关闭「保存完整 OCR 文字」时，旧截图通常搜不到正文。受保护截图、离线或未完成的录屏不进入检索。
- 索引状态会说明「多少项可搜、多少项未处理、多少项被排除」。空结果只代表当前范围没有命中，不代表事情没发生。
- **Index status → Clear index** 只删本机派生数据，不删截图、录屏原件，也不删你在资料库名称字段里手写的名字。注意它会移除派生标题层，包括你从建议里保留的名字；清掉后可以重建。
- 关闭 Content Search 会隐藏并清除它产生的正文与索引；若自动命名仍开着，标题可以保留。

**本机标题**

- 新录音 / 录屏在成功保存后，才可能在本机生成一个短标题；失败、取消、恢复材料不参与。
- 你写的名字优先。自动标题存在**单独的加密覆盖层**，不写进 `recording-library.json`，也不改文件名、文件夹或你手写的字段。
- 行上 ✨ 表示本机建议，✏️ 表示你保留或写下的名字。菜单可 **Why this name**、**Keep this name**、**Reset name to date**、**Don't suggest a name**。
- **Why this name** 只引用本机已保存的片段；没有可引用的原文时会明确为空。

**语音**

- 只有你打开语音开关才会请求系统「语音识别」权限；不会在启动、停止录制或恢复开关时弹窗。
- 只使用设备端识别；语言或离线模型不可用时直接关闭语音路径，不偷偷改用云端，也不在后台下载大模型。
- 关掉开关**不会**撤销系统权限；要撤销请到「系统设置 → 隐私与安全性 → 语音识别」。在系统设置里撤销后，应用会把开关关掉。

**云端与订阅**

- 本公开核心**没有**托管服务：没有 endpoint、区域、账号、登录、购买、恢复或计费流程。Cloud 两个开关显示为不可用；Subscription 卡显示「Hosted service is not connected」，购买 / 恢复按钮禁用。
- 除表格自动化识别外，其他本机功能不依赖订阅。表格自动化识别（捕获表格动作、识别/核对板、内联/完整编辑、列管理、复制/导出/拖拽与引擎设置）自 1.20.0 起通过通用能力扩展授权；本公开构建默认锁定/不可用，设置卡片显示中性说明并禁用引擎选择，不出现购买或解锁入口。截图、OCR、标注、条码、资料库、命名/检索、摘取与本地 Flow 等仍免费、本机、不上云。
- 若未来接入，代码侧只接受「先报价、后派发」：证据由你选择，单次最多 5 张，保留类别只接受 `none` / `ephemeral`；本公开核心这些路径没有实际运行。

**已知局限（不要当成已完成）**

- **Compare images by appearance** 与 **Suggest a next step after a capture** 在本版不可用、不能开启：前者没有视觉特征生产与匹配，后者没有独立建议引擎。保留条目是为了让未来版本识别已存的选择，不代表本版会分析内容或产生相似检索。
- 不做自动全库索引；旧素材必须手动重建。
- 再摘同处只支持同屏同几何，不跟踪窗口移动。
- 派生数据达到 256 MiB 上限时按最旧记录回收派生内容，不动原件。
- 这些能力尚未完成真机权限、长时录制、真实目标 App 拖放、四语言与完整测试验收。

---

## 使用场景

- 从**不可选中文本的 PDF**、视频会议共享屏、在线课程里提取文字。
- 截图后**直接标注**发群，或**窗口截图直接美化**后贴进文档。
- 识别截图里的**二维码与条码**并打开链接。
- 把最近几张截图**拖进聊天窗口**，不用先保存到桌面。
- 用**滚动截图**保存长文章、聊天记录、代码 diff。
- 用**录屏 + 系统音频**录一段演示，或用**录音**留下会议要点。

---

## 快捷键

| 操作 | 快捷键 |
|------|--------|
| 区域截图 | <kbd>⌘</kbd> + <kbd>⇧</kbd> + <kbd>1</kbd> |
| 窗口截图 | <kbd>⌘</kbd> + <kbd>⇧</kbd> + <kbd>2</kbd> |
| 全屏截图 | <kbd>⌘</kbd> + <kbd>⇧</kbd> + <kbd>3</kbd> |
| OCR 识别 | <kbd>⌘</kbd> + <kbd>⇧</kbd> + <kbd>O</kbd> |
| 置顶当前选区 | <kbd>⌘</kbd> + <kbd>P</kbd> |
| 选区识别条码 | <kbd>S</kbd> |
| 条码重新截屏识别 | <kbd>R</kbd> |
| 截图架分享外观 | <kbd>⌘</kbd> + <kbd>B</kbd> |
| 快速切换分享外观模板 | <kbd>⇧</kbd> + <kbd>B</kbd> |

截图架键盘模式（在架子的菜单里开启）：

| 操作 | 按键 |
|------|------|
| 选择上一张 / 下一张 | <kbd>←</kbd> / <kbd>→</kbd> |
| 复制 | <kbd>↵</kbd> |
| 打开编辑器 | <kbd>空格</kbd> |
| 另存为 | <kbd>⌘</kbd> + <kbd>S</kbd> |
| 移除 | <kbd>⌫</kbd> |
| 退出键盘模式 | <kbd>Esc</kbd> |

全局截图与 OCR 热键可在「设置 → 快捷键」中修改；置顶快捷键是选区上下文快捷键，不会注册为全局热键。录音快捷键默认不绑定，可在设置中指定。

---

## 下载、校验与更新

前往 [Releases](https://github.com/blackkcold/newshot/releases/latest) 下载：

| 文件 | 用途 |
|------|------|
| `NewShot-vX.Y.Z.dmg` | 安装包（Universal：Apple Silicon + Intel） |
| `NewShot-vX.Y.Z.dmg.sha256` | SHA-256 校验文件 |
| `appcast.xml` | Sparkle 自动更新源，应用自行读取，无需手动下载 |

```bash
# 校验下载的 DMG
shasum -a 256 -c NewShot-*.dmg.sha256
```

> [!WARNING]
> NewShot 使用固定的自签名证书，没有 Apple Developer ID，因此首次安装需在「系统设置 → 隐私与安全性」中允许打开。
> 固定证书让后续版本通过 Sparkle 原地更新，不再重复这一步；从 1.4.x 升到 1.5.0 时屏幕录制授权会重置一次。
> 截图、滚动截图、录屏与系统声音都需要「屏幕录制」权限。

---

## 常见问题

<details>
<summary><strong>首次打开提示「无法验证开发者」怎么办？</strong></summary>

打开「系统设置 → 隐私与安全性」，在安全性区域点「仍要打开」，然后再次确认。NewShot 没有 Apple Developer ID，这是自签名应用的正常首次流程；固定证书让后续自动更新不再重复授权。

</details>

<details>
<summary><strong>需要哪些系统权限？</strong></summary>

- **屏幕录制**：截图、滚动截图、录屏与系统声音。
- **麦克风**：仅在选择麦克风作为录音来源时需要。
- **语音识别**（本公开核心，未发布）：仅在你于「设置 → 智能截图增强」打开本机语音开关后，用于设备端转录；不会上传音频。

权限被拒绝时只禁用对应功能，不影响其他能力；可随时在系统设置中修改。关闭本机语音开关不会撤销系统权限，需要到系统设置单独撤销。

</details>

<details>
<summary><strong>截图或文字会被上传吗？</strong></summary>

不会。截图由 ScreenCaptureKit 在本机捕获，OCR 使用 Apple Vision 本地框架，条码使用本地 Vision barcode。没有遥测，没有后台网络请求。

本机智能同样不联网：标题、内容检索和语音识别都在本机完成，语音走设备端模型。云端两个开关在 本公开核心没有配置，无法打开，也不会发生上传或计费。当前版本只在以下情况联网：你主动检查更新、你主动下载 Tesseract 语言包，或你明确开启「自动检查更新」（每天最多一次）。更新包与 feed 都经过 EdDSA 签名校验。

</details>

<details>
<summary><strong>历史记录和录屏文件存在哪里？</strong></summary>

- 截图原图：`~/Library/Application Support/SnapGlass/History/v2/images/`（AES-256-GCM）
- OCR 文本：`~/Library/Application Support/SnapGlass/History/v2/entries/`（AES-256-GCM）
- 缩略图：`~/Library/Application Support/SnapGlass/History/v2/thumbs/`（未加密）
- 历史密钥：`~/Library/Application Support/SnapGlass/Security/history-v2.key`（`0600`）
- 本机智能派生数据：`~/Library/Application Support/SnapGlass/Intelligence/Derived/v1/`（AES-256-GCM，只有标题、检索片段、定位、覆盖与体积等派生元数据）
- 本机智能派生密钥：`~/Library/Application Support/SnapGlass/Security/derived-v1.key`（`0600`）
- 临时摘取 / 临时组：仅内存，关闭卡片或结束组即清除，也会到期
- 录屏 / 录音成品：你在设置中选择的录制目录（**未加密**）
- 崩溃日志：`~/Library/Logs/SnapGlass/`

注意：加密的只是上文明确标注的来源（历史 `History/v2` 的图片 / 条目、取色历史与派生记录）；缩略图、录制成品、恢复媒体、截图架拖出用的明文缓存与偏好设置都不是加密存储。详见 [隐私声明](Docs/PRIVACY.md)。

</details>

<details>
<summary><strong>设置里的 Intelligence 页面在哪里？正式版为什么没有？</strong></summary>

智能截图增强是 `dev` 分支上的未发布实现，只有从该分支自行构建的版本才有：设置 → 智能截图增强，所有增强开关默认关闭；截图快捷操作需要手动开启后才会在截图时按本机识别结果显示可用操作，按画面查找相似图片仍是实验占位。旧版正式版不包含这些入口。即使自行构建，也要自己逐项打开；打开前请先读上面的「开发中：本机智能」和 [隐私声明](Docs/PRIVACY.md)。

云端文本 / 图像请求与订阅界面在本公开核心不可用：没有服务地址、账号或购买流程，购买与恢复按钮是禁用的。不要为这些入口付费，也不存在可购买的套餐。表格自动化识别在本公开构建同样默认锁定/不可用，不提供假购买或假解锁；其他本机功能不受影响。

</details>

<details>
<summary><strong>支持 Intel Mac 吗？</strong></summary>

支持。Release 提供 Universal 二进制（arm64 + x86_64），最低 macOS 13.0。macOS 26 及以上会自动启用 Liquid Glass 外观，低版本自动降级。

</details>

<details>
<summary><strong>支持哪些语言？</strong></summary>

简体中文、English、日本語、한국어。界面跟随系统语言。

</details>

<details>
<summary><strong>如何彻底卸载？</strong></summary>

1. 退出 NewShot，把应用拖进废纸篓。
2. 如需删除本地数据，删除 `~/Library/Application Support/SnapGlass/`、`~/Library/Preferences/com.snapglass.app.plist` 和 `~/Library/Logs/SnapGlass/`。
3. 录屏 / 录音成品在你选择的录制目录中，需要单独删除。
4. 如不再使用，可在「系统设置 → 隐私与安全性 → 屏幕录制 / 麦克风」中移除 NewShot；用过 本公开核心的本机语音时，也在「语音识别」中移除。

</details>

<details>
<summary><strong>自动更新怎么工作？</strong></summary>

NewShot 使用 Sparkle 2 读取 `appcast.xml`，更新包与 feed 都经过 EdDSA 签名校验。默认允许手动检查；「自动检查 / 自动下载并安装」需要在设置中明确开启。存在未保存标注或正在录屏时，安装会自动推迟。

</details>

<details>
<summary><strong>录屏没有声音？</strong></summary>

先确认录制来源选的是「显示器 / 窗口 / 区域」并开启了系统音频；系统音频需要「屏幕录制」权限。若系统音频启动失败，NewShot 会继续录视频并在保存后提示「系统音频未能录制，视频已保存」，不会让整段录制作废。

</details>

<details>
<summary><strong>和系统截图怎么选？</strong></summary>

需要「截完就走、自动进剪贴板」时，系统截图足够。需要**截图架取用、滚动长图、识别后直接办事、分享外观、录屏录音**时，用 NewShot。两者可以共存，快捷键不冲突。

</details>

---

## 系统要求

- macOS 13.0+
- Universal 二进制（Apple Silicon / Intel）
- 截图、滚动截图、录屏与系统声音需要「屏幕录制」权限
- 本公开核心的本机语音（未发布）还需要「语音识别」权限与对应语言的设备端资源
- 构建需要 Xcode 16+、Swift 6.0

---

## 开发与构建

<details>
<summary>展开：本地构建、测试与项目结构</summary>

```bash
# 安装构建工具（SwiftLint 按 .swiftlint-version 固定，安装方式见 Docs/CONTRIBUTING.md）
brew install xcodegen

# 生成 Xcode 工程
xcodegen generate

# 构建 Release 产物（用固定证书签名）
./scripts/build.sh --version 1.9.4 --sign

# 只做本地调试构建（ad-hoc，无法自动更新）
./scripts/build.sh --no-sign

# 本地实验打包：每次生成唯一目录，永不覆盖
./scripts/build.sh --experimental

# 构建后打开 Finder（产物统一输出到 release/vX.Y.Z/）
./scripts/build.sh --open

# 运行全量测试
./scripts/test.sh
```

构建产物统一归档到 `release/vX.Y.Z/`，不使用 `output/` 目录。详见 [`Docs/RELEASE.md`](Docs/RELEASE.md)。

```
SnapGlass/
├── App/SnapGlass/           # macOS GUI App
├── Packages/                # 核心功能模块（SPM）
│   ├── SharedKit/            # 共享工具（偏好、图像编码、加密、日志）
│   ├── CaptureCore/          # 截图、录屏与录音（ScreenCaptureKit + AVFoundation）
│   ├── OCRCore/              # OCR（Vision + Tesseract 降级）
│   ├── BarcodeCore/          # 条码识别
│   ├── AnnotationCore/       # 标注工具集
│   ├── ScrollCore/           # 滚动截图拼接
│   ├── HistoryCore/          # 本地历史加密存储
│   └── AutomationCore/       # Automation 保留源码（不进入产品构建）
├── Docs/                     # 项目文档
├── scripts/                  # 构建与测试脚本
└── release/                  # 发版产物归档
```

</details>

---

## 文档

| 文档 | 说明 |
|------|------|
| [架构设计](Docs/ARCHITECTURE.md) | 协议分层与模块设计 |
| [隐私声明](Docs/PRIVACY.md) | 数据处理与隐私保护 |
| [安全策略](Docs/SECURITY.md) | 安全边界与漏洞报告 |
| [贡献指南](Docs/CONTRIBUTING.md) | 代码规范与 PR 流程 |
| [发版流程](Docs/RELEASE.md) | 构建与发布规范 |
| [测试指南](Docs/TESTING.md) | 自动化测试分层、离屏画布渲染与 Agent 后台场景 |
| [CI/CD 说明](Docs/CI.md) | GitHub Actions 工作流 |
| [更新日志](CHANGELOG.md) | 版本历史 |

---

## 贡献

欢迎贡献！请先阅读 [贡献指南](Docs/CONTRIBUTING.md)。

- **提交 PR**：标题遵循 [Conventional Commits](https://www.conventionalcommits.org/) 格式
- **报告问题**：使用 [GitHub Issues](https://github.com/blackkcold/newshot/issues)
- **安全漏洞**：请通过 GitHub Issues 私下报告，勿公开披露

---

## 许可证

[MITNC-1.0](LICENSE) © SnapGlass Contributors

本项目可重新授权的自有源码采用 `LicenseRef-MITNC-1.0`（MIT 风格、排除 Anthropic 的源码公开许可证，非 OSI 认可开源许可证）。符合许可条件的其他用户可商用、修改与再分发；分发时保留 `LICENSE` 和 [NOTICE](NOTICE)。第三方组件继续适用各自原许可；名称与图标遵循 [TRADEMARK.md](TRADEMARK.md)。

v1.11.0 及更早版本以 MIT 发布，此后已按 Apache-2.0 发布的版本与此前已分发副本的既有授权均不受此次迁移影响。首次贡献需同意 [CLA](Docs/CLA.md)，每个提交需带 `Signed-off-by`。
