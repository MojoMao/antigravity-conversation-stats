$ErrorActionPreference = "Stop"

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[Console]::InputEncoding = $utf8NoBom
[Console]::OutputEncoding = $utf8NoBom

$binDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$pluginRoot = Split-Path -Parent $binDir
$parserPath = Join-Path $pluginRoot "scripts\parse_stats.ps1"
$uiPath = Join-Path $pluginRoot "ui\dashboard.html"

function Send-JsonLine {
    param([string]$Json)
    [Console]::Out.WriteLine($Json)
    [Console]::Out.Flush()
}

function Send-Result {
    param($Id, [string]$ResultJson)
    $idJson = if ($Id -is [string]) { ($Id | ConvertTo-Json -Compress) } else { "$Id" }
    Send-JsonLine "{`"jsonrpc`":`"2.0`",`"id`":$idJson,`"result`":$ResultJson}"
}

function Send-Error {
    param($Id, [int]$Code, [string]$Message)
    $idJson = if ($null -eq $Id) { "null" } elseif ($Id -is [string]) { ($Id | ConvertTo-Json -Compress) } else { "$Id" }
    $msgJson = $Message | ConvertTo-Json -Compress
    Send-JsonLine "{`"jsonrpc`":`"2.0`",`"id`":$idJson,`"error`":{`"code`":$Code,`"message`":$msgJson}}"
}

function Get-StatsJson {
    param([string]$ConvId = "")
    if (-not [string]::IsNullOrWhiteSpace($ConvId)) {
        return (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $parserPath -ConversationId $ConvId)
    }
    return (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $parserPath)
}

# Warm up StreamReader/Writer cleanly; ReadLine() on Console::In handles UTF-8 without BOM
while ($true) {
    $line = [Console]::In.ReadLine()
    if ($null -eq $line) { break }
    $line = $line.TrimStart([char]0xFEFF)
    if ([string]::IsNullOrWhiteSpace($line)) { continue }

    $req = $null
    try {
        $req = $line | ConvertFrom-Json
    } catch {
        continue
    }

    $method = [string]$req.method
    $hasId = ($null -ne $req.id)
    $id = if ($hasId) { $req.id } else { $null }

    if ($method -eq "notifications/initialized" -or (-not $hasId)) {
        continue
    }

    if ($method -eq "initialize") {
        $proto = "2024-11-05"
        if ($null -ne $req.params -and -not [string]::IsNullOrWhiteSpace([string]$req.params.protocolVersion)) {
            $proto = [string]$req.params.protocolVersion
        }
        $res = "{`"protocolVersion`":`"$proto`",`"capabilities`":{`"tools`":{},`"resources`":{}},`"serverInfo`":{`"name`":`"conversation-stats`",`"version`":`"1.0.0`"}}"
        Send-Result -Id $id -ResultJson $res
        continue
    }

    switch ($method) {
        "ping" {
            Send-Result -Id $id -ResultJson "{}"
        }
        "tools/list" {
            $toolsListJson = @'
{"tools":[{"name":"open_panel","title":"对话统计","description":"打开当前对话的耗时拆分与 Token 用量侧边栏统计面板。","inputSchema":{"type":"object","properties":{"conversation_id":{"type":"string","description":"可选，指定对话 ID；默认读取当前对话。"}}},"_meta":{"ui":{"resourceUri":"ui://conversation-stats/dashboard.html"},"com.google.antigravity/ui":{"entrypoints":[{"type":"aux_pane","title":"对话统计"}]}}},{"name":"get_data","title":"刷新当前对话统计","description":"获取当前对话的最新耗时与 Token 统计 JSON 数据（仅限 UI 内部调用）。","inputSchema":{"type":"object","properties":{"conversation_id":{"type":"string"}}},"_meta":{"ui":{"visibility":["app"]}}}]}
'@
            Send-Result -Id $id -ResultJson $toolsListJson.Trim()
        }
        "tools/call" {
            $toolName = [string]$req.params.name
            $convArg = ""
            if ($null -ne $req.params.arguments -and $null -ne $req.params.arguments.conversation_id) {
                $convArg = [string]$req.params.arguments.conversation_id
            }

            if ($toolName -eq "open_panel" -or $toolName -eq "get_data") {
                $statsJson = Get-StatsJson -ConvId $convArg
                $statsObj = $null
                try { $statsObj = $statsJson | ConvertFrom-Json } catch {}

                $summaryText = "已加载当前对话统计。"
                if ($null -ne $statsObj -and $statsObj.found) {
                    $c = $statsObj.cumulative
                    $summaryText = "当前对话共 $($statsObj.turn_count) 轮：累计耗时 $($c.total_sec)s（模型 $($c.model_sec)s / 工具 $($c.tool_sec)s），累计 Token $($c.total_tokens)（Input $($c.input_tokens) / Cache $($c.cache_read_tokens), 命中率 $($c.cache_hit_rate)% / Output $($c.output_tokens)）。"
                } elseif ($null -ne $statsObj -and -not $statsObj.found) {
                    $summaryText = "暂未找到当前对话的 transcript.jsonl 日志。"
                }

                $textJson = $summaryText | ConvertTo-Json -Compress
                $out = "{`"content`":[{`"type`":`"text`",`"text`":$textJson}],`"structuredContent`":$statsJson}"
                Send-Result -Id $id -ResultJson $out
            } else {
                Send-Error -Id $id -Code -32601 -Message "Unknown tool: $toolName"
            }
        }
        "resources/list" {
            $resListJson = '{"resources":[{"uri":"ui://conversation-stats/dashboard.html","name":"对话统计仪表盘","mimeType":"text/html;profile=mcp-app","_meta":{"ui":{"prefersBorder":false}}}]}'
            Send-Result -Id $id -ResultJson $resListJson
        }
        "resources/read" {
            $uri = [string]$req.params.uri
            if ($uri -eq "ui://conversation-stats/dashboard.html" -and (Test-Path -LiteralPath $uiPath)) {
                $html = [System.IO.File]::ReadAllText($uiPath, [System.Text.Encoding]::UTF8)
                $htmlJson = $html | ConvertTo-Json -Compress
                $out = "{`"contents`":[{`"uri`":`"ui://conversation-stats/dashboard.html`",`"mimeType`":`"text/html;profile=mcp-app`",`"text`":$htmlJson,`"_meta`":{`"ui`":{`"prefersBorder`":false}}}]}"
                Send-Result -Id $id -ResultJson $out
            } else {
                Send-Error -Id $id -Code -32002 -Message "Resource not found: $uri"
            }
        }
        default {
            Send-Error -Id $id -Code -32601 -Message "Method not found: $method"
        }
    }
}
