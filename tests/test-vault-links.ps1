#requires -Version 7.0

param(
    [string]$ScriptPath = (Join-Path $PSScriptRoot '..\scripts\vault-links.ps1')
)

$ErrorActionPreference = 'Stop'

function New-WikiPage {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Content
    )
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    Set-Content -LiteralPath $Path -Value $Content -Encoding UTF8
}

function New-TestAgentPolicy {
    param([Parameter(Mandatory = $true)][string]$Root)

    New-WikiPage -Path (Join-Path $Root 'AGENTS.md') -Content @'
# AGENTS.md

<!-- AGENT_POLICY_START
{
  "version": 1,
  "managedUnitGlobs": ["projects/*", "research/*"],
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

$root = Join-Path ([System.IO.Path]::GetTempPath()) ("vault-links-test-" + [System.Guid]::NewGuid().ToString('N'))
$clean = Join-Path ([System.IO.Path]::GetTempPath()) ("vault-links-clean-" + [System.Guid]::NewGuid().ToString('N'))

try {
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    New-Item -ItemType Directory -Path $clean -Force | Out-Null
    New-TestAgentPolicy -Root $root
    New-TestAgentPolicy -Root $clean

    # --- problem root: alpha llm-wiki ---
    New-WikiPage -Path (Join-Path $root 'projects\alpha\llm-wiki\index.md') -Content @'
---
type: index
updated: 2026-06-15
confidence: high
---

# Alpha index

- [[memory]]
- [[decisions]]
- [[spec-v1.2]]
- [[nested]]
'@

    New-WikiPage -Path (Join-Path $root 'projects\alpha\llm-wiki\decisions.md') -Content @'
---
type: decision-log
updated: 2026-06-15
confidence: high
---

# Alpha decisions
'@

    New-WikiPage -Path (Join-Path $root 'projects\alpha\llm-wiki\memory.md') -Content @'
---
type: memory
updated: 2026-06-15
confidence: high
---

# Alpha memory

Good link to [[decisions]].
Aliased + anchor [[decisions|See decisions#^anchor]].
Self embed ![[memory]].
Broken link [[nonexistent-xyz]] here.
Inline code `[[should-be-ignored]]` must be skipped.

```
fenced [[also-ignored]] block
```

~~~
tilde [[tilde-ignored]] block
~~~

Attachment embed ![[pic.png]] skipped.
App pointer [[app/CHANGELOG]] should resolve.
HTML ref [[ghost-report.html]] is a file reference.
Code ref [[ghost-script.py]] is a file reference.
Dotted note [[spec-v1.2]] should resolve.
Dotted broken [[ghost-v9.9]] should be flagged.
Material-only basename [[source-only]] should not satisfy knowledge navigation.
'@

    # 点号笔记名（F1）：spec-v1.2 真实存在
    New-WikiPage -Path (Join-Path $root 'projects\alpha\llm-wiki\spec-v1.2.md') -Content @'
---
type: note
updated: 2026-06-15
confidence: high
---

# Spec v1.2
'@

    # 嵌套子目录页（F2）：被 root index.md 链接
    New-WikiPage -Path (Join-Path $root 'projects\alpha\llm-wiki\sub\nested.md') -Content @'
---
type: note
updated: 2026-06-15
confidence: high
---

# Nested
'@

    # 存在但未挂 index 的页
    New-WikiPage -Path (Join-Path $root 'projects\alpha\llm-wiki\orphanpage.md') -Content @'
---
type: note
updated: 2026-06-15
confidence: high
---

# Orphan page
'@

    # app/ 工程体文件：可被链接解析到，但其自身不被扫描
    New-WikiPage -Path (Join-Path $root 'projects\alpha\app\CHANGELOG.md') -Content @'
# Changelog

Broken link inside app [[zzz-nonexistent-in-app]] must NOT be scanned.
'@

    # notes/ 页：材料层，不被扫描。
    New-WikiPage -Path (Join-Path $root 'projects\alpha\notes\realnote.md') -Content @'
# Real note

Broken nav link [[notes-bogus-abc]] in a notes page (excluded from scan).
'@

    # sources/ 页：材料层里的同名页不能让知识层 basename 链接通过。
    New-WikiPage -Path (Join-Path $root 'projects\alpha\sources\source-only.md') -Content @'
# Source only

This material page is not part of the knowledge navigation index.
'@

    # work/ 页：原始草稿层，不被扫描。
    New-WikiPage -Path (Join-Path $root 'projects\alpha\work\scratch.md') -Content @'
# Scratch

Half-baked [[totally-bogus-xyz]] in work/ (excluded from scan).
'@

    # 缺 index.md 的 llm-wiki（F3）
    New-WikiPage -Path (Join-Path $root 'projects\beta2\llm-wiki\loner.md') -Content @'
---
type: note
updated: 2026-06-15
confidence: high
---

# Loner
'@

    # --- clean root (all links resolve, all pages indexed) ---
    New-WikiPage -Path (Join-Path $clean 'projects\clean\llm-wiki\index.md') -Content @'
---
type: index
updated: 2026-06-15
confidence: high
---

# Clean index

- [[notea]]
'@

    New-WikiPage -Path (Join-Path $clean 'projects\clean\llm-wiki\notea.md') -Content @'
---
type: note
updated: 2026-06-15
confidence: high
---

# Note A

Back to [[index]].
'@

    $res = & $ScriptPath -Root $root -Json | ConvertFrom-Json
    $brokenTargets = @($res | Where-Object { $_.code -eq 'broken-link' } | ForEach-Object { "$($_.target)" })
    $joined = ($brokenTargets -join '|')

    # === broken-link: 应报 ===
    if ($joined -notmatch 'nonexistent-xyz') { throw "Expected broken-link for nonexistent-xyz; got [$joined]." }
    if ($joined -notmatch 'ghost-v9\.9') { throw 'F1: dotted-name note link must be validated, not skipped.' }
    if ($joined -notmatch 'source-only') { throw 'Material dirs must not satisfy knowledge-layer basename navigation.' }

    # === broken-link: 不应报 ===
    foreach ($pat in @('should-be-ignored','also-ignored','tilde-ignored','pic\.png','ghost-report','ghost-script','decisions','spec-v1\.2','app/CHANGELOG','zzz-nonexistent-in-app','notes-bogus-abc','totally-bogus-xyz')) {
        if ($joined -match $pat) { throw "Did not expect broken-link matching '$pat'; got [$joined]." }
    }

    # 断链 finding 带行号与 path
    $bl = $res | Where-Object { $_.code -eq 'broken-link' -and $_.target -match 'nonexistent-xyz' } | Select-Object -First 1
    if ($bl.path -ne 'projects/alpha/llm-wiki/memory.md') { throw "Expected broken-link path memory.md, got $($bl.path)." }
    if (-not ($bl.line -gt 0)) { throw 'Expected broken-link to carry a line number.' }

    # === index-missing ===
    $idxMissing = @($res | Where-Object { $_.code -eq 'index-missing' } | ForEach-Object { $_.path })
    if ($idxMissing -notcontains 'projects/alpha/llm-wiki/orphanpage.md') { throw 'Expected index-missing for orphanpage.md.' }
    foreach ($p in @('projects/alpha/llm-wiki/memory.md','projects/alpha/llm-wiki/decisions.md','projects/alpha/llm-wiki/index.md','projects/alpha/llm-wiki/spec-v1.2.md')) {
        if ($idxMissing -contains $p) { throw "Did not expect index-missing for $p." }
    }
    if ($idxMissing -contains 'projects/alpha/llm-wiki/sub/nested.md') { throw 'F2: nested page linked from root index must not be index-missing.' }
    if ($idxMissing -contains 'projects/beta2/llm-wiki/loner.md') { throw 'F3: page under index-less llm-wiki must not be flagged index-missing.' }

    # === index-file-missing（F3）===
    $ifm = @($res | Where-Object { $_.code -eq 'index-file-missing' } | ForEach-Object { $_.path })
    if ($ifm -notcontains 'projects/beta2/llm-wiki/index.md') { throw 'F3: missing index.md should be reported as index-file-missing.' }

    # === 干净库 -Json 输出 [] ===
    $cleanRaw = (& $ScriptPath -Root $clean -Json) -join ''
    if ($cleanRaw.Trim() -ne '[]') { throw "Expected '[]' for clean root, got [$cleanRaw]." }

    Write-Host 'vault-links tests passed'
}
finally {
    foreach ($d in @($root, $clean)) {
        if (Test-Path -LiteralPath $d) { Remove-Item -LiteralPath $d -Recurse -Force }
    }
}
