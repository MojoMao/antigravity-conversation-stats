# 多电脑同步与本地开发指南

## 1. 本机项目与 Antigravity 插件目录的关系

本仓库（`e:\AI\对话统计`）是插件的**主开发目录与 Git 仓库**，关联远程仓库：
`https://github.com/MojoMao/antigravity-conversation-stats.git`

本机 Antigravity 实际加载的全局插件路径：
`C:\Users\Administrator\.gemini\config\plugins\conversation-stats`
已通过 **Windows 目录联接（Junction）** 直接指向 `e:\AI\对话统计`。

这意味着：
- 在 `e:\AI\对话统计` 中修改任何文件，Antigravity 插件目录会**实时同步**（若修改了 `bin/mcp_server.ps1` 或 `hooks.json`，重启一次 Antigravity 即可重新加载）。
- 只需维护 `e:\AI\对话统计` 这一个 Git 仓库。

---

## 2. 本机修改后推送到 GitHub

你可以直接对 Antigravity 说：**“帮我把最新改动提交并推送到 GitHub”**，或在终端执行：

```powershell
cd "e:\AI\对话统计"
git add .
git commit -m "描述你的改动"
git push
```

---

## 3. 在另一台 Windows 电脑安装或更新

### 方式一：让另一台电脑的 Antigravity 自动完成（无需传文件）

在另一台电脑打开 Antigravity 新建对话，发送：

```text
请帮我从 GitHub 自动安装或更新 Antigravity 的 conversation-stats 插件：
1. 仓库地址（公开仓库，无需登录）：https://github.com/MojoMao/antigravity-conversation-stats.git
2. 目标安装路径：%USERPROFILE%\.gemini\config\plugins\conversation-stats
3. 如果本机还没有安装 Git，请先用 winget（Git.Git）自动安装。
4. 如果目标路径还不存在，请用 git clone 克隆进去；如果已经存在且是 Git 仓库，请执行 git pull --ff-only 更新；如果已存在但不是 Git 仓库，请先备份为 conversation-stats.bak 后再克隆。
5. 完成后告诉我结果，并提醒我是否需要重启 Antigravity。
```

### 方式二：双击一键脚本

把仓库根目录的 [安装或更新对话统计插件.bat](../安装或更新对话统计插件.bat) 发到另一台电脑双击运行即可（微信/QQ 若拦截 `.bat`，可先压缩为 `.zip`）。

### 方式三：手动 Git 命令

```powershell
New-Item -ItemType Directory -Path "$env:USERPROFILE\.gemini\config\plugins" -Force | Out-Null
git clone https://github.com/MojoMao/antigravity-conversation-stats.git "$env:USERPROFILE\.gemini\config\plugins\conversation-stats"
```

后续更新：

```powershell
cd "$env:USERPROFILE\.gemini\config\plugins\conversation-stats"
git pull --ff-only
```

---

## 4. 注意事项

- **系统限制**：当前脚本基于 Windows 自带的 PowerShell 5.1（`powershell.exe`），Windows 开箱即用；macOS / Linux 暂不支持，需改写为 Python / Node.js 版本后方可使用。
- **脚本编码**：PowerShell 5.1 读取含中文的 `.ps1` 文件时要求 **UTF-8 with BOM** 编码；修改 `.ps1` 文件时请保留 UTF-8 BOM，避免中文输出乱码。
- **换行符**：`.gitattributes` 已配置 `*.ps1 text eol=crlf`，防止 Git 自动转换导致换行异常。
