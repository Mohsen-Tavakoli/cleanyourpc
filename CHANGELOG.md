# Changelog

All notable changes to **CleanYourPC** are documented in this file.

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
