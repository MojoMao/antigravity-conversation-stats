# 架构设计与指标口径

本插件完全基于本地文件系统与 Windows PowerShell 5.1（`powershell.exe`）实现，无外部依赖、无网络上报。

---

## 1. 数据来源与轮次划分

- **数据源**：Antigravity 2.0 在本地写入的对话日志：
  `%USERPROFILE%\.gemini\antigravity\brain\<conversationId>\.system_generated\logs\transcript.jsonl`
- **轮次（Turn）划分**：
  在 `scripts/parse_stats.ps1` 中，每当遇到 `type == "USER_INPUT"` 且 `source == "USER_EXPLICIT"` 的步骤时开启一个新轮次，该步骤至下一个用户显式输入之前的所有步骤归入同一轮。

---

## 2. 耗时拆分口径

- **总耗时 (`total_sec`)**：从该轮首个步骤的 `created_at` 到该轮最晚步骤时间（含 `GENERIC` 工具步骤的 `Completed At`；若传入 `-IncludeNow`，最新一轮会截至当前 UTC 时间）的差值。
- **工具耗时 (`tool_sec`)**：提取该轮所有 `GENERIC` 步骤中的 `Created At` 与 `Completed At` 时间区间，通过 `Merge-IntervalsSeconds` **合并重叠的并发工具区间**后求和，避免并发工具重复计时。
- **模型耗时 (`model_sec`)**：`max(0, total_sec - tool_sec)`（若工具区间汇总超过总耗时，总耗时向下取齐为工具耗时）。

---

## 3. Token 与缓存命中率口径

遍历轮内所有 `type == "PLANNER_RESPONSE"` 步骤累加：
- `input_tokens`：未命中缓存的输入 Token
- `cache_read_tokens`：命中缓存读取的 Token
- `output_tokens`：模型输出 Token
- **总计 Token (`total_tokens`)**：`input_tokens + cache_read_tokens + output_tokens`
- **缓存命中率 (`cache_hit_rate`)**：
  $$\text{cache\_hit\_rate} = \frac{\text{cache\_read\_tokens}}{\text{input\_tokens} + \text{cache\_read\_tokens}} \times 100\%$$

---

## 4. 三档上下文膨胀提醒

取最近一次 `PLANNER_RESPONSE` 步骤的上下文规模：`current_context_tokens = input_tokens + cache_read_tokens`。

| 级别 | 阈值 | 提示文案 |
| :--- | :--- | :--- |
| `none` | `< 100,000` | 无提醒 |
| `warning` | `>= 100,000` | 🟡 建议 `/compact` 压缩上下文 |
| `critical` | `>= 180,000` | 🔴 强烈建议运行 `/compact` 或开启新对话 |

提醒会同时展示在聊天内折叠摘要条、明细表最后一行以及侧边栏仪表盘顶部横幅中。

---

## 5. 零上下文占用的展示机制

1. **聊天内折叠摘要条（`hooks.json` -> `scripts/post_invocation_hook.ps1`）**
   - 挂载在 `PostInvocation` 生命周期上。
   - 仅当当前轮次最后一次模型调用**不再包含 `tool_calls`**（即本轮真正结束）时触发，避免工具调用中间态反复刷屏。
   - 使用 `<artifactDir>/scratch/.conversation_stats_state.json` 按 `(turn_index, last_planner_step_idx)` 去重。
   - 通过 `injectSteps[].systemMessage.metadata.user_markdown` 注入 `<details><summary>...</summary>...</details>`，**仅前端渲染给用户看，不进入后续模型上下文**。
2. **侧边栏仪表盘（`mcp_config.json` -> `bin/mcp_server.ps1` + `ui/dashboard.html`）**
   - 通过 MCP App 工具 `open_panel`（服务名 `conversation-stats_stats`）打开。
   - 页面内支持查看累计 KPI 卡片、逐轮 Token 堆叠图、耗时分布图与完整逐轮明细表，并可随时点击刷新。
