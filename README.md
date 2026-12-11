# Single-label AD domain → new domain migration

> **Use this when:** an AD domain has no DNS suffix (e.g. `CONTOSO` instead of `contoso.local` / `ad.contoso.com`) and is blocking modern features: Entra Connect, newer Exchange, some apps and DNS behaviour.
> **Platforms:** Windows Server 2019 DCs/members on Hyper-V, Windows 10/11 clients, GPO Folder Redirection  ·  **Effort:** 3–6 weeks elapsed (≈60 clients, 4 servers)  ·  **Risk:** High

> [!NOTE]
> **In plain words:** Some older office networks were set up with a one-word domain name (like `CONTOSO`) instead of a full one (like `ad.contoso.com`). It's like a house address with no street name: post mostly arrives, but newer Microsoft tools refuse to deliver to it. This guide builds a new, properly named domain and moves every user, PC and server across without losing files or settings.
>
> **Who it helps:** IT admins at small and mid-size offices whose domain blocks Entra Connect, newer Exchange or some apps.  
> **What you end up with:** A correctly named domain, everyone moved over, and the old domain switched off.  
> **Real-world size:** Written from a move of about 60 PCs and 4 servers over 3–6 weeks. The risk is high, so the move is done in waves with a way back.

**At a glance**

```mermaid
flowchart LR
  A["Old domain<br/>single-label name"] --> B["New domain<br/>with DNS suffix"]
  A -. "trust + ADMT<br/>or rebuild" .-> B
  B --> C["Migrate per wave:<br/>users, groups, PCs"]
  C --> D["Fix profiles and<br/>folder redirection"]
  D --> E["Move servers<br/>and apps"]
  E --> F["Decommission<br/>old domain"]
```

## Contents
- [Repository contents](#repository-contents)
- [1. Overview & scope](#1-overview--scope)
- [2. Review / discovery](#2-review--discovery)
- [3. Planning](#3-planning)
- [4. Deployment / configuration (per wave)](#4-deployment--configuration-per-wave)
- [5. Validation & testing (per user)](#5-validation--testing-per-user)
- [6. Rollback](#6-rollback)
- [7. Findings & exceptions](#7-findings--exceptions)
- [8. Lessons learned](#8-lessons-learned)
- [9. Close-out](#9-close-out)
- [References](#references)

## Repository contents
| Path | What it is |
|---|---|
| [`docs/precheck-checklist.md`](docs/precheck-checklist.md) | 12-area go/no-go checklist |
| [`docs/new-domain-build.md`](docs/new-domain-build.md) | New forest, DNS forwarders, two-way trust, ADMT and SID History prerequisites |
| [`docs/workstation-cutover-runbook.md`](docs/workstation-cutover-runbook.md) | Per-machine runbook for wave days, with timings and rollback |
| [`docs/server-moves.md`](docs/server-moves.md) | File/print, SQL Server (logins, service accounts, SPNs) and app server |
| [`scripts/Export-AdInventory.ps1`](scripts/Export-AdInventory.ps1) | Users, groups + members, computers, GPOs, shares, printers, SPNs → CSV/HTML |
| [`scripts/Get-DomainAccountDependencies.ps1`](scripts/Get-DomainAccountDependencies.ps1) | Services, scheduled tasks and IIS app pools on every server running as old-domain accounts |
| [`scripts/New-TargetDomainUsers.ps1`](scripts/New-TargetDomainUsers.ps1) | Fallback when ADMT/trust isn't possible: recreate users and group memberships from the inventory |
| [`scripts/Set-RedirectedFolderOwnership.ps1`](scripts/Set-RedirectedFolderOwnership.ps1) | Re-own redirected folders for the new-domain accounts |
| [`scripts/Test-UserCutover.ps1`](scripts/Test-UserCutover.ps1) | Run as the user after first login: domain, redirected paths, GPOs, drives, printers |
| [`scripts/Reset-OfflineFilesCache.ps1`](scripts/Reset-OfflineFilesCache.ps1) | Schedule an Offline Files (CSC) cache reset on the next reboot |

---

## 1. Overview & scope
**Example environment:** one Hyper-V host running four Server 2019 VMs (DC, app server, SQL server, file/print server) and ~60 domain-joined workstations with Folder Redirection via GPO.

**End state:** a new properly named domain (`ad.contoso.com`), all users, computers and servers moved, the old domain decommissioned.

---

## 2. Review / discovery

### Options considered
| Option | Pros | Cons | Verdict |
|---|---|---|---|
| Mitigate in place (registry/DNS workarounds) | No migration | Doesn't remove the blocker; unsupported for many products | ❌ |
| In-place rename (`rendom.exe`) | Keeps SIDs | Not supported with some apps/Exchange; complex; every machine needs two reboots; high blast radius | ❌ |
| **New domain + migrate** | Clean result; can be phased; small environment | More hands-on per machine | ✅ |

### Inventory
```powershell
Get-ADUser -Filter * -Properties * | Select SamAccountName,Enabled,LastLogonDate,HomeDirectory,ProfilePath
Get-ADComputer -Filter * -Properties OperatingSystem,LastLogonDate
Get-GPO -All | Select DisplayName,GpoStatus,ModificationTime
Get-SmbShare; Get-Printer
# Service accounts: services and scheduled tasks running as domain accounts
Get-CimInstance Win32_Service | Where StartName -like "CONTOSO\*" | Select Name,StartName
```
Scripted version:
```powershell
# Users, groups + members, computers, GPOs, shares, printers, SPNs -> CSV/HTML
.\scripts\Export-AdInventory.ps1 -OutDir C:\Temp\AdInventory -StaleDays 90

# Services, scheduled tasks and IIS app pools running as old-domain accounts on every server
.\scripts\Get-DomainAccountDependencies.ps1 -OldDomain CONTOSO | Export-Csv dependencies.csv -NoTypeInformation
```
Also: SQL logins mapped to domain accounts, app licensing tied to the hostname or domain, scanners (SMB to folder), DNS forwarders, DHCP options.

---

## 3. Planning

### Approach (7 steps)
1. **Discovery & backups**: full inventory, verified backups, Hyper-V checkpoints only as short-term rollback.
2. **Build the new domain**: new DC(s), DNS, sites, a **two-way trust** with the old domain (needed for ADMT and resource access during the transition).
3. **Users & groups**: ADMT with **SID History** (users keep access to old-domain resources during transition), or scripted recreation if the trust isn't possible.
   > **ADMT caveat:** ADMT 3.2 is deprecated and not updated for Windows Server 2016+ or Windows 10/11. It can't migrate profiles on those versions and needs workarounds (Credential Guard, delegation). Microsoft supports it best-effort only. Test it in the pilot, and keep the scripted path and a third-party profile tool ready.
4. **Workstations & profiles**: rejoin the new domain and remap the profile to the new account (profile-migration tool), so users keep their desktop and settings.
5. **Folder Redirection**: the highest-risk part (see below).
6. **Member servers**: file/print, app, SQL (logins, service accounts, SPNs).
7. **Decommission**: remove the trust, clean SID History, demote the old DCs.

### Folder Redirection: why it's the riskiest part
At cutover these all change **at the same time**: the user SID, the folder owner, the UNC path (if the server or namespace changes) and the Offline Files cache. Get one wrong and the user sees empty Documents/Desktop, or sync conflicts.

| Control | Setting |
|---|---|
| GPO target | Basic, `\\fileserver\Redirect$\%USERNAME%` (prefer a DFS namespace so the path never changes again) |
| "Grant the user exclusive rights" | **Off** (lets admins and the script fix ACLs) |
| "Move contents to new location" | Off during migration (data is already there) |
| Policy removal | Leave folder in new location |
| Offline Files | Plan a cache reset (`FormatDatabase` registry value + reboot) for pilot users who show conflicts |

Consider replacing Folder Redirection with **OneDrive Known Folder Move** if the client has M365. It removes the problem permanently.

### Pilot → waves
Pilot 3–5 users from different departments → go/no-go gate ([precheck-checklist.md §12](docs/precheck-checklist.md)) → waves of 10–15 machines.

---

## 4. Deployment / configuration (per wave)

### Before the first wave
1. Build the new forest, DNS forwarders both ways and the two-way trust: [`docs/new-domain-build.md`](docs/new-domain-build.md).
2. Walk the 12-area go/no-go list: [`docs/precheck-checklist.md`](docs/precheck-checklist.md).
3. If ADMT or the trust isn't possible, recreate users and groups from the inventory instead:
   ```powershell
   .\scripts\New-TargetDomainUsers.ps1 -InventoryDir C:\Temp\AdInventory -TargetOU 'OU=Users,OU=Company,DC=ad,DC=contoso,DC=com' -UpnSuffix ad.contoso.com -WhatIf
   # initial passwords go to .\initial-passwords.csv; store it securely and delete after go-live
   ```

### Each wave
Per-machine timings and rollback: [`docs/workstation-cutover-runbook.md`](docs/workstation-cutover-runbook.md).
1. Migrate the wave's users/groups (ADMT, SID History on) or confirm the scripted accounts exist.
2. Re-own the wave's redirected folders (dry run first):
   ```powershell
   .\scripts\Set-RedirectedFolderOwnership.ps1 -Root 'D:\Redirect$' -NewDomain 'NEWDOMAIN' -Users (Get-Content .\wave1.txt) -WhatIf
   .\scripts\Set-RedirectedFolderOwnership.ps1 -Root 'D:\Redirect$' -NewDomain 'NEWDOMAIN' -Users (Get-Content .\wave1.txt)
   ```
3. On each workstation: profile tool → join the new domain → reboot → user logs in with the new account.
4. `gpupdate /force`; confirm the redirection target and the Offline Files state. For laptops with sync conflicts, sync first, then schedule a cache reset:
   ```powershell
   .\scripts\Reset-OfflineFilesCache.ps1 -WhatIf
   .\scripts\Reset-OfflineFilesCache.ps1 -Reboot   # unsynchronised offline changes are lost
   ```
5. Map printers via the new-domain GPO.
6. Run the user check as the user (see [Validation](#5-validation--testing-per-user)).

### Servers (own change windows)
File/print, SQL Server (logins, service accounts, SPNs) and the app server: [`docs/server-moves.md`](docs/server-moves.md). Find every old-domain service account first:
```powershell
.\scripts\Get-DomainAccountDependencies.ps1 -OldDomain CONTOSO | Export-Csv dependencies.csv -NoTypeInformation
```
SQL logins: `ALTER LOGIN` or recreate + remap users; services: new service accounts.

## 5. Validation & testing (per user)
Run as the user after first login:
```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\Test-UserCutover.ps1 -ExpectedDomain NEWDOMAIN -ExpectedRedirectRoot '\\ad.contoso.com\dfs\Redirect'
```

| Check | Expected |
|---|---|
| `whoami` | `NEWDOMAIN\user` |
| Desktop/Documents | Same content, path points at the new UNC |
| `gpresult /r` | New-domain GPOs applied |
| Line-of-business app + SQL access | Works |
| Printers, mapped drives | Present |
| Offline Files (laptops) | No sync conflicts |

---

## 6. Rollback
Per machine: rejoin the old domain (the old account still exists) and restore the profile mapping. Per server: Hyper-V checkpoint (short-lived only). The point of no return is removing the trust and demoting the old DCs. Do it only after a full quiet period.

---

## 7. Findings & exceptions
Risks identified during discovery and pre-check planning (check each one in your own pilot):

| # | Risk found | Planned action |
|---|---|---|
| R1 | If Folder Redirection uses "Grant the user exclusive rights", admins can't read the folders to fix ACLs | Take ownership with the script, then apply the new ACLs |
| R2 | Offline Files cache on laptops holds items tied to the old SID | Cache reset for affected users |
| R3 | Application licensing may be tied to the domain or hostname | Contact the vendor before the app-server move |

**Exception:** `rendom` was rejected even though it preserves SIDs. The supportability and blast-radius risk outweighed the extra hands-on work in a 60-seat environment.

## 8. Lessons learned
1. Folder Redirection decides whether the project feels smooth to users. Pilot it hardest.
2. Use a DFS namespace for any new UNC path, so a server change never breaks redirection again.
3. If the client has M365, move to OneDrive Known Folder Move instead of migrating Folder Redirection.

## 9. Close-out
- [ ] Pre-check list signed ([`docs/precheck-checklist.md`](docs/precheck-checklist.md))
- [ ] Wave log and user validation sheet (`Test-UserCutover.ps1` results) filed
- [ ] New-domain GPO report saved (`Get-GPOReport -All -ReportType Html -Path gpo-report.html`)
- [ ] Trust removal, SID History clean-up and old DC demotion recorded

---

## Symptoms and error messages this guide helps with

If you searched for one of these, you're in the right place:

- **Domain join fails: "An Active Directory Domain Controller (AD DC) for the domain could not be contacted" on a single-label domain**: Newer Windows clients don't locate single-label domains by default; it's a sign the domain itself should be migrated, not patched forever.
- **Is a single-label domain (for example `CONTOSO` instead of `contoso.local`) still supported?**: Many current Microsoft products don't support or test single-label domains, so plan a move.
- **Can't use the domain as a UPN suffix for Microsoft 365 / Entra Connect**: Single-label and non-routable names can't be verified; add a routable UPN suffix during the migration.
- **ADMT: migrate users, groups and computers to a new domain with SID history**: The ADMT path in this guide, with prechecks.
- **User profiles or folder redirection broken after moving to a new domain**: Profile re-mapping and redirected-folder path fixes.

## References
**Microsoft Learn**
- [Best practices for AD domains that use single-label DNS names](https://learn.microsoft.com/troubleshoot/windows-server/active-directory/deployment-operation-ad-domains)
- [Assigning domain names](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/assigning-domain-names) · [Selecting the forest root domain](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/selecting-the-forest-root-domain)
- [Support policy and known issues for ADMT](https://learn.microsoft.com/troubleshoot/windows-server/active-directory/support-policy-and-known-issues-for-admt)
- [Deploy Folder Redirection with Offline Files](https://learn.microsoft.com/windows-server/storage/folder-redirection/deploy-folder-redirection) · [DFS Namespaces overview](https://learn.microsoft.com/windows-server/storage/dfs-namespaces/dfs-overview)
- [Reinitialise the Offline Files cache (FormatDatabase)](https://learn.microsoft.com/troubleshoot/windows-client/networking/access-offline-files-file-server-removed-from-network)
- [Redirect Windows known folders to OneDrive](https://learn.microsoft.com/sharepoint/redirect-known-folders)
- [Demoting domain controllers and domains](https://learn.microsoft.com/windows-server/identity/ad-ds/deploy/demoting-domain-controllers-and-domains--level-200-)
- [gpresult](https://learn.microsoft.com/windows-server/administration/windows-commands/gpresult) · [Get-ADUser](https://learn.microsoft.com/powershell/module/activedirectory/get-aduser)
