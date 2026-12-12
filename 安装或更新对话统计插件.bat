@echo off
chcp 65001 >nul
setlocal EnableDelayedExpansion

echo ==================================================
echo   Antigravity 对话耗时与 Token 统计插件 - 一键安装/更新
echo ==================================================
echo.

set "REPO_URL=https://github.com/MojoMao/antigravity-conversation-stats.git"
set "PLUGINS_ROOT=%USERPROFILE%\.gemini\config\plugins"
set "TARGET_DIR=%PLUGINS_ROOT%\conversation-stats"

:: 1. 查找或自动安装 Git
set "GIT_EXE="
where git >nul 2>&1
if %ERRORLEVEL%==0 (
    set "GIT_EXE=git"
) else if exist "C:\Program Files\Git\cmd\git.exe" (
    set "GIT_EXE=C:\Program Files\Git\cmd\git.exe"
) else if exist "%LOCALAPPDATA%\Programs\Git\cmd\git.exe" (
    set "GIT_EXE=%LOCALAPPDATA%\Programs\Git\cmd\git.exe"
)

if "%GIT_EXE%"=="" (
    echo [1/3] 未检测到 Git，正在尝试通过 winget 自动安装 Git for Windows...
    where winget >nul 2>&1
    if not %ERRORLEVEL%==0 (
        echo [错误] 当前系统未安装 Git 且不支持 winget。
        echo 请先手动下载安装 Git：https://git-scm.com/download/win
        echo 安装完成后重新双击本脚本即可。
        pause
        exit /b 1
    )
    winget install --id Git.Git -e --source winget --accept-package-agreements --accept-source-agreements
    if exist "C:\Program Files\Git\cmd\git.exe" (
        set "GIT_EXE=C:\Program Files\Git\cmd\git.exe"
    ) else if exist "%LOCALAPPDATA%\Programs\Git\cmd\git.exe" (
        set "GIT_EXE=%LOCALAPPDATA%\Programs\Git\cmd\git.exe"
    ) else (
        echo [错误] Git 安装后未找到执行文件，请重启电脑或手动安装 Git 后重试。
        pause
        exit /b 1
    )
) else (
    echo [1/3] 已检测到 Git，跳过安装。
)

:: 2. 确保插件根目录存在
if not exist "%PLUGINS_ROOT%" (
    mkdir "%PLUGINS_ROOT%"
)

:: 3. 克隆或更新插件
if exist "%TARGET_DIR%\.git" (
    echo [2/3] 检测到已安装插件，正在从 GitHub 拉取最新版本...
    "%GIT_EXE%" -C "%TARGET_DIR%" pull --ff-only
    if not %ERRORLEVEL%==0 (
        echo [错误] 拉取更新失败，请检查网络连接后重试。
        pause
        exit /b 1
    )
) else (
    if exist "%TARGET_DIR%" (
        echo [提示] 检测到旧的非 Git 版插件目录，正在备份为 conversation-stats.bak ...
        if exist "%PLUGINS_ROOT%\conversation-stats.bak" rmdir /s /q "%PLUGINS_ROOT%\conversation-stats.bak"
        move "%TARGET_DIR%" "%PLUGINS_ROOT%\conversation-stats.bak" >nul
    )
    echo [2/3] 正在从 GitHub 下载安装插件...
    "%GIT_EXE%" clone "%REPO_URL%" "%TARGET_DIR%"
    if not %ERRORLEVEL%==0 (
        echo [错误] 克隆仓库失败，请检查网络连接或确认能正常访问 GitHub。
        pause
        exit /b 1
    )
)

echo.
echo [3/3] 安装/更新完成！
echo 插件位置: %TARGET_DIR%
echo.
echo 下一步：
echo   1. 打开（或重启）Antigravity 桌面端
echo   2. 在 Customizations / Plugins 中确认「对话耗时与 Token 统计」已开启
echo.
pause
