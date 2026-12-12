# 对话耗时与 Token 统计 (`conversation-stats`)

零外部依赖的 Antigravity 2.0 全局统计插件，自动解析本地 `transcript.jsonl`，提供：

1. **聊天内可折叠摘要条**：每轮回复结束后自动注入一行摘要（默认折叠），展开可查看本轮与累计的耗时拆分（模型 vs 工具）及 Token 明细（Input / Cache Read / Output 与缓存命中率）。摘要通过 `user_markdown` 渲染，不占用模型上下文 Token。
2. **当前对话侧边栏仪表盘**：在侧边栏 `+` 菜单中选择 **对话统计**，或让 Agent 调用 `open_conversation_stats` / `/conversation-stats` 打开，查看 KPI 卡片、逐轮 Token 构成与耗时趋势图及逐轮明细表。

## 管理插件

可在 Antigravity 的 Customizations 页面随时开启或关闭本插件。
