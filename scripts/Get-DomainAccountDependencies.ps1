<#
.SYNOPSIS
  Find services, scheduled tasks and IIS app pools running as accounts of the old domain, on every server.
.EXAMPLE
  .\Get-DomainAccountDependencies.ps1 -OldDomain CONTOSO | Export-Csv dependencies.csv -NoTypeInformation
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $OldDomain,
    [string[]] $ComputerName = (Get-ADComputer -Filter 'OperatingSystem -like "*Server*" -and Enabled -eq $true').Name
)
$sb = {
    param($dom)
    $pattern = '^(' + [regex]::Escape($dom) + '\\|.+@)'
    Get-CimInstance Win32_Service | Where-Object { $_.StartName -match $pattern } | ForEach-Object {
        [pscustomobject]@{ Type = 'Service'; Name = $_.Name; Account = $_.StartName; Detail = $_.StartMode }
    }
    Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.Principal.UserId -match $pattern } | ForEach-Object {
        [pscustomobject]@{ Type = 'ScheduledTask'; Name = "$($_.TaskPath)$($_.TaskName)"; Account = $_.Principal.UserId; Detail = $_.State }
    }
    if (Get-Module -ListAvailable WebAdministration) {
        Import-Module WebAdministration
        Get-ChildItem IIS:\AppPools | Where-Object { $_.processModel.userName -match $pattern } | ForEach-Object {
            [pscustomobject]@{ Type = 'AppPool'; Name = $_.Name; Account = $_.processModel.userName; Detail = $_.State }
        }
    }
}
foreach ($c in $ComputerName) {
    try {
        Invoke-Command -ComputerName $c -ScriptBlock $sb -ArgumentList $OldDomain -ErrorAction Stop |
            Select-Object @{n='Server';e={$c}}, Type, Name, Account, Detail
    } catch {
        [pscustomobject]@{ Server = $c; Type = 'ERROR'; Name = ''; Account = ''; Detail = $_.Exception.Message }
    }
}
