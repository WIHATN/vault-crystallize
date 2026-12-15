#requires -Version 7.0

param(
    [string]$Root = '',
    [switch]$Json,
    [string]$ReportPath = ''
)

$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'vault-tool-common.ps1')

function Write-Report {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Text
    )
    if (Test-Path -LiteralPath $Path) {
        throw "ReportPath already exists: $Path"
    }
    Set-Content -LiteralPath $Path -Value $Text -Encoding UTF8
}

function Get-SectionBody {
    param(
        [Parameter(Mandatory = $true)][string]$Content,
        [Parameter(Mandatory = $true)][string]$Heading
    )

    $pattern = "(?ms)^##\s+$([regex]::Escape($Heading))\s*$\r?\n(.*?)(?=^##\s+|\z)"
    $match = [regex]::Match($Content, $pattern)
    if (-not $match.Success) { return '' }
    return $match.Groups[1].Value
}

function Get-TriggerEntries {
    param([Parameter(Mandatory = $true)][string]$IndexContent)

    $body = Get-SectionBody -Content $IndexContent -Heading 'Triggers'
    $entries = New-Object System.Collections.Generic.List[object]
    foreach ($line in ($body -split "\r?\n")) {
        if ($line -match '^\s*-\s+(.+?)\s*->\s*\[\[([^\]|#]+)(?:#[^\]|]+)?(?:\|[^\]]+)?\]\]\s*$') {
            $entries.Add([pscustomobject]@{
                condition = $matches[1].Trim()
                topic = $matches[2].Trim()
                line = $line.Trim()
            }) | Out-Null
        }
    }
    return $entries
}

function Get-SmokeFixtures {
    param([Parameter(Mandatory = $true)][string]$SmokeContent)

    $fixtures = New-Object System.Collections.Generic.List[object]
    foreach ($line in ($SmokeContent -split "\r?\n")) {
        if ($line -notmatch '^\|\s*S\d+\s*\|') { continue }
        $parts = @($line -split '\|')
        if ($parts.Count -lt 5) { continue }
        $id = $parts[1].Trim()
        $query = $parts[2].Trim()
        $expected = $parts[3].Trim()

        $kind = ''
        $topic = ''
        if ($expected -match '^hit\s*->\s*([A-Za-z0-9_-]+)\s*$') {
            $kind = 'hit'
            $topic = $matches[1]
        }
        elseif ($expected -match '^miss\s*->\s*(.+)$') {
            $kind = 'miss'
        }
        else {
            $kind = 'invalid'
        }

        $fixtures.Add([pscustomobject]@{
            id = $id
            query = $query
            expected = $expected
            kind = $kind
            topic = $topic
        }) | Out-Null
    }
    return $fixtures
}

$resolvedRoot = Resolve-VaultRoot -Root $Root
$indexPath = Join-Path $resolvedRoot 'global\llm-wiki\index.md'
$smokePath = Join-Path $resolvedRoot 'global\llm-wiki\trigger-smoke.md'

$findings = New-Object System.Collections.Generic.List[object]
if (-not (Test-Path -LiteralPath $indexPath)) {
    $findings.Add([pscustomobject]@{ code = 'missing-index'; target = 'global/llm-wiki/index.md'; message = 'Global trigger router is missing.' }) | Out-Null
}
if (-not (Test-Path -LiteralPath $smokePath)) {
    $findings.Add([pscustomobject]@{ code = 'missing-smoke'; target = 'global/llm-wiki/trigger-smoke.md'; message = 'Trigger smoke fixture file is missing.' }) | Out-Null
}

$triggers = @()
$fixtures = @()
if ($findings.Count -eq 0) {
    $indexContent = Get-Content -Raw -LiteralPath $indexPath -Encoding UTF8
    $smokeContent = Get-Content -Raw -LiteralPath $smokePath -Encoding UTF8
    $triggers = @(Get-TriggerEntries -IndexContent $indexContent)
    $fixtures = @(Get-SmokeFixtures -SmokeContent $smokeContent)

    if ($triggers.Count -eq 0) {
        $findings.Add([pscustomobject]@{ code = 'no-triggers'; target = 'global/llm-wiki/index.md'; message = 'No trigger entries parsed under ## Triggers.' }) | Out-Null
    }
    if ($triggers.Count -gt 12) {
        $findings.Add([pscustomobject]@{ code = 'too-many-triggers'; target = 'global/llm-wiki/index.md'; message = "Trigger count is $($triggers.Count); protocol max is 12." }) | Out-Null
    }
    if ($fixtures.Count -eq 0) {
        $findings.Add([pscustomobject]@{ code = 'no-fixtures'; target = 'global/llm-wiki/trigger-smoke.md'; message = 'No S-number smoke fixtures parsed.' }) | Out-Null
    }
    $fixtureCap = $triggers.Count + 4
    if ($fixtures.Count -gt $fixtureCap) {
        $findings.Add([pscustomobject]@{ code = 'too-many-fixtures'; target = 'global/llm-wiki/trigger-smoke.md'; message = "Smoke fixture count is $($fixtures.Count); protocol max is trigger count + 4 = $fixtureCap." }) | Out-Null
    }

    $missCount = @($fixtures | Where-Object { $_.kind -eq 'miss' }).Count
    if ($missCount -lt 2) {
        $findings.Add([pscustomobject]@{ code = 'too-few-miss-fixtures'; target = 'global/llm-wiki/trigger-smoke.md'; message = "Smoke fixtures include $missCount miss scenario(s); protocol minimum is 2." }) | Out-Null
    }

    $topicSet = @{}
    foreach ($trigger in $triggers) { $topicSet[$trigger.topic] = $trigger }

    foreach ($fixture in $fixtures) {
        if ($fixture.kind -eq 'invalid') {
            $findings.Add([pscustomobject]@{ code = 'invalid-fixture-expectation'; target = $fixture.id; message = "Invalid expectation: $($fixture.expected)" }) | Out-Null
            continue
        }
        if ($fixture.kind -eq 'hit') {
            if (-not $topicSet.ContainsKey($fixture.topic)) {
                $findings.Add([pscustomobject]@{ code = 'fixture-topic-not-in-triggers'; target = $fixture.id; message = "Fixture expects topic '$($fixture.topic)', but no trigger points to it." }) | Out-Null
                continue
            }
            $topicPath = Join-Path $resolvedRoot ("global\llm-wiki\$($fixture.topic).md")
            if (-not (Test-Path -LiteralPath $topicPath)) {
                $findings.Add([pscustomobject]@{ code = 'fixture-topic-file-missing'; target = $fixture.id; message = "Fixture expects missing topic file: global/llm-wiki/$($fixture.topic).md" }) | Out-Null
            }
        }
    }

    foreach ($trigger in $triggers) {
        $hitFixtures = @($fixtures | Where-Object { $_.kind -eq 'hit' -and $_.topic -eq $trigger.topic })
        if ($hitFixtures.Count -eq 0) {
            $findings.Add([pscustomobject]@{ code = 'trigger-without-hit-fixture'; target = $trigger.topic; message = "Trigger topic '$($trigger.topic)' has no hit fixture." }) | Out-Null
        }
    }
}

$findingArray = $findings.ToArray()
$triggerCount = @($triggers).Count
$fixtureCount = @($fixtures).Count
$result = [pscustomobject]@{
    root = $resolvedRoot
    triggerCount = $triggerCount
    fixtureCount = $fixtureCount
    findingCount = $findingArray.Count
    findings = $findingArray
}

if ($Json) {
    $output = $result | ConvertTo-Json -Depth 6
}
else {
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('# Trigger Smoke Report') | Out-Null
    $lines.Add('') | Out-Null
    $lines.Add("- Root: $resolvedRoot") | Out-Null
    $lines.Add("- Trigger count: $(@($triggers).Count)") | Out-Null
    $lines.Add("- Fixture count: $(@($fixtures).Count)") | Out-Null
    $lines.Add("- Finding count: $($findings.Count)") | Out-Null
    $lines.Add('') | Out-Null
    if ($findings.Count -eq 0) {
        $lines.Add('No findings.') | Out-Null
    }
    else {
        $lines.Add('## Findings') | Out-Null
        foreach ($finding in $findings) {
            $lines.Add("- [$($finding.code)] $($finding.target) - $($finding.message)") | Out-Null
        }
    }
    $output = ($lines -join [Environment]::NewLine)
}

if ($ReportPath) {
    Write-Report -Path $ReportPath -Text $output
}
else {
    Write-Output $output
}

if ($findings.Count -gt 0) { exit 1 }
