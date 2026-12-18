<#
.SYNOPSIS
Check a Windows user profile without changing it.
.EXAMPLE
.\profilelint
.EXAMPLE
.\profilelint -Object | Where-Object Status -eq Review
#>
[CmdletBinding(DefaultParameterSetName='Display')]
param(
    [string]$Path = $env:USERPROFILE,
    [Parameter(ParameterSetName='Display')][switch]$All,
    [Parameter(ParameterSetName='Details', Mandatory)][string]$Explain,
    [Parameter(ParameterSetName='Data', Mandatory)][switch]$Json,
    [Parameter(ParameterSetName='Objects', Mandatory)][switch]$Object,
    [Parameter(ParameterSetName='Usage', Mandatory)][switch]$Help
)
$ErrorActionPreference = 'Stop'
if ($Help) {
    @'
profilelint [-Path DIRECTORY] [-All | -Explain NAME | -Json | -Object | -Help]

Default         Show application findings and unrecognized empty folders
-All            Show top-level entries and matched nested paths
-Explain NAME   Show advice and reference for one exact entry name
-Json           Return all entries as a JSON array
-Object         Return all entries as PowerShell objects
-Help           Show this help
'@
    return
}

$findingsOnly = $PSCmdlet.ParameterSetName -eq 'Display' -and !$All
$rows = @(& "$PSScriptRoot\Scan-Profile.ps1" -Path $Path -FindingsOnly:$findingsOnly)
if ($Object) { return $rows }
if ($Json) { ConvertTo-Json -InputObject $rows -Depth 3 -Compress; return }
if ($Explain) {
    $Explain = $Explain.Replace('\', '/')
    $entry = $rows | Where-Object Name -eq $Explain
    if (!$entry) { throw "No entry named '$Explain' in '$Path'." }
    $entry | Format-List Name, Status, Advice, Reference
    return
}

$colors = [ordered]@{Movable='Cyan'; Review='Yellow'; Unknown='Gray'; OK='Green'}
Write-Host "profilelint  $Path"
$summary = foreach ($status in $colors.Keys) {
    if ($findingsOnly -and $status -in 'Unknown','OK') { continue }
    $group = @($rows | Where-Object Status -eq $status)
    "$($group.Count) $status"
    foreach ($item in $group) {
        Write-Host ('  {0,-8} ' -f $status) -ForegroundColor $colors[$status] -NoNewline
        if ($status -eq 'Unknown') { Write-Host $item.Name }
        else { Write-Host "$($item.Name)  $($item.Advice)" }
    }
}
Write-Host ($summary -join ' | ')
if ($rows.Status -contains 'Unknown') {
    Write-Host 'Unknown means no rule matched. Verify ownership before making changes.'
}
