# Changelog

All notable changes to **CleanYourPC** are documented in this file.

## [0.6.0] — 2026-11-30

### Added
- **Shared Core Libraries (`#4`):**
  - PowerShell shared modules: `tools/lib/common.ps1` (single-source `VERSION`, admin check, writable-dir fallback, SID/PII sanitizer, `New-CleanYourPCRestorePoint`, power & catalog helpers) and `tools/lib/ui.ps1` (banners, Beginner's Guide, offline Info Cards).
  - Python shared package: `tools/cyp_core/{catalog,matcher,compare,ui}.py`, keeping `tools/cleanyourpc.py` as a clean, backwards-compatible CLI entrypoint.
- **100% Offline Driver Health Audit & USB/Wi-Fi/Low-Disk Traps (`#1`):**
  - Expanded `tools/audit.ps1` (`schema_version: 3`) with a 100% offline **Driver Health Table** (`GPU`, `Wi-Fi`, `Bluetooth`, `Chipset`, `Ethernet`, `Storage`) + structured `drivers` and `pnp_errors` snapshot fields, vendor guidance (e.g., NVIDIA Pascal GTX 10-series R580 & Intel AX200 Wi-Fi/BT), and non-`OK` PnP yellow-bang detection.
  - Added read-only traps for **orphaned OEM NDIS packet filters** (`nt_rtf64`, Killer/cFos/SmartByte), **USB power-dropout risks** (`AC USB Selective Suspend`, `MSPower_DeviceEnable` on USB hubs/controllers, `VID_0000`/`Code 43`), **Wi-Fi power-saving & crash/recovery logs** (`5002`/`5005`, `4003`/`10002`), and **low `C:` free space (`< 15%` or `< 20 GB`)**.
  - `StartupApproved\Run`-aware startup counting so Task Manager-disabled entries are excluded from active startup counts and matching.
- **Reliable Restore Points, SID Scrubbing & Offline Driver Backup (`#2`):**
  - Bypassed Windows' silent 24-hour `Checkpoint-Computer` throttle by temporarily setting `SystemRestorePointCreationFrequency = 0` and restoring the original value in a `finally` block, with explicit `[RESTORE-POINT]` status entries in `logs/cleanyourpc-*.log`.
  - Scrubbed Windows User SIDs (`S-1-5-21-...` → `<USER-SID>`) across all logs and JSON snapshots.
  - Added 100% offline pre-update driver backup & rollback utility (`tools/driver-backup.ps1` using `pnputil /export-driver` & `/add-driver` + `drivers-manifest.json`, menu **`[9]`** in `CleanYourPC.bat`).
- **USB & Wi-Fi Low-Jitter Tweaks & Reversible Tuner (`#6`):**
  - Added `tweak:disable-ac-usb-selective-suspend` (`catalog/tweaks.json`, now `19` tweaks; AC-only, leaves DC/battery untouched) and updated `tweak:enable-hags` `learn_more` guidance for NVIDIA GTX 10-series (Pascal).
  - Added opt-in, fully backed-up `tools/usb-wifi-tune.ps1` (menu **`[8]`** in `CleanYourPC.bat`, 1-click rollback via `tools/restore.ps1` `usb-wifi.json` support) covering `MSPower_DeviceEnable`, orphaned OEM NDIS filter unbinding, dynamic `ValidRegistryValues`-checked Wi-Fi properties, and optional DNS switching with DHCP reset.
- **Offline Troubleshooting Guide (`#3`):**
  - Added `docs/USB-AND-WIFI-HEALTH.md` covering USB controller splitting, Wi-Fi 7 (`802.11be`) / Wi-Fi 6 (`802.11ax`) interop, mesh backhaul ping-pong diagnosis, duplicate browser ad-blocker stalls, and offline driver rollback.
- **Win10 Dogfooding Profile, Expanded Catalog & UX Polish (`#5`):**
  - Added verified Windows 10 Enterprise desktop profile `examples/msi-aegis-x3-win10/` (`+2.37 GB` free RAM, `+9.16 GB` `C:` free, `-16` Appx, `-4` services, `35/35` applied, `0` failed).
  - Expanded `catalog/protected.json` (`95` rules: `QcomWlanSrv`, `AtherosSvc`, `AdskLicensingService`, `FlexNet Licensing Service*`, `RTHDVCPL*`) and `catalog/{microsoft,oems/msi,oems/samsung,oems/thirdparty}.json` (`130` catalog items: Win10 DevHome/3DViewer/Wallet/Maps, OneDrive startup, MSI Help Desk/SCM, Killer/xTend, Samsung Mobile Connectivity `Manual`, Intel Telemetry, Razer Chroma/Game Manager/RGS, Edge Auto-Launch, Opera Auto-Update).
  - Interactive review prompts in PowerShell & Python now accept **`Y` / `Yes`** as an intuitive alias for **`[D]o/Apply`**.
- **Expanded Regression Suite:** `39` automated cross-platform Python & Windows PowerShell tests covering modular libraries, space-named service/task guardrails, JSON-safe SID scrubbing, schema v3 audit snapshots, `driver-backup.ps1`, `usb-wifi-tune.ps1`, and `Y` alias handling.

## [0.5.1] — 2026-11-29

### Fixed
- **Windows 11 24H2+ `UCPD.sys` Protection on `TaskbarDa`:** Gated `tweak:disable-taskbar-widgets` to `"max_build": 26099` (with `min_build`/`max_build` support in `cleanyourpc.ps1` and schema validation in `cleanyourpc.py`) so Windows 11 24H2/25H2+ users don't hit an `unauthorized operation` error caused by Microsoft's UCPD driver.
- **Banner Version Drift:** Added a single-source-of-truth root `VERSION` file read dynamically by `CleanYourPC.bat`, all `tools/*.ps1` scripts, and `tools/cleanyourpc.py`.
- **Regression Coverage:** Added 4 new tests (now `31` total) enforcing single-source version sync across every script, UCPD build-gating on `TaskbarDa`, and `min_build`/`max_build` schema validation.

## [0.5.0] — 2026-11-29

### Added
- **Universal CPU Boost Mode Switcher (`tools/cpu-boost.ps1`):**
  - Works on any Windows 10/11 active power plan (AMD Ryzen & Intel) with zero third-party drivers — check current status (`-Mode Status`) or switch AC/DC boost (`EfficientAggressive`, `Disabled`, `Aggressive`, `Enabled`) with `-DryRun` preview and instant rollback.
- **Safe Opt-In Storage Cleanup (`tools/cleanup-storage.ps1`):**
  - Scans and reports recoverable MB in `%TEMP%` (and `Windows\Temp` when Admin) plus optional official `DISM /StartComponentCleanup` (`-IncludeDism`), with `-DryRun` preview and strict guardrails that never touch Documents, Desktop, Downloads, Pictures, or OneDrive.
- **3 New Reversible Universal Tweaks (`catalog/tweaks.json` — now `18` total):**
  - `tweak:unhide-cpu-boost-mode` (Safe — reveals Windows' native `PERFBOOSTMODE` setting in Power Options)
  - `tweak:enable-hags` (Optional — enables Hardware-Accelerated GPU Scheduling `HwSchMode = 2`)
  - `tweak:disable-onedrive-sync-policy` (Optional — silences OneDrive auto-sync & Windows nag toasts without touching local files)
- **Safety-First GPU Undervolting Guide (`docs/GPU-UNDERVOLT.md`):**
  - Explains why CleanYourPC never auto-applies silicon-dependent voltage curves, how to distinguish power vs. thermal throttling via read-only `nvidia-smi`, conservative MSI Afterburner starting ranges, and safe stability testing rules.
- **Launcher & Agent Integration:** Added `[6] CPU Boost Mode Switcher` and `[7] Safe Storage Cleanup` to `CleanYourPC.bat` and updated `PROMPT.md` + `README.md`.
- **Expanded Regression Suite:** `27` automated cross-platform Python & Windows PowerShell tests.

## [0.4.0] — 2026-11-29

### Added
- **Multi-Session Rollback & Hardened Logging (`tools/restore.ps1`, `tools/cleanyourpc.ps1`, `CleanYourPC.bat`):**
  - Added `.\tools\restore.ps1 -RestoreAll` (reverts all sessions newest-to-oldest back to Day 0) + interactive restore submenu in `CleanYourPC.bat`.
  - Full line-by-line sanitized logging inside `restore.ps1` (`logs/restore-*.log`), plus `$env:COMPUTERNAME` (`<PC>`) hostname scrubbing alongside `%USERPROFILE%` and `%USERNAME%`.
  - Collision-safe backup/log paths (`-2`, `-3` if invoked twice in the same second) and automatic read-only USB fallback to `%LOCALAPPDATA%\CleanYourPC\`.
- **Smarter Read-Only Hardware, Driver & Display Audits (`tools/audit.ps1`, snapshot `schema_version: 2`):**
  - **BIOS Age Check** (>2 years old) and **GPU/iGPU Driver Age Check** (>18 months old, with *"Driver Only"* tip on hybrid-graphics laptops).
  - **Display Refresh Rate Mismatch Check** (catches 120–240Hz monitors accidentally left at 60Hz).
  - **Optional Read-Only NVIDIA Telemetry (`nvidia-smi`):** reports GPU temp, power draw/limit, and thermal throttling status with zero extra installs.
  - Structured numeric `metrics` in snapshots (`ram_free_gb`, `c_free_gb`, `running_services`, `appx_count`, `startup_count`).
- **Before vs. After Snapshot Comparator (`tools/cleanyourpc.py compare <before.json> <after.json>`):**
  - Computes exact RAM, service, Appx, startup, C: space, and resolved-trap deltas — with `--markdown` (ready to paste into `examples/<model>/README.md`) and `--json` output!
- **Expanded Regression Suite:** `25` automated cross-platform Python & Windows PowerShell tests.

## [0.3.0] — 2026-11-29

### Added
- **Offline Interactive `[I]nfo` Card (`i` or `?` during review)** in both `tools/cleanyourpc.ps1` and `tools/cleanyourpc.py`:
  - Plain-English explanation of the item type (`Store App`, `Windows Service — Disable / Set to Manual`, `Scheduled Task`, `Startup Entry`, `Registry Tweak`, `AC Power Fix`).
  - Clear safety guidance (`Safe` vs. `Optional` vs. `Uncataloged`), exact **How to undo** instructions, and exact technical details (registry paths + current → new values, task folder, or service status).
  - Plain-English **`learn_more` FAQ notes** inside `catalog/microsoft.json` and `catalog/tweaks.json` answering common worries offline (e.g., *"MapsBroker does NOT affect Google Maps in Chrome"*, *"UsbCeip does NOT affect USB mice/drives"*, *"dmwappushservice does NOT affect Wi-Fi"*).
- **Offline Beginner's Guide & Plain-English Glossary:**
  - Accessible via **`[H]`** in `CleanYourPC.bat`, **`[H]`** during 1-by-1 review, `.\tools\cleanyourpc.ps1 -HelpGuide`, or `python3 tools/cleanyourpc.py guide`.
- **Sanitized Session Logs & Backup Inspector:**
  - Every apply and restore run automatically writes a privacy-scrubbed debug log (`logs/cleanyourpc-*.log`, `logs/restore-*.log`) that strips `%USERPROFILE%` and `%USERNAME%` so users can safely share logs when troubleshooting.
  - Added `.\tools\restore.ps1 -ListBackups` so humans and AI agents can inspect every timestamped backup and its exact changed items before reverting.
- **CI & Governance:** Native Node 24 GitHub Actions CI (`actions/checkout@v7`, `actions/setup-python@v7`) running on `windows-latest` + `ubuntu-latest`, `CODEOWNERS`, PR template, and `main` branch protection.
- **Expanded Regression Suite:** `23` automated tests covering `[I]nfo`, `[H]elp` / `-HelpGuide`, sanitized session logs, `restore.ps1 -ListBackups`, and `learn_more` schema validation.

## [0.2.0] — 2026-11-29

### Added
- **Windows Telemetry Scheduled Tasks** in `catalog/microsoft.json` (1-by-1 user-selected, reversible):
  - `Microsoft Compatibility Appraiser` (`CompatTelRunner.exe`)
  - `ProgramDataUpdater`, `Consolidator`, and `UsbCeip`
- **`Automatic → Manual` Service Optimization (`service_action: "manual"`):**
  - Safely transitions boot-time services like `MapsBroker` and optional `WerSvc` to on-demand `Manual` startup (skips if already `Manual`; `restore.ps1` restores exact prior `StartMode`).
  - Also added `RemoteRegistry` (safe disable on personal PCs).
- **6 New Reversible Universal Tweaks** in `catalog/tweaks.json`:
  - Disable Advertising ID, Disable Tailored Experiences, Disable Activity History Sync, Disable Windows Copilot Policy (Win11), Show File Extensions (QoL), and Taskbar Right-Click "End Task" (Win11 QoL).
- **Optional Native Windows System Restore Point (`-CreateRestorePoint` / interactive prompt when Admin)** alongside CleanYourPC's JSON backups.
- **Read-Only Classic Win32 OEM Trialware Scanner** in `tools/audit.ps1` (detects classic `.exe`/`.msi` trialware like McAfee, ExpressVPN, WildTangent, CyberLink, Dropbox Promotion, Booking.com).
- **Samsung OEM Catalog** (`catalog/oems/samsung.json`).
- **Credits & Disclaimer** in `README.md` (crediting Gathin's `CleanYourTV`, `Sophia-Script`/`SophiApp`, `ChrisTitusTech/winutil`, and `Raphire/Win11Debloat`) + MIT "AS IS" responsibility disclaimer.

### Changed
- `tools/audit.ps1` now captures the safe Windows telemetry scheduled tasks in sanitized snapshots.
- Expanded `tools/cleanyourpc.py` validation and snapshot matching for `service_action: "manual"`.

## [0.1.0] — 2026-11-29

### Added
- Initial public release of **CleanYourPC** (`CleanYourPC.bat`, `tools/cleanyourpc.ps1`, `tools/audit.ps1`, `tools/restore.ps1`, `tools/cleanyourpc.py`).
- Dual-flow design: 100% offline USB-stick interactive 1-by-1 mode **and** online AI-agentic workflow (`PROMPT.md`, `AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, `-ApplyProfile`).
- Modular multi-OEM offline catalogs (`microsoft`, `hp`, `dell`, `lenovo`, `asus`, `acer`, `msi`, `thirdparty`), `90` hard-blocked `protected.json` rules, and `9` universal tweaks.
- First verified community PC profile (`examples/hp-omen-15-en0010ca/`) + `examples/_template/`.
- Cross-platform Python & Windows PowerShell regression test suite (`17` tests).
