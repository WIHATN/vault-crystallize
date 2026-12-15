#requires -Version 7.0

param(
    [string]$ScriptPath = (Join-Path $PSScriptRoot '..\scripts\vault-meta.ps1')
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

$root = Join-Path ([System.IO.Path]::GetTempPath()) ("vault-meta-test-" + [System.Guid]::NewGuid().ToString('N'))
$today = (Get-Date).ToString('yyyy-MM-dd')
$old = (Get-Date).AddDays(-100).ToString('yyyy-MM-dd')

try {
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    New-TestAgentPolicy -Root $root

    # 合法页（新鲜、high）
    New-WikiPage -Path (Join-Path $root 'projects\alpha\llm-wiki\decisions.md') -Content @"
---
type: decision-log
updated: $today
confidence: high
---

# Alpha decisions
"@

    # 过期 + unverified
    New-WikiPage -Path (Join-Path $root 'projects\beta\llm-wiki\memory.md') -Content @"
---
type: memory
updated: $old
confidence: unverified
---

# Beta memory
"@

    # research 域一页
    New-WikiPage -Path (Join-Path $root 'research\gamma\llm-wiki\pitfalls.md') -Content @"
---
type: pitfall
updated: $today
confidence: low
---

# Gamma pitfalls
"@

    # === Task 1 断言：默认 query -Json 列出全部 3 页 ===
    $all = & $ScriptPath -Root $root -Json | ConvertFrom-Json
    if ($all.Count -ne 3) {
        throw "Expected 3 pages, got $($all.Count)."
    }
    $paths = $all | ForEach-Object { $_.path }
    if ($paths -notcontains 'projects/alpha/llm-wiki/decisions.md') {
        throw 'Expected projects/alpha/llm-wiki/decisions.md in output.'
    }
    if ($paths -notcontains 'research/gamma/llm-wiki/pitfalls.md') {
        throw 'Expected research/gamma/llm-wiki/pitfalls.md in output.'
    }
    $alpha = $all | Where-Object { $_.path -eq 'projects/alpha/llm-wiki/decisions.md' }
    if ($alpha.type -ne 'decision-log') { throw "Expected type decision-log, got $($alpha.type)." }
    if ($alpha.status -ne 'active') { throw "Expected default status active, got $($alpha.status)." }

    # === Task 2 夹具：问题页 ===
    $future = (Get-Date).AddDays(10).ToString('yyyy-MM-dd')

    # 缺 confidence
    New-WikiPage -Path (Join-Path $root 'projects\delta\llm-wiki\methods.md') -Content @"
---
type: method
updated: $today
---

# Delta methods
"@

    # 枚举非法 + 日期非法
    New-WikiPage -Path (Join-Path $root 'projects\epsilon\llm-wiki\notes.md') -Content @"
---
type: wrongtype
updated: 2026-13-99
confidence: hihg
---

# Epsilon notes
"@

    # 未来日期
    New-WikiPage -Path (Join-Path $root 'projects\zeta\llm-wiki\memory.md') -Content @"
---
type: memory
updated: $future
confidence: high
---

# Zeta memory
"@

    # 前导空行后才是 frontmatter（F10）：应被正常解析，不误报缺字段
    New-WikiPage -Path (Join-Path $root 'projects\eta2\llm-wiki\leading.md') -Content @"

---
type: memory
updated: $today
confidence: high
---

# Leading blank frontmatter
"@

    # === Task 2 断言：audit -Json 报出应有 findings ===
    $audit = & $ScriptPath -Root $root -Audit -Json | ConvertFrom-Json
    function Test-Finding($items, $path, $code) {
        return [bool]($items | Where-Object { $_.path -eq $path -and $_.code -eq $code })
    }
    if (-not (Test-Finding $audit 'projects/delta/llm-wiki/methods.md' 'meta-missing-field')) {
        throw 'Expected meta-missing-field for delta methods.md.'
    }
    if (-not (Test-Finding $audit 'projects/epsilon/llm-wiki/notes.md' 'meta-invalid-enum')) {
        throw 'Expected meta-invalid-enum for epsilon notes.md.'
    }
    if (-not (Test-Finding $audit 'projects/epsilon/llm-wiki/notes.md' 'meta-invalid-date')) {
        throw 'Expected meta-invalid-date for epsilon notes.md.'
    }
    if (-not (Test-Finding $audit 'projects/zeta/llm-wiki/memory.md' 'meta-future-date')) {
        throw 'Expected meta-future-date for zeta memory.md.'
    }
    # 合法页不应产生 finding
    if (Test-Finding $audit 'projects/alpha/llm-wiki/decisions.md' 'meta-missing-field') {
        throw 'Did not expect findings for valid alpha decisions.md.'
    }
    # F10：前导空行后的 frontmatter 应被解析，不误报缺字段
    if (Test-Finding $audit 'projects/eta2/llm-wiki/leading.md' 'meta-missing-field') {
        throw 'F10: frontmatter after a leading blank line should still be parsed.'
    }

    # === Task 3 断言：query 过滤器 ===

    # -Confidence unverified,low → beta(unverified) + gamma(low)
    $weak = & $ScriptPath -Root $root -Confidence unverified,low -Json | ConvertFrom-Json
    $weakPaths = $weak | ForEach-Object { $_.path }
    if ($weak.Count -ne 2) { throw "Expected 2 weak-confidence pages, got $($weak.Count)." }
    if ($weakPaths -notcontains 'projects/beta/llm-wiki/memory.md') { throw 'Expected beta memory.md in weak set.' }
    if ($weakPaths -notcontains 'research/gamma/llm-wiki/pitfalls.md') { throw 'Expected gamma pitfalls.md in weak set.' }

    # -Type decision-log → 仅 alpha
    $decisions = & $ScriptPath -Root $root -Type decision-log -Json | ConvertFrom-Json
    if ($decisions.Count -ne 1) { throw "Expected 1 decision-log page, got $($decisions.Count)." }
    if ($decisions[0].path -ne 'projects/alpha/llm-wiki/decisions.md') { throw 'Expected alpha decisions.md for type filter.' }

    # -StaleDays 50 → 仅 beta(100天前)；其余为 today 或未来
    $stale = & $ScriptPath -Root $root -StaleDays 50 -Json | ConvertFrom-Json
    $stalePaths = $stale | ForEach-Object { $_.path }
    if ($stalePaths -notcontains 'projects/beta/llm-wiki/memory.md') { throw 'Expected beta memory.md in stale set.' }
    if ($stalePaths -contains 'projects/alpha/llm-wiki/decisions.md') { throw 'Did not expect fresh alpha in stale set.' }

    # === Task 4 断言：ReportPath 写文件且不覆盖 ===
    $report = Join-Path $root 'meta-report.md'
    & $ScriptPath -Root $root -Audit -ReportPath $report | Out-Null
    if (-not (Test-Path -LiteralPath $report)) { throw 'Expected report file to be written.' }
    $reportContent = Get-Content -Raw -LiteralPath $report
    if ($reportContent -notmatch 'meta-invalid-enum') { throw 'Expected audit findings in report file.' }

    $threw = $false
    try { & $ScriptPath -Root $root -Audit -ReportPath $report | Out-Null }
    catch { $threw = $true }
    if (-not $threw) { throw 'Expected error when ReportPath already exists.' }

    # === 回归：空结果 -Json 必须是合法 JSON 空数组 '[]' ===
    $emptyRaw = (& $ScriptPath -Root $root -Type glossary -Json) -join ''
    if ($emptyRaw.Trim() -ne '[]') { throw "Expected '[]' for empty query json, got [$emptyRaw]." }

    Write-Host 'vault-meta tests passed'
}
finally {
    if (Test-Path -LiteralPath $root) {
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}
