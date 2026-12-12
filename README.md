# 对话耗时与 Token 统计 (`conversation-stats`)

零外部依赖的 Antigravity 2.0 全局统计插件，自动解析本地 `transcript.jsonl`，提供：

1. **聊天内可折叠摘要条**：每轮回复结束后自动注入一行摘要（默认折叠），展开可查看本轮与累计的耗时拆分（模型 vs 工具）及 Token 明细（Input / Cache Read / Output 与缓存命中率）。摘要通过 `user_markdown` 渲染，不占用模型上下文 Token。
2. **当前对话侧边栏仪表盘**：在侧边栏 `+` 菜单中选择 **对话统计**，或让 Agent 调用 `open_panel` / `/conversation-stats` 打开，查看 KPI 卡片、逐轮 Token 构成与耗时趋势图及逐轮明细表。
3. **三档上下文膨胀提醒**：当单步上下文（`input_tokens + cache_read_tokens`）达到 **100k** 时发出黄色提醒（建议 `/compact`），达到 **180k** 时发出红色强提醒（强烈建议 `/compact` 或开启新对话）。

---

## 快速安装到另一台 Windows 电脑

仓库地址（公开仓库，无需登录 GitHub）：
`https://github.com/MojoMao/antigravity-conversation-stats.git`

### 方式一：直接发一段话让另一台电脑的 Antigravity 自动安装（推荐）

在另一台电脑打开 Antigravity 新建对话，复制以下内容发送即可（**首次安装**与**后续更新**通用）：

```text
请帮我从 GitHub 自动安装或更新 Antigravity 的 conversation-stats 插件：
1. 仓库地址（公开仓库，无需登录）：https://github.com/MojoMao/antigravity-conversation-stats.git
2. 目标安装路径：%USERPROFILE%\.gemini\config\plugins\conversation-stats
3. 如果本机还没有安装 Git，请先用 winget（Git.Git）自动安装。
4. 如果目标路径还不存在，请用 git clone 克隆进去；如果已经存在且是 Git 仓库，请执行 git pull --ff-only 更新；如果已存在但不是 Git 仓库，请先备份为 conversation-stats.bak 后再克隆。
5. 完成后告诉我结果，并提醒我是否需要重启 Antigravity。
```

### 方式二：双击一键安装/更新脚本

将本仓库中的 [安装或更新对话统计插件.bat](./安装或更新对话统计插件.bat) 发到另一台 Windows 电脑双击运行，脚本会自动检测/安装 Git，并将插件克隆或更新到 `%USERPROFILE%\.gemini\config\plugins\conversation-stats`。

> 安装或更新完成后，重启一次 Antigravity 并在 **Customizations / Plugins** 页面确认 **对话耗时与 Token 统计** 已开启。

---

## 项目结构

```text
.
├── plugin.json                      # 插件元数据与推荐提示词
├── hooks.json                       # PostInvocation 生命周期钩子配置
├── mcp_config.json                  # MCP Server 启动配置（PowerShell stdio）
├── assets/logo.svg                  # 插件图标
├── bin/mcp_server.ps1               # MCP Server（提供 open_panel 工具与 UI 资源）
├── scripts/
│   ├── parse_stats.ps1              # transcript.jsonl 解析、耗时拆分与三档预警计算
│   └── post_invocation_hook.ps1     # 轮末摘要注入与去重逻辑
├── skills/conversation-stats/
│   └── SKILL.md                     # /conversation-stats 触发说明
├── ui/dashboard.html                # 侧边栏统计仪表盘页面
├── docs/
│   ├── architecture.md              # 架构设计与指标口径说明
│   └── sync-guide.md                # 多电脑同步与本地开发指南
└── 安装或更新对话统计插件.bat        # Windows 一键安装/更新脚本
```

---

## 文档导航

- [架构设计与指标口径](./docs/architecture.md)：耗时拆分、Token 与缓存命中率公式、三档上下文阈值、零上下文注入机制。
- [多电脑同步与本地开发指南](./docs/sync-guide.md)：目录联接（Junction）本地开发模式、GitHub 推送流程与注意事项。
