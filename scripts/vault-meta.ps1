#requires -Version 7.0

param(
    [string]$Root = '',
    [switch]$Audit,
    [int]$StaleDays = 0,
    [string[]]$Confidence = @(),
    [string[]]$Type = @(),
    [string[]]$Status = @(),
    [switch]$Json,
    [string]$ReportPath = ''
)

$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion.Major -lt 7) {
    throw 'PowerShell 7+ is required. Run this script with pwsh, not powershell.exe.'
}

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

$script:ValidTypes = @('index','memory','decision-log','method','pitfall','entity','entity-index','concept','glossary','evidence-log','operation-log','topic','note')
$script:ValidConfidence = @('high','medium','low','unverified')
$script:ValidStatus = @('active','archived')

function Get-LlmWikiFiles {
    param([Parameter(Mandatory = $true)][string]$BasePath)

    $policy = Get-VaultAgentPolicy -Root $BasePath
    $skip = @('.git','.obsidian','node_modules','playground','.venv','__pycache__') + @($policy.materialDirs) + @($policy.engineeringDirs)
    $managedTops = @($policy.managedUnitGlobs | ForEach-Object { ($_ -split '/')[0] } | Where-Object { $_ })
    $topDirs = @($managedTops + @('global', 'llm-wiki') | Select-Object -Unique)

    foreach ($top in $topDirs) {
        $topPath = Join-Path $BasePath $top
        if (-not (Test-Path -LiteralPath $topPath)) { continue }
        $stack = New-Object System.Collections.Generic.Stack[string]
        $stack.Push($topPath)
        while ($stack.Count -gt 0) {
            $dir = $stack.Pop()
            foreach ($child in (Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue)) {
                if ($child.PSIsContainer) {
                    if ($skip -notcontains $child.Name) { $stack.Push($child.FullName) }
                }
                elseif ($child.Extension -eq '.md') {
                    $rel = ($child.FullName.Substring($BasePath.Length)).TrimStart('\','/') -replace '\\','/'
                    if (($rel -split '/') -contains 'llm-wiki') { Write-Output $child }
                }
            }
        }
    }
}

function Get-RelPath {
    param(
        [Parameter(Mandatory = $true)][string]$BasePath,
        [Parameter(Mandatory = $true)][string]$FullName
    )
    return ($FullName.Substring($BasePath.Length)).TrimStart('\','/') -replace '\\','/'
}

function Get-Frontmatter {
    param([Parameter(Mandatory = $true)][string]$FilePath)

    $lines = @(Get-Content -LiteralPath $FilePath -ErrorAction Stop)
    $meta = @{}
    $start = 0
    while ($start -lt $lines.Count -and [string]::IsNullOrWhiteSpace($lines[$start])) { $start++ }
    if ($start -ge $lines.Count -or $lines[$start].Trim() -ne '---') { return $meta }
    for ($i = $start + 1; $i -lt $lines.Count; $i++) {
        if ($lines[$i].Trim() -eq '---') { break }
        if ($lines[$i] -match '^([A-Za-z][A-Za-z0-9_-]*):\s*(.*)$') {
            $key = $matches[1]
            $val = $matches[2].Trim()
            $val = $val.Trim('"').Trim("'")
            $meta[$key] = $val
        }
    }
    return $meta
}

function Get-PageRecord {
    param(
        [Parameter(Mandatory = $true)][string]$RelPath,
        [Parameter(Mandatory = $true)][hashtable]$Meta
    )

    $updated = $Meta['updated']
    $ageDays = $null
    $parsedDate = $null
    if ($updated) {
        $dt = [datetime]::MinValue
        if ([datetime]::TryParseExact($updated, 'yyyy-MM-dd', [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$dt)) {
            $parsedDate = $dt
            $ageDays = [int]((Get-Date).Date - $dt.Date).TotalDays
        }
    }

    $statusVal = if ($Meta.ContainsKey('status') -and $Meta['status']) { $Meta['status'] } else { 'active' }

    [pscustomobject]@{
        path        = $RelPath
        type        = $Meta['type']
        updated     = $updated
        confidence  = $Meta['confidence']
        status      = $statusVal
        title       = $Meta['title']
        ageDays     = $ageDays
        _parsedDate = $parsedDate
    }
}

function Get-AuditFindings {
    param(
        [Parameter(Mandatory = $true)][string]$RelPath,
        [Parameter(Mandatory = $true)][hashtable]$Meta
    )

    $findings = New-Object System.Collections.Generic.List[object]

    $confidenceOptionalTypes = @('operation-log')
    foreach ($req in @('type','updated','confidence')) {
        if ($req -eq 'confidence' -and ($confidenceOptionalTypes -contains $Meta['type'])) { continue }
        if (-not $Meta.ContainsKey($req) -or [string]::IsNullOrWhiteSpace([string]$Meta[$req])) {
            $findings.Add([pscustomobject]@{ path = $RelPath; code = 'meta-missing-field'; field = $req; message = "Missing required field: $req" }) | Out-Null
        }
    }

    if ($Meta['type'] -and ($script:ValidTypes -notcontains $Meta['type'])) {
        $findings.Add([pscustomobject]@{ path = $RelPath; code = 'meta-invalid-enum'; field = 'type'; message = "Invalid type: $($Meta['type'])" }) | Out-Null
    }
    if ($Meta['confidence'] -and ($script:ValidConfidence -notcontains $Meta['confidence'])) {
        $findings.Add([pscustomobject]@{ path = $RelPath; code = 'meta-invalid-enum'; field = 'confidence'; message = "Invalid confidence: $($Meta['confidence'])" }) | Out-Null
    }
    if ($Meta['status'] -and ($script:ValidStatus -notcontains $Meta['status'])) {
        $findings.Add([pscustomobject]@{ path = $RelPath; code = 'meta-invalid-enum'; field = 'status'; message = "Invalid status: $($Meta['status'])" }) | Out-Null
    }

    if ($Meta['updated']) {
        $dt = [datetime]::MinValue
        if (-not [datetime]::TryParseExact($Meta['updated'], 'yyyy-MM-dd', [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$dt)) {
            $findings.Add([pscustomobject]@{ path = $RelPath; code = 'meta-invalid-date'; field = 'updated'; message = "Unparseable updated date: $($Meta['updated'])" }) | Out-Null
        }
        elseif ($dt.Date -gt (Get-Date).Date) {
            $findings.Add([pscustomobject]@{ path = $RelPath; code = 'meta-future-date'; field = 'updated'; message = "Future updated date: $($Meta['updated'])" }) | Out-Null
        }
    }

    return $findings
}

$resolvedRoot = Resolve-VaultRoot -Root $Root
$files = Get-LlmWikiFiles -BasePath $resolvedRoot

if ($Audit) {
    $findings = New-Object System.Collections.Generic.List[object]
    foreach ($file in $files) {
        $rel = Get-RelPath -BasePath $resolvedRoot -FullName $file.FullName
        try {
            $meta = Get-Frontmatter -FilePath $file.FullName
        }
        catch {
            $findings.Add([pscustomobject]@{ path = $rel; code = 'meta-read-error'; field = ''; message = "Failed to read: $($_.Exception.Message)" }) | Out-Null
            continue
        }
        foreach ($f in (Get-AuditFindings -RelPath $rel -Meta $meta)) {
            $findings.Add($f) | Out-Null
        }
    }

    $auditText = if ($findings.Count -gt 0) {
        ($findings | Format-Table -AutoSize | Out-String)
    } else {
        'No findings.'
    }

    if ($ReportPath -ne '') {
        Write-Report -Path $ReportPath -Text "vault-meta audit`nRoot: $resolvedRoot`nFindings: $($findings.Count)`n`n$auditText"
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
        Write-Host "vault-meta audit"
        Write-Host "Root: $resolvedRoot"
        Write-Host "Findings: $($findings.Count)"
        if ($findings.Count -gt 0) {
            $findings | Format-Table -AutoSize
        }
    }
}
else {
    $records = New-Object System.Collections.Generic.List[object]
    foreach ($file in $files) {
        $rel = Get-RelPath -BasePath $resolvedRoot -FullName $file.FullName
        try {
            $meta = Get-Frontmatter -FilePath $file.FullName
        }
        catch {
            continue
        }
        $records.Add((Get-PageRecord -RelPath $rel -Meta $meta)) | Out-Null
    }

    $result = $records
    if ($StaleDays -gt 0) {
        $result = $result | Where-Object { $null -ne $_.ageDays -and $_.ageDays -ge $StaleDays }
    }
    if ($Confidence.Count -gt 0) {
        $result = $result | Where-Object { $Confidence -contains $_.confidence }
    }
    if ($Type.Count -gt 0) {
        $result = $result | Where-Object { $Type -contains $_.type }
    }
    if ($Status.Count -gt 0) {
        $result = $result | Where-Object { $Status -contains $_.status }
    }
    $public = $result | Select-Object path, type, updated, confidence, status, title, ageDays

    $queryText = if ($public.Count -gt 0) {
        ($public | Format-Table -AutoSize | Out-String)
    } else {
        'No pages.'
    }

    if ($ReportPath -ne '') {
        Write-Report -Path $ReportPath -Text "vault-meta query`nRoot: $resolvedRoot`nPages: $($public.Count)`n`n$queryText"
    }

    if ($Json) {
        if ($public.Count -gt 0) {
            ConvertTo-JsonArray -Items $public -Depth 5
        }
        else {
            '[]'
        }
    }
    else {
        Write-Host "vault-meta query"
        Write-Host "Root: $resolvedRoot"
        Write-Host "Pages: $($public.Count)"
        if ($public.Count -gt 0) {
            $public | Format-Table -AutoSize
        }
    }
}
