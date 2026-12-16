# Changelog

All notable changes to **CleanYourPC** are documented in this file.

## [0.8.1] — 2026-12-15

### Fixed
- **Duplicate Driver-Backup Sentence in Aging Driver Traps (`#24`):**
  - Added `Format-AgingDriverTrap` (`tools/lib/audit-checks.ps1`) and updated `tools/audit.ps1` so aging Wi-Fi, Bluetooth, and Chipset driver traps no longer repeat `Back up drivers first via tools\driver-backup.ps1 before updating.` when `$dr.guidance` already references `driver-backup.ps1`.

### Added
- **Expanded ASUS/Conexant Hardware & Third-Party AV Startup Guardrails (`#25`):**
  - Expanded `catalog/protected.json` (`112` rules): hard-protected Conexant SmartAudio (`CxAudMsg`, `SAService`), ASUS SonicMaster/ICEpower (`ICEsoundService`), ASUS touchpad gestures (`ASUS Smart Gesture Launcher`), and third-party antivirus startup tray launchers (`AVG*`, `Avast*`, `*Kaspersky*`, `*Norton*`, `*Bitdefender*`, `ESET*`, `egui`, `*Malwarebytes*`).
- **Expanded Third-Party Telemetry, Startup Bloat & Bundled PUP Catalog (`#26`):**
  - Expanded `catalog/oems/thirdparty.json` (`148` catalog items): added `service:NvTelemetryContainer`, `task:NvTmRep_CrashReport*`, `startup:GoogleChromeAutoLaunch*`, `startup:Adobe Acrobat Synchronizer`, `startup:Logitech Download Assistant`, and bundled PUP/adware entries (`startup:Wavesor SWUpdater`, `task:WaveBrowser-AutoStart`, `task:WavesorSWUpdaterTaskUser*`, `startup:Web Companion`).
- **Dual-AV / Orphaned Antivirus Security Hygiene Warning (`#27`):**
  - Added `Get-MultiAntivirusWarning` (`tools/lib/audit-checks.ps1`): emits a read-only `defender_warning` and `[SECURITY HYGIENE]` trap (surfaced in CLI, JSON snapshots, and offline HTML reports) whenever Windows Security Center reports `2+` active antivirus products simultaneously.
- **4th Verified PC Profile — ASUS VivoBook X456UR (`#28`):**
  - Added **`examples/asus-x456ur-win10/`** (Windows 10 Education Build `19045`, Skylake i5-6200U, classic Standby `S3`): `6.33 → 7.95 GB` idle free RAM (`+1.62 GB`), `132 → 122` running services (`-10`), `59 → 30` Appx (`-29`), `7 → 3` startups (`-4`), `+2.55 GB` `C:` free, `-5.0 °C` idle ACPI temp, `59/59` applied (`0` failed), `9/9` drivers backed up, and `7/7` USB/Wi-Fi power-off flags disabled.

## [0.8.0] — 2026-12-04

### Added
- **Zero-Python Snapshot Comparison & Per-User Service Normalization (`#20`):**
  - Added `tools/compare.ps1` (`-Before`, `-After`, `-Markdown`, `-Json`, plus automatic oldest-vs-newest selection) so stock Windows 10/11 users and AI agents without Python can compare before/after snapshots offline.
  - Wired **`[11] Compare Before & After Snapshots`** into `CleanYourPC.bat`.
  - Normalized per-user Windows service session suffixes (`_[0-9a-f]{4,}$` → `_<session>`) across both `tools/compare.ps1` and `tools/cyp_core/compare.py`, eliminating false post-reboot service diffs and focusing strictly on `start_mode` changes (`Disabled` / `Manual`).
- **Explicit Per-Plan-Line Apply Outcomes, Summary Counters & Clean JSON Backups (`#17`):**
  - `-ProfilePath` / `-ApplyProfile` now tracks every planned target and logs explicit `[OK]`, `[SKIP]` (already compliant / OS-gated), `[WARN]` (not found), and `[BLOCKED]` (protected) outcomes plus a final `Planned | Applied | Compliant | Skipped | NotFound | Blocked | Failed` summary (console, logs, and `-Json`).
  - Fixed PowerShell 5.1 empty-array JSON serialization so unchanged backup files (`services.json`, `startup.json`, `tasks.json`, `power.json`) write valid `[]` instead of 0-byte files.
  - Enhanced `tools/restore.ps1` to remove newly-created empty parent keys when reverting `KeyExisted: false` registry entries, and silenced non-elevated `Get-Service` `InvalidOperationException` noise.
- **Audit Honesty, Surface `batteryreport` Fallback, `Iris Plus` AV1 & Non-Zero CIM Errors (`#18`):**
  - Added top-level `degraded: true/false` to `audit.ps1` snapshots and a warning banner in `report.py` when core CIM/WMI collectors fail (e.g., restricted agent sandboxes).
  - Added a zero-dependency `powercfg /batteryreport /xml` fallback (`ConvertFrom-BatteryReportXml`) in `Get-LaptopBatteryHealth` for Surface & Modern Standby laptops where `root\wmi` battery classes return empty, plus explicit `unavailable_reason` fields on battery and storage SMART telemetry.
  - Added `Intel(R) Iris(R) Plus Graphics` (10th-gen Ice Lake) to pre-AV1 GPU detection (`av1_hw_decode: false`, `vp9_hw_decode: true`).
  - `tools/driver-backup.ps1` and `tools/usb-wifi-tune.ps1` now report clear CIM/WMI errors and exit non-zero when WMI is blocked instead of silently printing 0 packages or offline/already-tuned.
- **Smart Driver & BIOS Health: `1968-07-17` INF Stub Filter, `.inf` Grouping & Surface OEM Guidance (`#19`):**
  - Added `Resolve-DriverHealthRecords` (`tools/lib/audit-checks.ps1`): classifies pre-1990 vendor INF stub dates (like Intel's `1968-07-17`) as `Stub (Chipset)` instead of `AGING (>2y)`, collapses duplicate Chipset devices sharing the same `.inf` + version (`xN devices`), detects Microsoft Surface OEM hardware to show Windows Update / Surface Driver Pack guidance instead of noisy generic aging traps, and populates `guidance` consistently across CLI and HTML reports.
- **Modern Standby (`S0ix`) & Wi-Fi Link-Quality Aware `usb-wifi-tune.ps1` (`#21`):**
  - Skips USB hub/controller `MSPower_DeviceEnable` changes by default on Modern Standby (`S0ix`) laptops to preserve sleep battery life (opt-in via `-IncludeUsbOnModernStandby`).
  - Added `Get-WifiLinkQuality` (`ConvertFrom-NetshWlanInterfaces`): skips aggressive `Preferred Band` and `Roaming Aggressiveness` overrides on healthy 5/6 GHz links (`Signal >= 80%` and `0` drops in 72h; opt-in via `-ForceWifiBandTuning`).
  - Clarified DNS benchmark winner output (`Cloudflare (15 ms) -> preset 'CloudflareGoogle'`) and recorded `wifi_self_recovered_7d` in `audit.ps1`.
- **Microsoft Surface Laptop 3 Tested Profile, Catalog/Guardrails Expansion & Runbook Upgrades (`#22`):**
  - Added 3rd verified PC profile: **`examples/microsoft-surface-laptop-3/`** (`1.80 → 3.58 GB` idle free RAM, `+30.9 GB` C: free, `80 → 45` Appx, `131 → 119` services, Modern Standby `S0ix`).
  - Expanded `catalog/protected.json` (`100` rules): added `esifsvc`, `IntelAudioService`, `WbioSrvc` (Windows Hello), `BDESVC` (BitLocker), and `PenService*`.
  - Expanded `catalog/microsoft.json` (`139` catalog items): added `Microsoft.M365Companions`, `Microsoft.OneConnect`, `Microsoft.Messaging`, `Microsoft.SurfaceHub`, `Microsoft.Whiteboard`, `MicrosoftTeams`, `MSTeams`, `Microsoft.ZuneMusic`, and `Microsoft.ZuneVideo`.
  - Added generic self-elevating `tools/run-plan.bat`, broadened `.gitignore` (`*plan*.txt`, `run-*.bat`), documented `appx` snapshot schema in `AGENTS.md`, and upgraded `PROMPT.md` with Admin-first audit guidance, sandbox/Python-stub notes, post-run plan verification, and reboot-resume checkpoints.

## [0.7.1] — 2026-12-04

### Added
- **Expanded Offline CPU & NVIDIA GPU Thermal/Fan Telemetry (`tools/audit.ps1`, `tools/lib/audit-checks.ps1`, `tools/cyp_core/report.py`):**
  - Added **`cpu_telemetry`** to `audit.ps1` snapshots (`Get-CpuLiveTelemetry`): reports live CPU load %, base vs. estimated boost clock MHz (via `Win32_PerfFormattedData_Counters_ProcessorInformation`), and best-effort ACPI thermal zone temperature (`MSAcpi_ThermalZoneTemperature`) using stock Windows CIM/WMI only.
  - Expanded **`nvidia_smi`** telemetry (`Get-NvidiaGpuTelemetry` / `ConvertFrom-NvidiaSmiLine`) to capture **GPU fan speed %** (`fan.speed`), **GPU utilization %** (`utilization.gpu`), and **P-state** (`pstate`, e.g., `P0` vs. `P8`), gracefully normalizing laptop `[N/A]` / `[Not Supported]` fields to `null`.
  - Added read-only thermal/fan traps (`Get-NvidiaGpuTraps`) for active GPU thermal throttling, elevated GPU temperature (`>= 83 °C`), or high GPU fan speed (`>= 80%`) at low GPU load (`<= 15%`).
  - Surfaced live CPU and NVIDIA GPU telemetry inside the offline HTML Health Scorecard (`tools/cyp_core/report.py`) with a clear note that per-core CPU temps, CPU package wattage (RAPL), and motherboard fan RPMs require a hardware sensor tool like HWiNFO64.

## [0.7.0] — 2026-12-04

### Added
- **Zero-Rescan Architecture, Native PowerShell `-Json` & AI-Model DX (`#14`):**
  - Extracted core scan, snapshot-loading, targeted-apply, matching, and backup/apply helpers into `tools/lib/engine.ps1` and modularized audit checks into `tools/lib/audit-checks.ps1`.
  - Added **`-FromSnapshot <snapshot.json>`** to `tools/cleanyourpc.ps1` so preview/matching reuses an existing `audit.ps1` snapshot without re-querying the entire OS.
  - Optimized `-ApplyProfile` with fast **targeted lookups** (queries only the target types/items in the approved plan file rather than re-scanning every service, task, and Store app).
  - Added interactive **Dry-Run → Save Plan / Apply** handoff so human users don't have to walk through a full scan and 1-by-1 review twice.
  - Added native PowerShell **`-Json`** output to both `tools/audit.ps1` and `tools/cleanyourpc.ps1 -NonInteractive` (zero Python required on stock Windows 10/11), documented exact `.plan.txt` syntax and `ExecutionPolicy Bypass` commands in `PROMPT.md` & `AGENTS.md`, removed global `$ErrorActionPreference = 'SilentlyContinue'` in `audit.ps1`, and added **Modern Standby (S0ix)** awareness for Microsoft Surface & thin-and-light ultrabooks.
- **Hardware Wear, Offline GPU AV1 Decode Advisory & 72h Wi-Fi Event Audit (`#8`, snapshot `schema_version: 4`):**
  - **SSD / NVMe SMART Health** (`storage_health` via `Get-PhysicalDisk` & `Get-StorageReliabilityCounter`) and **Laptop Battery Health** (`battery_health` via `BatteryStaticData`/`BatteryFullChargedCapacity`), both with explicit `requires_admin` + `Win32_Battery` fallbacks when run non-elevated.
  - **Offline GPU AV1 Hardware-Decode Advisory** (`gpu_codec_advisory`): detects pre-RTX 30 / pre-RDNA2 / pre-11th-gen GPUs lacking AV1 hardware decode and recommends blocking AV1 only (preserving hardware-decoded VP9 for 1080p60/4K).
  - **72-Hour Wi-Fi Drop & Driver Reset Event Audit** (`wifi_event_health`): scans System & WLAN-AutoConfig logs for Event `4003`, miniport halt `8000`, and firmware resets `5002`/`5005`/`5007`.
- **Read-Only Task Manager Summary & Security Hygiene Scanner (`#9`):**
  - Added `process_summary` (Top 5 RAM & Top 5 CPU processes) and 100% read-only `security_hygiene` checks (masquerading Windows system binaries, unsigned `.exe` in staging/Temp paths, encoded/hidden script persistence across processes/Startup/Scheduled Tasks, and Antivirus/Defender health + broad exclusions — explicitly noting it never auto-kills processes and does not replace antivirus).
- **7 New Reversible Win11 24H2/25H2 & Gaming/QoL Tweaks (`#10`, now `26` tweaks):**
  - `tweak:disable-windows-recall` (`min_build: 26100`), `tweak:disable-edge-background-boost`, `tweak:classic-right-click-menu` (with clean `(Default)` CLSID key rollback in `tools/restore.ps1`), `tweak:explorer-open-to-this-pc`, `tweak:disable-mouse-acceleration`, `tweak:disable-sticky-keys-popup`, and `tweak:disable-fast-startup` (`HiberbootEnabled = 0`, keeping full Hibernation intact).
- **Native Windows 11 DoH & Live DNS Latency Benchmark (`#11`):**
  - Added opt-in **`-EnableDoH`** (Windows 11 Build `>= 22000` `Set-DnsClientDohServerAddress` AutoUpgrade) and **`-BenchmarkDns` / `-DnsMode AutoBest`** (IPv4/IPv6 latency comparison across Cloudflare, Google, and Quad9 with graceful offline fallback to `CloudflareGoogle`) to `tools/usb-wifi-tune.ps1`, with full `doh_before` rollback in `tools/restore.ps1`.
- **Zero-Dependency Offline HTML Health Scorecard (`#12`):**
  - Added `tools/cyp_core/report.py` and `cleanyourpc.py report <snapshot.json> [after.json] --out report.html` generating a single-file, XSS-escaped, dark-mode offline HTML health scorecard with computed 0–100 health score, optional Before vs. After deltas, hardware wear, drivers, Wi-Fi telemetry, and security hygiene summary.
- **Safe Windows System Integrity Check & Repair Helper (`#13`):**
  - Added `tools/system-repair.ps1` (`-Mode Check | Scan | Repair`, `-DryRun`, sanitized logging) using only official Windows `DISM` and `sfc /scannow`, wired into `CleanYourPC.bat` as option **`[10]`**.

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
