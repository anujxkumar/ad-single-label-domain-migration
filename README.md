# Single-label AD domain → new domain migration

> **Use this when:** an AD domain has no DNS suffix (e.g. `CONTOSO` instead of `contoso.local` / `ad.contoso.com`) and is blocking modern features: Entra Connect, newer Exchange, some apps and DNS behaviour.
> **Platforms:** Windows Server 2019 DCs/members on Hyper-V, Windows 10/11 clients, GPO Folder Redirection  ·  **Effort:** 3–6 weeks elapsed (≈60 clients, 4 servers)  ·  **Risk:** High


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
Also: SQL logins mapped to domain accounts, app licensing tied to the hostname or domain, scanners (SMB to folder), DNS forwarders, DHCP options.

---

## 3. Planning

### Approach (7 steps)
1. **Discovery & backups**: full inventory, verified backups, Hyper-V checkpoints only as short-term rollback.
2. **Build the new domain**: new DC(s), DNS, sites, a **two-way trust** with the old domain (needed for ADMT and resource access during the transition).
3. **Users & groups**: ADMT with **SID History** (users keep access to old-domain resources during transition), or scripted recreation if the trust isn't possible.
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
1. Migrate users/groups (ADMT, SID History on).
2. Run [`Set-RedirectedFolderOwnership.ps1`](scripts/Set-RedirectedFolderOwnership.ps1) for the wave's users (dry-run first).
3. On each workstation: profile tool → join the new domain → reboot → user logs in with the new account.
4. `gpupdate /force`; confirm the redirection target and the Offline Files state.
5. Map printers via the new-domain GPO.
6. Move the server roles in their own change windows (SQL logins: `ALTER LOGIN` or recreate + remap users; services: new service accounts).

---

## 5. Validation & testing (per user)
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

## 9. Handover
Pre-check list (signed), wave log, user validation sheet, new GPO report, trust removal and DC demotion record.
