<#
.SYNOPSIS
Audits immediate Windows profile entries without changing them.
.EXAMPLE
.\Scan-Profile.ps1 | Format-Table Status, Name, Advice -Wrap
.EXAMPLE
.\Scan-Profile.ps1 | Where-Object Status -eq Movable | Format-List *
#>
[CmdletBinding()]
param([string]$Path = $env:USERPROFILE)

$profileDir = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
if ($profileDir -isnot [System.IO.DirectoryInfo]) { throw 'Expected a directory.' }

$windows = 'https://learn.microsoft.com/en-us/windows/win32/shell/knownfolderid'
$standard = @(
    '3D Objects','AppData','Contacts','Desktop','Documents','Downloads',
    'Favorites','Links','Music','OneDrive','Pictures','Saved Games',
    'Searches','Videos'
)
$rules = @{
    '.ssh' = 'OK','Windows OpenSSH uses this directory. Leave it in place.',
        'https://learn.microsoft.com/en-us/windows-server/administration/openssh/openssh-server-configuration'
    '.cargo' = 'Movable','Check CARGO_HOME first. If using defaults, close Rust tools, move to %LOCALAPPDATA%\Rust\cargo, set CARGO_HOME and update PATH and the Rustup uninstall path.',
        'https://doc.rust-lang.org/cargo/guide/cargo-home.html'
    '.rustup' = 'Movable','Check RUSTUP_HOME first. If using defaults, close Rust tools, move to %LOCALAPPDATA%\Rust\rustup and set RUSTUP_HOME to match.',
        'https://rust-lang.github.io/rustup/environment-variables.html'
    '.claude' = 'Review','Check CLAUDE_CONFIG_DIR and how each client starts before moving settings.',
        'https://code.claude.com/docs/en/settings'
    '.codex' = 'Review','Check CODEX_HOME in each client before moving configuration and session data.',
        'https://developers.openai.com/codex/config-advanced/'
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

Get-ChildItem -LiteralPath $profileDir.FullName -Force -ErrorAction Stop | ForEach-Object {
    $rule = if ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        if (Test-ProfileJunction $_) {
            'OK','Windows compatibility junction. Leave in place.',$windows
        } else {
            'Review','Other or unverified reparse point. Leave in place.',$windows
        }
    } elseif (!$_.PSIsContainer -and $_.Name -match '^ntuser\.(dat($|\.|\{)|ini$)') {
        'OK','Windows profile file. Leave in place.','https://learn.microsoft.com/en-us/windows/win32/sysinfo/registry-hives'
    } elseif ($_.PSIsContainer -and $rules.ContainsKey($_.Name)) {
        $rules[$_.Name]
    } else {
        'Unknown','No rule. Verify ownership before making changes.',$null
    }
    [pscustomobject]@{
        Status = $rule[0]
        Name = $_.Name
        Advice = $rule[1]
        Reference = $rule[2]
    }
} | Sort-Object Status, Name
