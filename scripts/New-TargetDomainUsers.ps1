<#
.SYNOPSIS
  Fallback when ADMT / trust is not possible: recreate users and group memberships in the new domain
  from Export-AdInventory.ps1 output. No SID History: resources must be re-ACLed.
.EXAMPLE
  .\New-TargetDomainUsers.ps1 -InventoryDir C:\Temp\AdInventory -TargetOU 'OU=Users,OU=Company,DC=ad,DC=contoso,DC=com' -UpnSuffix ad.contoso.com -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)] [string] $InventoryDir,
    [Parameter(Mandatory)] [string] $TargetOU,
    [Parameter(Mandatory)] [string] $UpnSuffix,
    [string] $GroupOU = $TargetOU,
    [string] $PasswordOut = '.\initial-passwords.csv'
)
Import-Module ActiveDirectory
$users   = Import-Csv (Join-Path $InventoryDir 'users.csv')  | Where-Object { $_.Enabled -eq 'True' -and $_.Stale -ne 'True' }
$groups  = Import-Csv (Join-Path $InventoryDir 'groups.csv') | Where-Object { $_.DistinguishedName -notmatch 'CN=Builtin|CN=Users,DC' }
$members = Import-Csv (Join-Path $InventoryDir 'group-members.csv')
$pw = [System.Collections.Generic.List[object]]::new()

foreach ($u in $users) {
    if (Get-ADUser -Filter "SamAccountName -eq '$($u.SamAccountName)'" -ErrorAction SilentlyContinue) { continue }
    $plain = -join ((48..57) + (65..90) + (97..122) + 33, 35, 37 | Get-Random -Count 16 | ForEach-Object { [char]$_ })
    $params = @{
        Name                  = $u.Name
        SamAccountName        = $u.SamAccountName
        UserPrincipalName     = "$($u.SamAccountName)@$UpnSuffix"
        EmailAddress          = $u.mail
        Description           = $u.Description
        Path                  = $TargetOU
        AccountPassword       = (ConvertTo-SecureString $plain -AsPlainText -Force)
        ChangePasswordAtLogon = $true
        Enabled               = $true
    }
    if ($PSCmdlet.ShouldProcess($u.SamAccountName, 'Create user')) {
        New-ADUser @params
        $pw.Add([pscustomobject]@{ SamAccountName = $u.SamAccountName; Password = $plain })
    }
}
foreach ($g in $groups) {
    if (Get-ADGroup -Filter "Name -eq '$($g.Name)'" -ErrorAction SilentlyContinue) { continue }
    if ($PSCmdlet.ShouldProcess($g.Name, 'Create group')) {
        New-ADGroup -Name $g.Name -GroupScope $g.GroupScope -GroupCategory $g.GroupCategory -Description $g.Description -Path $GroupOU
    }
}
foreach ($m in $members) {
    if ($PSCmdlet.ShouldProcess("$($m.Member) -> $($m.Group)", 'Add member')) {
        Add-ADGroupMember -Identity $m.Group -Members $m.Member -ErrorAction SilentlyContinue
    }
}
if ($pw.Count) { $pw | Export-Csv $PasswordOut -NoTypeInformation; Write-Warning "Passwords in $PasswordOut. Move to the vault and delete." }
