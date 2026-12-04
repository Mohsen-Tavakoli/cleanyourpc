# Restoring From a CleanYourPC Backup

Every time you apply changes with `CleanYourPC.bat` or `tools/cleanyourpc.ps1`, CleanYourPC saves a timestamped snapshot under `backups/backup-YYYYMMDD-HHMMSS/` **before** touching anything.

## Option 1: Double-Click Rollback (Easiest)

1. Right-click **`CleanYourPC.bat`** → **Run as administrator** (Admin is only needed if you disabled Windows Services, System Scheduled Tasks, or Power/HKLM/USB/Wi-Fi tweaks).
2. Choose **`[5] Restore From Backup`**.
3. Reboot if any Windows Services or Explorer tweaks were restored.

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

Every apply and restore run also writes a sanitized debug log under `logs/` (with `%USERPROFILE%`, `%USERNAME%`, `%COMPUTERNAME%`, and Windows User SIDs automatically scrubbed) so you can safely share it if you need troubleshooting help.

## What Gets Restored Automatically

- **Windows Services (`services.json`):** Restored to their exact original `StartMode` (`Automatic` / `Manual`) and restarted if they were previously running.
- **Scheduled Tasks (`tasks.json`):** Re-enabled via `Enable-ScheduledTask`.
- **Startup Entries (`startup.json`):** Restored to their exact original Registry key, value, and type.
- **Registry Tweaks (`registry.json`):** Restored to their exact previous value/type (or cleanly deleted — including created `(Default)` CLSID keys like Win11 Classic Right-Click — if they did not exist before).
- **AC Power Settings (`power.json`):** Restored to exact previous `powercfg` AC indices on the original scheme.
- **USB & Wi-Fi Tuner Settings (`usb-wifi.json`):** Restores `MSPower_DeviceEnable` flags, re-enables unbound OEM NDIS filters, restores IPv4/IPv6 DNS independently (DHCP vs. Static), restores native Windows 11 DNS-over-HTTPS (`doh_before`) AutoUpgrade state, and restores Wi-Fi adapter advanced properties.
- **Store Apps (`appx.json`):** CleanYourPC first attempts an offline re-registration via `Add-AppxPackage -Register` if the app's files are still present in `WindowsApps`. Otherwise, you can reinstall any Store app anytime from the **Microsoft Store** (or `winget`) once online.
- **Pre-Update Driver Backups (`backups/drivers-YYYYMMDD-HHmmss/`):** Run **`[9]` Pre-Update Driver Backup & Rollback** → **`[2]`** (or `.\tools\driver-backup.ps1 -Action Restore -OpenSystemRestore`) to stage/reinstall backed-up OEM `.inf` packages 100% offline.
