$ErrorActionPreference = "Stop"

try {
    [Console]::InputEncoding = New-Object System.Text.UTF8Encoding($false)
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
} catch {}

function Write-Noop {
    Write-Output '{"injectSteps":[],"terminationBehavior":""}'
    exit 0
}

try {
    $rawInput = [Console]::In.ReadToEnd()
    if ([string]::IsNullOrWhiteSpace($rawInput)) {
        Write-Noop
    }
    $payload = $rawInput | ConvertFrom-Json
} catch {
    Write-Noop
}

$transcriptPath = [string]$payload.transcriptPath
$convId = [string]$payload.conversationId
$artifactDir = [string]$payload.artifactDirectoryPath

if ([string]::IsNullOrWhiteSpace($transcriptPath) -or -not (Test-Path -LiteralPath $transcriptPath)) {
    Write-Noop
}

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$parserPath = Join-Path $scriptDir "parse_stats.ps1"
if (-not (Test-Path -LiteralPath $parserPath)) {
    Write-Noop
}

try {
    $statsJson = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $parserPath -TranscriptPath $transcriptPath -ConversationId $convId -IncludeNow
    $stats = $statsJson | ConvertFrom-Json
} catch {
    Write-Noop
}

if ($null -eq $stats -or -not $stats.found -or $stats.turn_count -le 0) {
    Write-Noop
}

$turns = @($stats.turns)
$lastTurn = $turns[$turns.Count - 1]

# Only inject when the turn's latest model call finished without emitting more tool calls
if ($lastTurn.last_has_tool_calls -eq $true -and $env:CONVERSATION_STATS_FORCE_INJECT -ne "1") {
    Write-Noop
}

# Deduplicate per (turn_index, last_planner_step_idx)
$stateKey = "$($lastTurn.turn_index):$($lastTurn.last_planner_step_idx)"
if (-not [string]::IsNullOrWhiteSpace($artifactDir)) {
    try {
        $scratchDir = Join-Path $artifactDir "scratch"
        if (-not (Test-Path -LiteralPath $scratchDir)) {
            [void](New-Item -ItemType Directory -Path $scratchDir -Force)
        }
        $stateFile = Join-Path $scratchDir ".conversation_stats_state.json"
        $stateMap = @{}
        if (Test-Path -LiteralPath $stateFile) {
            $loaded = [System.IO.File]::ReadAllText($stateFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
            foreach ($p in $loaded.PSObject.Properties) {
                $stateMap[$p.Name] = $p.Value
            }
        }
        if ($stateMap.ContainsKey($convId) -and $stateMap[$convId] -eq $stateKey) {
            Write-Noop
        }
        $stateMap[$convId] = $stateKey
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($stateFile, ($stateMap | ConvertTo-Json -Compress), $utf8NoBom)
    } catch {}
}

$md = [string]$stats.markdown_details
if ([string]::IsNullOrWhiteSpace($md)) {
    Write-Noop
}

$stepObj = [ordered]@{
    systemMessage = [ordered]@{
        systemMessage = ""
        metadata = [ordered]@{
            user_markdown = $md
        }
    }
}
$stepJson = $stepObj | ConvertTo-Json -Depth 6 -Compress
$outJson = "{`"injectSteps`":[$stepJson],`"terminationBehavior`":`"`"}"
Write-Output $outJson
