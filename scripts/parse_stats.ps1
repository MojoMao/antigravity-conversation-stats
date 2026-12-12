param(
    [string]$TranscriptPath = "",
    [string]$ConversationId = "",
    [switch]$IncludeNow,
    [switch]$FormatMarkdown
)

$ErrorActionPreference = "Stop"

[long]$WarnContextTokens = 100000
[long]$CritContextTokens = 180000

try {
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
} catch {}

function Resolve-TranscriptPath {
    param([string]$ExplicitPath, [string]$ConvId)

    if (-not [string]::IsNullOrWhiteSpace($ExplicitPath) -and (Test-Path -LiteralPath $ExplicitPath)) {
        return $ExplicitPath
    }

    $brainRoot = Join-Path $env:USERPROFILE ".gemini\antigravity\brain"
    $targetId = $ConvId
    if ([string]::IsNullOrWhiteSpace($targetId)) {
        $targetId = $env:ANTIGRAVITY_CONVERSATION_ID
    }

    if (-not [string]::IsNullOrWhiteSpace($targetId)) {
        $candidate = Join-Path $brainRoot "$targetId\.system_generated\logs\transcript.jsonl"
        if (Test-Path -LiteralPath $candidate) {
            return $candidate
        }
    }

    if (Test-Path -LiteralPath $brainRoot) {
        $latest = Get-ChildItem -Path $brainRoot -Filter "transcript.jsonl" -Recurse -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTimeUtc -Descending |
            Select-Object -First 1
        if ($null -ne $latest) {
            return $latest.FullName
        }
    }

    return ""
}

function Parse-Timestamp {
    param([string]$Raw)
    if ([string]::IsNullOrWhiteSpace($Raw)) { return $null }
    $s = $Raw.Trim()
    try {
        $dto = [System.DateTimeOffset]::Parse(
            $s,
            [System.Globalization.CultureInfo]::InvariantCulture,
            [System.Globalization.DateTimeStyles]::AssumeUniversal
        )
        return $dto.ToUniversalTime()
    } catch {
        return $null
    }
}

function Format-Duration {
    param([double]$Seconds)
    if ($Seconds -lt 0) { $Seconds = 0 }
    if ($Seconds -lt 60) {
        return ("{0:0.0}s" -f $Seconds)
    }
    $mins = [int][math]::Floor($Seconds / 60)
    $rem = $Seconds - ($mins * 60)
    if ($mins -lt 60) {
        return ("{0}m {1:0.0}s" -f $mins, $rem)
    }
    $hrs = [int][math]::Floor($mins / 60)
    $remMins = $mins % 60
    return ("{0}h {1}m" -f $hrs, $remMins)
}

function Format-Tokens {
    param([long]$Count)
    if ($Count -ge 1000000) {
        return ("{0:0.00}M" -f ($Count / 1000000.0))
    }
    if ($Count -ge 1000) {
        return ("{0:0.0}k" -f ($Count / 1000.0))
    }
    return ("{0}" -f $Count)
}

function Get-Preview {
    param([string]$Raw)
    if ([string]::IsNullOrWhiteSpace($Raw)) { return "(无文本)" }
    $text = $Raw
    if ($text -match "(?s)<USER_REQUEST>\s*(.*?)\s*</USER_REQUEST>") {
        $text = $Matches[1]
    }
    $text = ($text -replace "[\r\n\t]+", " ").Trim()
    $text = ($text -replace "\s{2,}", " ")
    if ($text.Length -gt 28) {
        return $text.Substring(0, 28) + "..."
    }
    if ([string]::IsNullOrWhiteSpace($text)) { return "(无文本)" }
    return $text
}

function Merge-IntervalsSeconds {
    param($Intervals)
    if ($null -eq $Intervals -or $Intervals.Count -eq 0) { return 0.0 }
    $sorted = $Intervals | Sort-Object { $_.Start.UtcTicks }
    $merged = New-Object System.Collections.ArrayList
    $curStart = $sorted[0].Start
    $curEnd = $sorted[0].End
    for ($i = 1; $i -lt $sorted.Count; $i++) {
        $item = $sorted[$i]
        if ($item.Start -le $curEnd) {
            if ($item.End -gt $curEnd) {
                $curEnd = $item.End
            }
        } else {
            [void]$merged.Add(@{ Start = $curStart; End = $curEnd })
            $curStart = $item.Start
            $curEnd = $item.End
        }
    }
    [void]$merged.Add(@{ Start = $curStart; End = $curEnd })

    $sum = 0.0
    foreach ($m in $merged) {
        $diff = ($m.End - $m.Start).TotalSeconds
        if ($diff -gt 0) { $sum += $diff }
    }
    return $sum
}

$resolved = Resolve-TranscriptPath -ExplicitPath $TranscriptPath -ConvId $ConversationId
if ([string]::IsNullOrWhiteSpace($resolved) -or -not (Test-Path -LiteralPath $resolved)) {
    $emptyResult = [ordered]@{
        found = $false
        conversation_id = $ConversationId
        transcript_path = $resolved
        turn_count = 0
        turns = @()
        cumulative = [ordered]@{
            total_sec = 0.0
            model_sec = 0.0
            tool_sec = 0.0
            input_tokens = 0
            cache_read_tokens = 0
            output_tokens = 0
            total_tokens = 0
            cache_hit_rate = 0.0
        }
        context_alert = [ordered]@{
            level = "none"
            current_context_tokens = 0
            warn_threshold = $WarnContextTokens
            crit_threshold = $CritContextTokens
            message = ""
        }
        markdown_details = ""
    }
    Write-Output ($emptyResult | ConvertTo-Json -Depth 6 -Compress)
    exit 0
}

$convIdOut = $ConversationId
if ([string]::IsNullOrWhiteSpace($convIdOut)) {
    if ($resolved -match "brain[\\/]([^\\/]+)[\\/]\.system_generated") {
        $convIdOut = $Matches[1]
    }
}

$lines = [System.IO.File]::ReadAllLines($resolved, [System.Text.Encoding]::UTF8)
$steps = New-Object System.Collections.ArrayList
foreach ($line in $lines) {
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    try {
        $obj = $line | ConvertFrom-Json
        if ($null -ne $obj) { [void]$steps.Add($obj) }
    } catch {}
}

$turnBuckets = New-Object System.Collections.ArrayList
$currentTurn = $null

foreach ($st in $steps) {
    $stType = [string]$st.type
    $stSource = [string]$st.source
    if ($stType -eq "USER_INPUT" -and $stSource -eq "USER_EXPLICIT") {
        $currentTurn = @{
            Steps = (New-Object System.Collections.ArrayList)
        }
        [void]$turnBuckets.Add($currentTurn)
    }
    if ($null -ne $currentTurn) {
        [void]$currentTurn.Steps.Add($st)
    }
}

$turnsOut = New-Object System.Collections.ArrayList
$cumTotalSec = 0.0
$cumModelSec = 0.0
$cumToolSec = 0.0
[long]$cumIn = 0
[long]$cumCache = 0
[long]$cumOut = 0
[long]$latestContextTokens = 0

$nowUtc = [System.DateTimeOffset]::UtcNow

for ($idx = 0; $idx -lt $turnBuckets.Count; $idx++) {
    $bucket = $turnBuckets[$idx]
    $tSteps = $bucket.Steps
    if ($tSteps.Count -eq 0) { continue }

    $firstStep = $tSteps[0]
    $startTime = Parse-Timestamp -Raw ([string]$firstStep.created_at)
    if ($null -eq $startTime) { continue }
    $endTime = $startTime

    $toolIntervals = New-Object System.Collections.ArrayList
    [long]$inTok = 0
    [long]$cacheTok = 0
    [long]$outTok = 0
    $modelCalls = 0
    $toolCallsCount = 0
    $lastHasToolCalls = $false
    $lastPlannerStepIdx = -1
    $lastModelName = ""

    foreach ($s in $tSteps) {
        $sCreated = Parse-Timestamp -Raw ([string]$s.created_at)
        if ($null -ne $sCreated -and $sCreated -gt $endTime) {
            $endTime = $sCreated
        }

        $sType = [string]$s.type
        if ($sType -eq "PLANNER_RESPONSE") {
            $modelCalls++
            if ($null -ne $s.model -and -not [string]::IsNullOrWhiteSpace([string]$s.model)) {
                $lastModelName = [string]$s.model
            }
            if ($null -ne $s.input_tokens) { $inTok += [long]$s.input_tokens }
            if ($null -ne $s.cache_read_tokens) { $cacheTok += [long]$s.cache_read_tokens }
            if ($null -ne $s.output_tokens) { $outTok += [long]$s.output_tokens }
            [long]$stepIn = if ($null -ne $s.input_tokens) { [long]$s.input_tokens } else { 0 }
            [long]$stepCache = if ($null -ne $s.cache_read_tokens) { [long]$s.cache_read_tokens } else { 0 }
            $stepCtx = $stepIn + $stepCache
            if ($stepCtx -gt 0) {
                $latestContextTokens = $stepCtx
            }
            $lastPlannerStepIdx = [int]$s.step_index

            $hasTools = $false
            if ($null -ne $s.tool_calls) {
                $tcCount = @($s.tool_calls).Count
                if ($tcCount -gt 0) {
                    $hasTools = $true
                    $toolCallsCount += $tcCount
                }
            }
            $lastHasToolCalls = $hasTools
        } elseif ($sType -eq "GENERIC") {
            $cText = [string]$s.content
            if (-not [string]::IsNullOrWhiteSpace($cText)) {
                $cStart = $null
                $cEnd = $null
                if ($cText -match "(?m)^Created At:\s*(.+)$") {
                    $cStart = Parse-Timestamp -Raw $Matches[1]
                }
                if ($cText -match "(?m)^Completed At:\s*(.+)$") {
                    $cEnd = Parse-Timestamp -Raw $Matches[1]
                }
                if ($null -ne $cEnd -and $cEnd -gt $endTime) {
                    $endTime = $cEnd
                }
                if ($null -ne $cStart -and $null -ne $cEnd -and $cEnd -ge $cStart) {
                    [void]$toolIntervals.Add(@{ Start = $cStart; End = $cEnd })
                }
            }
        }
    }

    if ($IncludeNow -and ($idx -eq ($turnBuckets.Count - 1))) {
        if ($nowUtc -gt $endTime) {
            $endTime = $nowUtc
        }
    }

    $toolSec = [math]::Round((Merge-IntervalsSeconds -Intervals $toolIntervals), 2)
    $totalSec = [math]::Round([math]::Max(0.0, ($endTime - $startTime).TotalSeconds), 2)
    if ($toolSec -gt $totalSec) {
        $totalSec = $toolSec
    }
    $modelSec = [math]::Round([math]::Max(0.0, ($totalSec - $toolSec)), 2)

    $totalInput = $inTok + $cacheTok
    $totalTokens = $totalInput + $outTok
    $hitRate = if ($totalInput -gt 0) { [math]::Round((100.0 * $cacheTok / $totalInput), 1) } else { 0.0 }

    $cumTotalSec = [math]::Round(($cumTotalSec + $totalSec), 2)
    $cumModelSec = [math]::Round(($cumModelSec + $modelSec), 2)
    $cumToolSec = [math]::Round(($cumToolSec + $toolSec), 2)
    $cumIn += $inTok
    $cumCache += $cacheTok
    $cumOut += $outTok

    $turnObj = [ordered]@{
        turn_index = ($idx + 1)
        preview = (Get-Preview -Raw ([string]$firstStep.content))
        model = $lastModelName
        total_sec = $totalSec
        model_sec = $modelSec
        tool_sec = $toolSec
        input_tokens = $inTok
        cache_read_tokens = $cacheTok
        output_tokens = $outTok
        total_tokens = $totalTokens
        cache_hit_rate = $hitRate
        model_calls = $modelCalls
        tool_calls = $toolCallsCount
        last_has_tool_calls = $lastHasToolCalls
        last_planner_step_idx = $lastPlannerStepIdx
        cum_total_sec = $cumTotalSec
    }
    [void]$turnsOut.Add($turnObj)
}

$cumTotalInput = $cumIn + $cumCache
$cumTotalTokens = $cumTotalInput + $cumOut
$cumHitRate = if ($cumTotalInput -gt 0) { [math]::Round((100.0 * $cumCache / $cumTotalInput), 1) } else { 0.0 }

$alertLevel = "none"
$alertMsg = ""
$alertSuffix = ""
$ctxTableCell = "$(Format-Tokens $latestContextTokens)"
if ($latestContextTokens -ge $CritContextTokens) {
    $alertLevel = "critical"
    $alertMsg = "当前上下文已达 $(Format-Tokens $latestContextTokens)，强烈建议运行 /compact 或开启新对话"
    $alertSuffix = " · 🔴 上下文 $(Format-Tokens $latestContextTokens)，建议 /compact 或开新对话"
    $ctxTableCell = "$(Format-Tokens $latestContextTokens) (🔴 建议 /compact 或开新对话)"
} elseif ($latestContextTokens -ge $WarnContextTokens) {
    $alertLevel = "warning"
    $alertMsg = "当前上下文已达 $(Format-Tokens $latestContextTokens)，建议运行 /compact 压缩上下文"
    $alertSuffix = " · 🟡 上下文 $(Format-Tokens $latestContextTokens)，建议 /compact"
    $ctxTableCell = "$(Format-Tokens $latestContextTokens) (🟡 建议 /compact)"
}

$contextAlert = [ordered]@{
    level = $alertLevel
    current_context_tokens = $latestContextTokens
    warn_threshold = $WarnContextTokens
    crit_threshold = $CritContextTokens
    message = $alertMsg
}

$mdDetails = ""
if ($turnsOut.Count -gt 0) {
    $lt = $turnsOut[$turnsOut.Count - 1]
    $summaryLine = "⏱ 本轮 $(Format-Duration $lt.total_sec) (模型 $(Format-Duration $lt.model_sec) / 工具 $(Format-Duration $lt.tool_sec)) · 📊 In $(Format-Tokens $lt.input_tokens) · Cache $(Format-Tokens $lt.cache_read_tokens) ($($lt.cache_hit_rate)%) · Out $(Format-Tokens $lt.output_tokens) · 累计 $(Format-Duration $cumTotalSec) / $(Format-Tokens $cumTotalTokens)$alertSuffix"
    $tableLines = @(
        "| 指标 | 本轮 (#$($lt.turn_index)) | 对话累计 |",
        "| :--- | :---: | :---: |",
        "| 总耗时 | $(Format-Duration $lt.total_sec) | $(Format-Duration $cumTotalSec) |",
        "| 模型耗时 | $(Format-Duration $lt.model_sec) | $(Format-Duration $cumModelSec) |",
        "| 工具耗时 | $(Format-Duration $lt.tool_sec) | $(Format-Duration $cumToolSec) |",
        "| Input Token | $(Format-Tokens $lt.input_tokens) ($($lt.input_tokens)) | $(Format-Tokens $cumIn) ($cumIn) |",
        "| Cache Read | $(Format-Tokens $lt.cache_read_tokens) ($($lt.cache_hit_rate)%) | $(Format-Tokens $cumCache) ($cumHitRate%) |",
        "| Output Token | $(Format-Tokens $lt.output_tokens) ($($lt.output_tokens)) | $(Format-Tokens $cumOut) ($cumOut) |",
        "| 总计 Token | $(Format-Tokens $lt.total_tokens) ($($lt.total_tokens)) | $(Format-Tokens $cumTotalTokens) ($cumTotalTokens) |",
        "| 当前上下文 | $ctxTableCell | — |"
    ) -join "`n"
    $mdDetails = "<details><summary>$summaryLine</summary>`n`n$tableLines`n`n</details>"
}

$turnsArray = @($turnsOut.ToArray())
$result = [ordered]@{
    found = $true
    conversation_id = $convIdOut
    transcript_path = $resolved
    turn_count = $turnsArray.Count
    turns = $turnsArray
    cumulative = [ordered]@{
        total_sec = $cumTotalSec
        model_sec = $cumModelSec
        tool_sec = $cumToolSec
        input_tokens = $cumIn
        cache_read_tokens = $cumCache
        output_tokens = $cumOut
        total_tokens = $cumTotalTokens
        cache_hit_rate = $cumHitRate
    }
    context_alert = $contextAlert
    markdown_details = $mdDetails
}

if ($FormatMarkdown) {
    Write-Output $mdDetails
} else {
    $jsonOut = $result | ConvertTo-Json -Depth 8 -Compress
    if ($turnsArray.Count -eq 1) {
        # Ensure single-element turns array stays a JSON array in PowerShell 5.1
        $turnsJson = "[" + ($turnsArray[0] | ConvertTo-Json -Depth 6 -Compress) + "]"
        $resultCopy = [ordered]@{
            found = $result.found
            conversation_id = $result.conversation_id
            transcript_path = $result.transcript_path
            turn_count = $result.turn_count
            turns = "__TURNS_PLACEHOLDER__"
            cumulative = $result.cumulative
            context_alert = $result.context_alert
            markdown_details = $result.markdown_details
        }
        $jsonOut = ($resultCopy | ConvertTo-Json -Depth 8 -Compress).Replace('"__TURNS_PLACEHOLDER__"', $turnsJson)
    }
    Write-Output $jsonOut
}
