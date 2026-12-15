#requires -Version 7.0

function Get-DefaultVaultAgentPolicy {
    return [pscustomobject]@{
        version                     = 1
        managedUnitGlobs            = @('projects/*', 'research/*')
        projectNamePrefixes         = @()
        managedRootAllowedEntries   = @('README.md', 'AGENTS.md', 'CLAUDE.md', 'Handoff.md', 'llm-wiki')
        materialDirs                = @('notes', 'docs', 'sources', 'deliverables', 'scratch', 'work', 'outputs', 'attachments', 'references', 'experiments', 'data', 'papers')
        engineeringDirs             = @('app', 'system')
        sensitivePathPatterns       = @()
        rootMarkdownDefaultDir      = 'notes'
        engineeringRootFallbackDirs = @('system', 'app', 'scratch', 'work')
        llmWikiPagePolicy           = [pscustomobject]@{
            pathPattern               = '(^|/)llm-wiki/.*\.md$'
            requiredFrontmatterFields = @('type', 'updated', 'confidence')
            confidenceOptionalTypes   = @('operation-log')
            validTypes                = @('index', 'memory', 'decision-log', 'method', 'pitfall', 'entity', 'entity-index', 'concept', 'glossary', 'evidence-log', 'operation-log', 'topic', 'note')
            validConfidence           = @('high', 'medium', 'low', 'unverified')
            validStatus               = @('active', 'archived')
            maxLines                  = 200
            denyTableAliasedWikilinks = $true
        }
    }
}

function Resolve-VaultRoot {
    param([string]$Root = '')

    if (-not [string]::IsNullOrWhiteSpace($Root)) {
        return (Resolve-Path -LiteralPath $Root).Path
    }

    $start = (Get-Location).Path
    $cur = $start
    $policyCandidate = $null
    $layoutCandidate = $null

    while (-not [string]::IsNullOrWhiteSpace($cur)) {
        $agentsFile = Join-Path $cur 'AGENTS.md'
        if (Test-Path -LiteralPath $agentsFile) {
            $raw = Get-Content -Raw -LiteralPath $agentsFile -Encoding UTF8 -ErrorAction SilentlyContinue
            if ($raw -match '(?s)<!--\s*AGENT_POLICY_START\s*\{.*?\}\s*AGENT_POLICY_END\s*-->') {
                $policyCandidate = $cur
                break
            }
        }

        if (-not $layoutCandidate) {
            $hasMultiUnit = (Test-Path -LiteralPath (Join-Path $cur 'Handoff.md')) -and (
                (Test-Path -LiteralPath (Join-Path $cur 'projects')) -or
                (Test-Path -LiteralPath (Join-Path $cur 'research')) -or
                (Test-Path -LiteralPath (Join-Path $cur 'global\llm-wiki'))
            )
            if ($hasMultiUnit) {
                $layoutCandidate = $cur
            }
        }

        $parent = Split-Path -Parent $cur
        if ([string]::IsNullOrWhiteSpace($parent) -or $parent -eq $cur) { break }
        $cur = $parent
    }

    if ($policyCandidate) { return $policyCandidate }
    if ($layoutCandidate) { return $layoutCandidate }
    return $start
}

function Get-VaultAgentPolicy {
    param([Parameter(Mandatory = $true)][string]$Root)

    $default = Get-DefaultVaultAgentPolicy
    $agentsPath = Join-Path $Root 'AGENTS.md'
    if (-not (Test-Path -LiteralPath $agentsPath)) {
        return $default
    }

    $content = Get-Content -Raw -LiteralPath $agentsPath -Encoding UTF8
    $pattern = '(?s)<!--\s*AGENT_POLICY_START\s*(\{.*?\})\s*AGENT_POLICY_END\s*-->'
    $match = [regex]::Match($content, $pattern)
    if (-not $match.Success) {
        return $default
    }

    $parsed = $match.Groups[1].Value | ConvertFrom-Json
    foreach ($prop in $default.PSObject.Properties) {
        if (-not ($parsed.PSObject.Properties.Name -contains $prop.Name)) {
            $parsed | Add-Member -NotePropertyName $prop.Name -NotePropertyValue $prop.Value
        }
    }
    return $parsed
}

function ConvertTo-JsonArray {
    param(
        [AllowNull()][object]$Items,
        [int]$Depth = 5
    )

    $array = @()
    if ($null -ne $Items) {
        if ($Items -is [System.Collections.IEnumerable] -and -not ($Items -is [string])) {
            foreach ($item in $Items) { $array += $item }
        }
        else {
            $array = @($Items)
        }
    }

    return (ConvertTo-Json -InputObject $array -Depth $Depth)
}

function Get-VaultSegments {
    param([Parameter(Mandatory = $true)][string]$RelativePath)

    return (($RelativePath -replace '\\', '/') -split '/' | Where-Object { $_ -ne '' })
}

function Test-HasManagedUnitsLayout {
    param(
        [Parameter(Mandatory = $true)][string]$BasePath,
        [Parameter(Mandatory = $true)][object]$Policy
    )

    foreach ($glob in @($Policy.managedUnitGlobs)) {
        $topName = ($glob -split '/')[0]
        if ($topName -and (Test-Path -LiteralPath (Join-Path $BasePath $topName))) {
            return $true
        }
    }
    return $false
}

function Test-ManagedUnitPath {
    param(
        [Parameter(Mandatory = $true)][string]$RelativePath,
        [Parameter(Mandatory = $true)][object]$Policy
    )

    $segments = @(Get-VaultSegments -RelativePath $RelativePath)
    if ($segments.Count -lt 2) { return $false }

    $prefix = "$($segments[0])/*"
    return ($Policy.managedUnitGlobs -contains $prefix)
}

function Test-ManagedRootHandoffPath {
    param(
        [Parameter(Mandatory = $true)][string]$RelativePath,
        [Parameter(Mandatory = $true)][object]$Policy
    )

    $segments = @(Get-VaultSegments -RelativePath $RelativePath)
    return (
        $segments.Count -eq 3 -and
        (Test-ManagedUnitPath -RelativePath $RelativePath -Policy $Policy) -and
        $segments[2] -eq 'Handoff.md'
    )
}

function Test-ManagedKnowledgeMarkdownPath {
    param(
        [Parameter(Mandatory = $true)][string]$RelativePath,
        [Parameter(Mandatory = $true)][object]$Policy
    )

    $segments = @(Get-VaultSegments -RelativePath $RelativePath)
    if ($segments.Count -lt 3) { return $false }
    if (-not (Test-ManagedUnitPath -RelativePath $RelativePath -Policy $Policy)) { return $false }

    if ($segments.Count -eq 3 -and ($Policy.managedRootAllowedEntries -contains $segments[2])) {
        return $true
    }

    return ($segments[2] -eq 'llm-wiki')
}

function Test-RootOrGlobalKnowledgeMarkdownPath {
    param([Parameter(Mandatory = $true)][string]$RelativePath)

    $segments = @(Get-VaultSegments -RelativePath $RelativePath)
    if ($segments.Count -eq 1 -and $RelativePath.EndsWith('.md')) { return $true }
    if ($segments.Count -gt 1 -and $segments[0] -eq 'llm-wiki' -and $RelativePath.EndsWith('.md')) { return $true }
    return ($segments.Count -gt 1 -and $segments[0] -eq 'global' -and $RelativePath.EndsWith('.md'))
}

function Test-ExcludedContentSegment {
    param(
        [Parameter(Mandatory = $true)][string]$RelativePath,
        [Parameter(Mandatory = $true)][object]$Policy
    )

    $segments = @(Get-VaultSegments -RelativePath $RelativePath)
    $excluded = @($Policy.materialDirs) + @($Policy.engineeringDirs)
    foreach ($segment in $segments) {
        if ($excluded -contains $segment) { return $true }
    }
    return $false
}
