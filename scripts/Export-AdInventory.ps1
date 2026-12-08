<#
.SYNOPSIS
  Export an AD domain inventory for migration planning (run on a DC or with RSAT).
.EXAMPLE
  .\Export-AdInventory.ps1 -OutDir C:\Temp\AdInventory -StaleDays 90
#>
[CmdletBinding()]
param([string] $OutDir = 'C:\Temp\AdInventory', [int] $StaleDays = 90)
Import-Module ActiveDirectory, GroupPolicy
New-Item $OutDir -ItemType Directory -Force | Out-Null
$stale = (Get-Date).AddDays(-$StaleDays)
function Save($o, $n) { $o | Export-Csv (Join-Path $OutDir "$n.csv") -NoTypeInformation; '{0,-22} {1}' -f $n, @($o).Count }

Save (Get-ADUser -Filter * -Properties Enabled, LastLogonDate, HomeDirectory, HomeDrive, ProfilePath, ScriptPath, mail, Description, ServicePrincipalName, PasswordNeverExpires |
    Select-Object SamAccountName, Name, Enabled, LastLogonDate, @{n='Stale';e={ $_.LastLogonDate -lt $stale }}, mail, HomeDirectory, HomeDrive, ProfilePath, ScriptPath, PasswordNeverExpires,
        @{n='SPNs';e={ $_.ServicePrincipalName -join ';' }}, DistinguishedName) 'users'

Save (Get-ADGroup -Filter * -Properties Description, ManagedBy | Select-Object Name, GroupScope, GroupCategory, Description, DistinguishedName) 'groups'
$members = foreach ($g in Get-ADGroup -Filter *) {
    Get-ADGroupMember $g -ErrorAction SilentlyContinue | ForEach-Object { [pscustomobject]@{ Group = $g.Name; Member = $_.SamAccountName; Type = $_.objectClass } }
}
Save $members 'group-members'

Save (Get-ADComputer -Filter * -Properties OperatingSystem, LastLogonDate, IPv4Address |
    Select-Object Name, OperatingSystem, IPv4Address, LastLogonDate, @{n='Stale';e={ $_.LastLogonDate -lt $stale }}, DistinguishedName) 'computers'

Save (Get-ADOrganizationalUnit -Filter * | Select-Object Name, DistinguishedName, @{n='GPOLinks';e={ $_.LinkedGroupPolicyObjects.Count }}) 'ous'
Save (Get-GPO -All | Select-Object DisplayName, GpoStatus, ModificationTime, Id) 'gpos'
Get-GPOReport -All -ReportType Html -Path (Join-Path $OutDir 'gpo-report.html')

$servers = Get-ADComputer -Filter 'OperatingSystem -like "*Server*"' | Select-Object -ExpandProperty Name
$shares = foreach ($s in $servers) {
    Get-SmbShare -CimSession $s -Special $false -ErrorAction SilentlyContinue | Select-Object @{n='Server';e={$s}}, Name, Path, Description
}
Save $shares 'shares'
$printers = foreach ($s in $servers) {
    Get-Printer -ComputerName $s -ErrorAction SilentlyContinue | Where-Object Shared | Select-Object @{n='Server';e={$s}}, Name, ShareName, DriverName, PortName
}
Save $printers 'printers'
"Inventory in $OutDir"
