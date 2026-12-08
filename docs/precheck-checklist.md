# Pre-check list: AD domain migration

Tick every item before the pilot. Section 12 is the go/no-go gate.

## 1. Business & scheduling
- [ ] Change window agreed; users notified
- [ ] Department champions identified for the pilot
- [ ] Blackout dates (payroll, month-end) known

## 2. Backups & rollback
- [ ] System-state backup of all DCs; **test restore performed**
- [ ] Full VM backups of all servers
- [ ] File-server data backup verified
- [ ] Rollback steps per machine documented

## 3. AD health & inventory
- [ ] `dcdiag /v` and `repadmin /replsummary` clean
- [ ] Users, groups, computers, service accounts exported
- [ ] Stale accounts identified (exclude from migration)

## 4. DNS & network
- [ ] New domain DNS zone + conditional forwarders both ways
- [ ] DHCP options plan (DNS servers, suffix) for cutover
- [ ] Time sync hierarchy correct

## 5. Group Policy
- [ ] GPO report exported (`Get-GPOReport -All -ReportType Html`)
- [ ] New-domain GPOs recreated and linked to the matching OUs

## 6. Folder Redirection & Offline Files
- [ ] Current GPO settings recorded (exclusive rights? move contents?)
- [ ] Redirect share ACLs + NTFS ACLs documented
- [ ] Ownership script tested on a copy (dry-run)
- [ ] Offline Files reset procedure ready

## 7. File & print
- [ ] Shares and share/NTFS permissions exported
- [ ] Printers + drivers + deployment method documented

## 8. SQL Server
- [ ] Domain logins and service accounts listed
- [ ] SPNs documented (`setspn -L`)
- [ ] Application connection strings checked

## 9. Application server
- [ ] Vendor contacted about domain/hostname licensing
- [ ] Services and scheduled tasks running as domain accounts listed

## 10. Workstations
- [ ] Local admin credentials available on every machine (rejoin safety)
- [ ] Profile migration tool licensed and tested
- [ ] Laptops: cached credentials, VPN dependencies

## 11. New domain build readiness
- [ ] New DCs healthy and replicating
- [ ] Two-way trust validated
- [ ] ADMT installed; SID filtering/quarantine configured for SID History

## 12. Pilot & go / no-go gate
- [ ] Pilot users validated (validation table in the [README](../README.md) §5)
- [ ] No P1 issues open
- [ ] Client sign-off recorded

| Role | Name | Go / No-go | Date |
|---|---|---|---|
| Technical lead | | | |
| Client owner | | | |
