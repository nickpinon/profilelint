# Run on Windows with an NTFS temporary directory.
$ErrorActionPreference = 'Stop'
$cli = Join-Path $PSScriptRoot '..\profilelint.ps1'
$scanner = Join-Path $PSScriptRoot '..\Scan-Profile.ps1'
$root = Join-Path $env:TEMP ([guid]::NewGuid().ToString())
New-Item -ItemType Directory -Path $root | Out-Null
try {
    foreach ($name in 'empty','nonempty','Documents','.cache\codex-runtimes','.config\git','.local','other\wezterm') {
        [IO.Directory]::CreateDirectory("$root\$name") | Out-Null
    }
    $hidden = New-Item -ItemType File -Path "$root\nonempty\hidden"
    $hidden.Attributes = 'Hidden'
    New-Item -ItemType File -Path "$root\.config\git\ignore" | Out-Null
    New-Item -ItemType Junction -Path "$root\.local\share" -Target "$root\other" | Out-Null
    try {
        $status = @{}
        & $cli -Path $root -Object | ForEach-Object { $status[$_.Name] = $_.Status }
        if ($status['.config/git/ignore'] -ne 'OK') { throw 'Nested file was missed' }
        if ($status.ContainsKey('.local/share/wezterm')) { throw 'Followed a junction' }
        if ($status['nonempty'] -ne 'Unknown') { throw 'Missed a hidden file' }
        if ($status['Documents'] -ne 'OK') { throw 'Flagged a standard folder' }

        $hits = @(& $scanner -Path $root -FindingsOnly)
        if (Compare-Object @('empty','.cache/codex-runtimes') $hits.Name) {
            throw 'Unexpected default findings'
        }
        & $cli -Path $root -Explain '.config\git\ignore' | Out-Null
    } finally {
        [IO.Directory]::Delete("$root\.local\share")
    }
} finally {
    if (Test-Path -LiteralPath "$root\.local\share") { throw "Test junction still present. Preserved $root." }
    Remove-Item -LiteralPath $root -Recurse -Force
}
'Path checks passed'
