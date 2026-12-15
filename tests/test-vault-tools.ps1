#requires -Version 7.0

param(
    [string]$ScriptsDir = (Resolve-Path (Join-Path $PSScriptRoot '..\scripts')).Path,
    [string]$TestsDir = $PSScriptRoot
)

$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion.Major -lt 7) {
    throw 'PowerShell 7+ is required. Run this script with pwsh, not powershell.exe.'
}

$scripts = Get-ChildItem -LiteralPath $ScriptsDir, $TestsDir -Filter '*.ps1' -File
foreach ($script in $scripts) {
    $tokens = $null
    $errors = $null
    [System.Management.Automation.Language.Parser]::ParseFile($script.FullName, [ref]$tokens, [ref]$errors) | Out-Null
    if ($errors.Count -gt 0) {
        $messages = $errors | ForEach-Object { "$($script.Name):$($_.Extent.StartLineNumber):$($_.Extent.StartColumnNumber) $($_.Message)" }
        throw ("PowerShell parser errors:`n" + ($messages -join "`n"))
    }
}

& (Join-Path $TestsDir 'test-vault-health.ps1') -ScriptPath (Join-Path $ScriptsDir 'vault-health.ps1')
& (Join-Path $TestsDir 'test-vault-meta.ps1') -ScriptPath (Join-Path $ScriptsDir 'vault-meta.ps1')
& (Join-Path $TestsDir 'test-vault-links.ps1') -ScriptPath (Join-Path $ScriptsDir 'vault-links.ps1')

# Portability check: standalone vault without AGENT_POLICY_START in AGENTS.md and cwd-based default root
$portableRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("vault-portable-test-" + [System.Guid]::NewGuid().ToString('N'))
try {
    New-Item -ItemType Directory -Path (Join-Path $portableRoot 'llm-wiki') -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $portableRoot 'Handoff.md') -Encoding UTF8 -Value @'
# Handoff - portable

> Updated: 2026-06-15 · By: test (thread: portable)

## Status
Clean standalone vault without AGENT_POLICY block.

## Last Done
- Verified standalone fallback.（2026-06-15）

## Active Files
None.

## Decisions
- See [[llm-wiki/decisions]].

## Open Questions
- None.

## Next Actions
- [ ] Next item.

## Resume
Start at [[llm-wiki/index]].
'@
    Set-Content -LiteralPath (Join-Path $portableRoot 'llm-wiki\index.md') -Encoding UTF8 -Value @'
---
type: index
updated: 2026-06-15
confidence: high
---

# Index

## Read First

- [[decisions]]

## Pages

- [[decisions]]
'@
    Set-Content -LiteralPath (Join-Path $portableRoot 'llm-wiki\decisions.md') -Encoding UTF8 -Value @'
---
type: decision-log
updated: 2026-06-15
confidence: high
---

# Decisions
'@

    Push-Location -LiteralPath $portableRoot
    try {
        $healthReport = Join-Path $portableRoot 'health.md'
        & (Join-Path $ScriptsDir 'vault-health.ps1') -ReportPath $healthReport | Out-Null
        $healthText = Get-Content -Raw -LiteralPath $healthReport
        if ($healthText -notmatch '- Findings: 0') {
            throw "Expected 0 findings on clean standalone vault without AGENT_POLICY, got:`n$healthText"
        }

        $metaJson = (& (Join-Path $ScriptsDir 'vault-meta.ps1') -Audit -Json) -join ''
        if ($metaJson.Trim() -ne '[]') {
            throw "Expected '[]' from vault-meta -Audit on standalone vault, got [$metaJson]."
        }

        $linksJson = (& (Join-Path $ScriptsDir 'vault-links.ps1') -Json) -join ''
        if ($linksJson.Trim() -ne '[]') {
            throw "Expected '[]' from vault-links on standalone vault, got [$linksJson]."
        }
    }
    finally {
        Pop-Location
    }
}
finally {
    if (Test-Path -LiteralPath $portableRoot) {
        Remove-Item -LiteralPath $portableRoot -Recurse -Force
    }
}

Write-Host 'vault tool tests passed'
