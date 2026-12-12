---
name: conversation-stats
description: 打开当前对话的耗时与 Token 统计侧边栏面板，或汇报本轮及累计耗时拆分与 Token 用量。当用户询问耗时、Token 用量、缓存命中率或使用 /conversation-stats 时触发。
---

# 对话耗时与 Token 统计

当用户希望查看当前对话的耗时拆分或 Token 统计面板时，直接调用 MCP 工具 `open_panel`（所属服务 `conversation-stats_stats`）。

- 如未指定 `conversation_id`，无需传参，工具会自动读取当前对话。
- 调用后用简短中文向用户说明关键数据，并提示可在右侧面板中随时点击「刷新」查看最新状态。
