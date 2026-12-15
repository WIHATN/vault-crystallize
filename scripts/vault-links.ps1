#requires -Version 7.0

param(
    [string]$Root = '',
    [switch]$Json,
    [string]$ReportPath = ''
)

$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion.Major -lt 7) {
    throw 'PowerShell 7+ is required. Run this script with pwsh, not powershell.exe.'
}

. (Join-Path $PSScriptRoot 'vault-tool-common.ps1')

$script:SkipDirs = @('.git','.obsidian','node_modules','playground','.venv','__pycache__')

$script:FileRefExts = @(
    '.png','.jpg','.jpeg','.gif','.svg','.webp','.bmp','.ico',
    '.pdf','.canvas','.xlsx','.xls','.docx','.doc','.pptx','.ppt',
    '.mp4','.mov','.avi','.mp3','.wav','.zip','.gz','.7z','.tar',
    '.py','.ipynb','.js','.mjs','.ts','.tsx','.jsx','.json','.yaml','.yml','.toml','.ini','.cfg',
    '.html','.htm','.css','.scss','.sh','.ps1','.psm1','.bat','.sql','.csv','.tsv','.txt','.log',
    '.c','.cpp','.cc','.h','.hpp','.cs','.java','.go','.rs','.rb','.php','.r','.m','.tex','.bib','.base'
)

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

function Get-RelPath {
    param(
        [Parameter(Mandatory = $true)][string]$BasePath,
        [Parameter(Mandatory = $true)][string]$FullName
    )
    return ($FullName.Substring($BasePath.Length)).TrimStart('\','/') -replace '\\','/'
}

function Get-VaultMarkdown {
    param([Parameter(Mandatory = $true)][string]$BasePath)

    $stack = New-Object System.Collections.Generic.Stack[string]
    $stack.Push($BasePath)
    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        foreach ($child in (Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue)) {
            if ($child.PSIsContainer) {
                if ($script:SkipDirs -notcontains $child.Name) { $stack.Push($child.FullName) }
            }
            elseif ($child.Extension -eq '.md') {
                Write-Output $child
            }
        }
    }
}

function Resolve-LinkTarget {
    param(
        [Parameter(Mandatory = $true)][string]$Target,
        [Parameter(Mandatory = $true)][string]$SourceRelPath
    )

    $t = $Target.ToLowerInvariant()
    if ($t -match '/') {
        if ($script:ByRelPath.ContainsKey($t)) { return $true }
        foreach ($candidate in (Get-ExplicitLinkCandidates -Target $Target -SourceRelPath $SourceRelPath)) {
            if ($script:ByExistingRelPath.ContainsKey($candidate.ToLowerInvariant())) { return $true }
        }
        return $false
    }

    if ($script:ByBasename.ContainsKey($t)) { return $true }
    foreach ($candidate in (Get-ExplicitLinkCandidates -Target $Target -SourceRelPath $SourceRelPath)) {
        if ($script:ByExistingRelPath.ContainsKey($candidate.ToLowerInvariant())) { return $true }
    }
    return $false
}

function Join-VaultRelativePath {
    param(
        [Parameter(Mandatory = $true)][string]$BaseRelPath,
        [Parameter(Mandatory = $true)][string]$Target
    )

    $parts = New-Object System.Collections.Generic.List[string]
    foreach ($segment in (($BaseRelPath -replace '\\','/') -split '/')) {
        if ($segment -and $segment -ne '.') { $parts.Add($segment) | Out-Null }
    }

    foreach ($segment in (($Target -replace '\\','/') -split '/')) {
        if (-not $segment -or $segment -eq '.') { continue }
        if ($segment -eq '..') {
            if ($parts.Count -gt 0) { $parts.RemoveAt($parts.Count - 1) }
            continue
        }
        $parts.Add($segment) | Out-Null
    }

    return ($parts -join '/')
}

function Get-ExplicitLinkCandidates {
    param(
        [Parameter(Mandatory = $true)][string]$Target,
        [Parameter(Mandatory = $true)][string]$SourceRelPath
    )

    $sourceDir = Split-Path -Parent ($SourceRelPath -replace '\\','/')
    if ($null -eq $sourceDir) { $sourceDir = '' }
    $sourceSegments = @(Get-VaultSegments -RelativePath $SourceRelPath)
    $unitRoot = if ((Test-ManagedUnitPath -RelativePath $SourceRelPath -Policy $script:Policy) -and $sourceSegments.Count -ge 2) {
        "$($sourceSegments[0])/$($sourceSegments[1])"
    } else {
        ''
    }

    $candidates = New-Object System.Collections.Generic.List[string]
    $targets = @($Target, "$Target.md")

    foreach ($candidateTarget in $targets) {
        $candidates.Add((Join-VaultRelativePath -BaseRelPath $sourceDir -Target $candidateTarget)) | Out-Null
        if ($unitRoot -ne '') {
            $candidates.Add((Join-VaultRelativePath -BaseRelPath $unitRoot -Target $candidateTarget)) | Out-Null
        }
    }

    return $candidates
}

function Get-LinkFindings {
    param(
        [Parameter(Mandatory = $true)][string]$RelPath,
        [Parameter(Mandatory = $true)][string]$FilePath
    )

    $findings = New-Object System.Collections.Generic.List[object]
    $lines = @(Get-Content -LiteralPath $FilePath -ErrorAction Stop)
    $inFence = $false

    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -match '^\s*(```|~~~)') { $inFence = -not $inFence; continue }
        if ($inFence) { continue }

        $clean = [regex]::Replace($line, '`[^`]*`', '')
        foreach ($match in [regex]::Matches($clean, '!?\[\[([^\]]+)\]\]')) {
            $inner = $match.Groups[1].Value
            $target = ((($inner -split '\|')[0]) -split '#')[0].Trim()
            if ([string]::IsNullOrWhiteSpace($target)) { continue }
            $target = $target -replace '\.md$',''

            if ($script:FileRefExts -contains [System.IO.Path]::GetExtension($target).ToLowerInvariant()) { continue }
            if (Test-ExcludedContentSegment -RelativePath ($target -replace '\\','/') -Policy $script:Policy) { continue }

            if (-not (Resolve-LinkTarget -Target $target -SourceRelPath $RelPath)) {
                $findings.Add([pscustomobject]@{
                    path    = $RelPath
                    line    = ($i + 1)
                    code    = 'broken-link'
                    target  = $inner
                    message = "Broken link: [[$inner]]"
                }) | Out-Null
            }
        }
    }
    return $findings
}

function Get-IndexMissingFindings {
    param(
        [Parameter(Mandatory = $true)][string]$BasePath,
        [Parameter(Mandatory = $true)][object[]]$AllMd
    )

    $findings = New-Object System.Collections.Generic.List[object]
    $managedTops = @($script:Policy.managedUnitGlobs | ForEach-Object { ($_ -split '/')[0] } | Where-Object { $_ })

    $roots = @{}
    foreach ($f in $AllMd) {
        $rel = Get-RelPath -BasePath $BasePath -FullName $f.FullName
        $segs = $rel -split '/'
        if ($segs -contains 'app' -or $segs -contains 'system') { continue }
        if (($managedTops -contains $segs[0]) -and ($segs -contains 'llm-wiki')) {
            $i = [array]::IndexOf($segs, 'llm-wiki')
            $roots[($segs[0..$i] -join '/')] = $true
        }
        elseif (-not $script:HasManagedUnits -and $segs[0] -eq 'llm-wiki') {
            $roots['llm-wiki'] = $true
        }
    }

    foreach ($rootRel in $roots.Keys) {
        $rootFull = Join-Path $BasePath ($rootRel -replace '/','\')
        $indexPath = Join-Path $rootFull 'index.md'
        $idxRel = Get-RelPath -BasePath $BasePath -FullName $indexPath

        if (-not (Test-Path -LiteralPath $indexPath)) {
            $findings.Add([pscustomobject]@{ path = $idxRel; line = $null; code = 'index-file-missing'; target = $null; message = 'llm-wiki index.md does not exist' }) | Out-Null
            continue
        }

        $linked = @{}
        $inFence = $false
        foreach ($l in (Get-Content -LiteralPath $indexPath -ErrorAction SilentlyContinue)) {
            if ($l -match '^\s*(```|~~~)') { $inFence = -not $inFence; continue }
            if ($inFence) { continue }
            $clean = [regex]::Replace($l, '`[^`]*`', '')
            foreach ($match in [regex]::Matches($clean, '!?\[\[([^\]]+)\]\]')) {
                $t = ((($match.Groups[1].Value -split '\|')[0]) -split '#')[0].Trim() -replace '\.md$',''
                if ($t) { $linked[($t -split '/')[-1].ToLowerInvariant()] = $true }
            }
        }

        foreach ($p in (Get-ChildItem -LiteralPath $rootFull -Recurse -File -Filter '*.md' -ErrorAction SilentlyContinue)) {
            if ($p.Name -eq 'index.md') { continue }
            $base = [System.IO.Path]::GetFileNameWithoutExtension($p.Name).ToLowerInvariant()
            if (-not $linked.ContainsKey($base)) {
                $rel = Get-RelPath -BasePath $BasePath -FullName $p.FullName
                $findings.Add([pscustomobject]@{ path = $rel; line = $null; code = 'index-missing'; target = $null; message = "Not linked from $idxRel" }) | Out-Null
            }
        }
    }
    return $findings
}

$resolvedRoot = Resolve-VaultRoot -Root $Root
$script:Policy = Get-VaultAgentPolicy -Root $resolvedRoot
$script:HasManagedUnits = Test-HasManagedUnitsLayout -BasePath $resolvedRoot -Policy $script:Policy
$script:RawDirs = @($script:Policy.materialDirs) + @($script:Policy.engineeringDirs)

$allMd = @(Get-VaultMarkdown -BasePath $resolvedRoot)
$knowledgeMd = @($allMd | Where-Object {
    $rel = Get-RelPath -BasePath $resolvedRoot -FullName $_.FullName
    (Test-RootOrGlobalKnowledgeMarkdownPath -RelativePath $rel) -or
    (Test-ManagedKnowledgeMarkdownPath -RelativePath $rel -Policy $script:Policy)
})
$script:ByBasename = @{}
$script:ByRelPath = @{}
$script:ByExistingRelPath = @{}
foreach ($f in $allMd) {
    $rel = Get-RelPath -BasePath $resolvedRoot -FullName $f.FullName
    $relNoExt = ($rel -replace '\.md$','').ToLowerInvariant()
    $script:ByExistingRelPath[$relNoExt] = $true
}
foreach ($f in $knowledgeMd) {
    $base = [System.IO.Path]::GetFileNameWithoutExtension($f.Name).ToLowerInvariant()
    $script:ByBasename[$base] = $true
    $rel = Get-RelPath -BasePath $resolvedRoot -FullName $f.FullName
    $relNoExt = ($rel -replace '\.md$','').ToLowerInvariant()
    $script:ByRelPath[$relNoExt] = $true
}

$scanFiles = @($knowledgeMd | Where-Object {
    $rel = Get-RelPath -BasePath $resolvedRoot -FullName $_.FullName
    if ($script:HasManagedUnits) {
        Test-ManagedKnowledgeMarkdownPath -RelativePath $rel -Policy $script:Policy
    }
    else {
        $segs = @(Get-VaultSegments -RelativePath $rel)
        ($segs.Count -eq 1 -and ($script:Policy.managedRootAllowedEntries -contains $segs[0])) -or
        ($segs.Count -ge 2 -and $segs[0] -eq 'llm-wiki')
    }
})

$findings = New-Object System.Collections.Generic.List[object]
foreach ($file in $scanFiles) {
    $rel = Get-RelPath -BasePath $resolvedRoot -FullName $file.FullName
    try {
        foreach ($x in (Get-LinkFindings -RelPath $rel -FilePath $file.FullName)) {
            $findings.Add($x) | Out-Null
        }
    }
    catch {
        $findings.Add([pscustomobject]@{ path = $rel; line = $null; code = 'link-read-error'; target = $null; message = "Failed to read: $($_.Exception.Message)" }) | Out-Null
    }
}

foreach ($x in (Get-IndexMissingFindings -BasePath $resolvedRoot -AllMd $knowledgeMd)) {
    $findings.Add($x) | Out-Null
}

$findingsText = if ($findings.Count -gt 0) {
    ($findings | Format-Table -AutoSize | Out-String)
} else {
    'No findings.'
}

if ($ReportPath -ne '') {
    Write-Report -Path $ReportPath -Text "vault-links`nRoot: $resolvedRoot`nFindings: $($findings.Count)`n`n$findingsText"
}

if ($Json) {
    if ($findings.Count -gt 0) {
        ConvertTo-JsonArray -Items $findings -Depth 5
    }
    else {
        '[]'
    }
}
else {
    Write-Host "vault-links"
    Write-Host "Root: $resolvedRoot"
    Write-Host "Findings: $($findings.Count)"
    if ($findings.Count -gt 0) {
        $findings | Format-Table -AutoSize
    }
}
