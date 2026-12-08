<#
.SYNOPSIS
  Schedule an Offline Files (CSC) cache reset at next reboot. Run as administrator.
.DESCRIPTION
  Sets FormatDatabase = 1 under the CSC service parameters. On reboot Windows wipes the local
  Offline Files cache. UNSYNCED CHANGES IN THE CACHE ARE LOST: open Sync Center first, resolve
  conflicts, and copy anything unsynced to a safe place.
.EXAMPLE
  .\Reset-OfflineFilesCache.ps1 -WhatIf
  .\Reset-OfflineFilesCache.ps1 -Reboot
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param([switch] $Reboot)
$key = 'HKLM:\SYSTEM\CurrentControlSet\Services\CSC\Parameters'
if ($PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Reset Offline Files cache at next boot (unsynced changes are lost)')) {
    if (-not (Test-Path $key)) { New-Item $key -Force | Out-Null }
    New-ItemProperty -Path $key -Name FormatDatabase -Value 1 -PropertyType DWord -Force | Out-Null
    'FormatDatabase set. The cache will be cleared at the next reboot.'
    if ($Reboot) { Restart-Computer -Force }
}
