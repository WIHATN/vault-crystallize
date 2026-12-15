#requires -Version 7.0

param(
    [string]$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
)

$ErrorActionPreference = 'Stop'

$requiredFiles = @(
    'SKILL.md',
    'README.md',
    'scripts/vault-tool-common.ps1',
    'scripts/vault-health.ps1',
    'scripts/vault-meta.ps1',
    'scripts/vault-links.ps1',
    'scripts/vault-trigger-smoke.mjs',
    'scripts/vault-trigger-smoke.ps1'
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

$forbiddenPaths = @(
    'commands',
    '.claude-plugin',
    '.codex-plugin',
    'codex',
    'skills/crystallize',
    'skills/distill'
)
foreach ($path in $forbiddenPaths) {
    if (Test-Path -LiteralPath (Join-Path $Root $path)) {
        throw "$path must not exist; vault-crystallize ships as a single ordinary skill without command wrappers, alias skills, or plugin manifests"
    }
}

$skillContent = Get-Content -Raw -LiteralPath (Join-Path $Root 'SKILL.md') -Encoding UTF8
if ($skillContent -notmatch '(?m)^name:\s+vault-crystallize$') {
    throw 'SKILL.md must declare name: vault-crystallize'
}
if ($skillContent -match '(?i)(##\s+Command:\s*distill|/distill|\bcommands/)') {
    throw 'SKILL.md must not reference removed distill workflow or commands/ wrappers'
}

foreach ($file in $requiredFiles) {
    $content = Get-Content -Raw -LiteralPath (Join-Path $Root $file) -Encoding UTF8
    if ($content -match '(?i)(d:[\\/]agent-vault|global[\\/]tools[\\/]vault-)') {
        throw "$file must not hard-code machine-specific vault paths or legacy global/tools paths"
    }
}

Write-Output 'artifact validation passed'
