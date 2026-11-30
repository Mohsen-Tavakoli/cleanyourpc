# Restoring From a CleanYourPC Backup

Every time you apply changes with `CleanYourPC.bat` or `tools/cleanyourpc.ps1`, CleanYourPC saves a timestamped snapshot under `backups/backup-YYYYMMDD-HHMMSS/` **before** touching anything.

## Option 1: Double-Click Rollback (Easiest)

1. Right-click **`CleanYourPC.bat`** → **Run as administrator** (Admin is only needed if you disabled Windows Services or System Scheduled Tasks).
2. Choose **`[4] Restore From Backup`**.
3. Reboot if any Windows Services were restored.

## Option 2: PowerShell Command (Humans & AI Agents)

List all available backups and see exactly what each one changed:

```powershell
.\tools\restore.ps1 -ListBackups
```

Restore the most recent backup automatically:

```powershell
.\tools\restore.ps1
```

Or revert **all** CleanYourPC sessions (newest → oldest) back to Day 0:

```powershell
.\tools\restore.ps1 -RestoreAll
```

Or target a specific backup folder:

```powershell
.\tools\restore.ps1 -BackupDir ".\backups\backup-20261129-203000"
```

Every apply and restore run also writes a sanitized debug log under `logs/` (with `%USERPROFILE%` and `%USERNAME%` automatically scrubbed) so you can safely share it if you need troubleshooting help.

## What Gets Restored Automatically

- **Windows Services (`services.json`):** Restored to their exact original `StartMode` (`Automatic` / `Manual`) and restarted if they were previously running.
- **Scheduled Tasks (`tasks.json`):** Re-enabled via `Enable-ScheduledTask`.
- **Startup Entries (`startup.json`):** Restored to their exact original Registry key, value, and type.
- **Store Apps (`appx.json`):** CleanYourPC first attempts an offline re-registration via `Add-AppxPackage -Register` if the app's files are still present in `WindowsApps`. Otherwise, you can reinstall any Store app anytime from the **Microsoft Store** (or `winget`) once online.
