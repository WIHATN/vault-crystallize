param(
    [string]$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
)

$ErrorActionPreference = 'Stop'

$requiredFiles = @(
    'SKILL.md',
    'commands/crystallize.md',
    'commands/distill.md',
    'commands/codex/crystallize.md',
    'commands/codex/distill.md',
    'commands/claude/crystallize.md',
    'commands/claude/distill.md',
    'commands/gemini/crystallize.toml',
    'commands/gemini/distill.toml'
)

$missing = @()
foreach ($file in $requiredFiles) {
    if (-not (Test-Path -LiteralPath (Join-Path $Root $file))) {
        $missing += $file
    }
}

if ($missing.Count -gt 0) {
    throw "Missing required artifact(s): $($missing -join ', ')"
}

if (Test-Path -LiteralPath (Join-Path $Root '.claude-plugin')) {
    throw ".claude-plugin must not exist; Claude installation uses ordinary skills and command files"
}
if (Test-Path -LiteralPath (Join-Path $Root '.codex-plugin')) {
    throw ".codex-plugin must not exist; Codex installation uses ordinary sibling skills"
}
if (Test-Path -LiteralPath (Join-Path $Root 'codex')) {
    throw "codex/ must not exist; platform-specific alias directories create duplicate discovery paths"
}

$forbiddenAliasSkills = @(
    'skills/crystallize',
    'skills/distill'
)
foreach ($path in $forbiddenAliasSkills) {
    if (Test-Path -LiteralPath (Join-Path $Root $path)) {
        throw "$path must not exist; the main skill already handles this trigger"
    }
}

$skillNames = @{
    'SKILL.md' = 'vault-crystallize'
}

$ordinaryCodexLayout = @(
    'vault-crystallize/SKILL.md'
)
foreach ($installPath in $ordinaryCodexLayout) {
    if ($installPath -notmatch '^[a-z0-9-]+/SKILL\.md$') {
        throw "Invalid ordinary Codex skill install path: $installPath"
    }
}

$ordinaryClaudeLayout = @(
    'vault-crystallize/SKILL.md',
    'commands/crystallize.md',
    'commands/distill.md'
)
foreach ($installPath in $ordinaryClaudeLayout) {
    if ($installPath -notmatch '^([a-z0-9-]+/SKILL\.md|commands/[a-z0-9-]+\.md)$') {
        throw "Invalid ordinary Claude install path: $installPath"
    }
}

foreach ($entry in $skillNames.GetEnumerator()) {
    $content = Get-Content -Raw -LiteralPath (Join-Path $Root $entry.Key)
    if ($content -notmatch "(?m)^name:\s+$([regex]::Escape($entry.Value))$") {
        throw "$($entry.Key) must declare name: $($entry.Value)"
    }
}

Write-Output 'artifact validation passed'
