<#
.SYNOPSIS
Audits Windows profile entries and configured nested paths without changing them.
.EXAMPLE
.\Scan-Profile.ps1 | Format-Table Status, Name, Advice -Wrap
.EXAMPLE
.\Scan-Profile.ps1 | Where-Object Status -eq Movable | Format-List *
#>
[CmdletBinding()]
param([string]$Path = $env:USERPROFILE, [switch]$FindingsOnly)

$profileDir = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
if ($profileDir -isnot [System.IO.DirectoryInfo]) { throw 'Expected a directory.' }
$isCurrentProfile = [string]::Equals($profileDir.FullName.TrimEnd('\'), $env:USERPROFILE.TrimEnd('\'), 'OrdinalIgnoreCase')

$windows = 'https://learn.microsoft.com/en-us/windows/win32/shell/knownfolderid'
$standard = @(
    '3D Objects','AppData','Contacts','Desktop','Documents','Downloads',
    'Favorites','Links','Music','OneDrive','Pictures','Saved Games',
    'Searches','Videos'
)
$rules = @{}
$appRules = @{}
$parents = @{}
$files = @(Get-ChildItem -LiteralPath "$PSScriptRoot\rules" -Filter '*.json' -File -ErrorAction Stop)
if (!$files.Count) { throw 'No application rules found.' }
foreach ($file in $files) {
    try {
        $raw = Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8 -ErrorAction Stop
        $entries = ConvertFrom-Json -InputObject $raw -ErrorAction Stop
        if ($raw.TrimStart()[0] -ne '[' -or !$entries) { throw 'Expected a nonempty JSON array.' }
        foreach ($entry in $entries) {
            foreach ($property in $entry.PSObject.Properties.Name) {
                if ($property -cnotin 'name','kind','status','advice','reference','env') {
                    throw "Unexpected field $property."
                }
            }
            foreach ($field in 'name','kind','status','advice','reference') {
                if ($entry.$field -isnot [string] -or [string]::IsNullOrWhiteSpace($entry.$field)) {
                    throw "Missing or invalid $field."
                }
            }
            $envName = $null
            if ($entry.PSObject.Properties.Name -contains 'env') {
                if ($entry.env -isnot [string] -or $entry.env -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
                    throw 'Invalid env.'
                }
                $envName = $entry.env
            }
            if ($entry.name -notmatch '^(?:[^\\/:*?"<>|\x00-\x1f]*[^\\/:*?"<>|\x00-\x1f. ]/)*[^\\/:*?"<>|\x00-\x1f]*[^\\/:*?"<>|\x00-\x1f. ]$') {
                throw 'Expected a profile-relative name with literal segments separated by /.'
            }
            $parent = $entry.name
            while ($parent.Contains('/')) {
                $parent = $parent.Substring(0, $parent.LastIndexOf('/'))
                $parents[$parent] = $true
            }
            if ($entry.kind -cnotin 'File','Directory') { throw 'Expected File or Directory.' }
            if ($entry.status -cnotin 'OK','Review','Movable') { throw 'Invalid status.' }
            $key = "$($entry.kind):$($entry.name)"
            if ($appRules.ContainsKey($key)) { throw "Duplicate rule for $key." }
            $status = $entry.status
            $advice = $entry.advice
            if ($envName -and $isCurrentProfile -and ![string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable($envName))) {
                $status = 'OK'
                $advice = "$envName is set."
            }
            $appRules[$key] = $status, $advice, $entry.reference
        }
    } catch {
        throw "Invalid rule file $($file.Name) - $_"
    }
}
foreach ($name in $standard) {
    $rules[$name] = 'OK','Standard Windows folder name. Leave in place.',$windows
}
foreach ($name in 'projects','src') {
    $rules[$name] = 'OK','Personal code directory.','Local convention'
}

$junctions = @{
    'Application Data' = 'AppData\Roaming'
    'Local Settings' = 'AppData\Local'
    'My Documents' = 'Documents'
    'Cookies' = 'AppData\Local\Microsoft\Windows\INetCookies'
    'NetHood' = 'AppData\Roaming\Microsoft\Windows\Network Shortcuts'
    'PrintHood' = 'AppData\Roaming\Microsoft\Windows\Printer Shortcuts'
}
foreach ($name in 'Recent','SendTo','Start Menu','Templates') {
    $junctions[$name] = "AppData\Roaming\Microsoft\Windows\$name"
}

function Test-ProfileJunction($Entry) {
    if (!$Entry.PSIsContainer -or !$junctions.ContainsKey($Entry.Name)) { return $false }

    # Query the link itself. Windows PowerShell can leave LinkType blank.
    # Fail closed if fsutil is unavailable or its output format differs.
    try {
        $info = & "$env:SystemRoot\System32\fsutil.exe" reparsepoint query $Entry.FullName 2>$null
        if ($LASTEXITCODE -ne 0 -or !$info -or $info[0] -notmatch ':\s*0xa0000003\s*$') {
            return $false
        }
        $target = [IO.Path]::Combine($profileDir.FullName, $junctions[$Entry.Name])
        $expected = [regex]::Escape('\??\' + $target)
        return @($info -match "^Substitute Name:\s*$expected$").Count -eq 1
    } catch {
        return $false
    }
}

# Enumerate only parents of configured paths. Never follow a child link.
function Get-NestedMatches($Directory, $Prefix) {
    try {
        $children = Get-ChildItem -LiteralPath $Directory.FullName -Force -ErrorAction Stop
    } catch {
        Write-Warning "Unable to inspect $Prefix"
        return
    }
    foreach ($child in $children) {
        if ($child.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        $relative = "$Prefix/$($child.Name)"
        $kind = if ($child.PSIsContainer) { 'Directory' } else { 'File' }
        $match = $appRules["${kind}:$relative"]
        if ($match -and (!$FindingsOnly -or $match[0] -ne 'OK')) {
            [pscustomobject]@{
                Status = $match[0]
                Name = $relative
                Advice = $match[1]
                Reference = $match[2]
            }
        }
        if ($child.PSIsContainer -and $parents.ContainsKey($relative)) {
            Get-NestedMatches $child $relative
        }
    }
}

function Test-EmptyDirectory($Directory) {
    # Include hidden and system items. Stop at the first child.
    try {
        $iterator = $Directory.EnumerateFileSystemInfos().GetEnumerator()
        try { return !$iterator.MoveNext() } finally { $iterator.Dispose() }
    } catch {
        return $false
    }
}

Get-ChildItem -LiteralPath $profileDir.FullName -Force -ErrorAction Stop | ForEach-Object {
    $kind = if ($_.PSIsContainer) { "Directory" } else { "File" }
    $key = "${kind}:$($_.Name)"
    $isLink = $_.Attributes -band [IO.FileAttributes]::ReparsePoint
    if ($isLink -and $FindingsOnly) { return }
    if (!$isLink -and $_.PSIsContainer -and $parents.ContainsKey($_.Name)) {
        Get-NestedMatches $_ $_.Name
    }
    $rule = if ($isLink) {
        if (Test-ProfileJunction $_) {
            'OK','Windows compatibility junction. Leave in place.',$windows
        } else {
            'Review','Other or unverified reparse point. Leave in place.',$windows
        }
    } elseif (!$_.PSIsContainer -and $_.Name -match '^ntuser\.(dat($|\.|\{)|ini$)') {
        'OK','Windows profile file. Leave in place.','https://learn.microsoft.com/en-us/windows/win32/sysinfo/registry-hives'
    } elseif ($_.PSIsContainer -and $rules.ContainsKey($_.Name)) {
        $rules[$_.Name]
    } elseif ($appRules.ContainsKey($key)) {
        $appRules[$key]
    } elseif ($_.PSIsContainer -and (Test-EmptyDirectory $_)) {
        'Review','Empty directory. Check which application owns it before removing it.',$null
    } else {
        'Unknown','No rule. Verify ownership before making changes.',$null
    }
    if ($FindingsOnly -and $rule[0] -notin 'Movable','Review') { return }
    [pscustomobject]@{
        Status = $rule[0]
        Name = $_.Name
        Advice = $rule[1]
        Reference = $rule[2]
    }
} | Sort-Object Status, Name
