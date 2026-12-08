<#
.SYNOPSIS
  Run as the USER after their first login in the new domain. Prints a pass/fail table to paste into the wave log.
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\Test-UserCutover.ps1 -ExpectedDomain CONTOSO2 -ExpectedRedirectRoot '\\ad.contoso.com\dfs\Redirect'
#>
param(
    [Parameter(Mandatory)] [string] $ExpectedDomain,
    [string] $ExpectedRedirectRoot,
    [string[]] $ExpectedDrives = @(),
    [string[]] $ExpectedPrinters = @()
)
$r = [System.Collections.Generic.List[object]]::new()
function Add($c, $ok, $v) { $r.Add([pscustomobject]@{ Check = $c; Result = if ($ok) { 'PASS' } else { 'FAIL' }; Value = $v }) }

$who = whoami
Add 'Logged-on domain' ($who -like "$ExpectedDomain\*") $who

$usf = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
foreach ($k in @{ Desktop = 'Desktop'; Documents = 'Personal'; Pictures = 'My Pictures' }.GetEnumerator()) {
    $path = [Environment]::ExpandEnvironmentVariables($usf.($k.Value))
    $ok = (Test-Path $path) -and (-not $ExpectedRedirectRoot -or $path -like "$ExpectedRedirectRoot*")
    Add "Folder: $($k.Key)" $ok $path
}

$gp = gpresult /r /scope user 2>$null
$applied = ($gp | Select-String -Pattern '^\s{8}\S' | ForEach-Object { $_.Line.Trim() }) -join '; '
Add 'User GPOs applied' ([bool]$applied) $applied

$drives = Get-PSDrive -PSProvider FileSystem | Where-Object DisplayRoot | ForEach-Object { "$($_.Name): $($_.DisplayRoot)" }
foreach ($d in $ExpectedDrives) { Add "Drive $d" ($drives -match "^$d") ($drives -join '; ') }

$printers = (Get-Printer -ErrorAction SilentlyContinue).Name
foreach ($p in $ExpectedPrinters) { Add "Printer $p" ($printers -contains $p) '' }

$csc = Get-CimInstance Win32_OfflineFilesCache -ErrorAction SilentlyContinue
if ($csc) { Add 'Offline Files enabled' $csc.Enabled $csc.Location }

$r | Format-Table -AutoSize
