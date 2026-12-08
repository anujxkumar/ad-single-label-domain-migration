# Member servers

Each in its own change window, after workstations are mostly done.

## File / print server
1. Join the new domain (rename only if needed; DFS namespace hides the name from users).
2. If not relying on SID History long-term: ADMT **Security Translation** (add) on the data volumes, or re-ACL with new-domain groups.
3. Recreate share permissions with new-domain groups (export from `Get-SmbShareAccess` before).
4. Printers: redeploy via new-domain GPO (Group Policy Preferences → Printers), test from a migrated PC.
5. Run `Set-RedirectedFolderOwnership.ps1` for any users not yet done.

## SQL Server
~~~sql
-- List Windows logins
SELECT name, type_desc FROM sys.server_principals WHERE type IN ('U','G');

-- Create the new login and remap each database user
CREATE LOGIN [CONTOSO2\AppUsers] FROM WINDOWS;
USE AppDb;
ALTER USER [CONTOSO\AppUsers] WITH LOGIN = [CONTOSO2\AppUsers], NAME = [CONTOSO2\AppUsers];
~~~
- Server roles (sysadmin etc.): re-grant to new-domain logins.
- Service accounts: change SQL Server / Agent services to new-domain accounts or gMSAs with **SQL Server Configuration Manager** (not services.msc).
- SPNs: `setspn -L CONTOSO\svc-sql` → register the same SPNs on the new account (`setspn -S MSSQLSvc/sql01.ad.contoso.com:1433 CONTOSO2\svc-sql`), remove the old ones.
- Agent jobs owned by old logins: change owner.

## Application server
- Services, scheduled tasks and IIS app pools from `Get-DomainAccountDependencies.ps1` → new accounts.
- Vendor licence tied to domain/hostname: get the new key **before** the window.
- Connection strings with `CONTOSO\` or the old FQDN: update.

## Last: decommission the old domain
After a quiet period (no logons to old DCs: check Security log 4624 / `Get-ADUser -Filter * -Properties LastLogonDate` in the old domain):
1. Remove the trust; re-enable SID filtering if any trust remains.
2. Clean SID History from migrated accounts (`Set-ADUser <u> -Remove @{ sIDHistory = <sid> }`) once all resources are re-ACLed.
3. Demote the old DCs; clean DNS and DHCP options.
