#requires -Version 7.0

param(
    [string]$Root = '',
    [string]$ReportPath = ''
)

$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion.Major -lt 7) {
    throw 'PowerShell 7+ is required. Run this script with pwsh, not powershell.exe.'
}

. (Join-Path $PSScriptRoot 'vault-tool-common.ps1')

function Convert-ToRelativePath {
    param(
        [Parameter(Mandatory = $true)][string]$BasePath,
        [Parameter(Mandatory = $true)][string]$Path
    )

    $baseFull = [System.IO.Path]::GetFullPath($BasePath).TrimEnd('\') + '\'
    $pathFull = [System.IO.Path]::GetFullPath($Path)
    $baseUri = New-Object System.Uri($baseFull)
    $pathUri = New-Object System.Uri($pathFull)
    $relativeUri = $baseUri.MakeRelativeUri($pathUri).ToString()
    return [System.Uri]::UnescapeDataString($relativeUri)
}

function Convert-ToVaultPath {
    param([Parameter(Mandatory = $true)][string]$Path)

    return ($Path -replace '\\', '/')
}

function Test-SkipPath {
    param([Parameter(Mandatory = $true)][string]$RelativePath)

    $path = Convert-ToVaultPath $RelativePath
    $segments = $path -split '/'

    if ($segments -contains '.git') { return $true }
    if ($segments -contains '.obsidian') { return $true }
    if ($segments -contains 'playground') { return $true }
    if ($segments -contains 'node_modules') { return $true }
    if ($segments -contains '.venv') { return $true }
    if ($segments -contains '__pycache__') { return $true }
    return $false
}

function Get-VaultFiles {
    param([Parameter(Mandatory = $true)][string]$BasePath)

    $pending = New-Object System.Collections.Generic.Stack[System.IO.DirectoryInfo]
    $pending.Push((Get-Item -LiteralPath $BasePath))

    while ($pending.Count -gt 0) {
        $directory = $pending.Pop()
        $children = Get-ChildItem -LiteralPath $directory.FullName -Force -ErrorAction SilentlyContinue

        foreach ($child in $children) {
            $relativePath = Convert-ToRelativePath -BasePath $BasePath -Path $child.FullName

            if (-not (Test-SkipPath $relativePath)) {
                if ($child.PSIsContainer) {
                    $pending.Push($child)
                }
                else {
                    Write-Output $child
                }
            }
        }
    }
}

function Add-Finding {
    param(
        [Parameter(Mandatory = $true)][string]$Level,
        [Parameter(Mandatory = $true)][string]$Code,
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Message
    )

    $script:Findings.Add([pscustomobject]@{
        Level = $Level
        Code = $Code
        Path = $Path
        Message = $Message
    }) | Out-Null
}

function Test-HandoffSections {
    param(
        [Parameter(Mandatory = $true)][System.IO.FileInfo]$File,
        [Parameter(Mandatory = $true)][string]$RelativePath
    )

    $requiredSections = @(
        'Status',
        'Last Done',
        'Active Files',
        'Decisions',
        'Open Questions',
        'Next Actions',
        'Resume'
    )

    $content = Get-Content -Raw -LiteralPath $File.FullName
    foreach ($section in $requiredSections) {
        $escaped = [regex]::Escape($section)
        if ($content -notmatch "(?m)^#+\s+$escaped\s*$") {
            Add-Finding `
                -Level 'warning' `
                -Code 'handoff-missing-section' `
                -Path $RelativePath `
                -Message "Missing section: $section"
        }
    }
}

function Get-MarkdownSectionLines {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][AllowEmptyString()][string[]]$Lines,
        [Parameter(Mandatory = $true)][string]$Section
    )

    $escaped = [regex]::Escape($Section)
    $collected = @()
    $inSection = $false
    foreach ($line in $Lines) {
        if ($line -match "^##\s+$escaped\s*$") { $inSection = $true; continue }
        if ($inSection -and $line -match '^##\s+') { break }
        if ($inSection) { $collected += $line }
    }
    return $collected
}

function Test-HandoffFormat {
    param(
        [Parameter(Mandatory = $true)][System.IO.FileInfo]$File,
        [Parameter(Mandatory = $true)][string]$RelativePath
    )

    $lines = @(Get-Content -LiteralPath $File.FullName)

    $header = $lines | Where-Object { $_ -match '^>' } | Select-Object -First 1
    if (-not $header -or $header -notmatch '^> Updated: \d{4}-\d{2}-\d{2}( \d{2}:\d{2})? · By: .+ \(thread: .+\)$') {
        Add-Finding `
            -Level 'warning' `
            -Code 'handoff-header-format' `
            -Path $RelativePath `
            -Message 'Header blockquote must match "> Updated: YYYY-MM-DD[ HH:MM] · By: <tool> (thread: <brief>)".'
    }

    $statusLines = @(Get-MarkdownSectionLines -Lines $lines -Section 'Status' | Where-Object { $_.Trim() -ne '' })
    if ($statusLines.Count -gt 1) {
        Add-Finding `
            -Level 'warning' `
            -Code 'handoff-status-format' `
            -Path $RelativePath `
            -Message "Status has $($statusLines.Count) non-empty lines; protocol requires a single line."
    }
    elseif ($statusLines.Count -eq 1 -and $statusLines[0].Length -gt 80) {
        Add-Finding `
            -Level 'warning' `
            -Code 'handoff-status-format' `
            -Path $RelativePath `
            -Message "Status is $($statusLines[0].Length) characters; protocol max is 80."
    }

    $lastDoneBullets = @(Get-MarkdownSectionLines -Lines $lines -Section 'Last Done' | Where-Object { $_ -match '^- ' })
    if ($lastDoneBullets.Count -gt 4) {
        Add-Finding `
            -Level 'warning' `
            -Code 'handoff-lastdone-format' `
            -Path $RelativePath `
            -Message "Last Done has $($lastDoneBullets.Count) entries; protocol max is 4 (sliding window)."
    }
    $undated = @($lastDoneBullets | Where-Object { $_ -notmatch '[（(]\d{4}-\d{2}-\d{2}[）)]\s*$' })
    if ($undated.Count -gt 0) {
        Add-Finding `
            -Level 'warning' `
            -Code 'handoff-lastdone-format' `
            -Path $RelativePath `
            -Message "$($undated.Count) Last Done entry(ies) missing the (YYYY-MM-DD) date suffix."
    }
    $unverified = @($lastDoneBullets | Where-Object { $_ -match '(?i)^-\s+\[(未验证|unverified)\]' })
    if ($unverified.Count -gt 0) {
        Add-Finding `
            -Level 'warning' `
            -Code 'handoff-lastdone-format' `
            -Path $RelativePath `
            -Message "Last Done contains $($unverified.Count) explicitly unverified entry(ies); move them to Open Questions."
    }

    $checkboxes = @(Get-MarkdownSectionLines -Lines $lines -Section 'Next Actions' | Where-Object { $_ -match '^- \[[ xX]\]' })
    if ($checkboxes.Count -gt 3) {
        Add-Finding `
            -Level 'warning' `
            -Code 'handoff-nextactions-count' `
            -Path $RelativePath `
            -Message "Next Actions has $($checkboxes.Count) checkboxes; protocol max is 3 (sliding window)."
    }
}

function Test-TimelineFormat {
    param(
        [Parameter(Mandatory = $true)][System.IO.FileInfo]$File,
        [Parameter(Mandatory = $true)][string]$RelativePath
    )

    $lines = @(Get-Content -LiteralPath $File.FullName)
    $entries = @($lines | Where-Object { $_ -match '^##\s+' })
    $invalid = @($entries | Where-Object { $_ -notmatch '^##\s+\d{4}-\d{2}-\d{2}\s+·\s+.+$' })

    if ($entries.Count -eq 0 -or $invalid.Count -gt 0) {
        Add-Finding `
            -Level 'warning' `
            -Code 'timeline-entry-format' `
            -Path $RelativePath `
            -Message 'timeline.md must contain dated "## YYYY-MM-DD · <title>" entries.'
    }
}

function Test-RequiredPaths {
    param(
        [Parameter(Mandatory = $true)][System.IO.DirectoryInfo]$Directory,
        [Parameter(Mandatory = $true)][string]$BaseRelativePath,
        [Parameter(Mandatory = $true)][string]$Code,
        [Parameter(Mandatory = $true)][string[]]$RequiredPaths
    )

    foreach ($requiredPath in $RequiredPaths) {
        $absolutePath = Join-Path $Directory.FullName $requiredPath
        if (-not (Test-Path -LiteralPath $absolutePath)) {
            $findingPath = Convert-ToVaultPath (Join-Path $BaseRelativePath $requiredPath)
            Add-Finding `
                -Level 'warning' `
                -Code $Code `
                -Path $findingPath `
                -Message "Missing required path: $requiredPath"
        }
    }
}

function Test-ProjectSkeletons {
    param([Parameter(Mandatory = $true)][string]$BasePath)

    $policy = $script:Policy
    $managedRootRequiredPaths = @($policy.managedRootAllowedEntries)

    foreach ($glob in @($policy.managedUnitGlobs)) {
        $rootName = ($glob -split '/')[0]
        if (-not $rootName) { continue }
        $unitsRoot = Join-Path $BasePath $rootName
        if (-not (Test-Path -LiteralPath $unitsRoot)) { continue }

        $code = if ($rootName -eq 'research') { 'research-missing-required-path' } else { 'project-missing-required-path' }
        foreach ($unit in Get-ChildItem -LiteralPath $unitsRoot -Directory -Force) {
            $relativePath = Convert-ToVaultPath (Convert-ToRelativePath -BasePath $BasePath -Path $unit.FullName)
            Test-RequiredPaths `
                -Directory $unit `
                -BaseRelativePath $relativePath `
                -Code $code `
                -RequiredPaths $managedRootRequiredPaths
        }
    }
}

function Test-ProjectNamePrefixes {
    param([Parameter(Mandatory = $true)][string]$BasePath)

    $policy = $script:Policy
    $allowedPrefixes = @($policy.projectNamePrefixes)
    if ($allowedPrefixes.Count -eq 0) { return }

    $projectsRoot = Join-Path $BasePath 'projects'
    if (-not (Test-Path -LiteralPath $projectsRoot)) { return }

    foreach ($project in Get-ChildItem -LiteralPath $projectsRoot -Directory -Force) {
        $hasAllowedPrefix = $false
        foreach ($prefix in $allowedPrefixes) {
            if ($project.Name.StartsWith([string]$prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                $hasAllowedPrefix = $true
                break
            }
        }

        if (-not $hasAllowedPrefix) {
            $relativePath = Convert-ToVaultPath (Convert-ToRelativePath -BasePath $BasePath -Path $project.FullName)
            Add-Finding `
                -Level 'warning' `
                -Code 'project-name-prefix' `
                -Path $relativePath `
                -Message "Project directory must start with one of: $($allowedPrefixes -join ', ')."
        }
    }
}

function Test-AgentDocPairs {
    param([Parameter(Mandatory = $true)][string]$BasePath)

    $policy = $script:Policy
    $agentDocs = Get-VaultFiles -BasePath $BasePath |
        Where-Object { $_.Name -in @('AGENTS.md', 'CLAUDE.md') } |
        Where-Object {
            $relativePath = Convert-ToVaultPath (Convert-ToRelativePath -BasePath $BasePath -Path $_.FullName)
            -not (Test-ExcludedContentSegment -RelativePath $relativePath -Policy $policy)
        }

    $directories = $agentDocs |
        ForEach-Object { $_.Directory.FullName } |
        Sort-Object -Unique

    foreach ($directory in $directories) {
        $agentsPath = Join-Path $directory 'AGENTS.md'
        $claudePath = Join-Path $directory 'CLAUDE.md'

        if ((Test-Path -LiteralPath $agentsPath) -and -not (Test-Path -LiteralPath $claudePath)) {
            $relativePath = Convert-ToVaultPath (Convert-ToRelativePath -BasePath $BasePath -Path $claudePath)
            Add-Finding `
                -Level 'warning' `
                -Code 'agent-doc-unpaired' `
                -Path $relativePath `
                -Message 'AGENTS.md and CLAUDE.md should exist in the same directory.'
        }

        if ((Test-Path -LiteralPath $claudePath) -and -not (Test-Path -LiteralPath $agentsPath)) {
            $relativePath = Convert-ToVaultPath (Convert-ToRelativePath -BasePath $BasePath -Path $agentsPath)
            Add-Finding `
                -Level 'warning' `
                -Code 'agent-doc-unpaired' `
                -Path $relativePath `
                -Message 'AGENTS.md and CLAUDE.md should exist in the same directory.'
        }
    }
}

function Test-EngineeringAgentDocs {
    param([Parameter(Mandatory = $true)][string]$BasePath)

    $policy = $script:Policy

    foreach ($glob in @($policy.managedUnitGlobs)) {
        $rootName = ($glob -split '/')[0]
        $unitsRoot = Join-Path $BasePath $rootName
        if (-not (Test-Path -LiteralPath $unitsRoot)) { continue }

        foreach ($unit in Get-ChildItem -LiteralPath $unitsRoot -Directory -Force) {
            foreach ($engineeringDir in $policy.engineeringDirs) {
                $engineeringPath = Join-Path $unit.FullName $engineeringDir
                if (-not (Test-Path -LiteralPath $engineeringPath)) { continue }

                $agentDocs = Get-ChildItem -LiteralPath $engineeringPath -Recurse -Force -File -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -in @('AGENTS.md', 'CLAUDE.md') }

                foreach ($agentDoc in $agentDocs) {
                    $relativePath = Convert-ToVaultPath (Convert-ToRelativePath -BasePath $BasePath -Path $agentDoc.FullName)
                    if (($relativePath -split '/') -contains '.git') { continue }

                    Add-Finding `
                        -Level 'warning' `
                        -Code 'agent-doc-in-engineering-dir' `
                        -Path $relativePath `
                        -Message 'Project-level AGENTS.md and CLAUDE.md should live at the project root, not in app/ or system/.'
                }
            }
        }
    }
}

function Test-EngineeringRepoPrivacy {
    param([Parameter(Mandatory = $true)][string]$BasePath)

    $policy = $script:Policy
    $privateContextPattern = '(^|/)(AGENTS\.md|CLAUDE\.md|Handoff\.md)(/|$)|(^|/)llm-wiki(/|$)'

    foreach ($glob in @($policy.managedUnitGlobs)) {
        $rootName = ($glob -split '/')[0]
        $unitsRoot = Join-Path $BasePath $rootName
        if (-not (Test-Path -LiteralPath $unitsRoot)) { continue }

        foreach ($unit in Get-ChildItem -LiteralPath $unitsRoot -Directory -Force) {
            foreach ($engineeringDir in $policy.engineeringDirs) {
                $engineeringPath = Join-Path $unit.FullName $engineeringDir
                if (-not (Test-Path -LiteralPath (Join-Path $engineeringPath '.git'))) { continue }

                $repoRoot = & git -C $engineeringPath rev-parse --show-toplevel 2>$null
                if ($LASTEXITCODE -ne 0 -or -not $repoRoot) { continue }
                if ([System.IO.Path]::GetFullPath($repoRoot.Trim()) -ne [System.IO.Path]::GetFullPath($engineeringPath)) { continue }

                $trackedPaths = @(& git -C $engineeringPath ls-files 2>$null)
                if ($LASTEXITCODE -ne 0) { continue }

                foreach ($trackedPath in $trackedPaths) {
                    $vaultPath = Convert-ToVaultPath $trackedPath
                    if ($vaultPath -notmatch $privateContextPattern) { continue }

                    $relativePath = Convert-ToVaultPath (
                        Convert-ToRelativePath -BasePath $BasePath -Path (Join-Path $engineeringPath $trackedPath)
                    )
                    Add-Finding `
                        -Level 'warning' `
                        -Code 'private-context-tracked-in-engineering-repo' `
                        -Path $relativePath `
                        -Message 'Independent app/system repositories must not track vault-private agent context.'
                }
            }
        }
    }
}

function Test-RootHandoffIndex {
    param([Parameter(Mandatory = $true)][string]$BasePath)

    if (-not $script:HasManagedUnits) { return }

    $rootHandoff = Join-Path $BasePath 'Handoff.md'
    if (-not (Test-Path -LiteralPath $rootHandoff)) { return }

    $policy = $script:Policy
    $lines = @(Get-Content -LiteralPath $rootHandoff -Encoding UTF8)
    $indexBody = (Get-MarkdownSectionLines -Lines $lines -Section 'Active Projects') -join "`n"
    $rootNames = @($policy.managedUnitGlobs | ForEach-Object { ($_ -split '/')[0] })

    foreach ($rootName in $rootNames) {
        $unitsRoot = Join-Path $BasePath $rootName
        if (-not (Test-Path -LiteralPath $unitsRoot)) { continue }

        foreach ($unit in Get-ChildItem -LiteralPath $unitsRoot -Directory -Force) {
            if (-not (Test-Path -LiteralPath (Join-Path $unit.FullName 'Handoff.md'))) { continue }
            $unitPath = "$rootName/$($unit.Name)"
            if ($indexBody -notmatch [regex]::Escape("[[$unitPath/Handoff")) {
                Add-Finding `
                    -Level 'warning' `
                    -Code 'root-handoff-index-missing' `
                    -Path "$unitPath/Handoff.md" `
                    -Message 'Managed unit is not listed in root Handoff.md ## Active Projects; a cold-start agent cannot find it.'
            }
        }
    }

    $unitPattern = "^($($rootNames -join '|'))/[^/]+/Handoff$"
    foreach ($match in [regex]::Matches($indexBody, '\[\[([^\]|#]+)')) {
        $target = $match.Groups[1].Value.Trim()
        if ($target -notmatch $unitPattern) { continue }
        if (-not (Test-Path -LiteralPath (Join-Path $BasePath "$target.md"))) {
            Add-Finding `
                -Level 'warning' `
                -Code 'root-handoff-index-stale' `
                -Path 'Handoff.md' `
                -Message "Active Projects entry points to a missing unit Handoff: $target.md"
        }
    }
}

function Test-MarkdownFile {
    param(
        [Parameter(Mandatory = $true)][System.IO.FileInfo]$File,
        [Parameter(Mandatory = $true)][string]$RelativePath
    )

    $vaultPath = Convert-ToVaultPath $RelativePath
    $lines = @(Get-Content -LiteralPath $File.FullName)
    $content = $lines -join "`n"

    if ($lines.Count -gt 200) {
        Add-Finding `
            -Level 'info' `
            -Code 'markdown-length' `
            -Path $RelativePath `
            -Message "Markdown file has $($lines.Count) lines."
    }

    if (($vaultPath -split '/') -contains 'llm-wiki') {
        if ($lines.Count -eq 0 -or $lines[0] -ne '---') {
            Add-Finding `
                -Level 'warning' `
                -Code 'llm-wiki-frontmatter' `
                -Path $RelativePath `
                -Message 'llm-wiki markdown should start with frontmatter.'
        }
    }
    if ($vaultPath -match '(^|/)llm-wiki/timeline\.md$') {
        Test-TimelineFormat -File $File -RelativePath $vaultPath
    }

    if ($vaultPath -match '(^|/)llm-wiki/index\.md$' -and $content -notmatch '\[\[[^\]]+\]\]') {
        Add-Finding `
            -Level 'warning' `
            -Code 'llm-wiki-index-links' `
            -Path $RelativePath `
            -Message 'llm-wiki/index.md should include at least one wikilink.'
    }

    if ($vaultPath -match '(^|/)llm-wiki/index\.md$') {
        $readFirst = @(Get-MarkdownSectionLines -Lines $lines -Section 'Read First' | Where-Object { $_ -match '^- ' })
        if ($readFirst.Count -gt 3) {
            Add-Finding `
                -Level 'warning' `
                -Code 'llm-wiki-index-readfirst-overflow' `
                -Path $RelativePath `
                -Message "Read First has $($readFirst.Count) entries; protocol max is 3 - current status belongs in Handoff, not the index."
        }
    }

    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line.TrimStart().StartsWith('|') -and $line -match '\[\[[^\]\|]+\|[^\]]+\]\]') {
            $lineNo = $i + 1
            Add-Finding `
                -Level 'warning' `
                -Code 'table-aliased-wikilink' `
                -Path "${RelativePath}:$lineNo" `
                -Message 'Table row contains an aliased wikilink.'
        }
    }
}

function Convert-FindingsToMarkdown {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][System.Collections.Generic.List[object]]$Items,
        [Parameter(Mandatory = $true)][string]$ResolvedRoot
    )

    $output = New-Object System.Collections.Generic.List[string]
    $output.Add('# Vault Health Report') | Out-Null
    $output.Add('') | Out-Null
    $output.Add('## Summary') | Out-Null
    $output.Add('') | Out-Null
    $output.Add("- Root: $ResolvedRoot") | Out-Null
    $output.Add("- Findings: $($Items.Count)") | Out-Null
    $output.Add('') | Out-Null
    $output.Add('## Findings') | Out-Null
    $output.Add('') | Out-Null

    if ($Items.Count -eq 0) {
        $output.Add('No findings.') | Out-Null
    }
    else {
        $output.Add('| Level | Code | Path | Message |') | Out-Null
        $output.Add('| --- | --- | --- | --- |') | Out-Null
        foreach ($item in $Items) {
            $level = ($item.Level -replace '\|', '\|')
            $code = ($item.Code -replace '\|', '\|')
            $path = ($item.Path -replace '\|', '\|')
            $message = ($item.Message -replace '\|', '\|')
            $output.Add("| $level | $code | $path | $message |") | Out-Null
        }
    }

    return ($output -join "`n")
}

$resolvedRoot = Resolve-VaultRoot -Root $Root
$script:Policy = Get-VaultAgentPolicy -Root $resolvedRoot
$script:HasManagedUnits = Test-HasManagedUnitsLayout -BasePath $resolvedRoot -Policy $script:Policy
$Findings = New-Object System.Collections.Generic.List[object]

Test-ProjectNamePrefixes -BasePath $resolvedRoot
Test-ProjectSkeletons -BasePath $resolvedRoot
Test-AgentDocPairs -BasePath $resolvedRoot
Test-EngineeringAgentDocs -BasePath $resolvedRoot
Test-EngineeringRepoPrivacy -BasePath $resolvedRoot
Test-RootHandoffIndex -BasePath $resolvedRoot

$files = Get-VaultFiles -BasePath $resolvedRoot

foreach ($file in $files) {
    $relativePath = Convert-ToRelativePath -BasePath $resolvedRoot -Path $file.FullName
    $vaultPath = Convert-ToVaultPath $relativePath

    if (
        -not (Test-SkipPath $relativePath) -and
        (
            (Test-RootOrGlobalKnowledgeMarkdownPath -RelativePath $vaultPath) -or
            (Test-ManagedKnowledgeMarkdownPath -RelativePath $vaultPath -Policy $script:Policy)
        )
    ) {
        $isUnitHandoff = (
            $file.Name -eq 'Handoff.md' -and (
                (Test-ManagedRootHandoffPath -RelativePath $vaultPath -Policy $script:Policy) -or
                (-not $script:HasManagedUnits -and $vaultPath -eq 'Handoff.md')
            )
        )
        if ($isUnitHandoff) {
            Test-HandoffSections -File $file -RelativePath $vaultPath
            Test-HandoffFormat -File $file -RelativePath $vaultPath
        }

        if ($file.Extension -eq '.md') {
            Test-MarkdownFile -File $file -RelativePath $vaultPath
        }
    }
}

Write-Host 'Vault health summary'
Write-Host "Root: $resolvedRoot"
Write-Host "Findings: $($Findings.Count)"

if ($Findings.Count -gt 0) {
    $Findings | Sort-Object Level, Code, Path | Format-Table -AutoSize
}

if ($ReportPath -ne '') {
    if (Test-Path -LiteralPath $ReportPath) {
        throw "ReportPath already exists: $ReportPath"
    }

    $report = Convert-FindingsToMarkdown -Items $Findings -ResolvedRoot $resolvedRoot
    Set-Content -LiteralPath $ReportPath -Value $report -Encoding UTF8
}
