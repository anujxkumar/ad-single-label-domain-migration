# Workstation cutover runbook (per machine, ~30–45 min)

**Before the wave:** users and groups migrated; ownership script run for the wave; user told to save and log off; local admin password for the PC in hand.

| # | Step | Time | Check |
|---|---|---|---|
| 1 | Log in as **local admin** (not the user) | 2 min | |
| 2 | Confirm the profile tool sees the old profile `CONTOSO\user` | 2 min | Profile size noted |
| 3 | Run the profile tool: map `CONTOSO\user` → `CONTOSO2\user`, **join** `ad.contoso.com` | 5–10 min | Tool log OK |
| 4 | Reboot | 3 min | |
| 5 | User logs in as `CONTOSO2\user` (UPN works too: `user@ad.contoso.com`) | 3 min | Same wallpaper / desktop |
| 6 | `gpupdate /force` → log off/on if redirection asks | 5 min | |
| 7 | Run `scripts\Test-UserCutover.ps1` as the user | 2 min | All checks OK |
| 8 | Open Outlook, Teams, LOB app; print a test page | 5 min | |
| 9 | Laptops: check Sync Center for conflicts | 3 min | If conflicts → Reset-OfflineFilesCache.ps1 (after copying any unsynced files) |
| 10 | Mark the wave log | 1 min | |

## Rollback (per machine)
1. Local admin → **Disconnect from domain** → join `CONTOSO` again (old account still exists).
2. Profile tool: map the profile back to `CONTOSO\user`.
3. Reboot → user logs in as before. Record why in the wave log.

## Wave log
| PC | User | Start | End | Result | Notes |
|---|---|---|---|---|---|
| | | | | | |
