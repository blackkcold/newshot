# NewShot · 免费开源核心

本仓是 NewShot 免费核心的**唯一事实来源**。请先阅读 [开发约定](Docs/AGENTS.md)、[测试指南](Docs/TESTING.md) 与 [跨仓协作与脱敏指南](Docs/RIVER-HANDOFF.md)。

## 公开仓职责

- 免费核心、本机能力、公开测试与 `Packages/PlusAPI` 通用扩展协议只在本仓维护、测试和发布。
- 本仓必须能在没有任何闭源扩展的情况下独立构建、测试和运行。
- 付费云端、闭源扩展、官方签名与发布配置不在本仓；相关任务按 `Docs/RIVER-HANDOFF.md` 路由给维护者/私有扩展仓处理。

## Agent / 开发者规则

- 只读取本仓代码、文档与本地公开环境；**不要**读取、搜索或引用本机私有扩展仓目录、私有笔记、私有分支或私有日志。
- 任务若涉及付费/闭源扩展、服务端、官方签名或发布配置，或归属不确定：停止执行，不访问私有路径，按 `Docs/RIVER-HANDOFF.md` 输出脱敏任务摘要并等待维护者/用户决策。
- 核心/免费功能：在本仓分支实现，补充测试，运行 `bash scripts/check-river-boundary.sh` 与 `bash scripts/test.sh`，`main` 仅通过 PR 合入。
- 需要新扩展点：先在本仓增加通用 `PlusAPI` 协议与无实现契约测试，再合并；不得出现闭源实现或私有标识。
- 脱敏交接、附件/截图/日志检查与禁止项：见 [Docs/RIVER-HANDOFF.md](Docs/RIVER-HANDOFF.md)。
- 提交、推送、清理和发布分别遵循用户授权；`main` 只接受 PR。
