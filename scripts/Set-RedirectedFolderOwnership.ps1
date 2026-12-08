<#
.SYNOPSIS
  Re-own redirected folders for users migrated to a new domain and grant the new account Full Control.

.DESCRIPTION
  For each folder under the redirect root whose name matches a username:
    - Sets the owner to NEWDOMAIN\<user>
    - Grants NEWDOMAIN\<user> FullControl (inherit to children)
    - Optionally recurses ownership to all child items
  Run with -WhatIf first. Run as an admin with the SeRestore/SeTakeOwnership privileges.

.EXAMPLE
  .\Set-RedirectedFolderOwnership.ps1 -Root 'D:\Redirect$' -NewDomain 'NEWDOMAIN' -Users (Get-Content .\wave1.txt) -WhatIf
  .\Set-RedirectedFolderOwnership.ps1 -Root 'D:\Redirect$' -NewDomain 'NEWDOMAIN' -Users (Get-Content .\wave1.txt) -Recurse
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)] [string]   $Root,
    [Parameter(Mandatory)] [string]   $NewDomain,
    [Parameter(Mandatory)] [string[]] $Users,
    [switch] $Recurse,
    [string] $LogPath = ".\ownership-$(Get-Date -Format yyyyMMdd-HHmm).log"
)

function Write-Log($msg) { $line = "$(Get-Date -Format s)  $msg"; $line | Tee-Object -FilePath $LogPath -Append }

foreach ($u in $Users) {
    $folder = Join-Path $Root $u
    if (-not (Test-Path $folder)) { Write-Log "SKIP  $u  (folder not found)"; continue }

    $account = "$NewDomain\$u"
    try {
        $null = ([System.Security.Principal.NTAccount]$account).Translate([System.Security.Principal.SecurityIdentifier])
    } catch { Write-Log "ERROR $u  account $account not resolvable"; continue }

    if ($PSCmdlet.ShouldProcess($folder, "Set owner + FullControl for $account")) {
        # Ownership (icacls works even when admins have no read access)
        $ownerArgs = @("$folder", '/setowner', $account, '/C', '/Q')
        if ($Recurse) { $ownerArgs += '/T' }
        & icacls @ownerArgs | Out-Null
        # Full control, inherited
        icacls "$folder" /grant "${account}:(OI)(CI)F" /C /Q | Out-Null
        Write-Log "OK    $u  -> $account"
    }
}
Write-Log "Done. Log: $LogPath"
