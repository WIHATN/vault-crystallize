#requires -Version 7.0

param(
    [string]$ScriptPath = (Join-Path $PSScriptRoot '..\scripts\vault-health.ps1')
)

$ErrorActionPreference = 'Stop'

function New-TextFile {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Content
    )

    $directory = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }

    Set-Content -LiteralPath $Path -Value $Content -Encoding UTF8
}

function New-TestAgentPolicy {
    param([Parameter(Mandatory = $true)][string]$Root)

    New-TextFile -Path (Join-Path $Root 'AGENTS.md') -Content @'
# AGENTS.md

<!-- AGENT_POLICY_START
{
  "version": 1,
  "managedUnitGlobs": ["projects/*", "research/*"],
  "projectNamePrefixes": ["skill-", "app-", "ops-", "case-"],
  "managedRootAllowedEntries": ["README.md", "AGENTS.md", "CLAUDE.md", "Handoff.md", "llm-wiki"],
  "materialDirs": ["notes", "docs", "sources", "deliverables", "scratch", "work", "outputs", "attachments", "references", "experiments", "data", "papers"],
  "engineeringDirs": ["app", "system"],
  "sensitivePathPatterns": [],
  "rootMarkdownDefaultDir": "notes",
  "engineeringRootFallbackDirs": ["system", "app", "scratch", "work"]
}
AGENT_POLICY_END -->
'@
}

function New-MinimalHandoff {
    param([Parameter(Mandatory = $true)][string]$Path)

    New-TextFile -Path $Path -Content @'
# Handoff - test

> Updated: 2026-06-07 00:00 · By: test (thread: fixture)

## Status
Fixture.

## Last Done
- 已核实：profile 仍处于未验证状态。（2026-06-07）

## Active Files
- `README.md` - Fixture.

## Decisions
- Fixture.

## Open Questions
- None.

## Next Actions
- [ ] Fixture.

## Resume
Fixture.
'@
}

function New-MinimalWikiIndex {
    param([Parameter(Mandatory = $true)][string]$Path)

    New-TextFile -Path $Path -Content @'
---
title: "Index"
type: index
updated: 2026-06-07
status: active
confidence: high
sources: []
related:
  - "[[memory]]"
---

# Index

## Read First

- [[decisions#^a]]
- [[decisions#^b]]
- [[decisions#^c]]

## Task Routes

- task 1 -> [[methods#Workflow 1]]
- task 2 -> [[methods#Workflow 2]]
- task 3 -> [[pitfalls#Pitfall 3]]
- task 4 -> [[decisions#Decision 4]]

## Pages

- [[memory]]
'@
}

$root = Join-Path ([System.IO.Path]::GetTempPath()) ("vault-health-test-" + [System.Guid]::NewGuid().ToString('N'))
$report = Join-Path $root 'report.md'

try {
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    New-TestAgentPolicy -Root $root

    $project = Join-Path $root 'projects\missing-agent'
    New-TextFile -Path (Join-Path $project 'README.md') -Content '# Missing Agent Project'
    New-MinimalHandoff -Path (Join-Path $project 'Handoff.md')
    New-MinimalWikiIndex -Path (Join-Path $project 'llm-wiki\index.md')
    New-TextFile -Path (Join-Path $project 'llm-wiki\timeline.md') -Content @'
---
type: operation-log
updated: 2026-06-07
status: active
---
# Project Timeline
## 2026-06-07 · fixture
- Scope: fixture.
- Summary: fixture.
'@

    $research = Join-Path $root 'research\missing-agent'
    New-TextFile -Path (Join-Path $research 'README.md') -Content '# Missing Agent Research'
    New-MinimalHandoff -Path (Join-Path $research 'Handoff.md')
    New-MinimalWikiIndex -Path (Join-Path $research 'llm-wiki\index.md')

    New-TextFile -Path (Join-Path $project 'work\long-draft.md') -Content (('# Draft' + [Environment]::NewLine) * 250)
    New-TextFile -Path (Join-Path $project 'system\AGENTS.md') -Content '# Wrong place'
    $publicRepo = Join-Path $project 'app'
    New-TextFile -Path (Join-Path $publicRepo 'AGENTS.md') -Content '# Private context leak'
    & git -C $publicRepo init --quiet
    & git -C $publicRepo add AGENTS.md

    # Drifted unit: violates handoff-protocol format limits and the Read First cap
    $drift = Join-Path $root 'projects\drift-unit'
    New-TextFile -Path (Join-Path $drift 'Handoff.md') -Content @'
# Handoff - drift

> 更新: 2026-06-07 · 更新者: test (thread: fixture)

## Status
This status line is intentionally padded far beyond the eighty character protocol limit to trigger the finding.

## Last Done
- One.（2026-06-01）
- Two.（2026-06-02）
- [unverified] Three.（2026-06-03）
- Four.（2026-06-04）
- Five without date suffix.

## Active Files
- `README.md` - Fixture.

## Decisions
- Fixture.

## Open Questions
- None.

## Next Actions
- [ ] A.
- [ ] B.
- [ ] C.
- [ ] D.

## Resume
Fixture.
'@
    New-TextFile -Path (Join-Path $drift 'llm-wiki\index.md') -Content @'
---
type: index
updated: 2026-06-07
confidence: high
---

# Index

## Read First

- [[decisions#^a]]
- [[decisions#^b]]
- [[decisions#^c]]
- [[decisions#^d]]

## Pages

- [[memory]]
'@
    New-TextFile -Path (Join-Path $drift 'llm-wiki\timeline.md') -Content @'
---
type: operation-log
updated: 2026-06-07
status: active
---
# Project Timeline
## 2026-06-07 - log-style heading is invalid for timeline
- Scope: fixture.
- Summary: fixture.
'@

    # Root Handoff index: lists the two compliant units, omits drift-unit, keeps one stale entry
    New-TextFile -Path (Join-Path $root 'Handoff.md') -Content @'
# Handoff

> Updated: 2026-06-07 · By: test (thread: fixture)

## Active Projects

- [[projects/missing-agent/Handoff|missing-agent]] - fixture unit.
- [[research/missing-agent/Handoff|missing-agent research]] - fixture unit.
- [[projects/ghost/Handoff|ghost]] - stale entry.
'@

    & $ScriptPath -Root $root -ReportPath $report | Out-Null
    $content = Get-Content -Raw -LiteralPath $report

    if ($content -notmatch 'project-missing-required-path') {
        throw 'Expected project-missing-required-path finding.'
    }

    if ($content -notmatch 'project-name-prefix \| projects/missing-agent') {
        throw 'Expected unprefixed project directory to be reported.'
    }

    if ($content -notmatch 'project-name-prefix \| projects/drift-unit') {
        throw 'Expected second unprefixed project directory to be reported.'
    }

    if ($content -match 'project-name-prefix \| research/missing-agent') {
        throw 'Research directory names must not be subject to project prefixes.'
    }

    if ($content -notmatch 'research-missing-required-path') {
        throw 'Expected research-missing-required-path finding.'
    }

    if ($content -notmatch 'projects/missing-agent/AGENTS\.md') {
        throw 'Expected missing project AGENTS.md to be reported.'
    }

    if ($content -notmatch 'research/missing-agent/CLAUDE\.md') {
        throw 'Expected missing research CLAUDE.md to be reported.'
    }

    if ($content -match 'projects/missing-agent/work/long-draft\.md') {
        throw 'Material-layer work/ markdown should not be health-scanned.'
    }

    if ($content -match 'project-missing-required-path \| projects/missing-agent/(notes|sources|deliverables|scratch|work|outputs|attachments)') {
        throw 'Material directories must be optional and created only when needed.'
    }

    if ($content -notmatch 'agent-doc-in-engineering-dir') {
        throw 'Expected agent-doc-in-engineering-dir finding.'
    }

    if ($content -notmatch 'projects/missing-agent/system/AGENTS\.md') {
        throw 'Expected system/AGENTS.md to be reported.'
    }

    if ($content -notmatch 'private-context-tracked-in-engineering-repo \| projects/missing-agent/app/AGENTS\.md') {
        throw 'Expected tracked private context in app Git to be reported.'
    }

    foreach ($expected in @(
        'handoff-header-format',
        'handoff-status-format',
        'handoff-lastdone-format',
        'handoff-nextactions-count',
        'llm-wiki-index-readfirst-overflow',
        'root-handoff-index-missing',
        'root-handoff-index-stale',
        'timeline-entry-format'
    )) {
        if ($content -notmatch [regex]::Escape($expected)) {
            throw "Expected $expected finding."
        }
    }

    if ($content -match 'handoff-header-format \| projects/missing-agent/Handoff\.md') {
        throw 'Compliant fixture Handoff should not trigger handoff-header-format.'
    }
    if ($content -match 'timeline-entry-format \| projects/missing-agent/llm-wiki/timeline\.md') {
        throw 'Compliant fixture timeline should not trigger timeline-entry-format.'
    }
    if ($content -notmatch 'timeline-entry-format \| projects/drift-unit/llm-wiki/timeline\.md') {
        throw 'A log-style dated heading must not pass as a project timeline entry.'
    }

    if ($content -match 'llm-wiki-index-readfirst-overflow \| projects/missing-agent/llm-wiki/index\.md') {
        throw 'Compliant fixture wiki index with Read First=3 and Task Routes>=4 should not trigger llm-wiki-index-readfirst-overflow.'
    }
    if ($content -notmatch 'llm-wiki-index-readfirst-overflow \| projects/drift-unit/llm-wiki/index\.md') {
        throw 'Expected drift-unit with 4 Read First entries to trigger llm-wiki-index-readfirst-overflow.'
    }

    if ($content -match 'handoff-lastdone-format \| projects/missing-agent/Handoff\.md') {
        throw 'A verified completion that mentions unverified downstream state must remain valid.'
    }

    if ($content -notmatch 'Last Done contains 1 explicitly unverified entry') {
        throw 'Expected explicitly unverified Last Done entry to be reported.'
    }

    if ($content -notmatch 'root-handoff-index-missing \| projects/drift-unit/Handoff\.md') {
        throw 'Expected drift-unit to be reported as missing from the root Handoff index.'
    }

    if ($content -notmatch 'root-handoff-index-stale \| Handoff\.md \| [^|]*projects/ghost/Handoff\.md') {
        throw 'Expected the ghost entry to be reported as stale.'
    }

    Write-Host 'vault-health tests passed'
}
finally {
    if (Test-Path -LiteralPath $root) {
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}
