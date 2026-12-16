<div align="center">

# CleanYourPC

**Your Windows PC, minus the bloat, telemetry, and hidden OEM traps.**
*100% offline-ready or AI-agent guided · Windows 10 & 11 · Any PC brand · Every change opt-in and 1-click reversible.*

[![CI](https://github.com/Mohsen-Tavakoli/cleanyourpc/actions/workflows/ci.yml/badge.svg)](https://github.com/Mohsen-Tavakoli/cleanyourpc/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/Mohsen-Tavakoli/cleanyourpc?style=flat&color=2ea44f&labelColor=15181e)](https://github.com/Mohsen-Tavakoli/cleanyourpc/releases)
[![Windows](https://img.shields.io/badge/Windows-10%20%26%2011-0078d4?style=flat&labelColor=15181e)](#start-here)
[![Offline Ready](https://img.shields.io/badge/Offline-100%25%20USB%20Ready-6e40c9?style=flat&labelColor=15181e)](#quick-start)
[![License: MIT](https://img.shields.io/badge/License-MIT-f5b041?style=flat&labelColor=15181e)](LICENSE)

</div>

---

## Start here

| You have | Go to |
|---|---|
| **A Windows 10/11 PC + an AI coding assistant** *(Antigravity, Claude Code, Codex, Cursor)* | [Online AI-Agent Flow](#option-a-online-ai-agent-flow): clone & paste [`PROMPT.md`](PROMPT.md) — your assistant audits, researches unknown OEM apps/BIOS/drivers, and applies only what you approve. |
| **A Windows 10/11 PC, no AI or no internet** *(e.g. handing a USB stick to a friend)* | [Offline USB-Stick Flow](#option-b-100-offline-usb-stick-flow): copy the folder, double-click [`CleanYourPC.bat`](CleanYourPC.bat), and review items 1-by-1 with built-in `[I]nfo` cards. |
| **Want to preview safely first** | Run `.\tools\cleanyourpc.ps1 -DryRun` or pick `[1]` in `CleanYourPC.bat` — changes **nothing**. |
| **Want to see what it looks like first** | [What it looks like](#what-it-looks-like): real terminal demos of the Offline Info Card, Beginner's Guide, and Audit report. |

[How it works](#how-it-works) · [Quick start](#quick-start) · [What it looks like](#what-it-looks-like) · [Safety guardrails](#safety-guardrails) · [Tested PCs](#tested-pcs) · [Restoring](#restoring-your-pc) · [FAQ](#questions-people-ask) · [Acknowledgments](#acknowledgments--inspiration) · [Disclaimer](#disclaimer--safety-notice)

---

## How it works

Windows 10 and 11 ship with preinstalled Store apps, background telemetry tasks (like `CompatTelRunner.exe`), OEM promo services, and hidden power-plan traps. CleanYourPC inspects **only what is actually installed on your PC** and walks you through it cleanly:

| Step | What happens |
|---|---|
| **1. Audit** | Scans your live PC read-only (Appx apps, services, scheduled tasks, startup entries, OEM AC power settings, HDMI refresh caps, and classic Win32 trialware). |
| **2. Review 1-by-1** | Shows every detected item in plain English (`Safe` first, then `Optional`). Press **`[I]`** on any item for an offline Info Card explaining what it is, whether it affects Wi-Fi/USB/apps, and how to undo it. |
| **3. Back up** | Saves your exact pre-change services, scheduled tasks, startup keys, registry values, and AC power settings to `backups/backup-<timestamp>/` (plus an optional Windows System Restore Point). |
| **4. Apply or Restore** | Applies only what you explicitly selected — double-checking `112` hard-blocked guardrails — and gives you a 1-command rollback via [`tools/restore.ps1`](tools/restore.ps1). |

**No internet required, no `irm | iex` remote pipe, no compiled `.exe`, 112 hard-blocked guardrails, and a 1-command restore if you change your mind.**

---

## Quick start

### Option A: Online AI-Agent Flow
Works with **Antigravity**, **Claude Code**, **Codex**, **Gemini CLI**, or **Cursor** (`AGENTS.md` / `CLAUDE.md` / `GEMINI.md` auto-load when you open the repo):

1. Clone the repo: `git clone https://github.com/Mohsen-Tavakoli/cleanyourpc`
2. Open the folder in your AI assistant (or paste [`PROMPT.md`](PROMPT.md)).
3. The assistant runs a **single-pass** read-only audit (`audit.ps1 -OutFile .\snapshots\before.json -Json`) and reuses that snapshot for matching (`cleanyourpc.ps1 -FromSnapshot .\snapshots\before.json -NonInteractive -IncludeUnknown -Json`) — **zero redundant scans, zero Python required on Windows**. It researches any uncataloged OEM software or outdated BIOS/drivers online, explains your choices, writes your approved plan to `my-pc.plan.txt`, and applies only those targeted items through our guardrailed engine:
   ```powershell
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\cleanyourpc.ps1 -ProfilePath .\my-pc.plan.txt -ApplyProfile -CreateRestorePoint
   ```

### Option B: 100% Offline USB-Stick Flow (Zero Internet, Zero Installs)
Works on stock Windows 10 & 11 PowerShell 5.1 — copy the folder onto a USB drive and double-click **[`CleanYourPC.bat`](CleanYourPC.bat)** (or right-click → **Run as administrator** for Windows Services, System Tasks, and Power/HKLM tweaks):

- **`[1]` Interactive 1-by-1 Preview (Dry-Run)** — safe rehearsal; changes **nothing** (with optional save-plan or direct apply handoff so you don't re-scan twice).
- **`[2]` Interactive 1-by-1 Clean & Tune** — review bloat, telemetry tasks, `Automatic → Manual` services, and `26` universal tweaks 1-by-1 (`[D]isable / [K]eep / [I]nfo / [A]ll Safe / [S]kip / [H]elp / [Q]uit`).
- **`[3]` Deep Discovery Mode** — also inspects uncataloged Store apps & Startup entries on *any* PC brand (still shielding all `112` protected rules).
- **`[4]` Read-Only PC Audit & Health Report** — saves a sanitized offline snapshot (`schema_version: 4`): live CPU & NVIDIA GPU fan/util/P-state telemetry, SSD/NVMe SMART & laptop battery wear (with `powercfg /batteryreport` fallback), offline GPU AV1 hardware-decode advisory, Modern Standby (S0ix) detection, grouped Driver Health table with Surface/OEM guidance, 72h Wi-Fi reset events, Task Manager top RAM/CPU, read-only Security Hygiene anomaly check, USB/NDIS/low-disk traps, Hz mismatch, and Win32 trialware.
- **`[5]` Restore From Backup** — restore latest backup or **all sessions** back to Day 0 (including USB/Wi-Fi & Win11 DoH backups).
- **`[6]` CPU Boost Mode Switcher** — switch AC CPU boost (`Efficient Aggressive` / `Disabled` / `Aggressive`) natively with zero third-party drivers.
- **`[7]` Safe Storage Cleanup** — preview & clear `%TEMP%` + optional official `DISM` cache (never touches personal files).
- **`[8]` USB & Wi-Fi Low-Jitter Tuner** — opt-in, backed-up, Modern Standby (`S0ix`) & Wi-Fi link-quality aware USB power-off, orphaned OEM NDIS filter unbind, dynamic Wi-Fi tuning, live IPv4/IPv6 DNS latency benchmark, and native Windows 11 DNS-over-HTTPS (`-EnableDoH`, reversible via `[5]` Restore).
- **`[9]` Pre-Update Driver Backup & Rollback** — 100% offline `pnputil` OEM `.inf` driver export/reinstall + System Restore Point before updating drivers.
- **`[10]` System Integrity Check & Repair** — safe opt-in `DISM /CheckHealth`, `/ScanHealth`, or `/RestoreHealth` + `sfc /scannow` helper with sanitized logs.
- **`[11]` Compare Before & After Snapshots** — 100% offline, zero-Python before/after metric & inventory diff (with per-user service normalization).
- **`[H]` Beginner's Guide & Plain-English Glossary** — 1-screen offline explainer before you start.

---

## What it looks like

### Press `[I]` on any item for a plain-English Offline Info Card
```text
[1/10] Downloaded Maps Manager (Set to Manual)
  Type     : SERVICE  |  Target: MapsBroker
  Category : Background Service Optimization  |  Tier: SAFE
  What     : Runs automatically at boot for offline Windows Maps even if you never use Maps.
  Impact   : Switched from Automatic to Manual (starts on demand if an app ever needs it). Fully reversible.
  Action? [D]o (Set Manual) / [K]eep (Enter) / [I]nfo / [A]ll Safe / [S]kip cat / [H]elp / [Q]uit: i

  +--- OFFLINE INFO CARD ----------------------------------------------+
  | Item        : Downloaded Maps Manager (Set to Manual)
  | What type?  : Windows Service (Set to Manual): A background Windows component.
  |               Switching it from Automatic to Manual stops it wasting RAM at boot,
  |               while still letting Windows start it on demand if an app asks for it.
  | Guidance    : SAFE (Recommended for most PCs) — low risk, no impact on core Windows,
  |               Wi-Fi, antivirus, or hardware.
  | Good to know: Does NOT affect Google Maps, Apple Maps, or any maps in your web browser.
  |               It only stops the built-in Windows Offline Maps downloader at boot.
  | How to undo : Run Restore From Backup (as Admin) — restores original startup mode (Auto).
  | Technical   : Downloaded Maps Manager [Auto/Stopped]
  +--------------------------------------------------------------------+
```

<details>
<summary><b>Click to see the Offline Beginner's Guide (<code>.\tools\cleanyourpc.ps1 -HelpGuide</code>)</b></summary>

```text
========================================================================
  CleanYourPC v0.8.1 — Offline Beginner's Guide & Plain-English Glossary
========================================================================

WHAT ARE THESE ITEM TYPES?
  APPX (Store App)  : Preinstalled Windows Store apps (like Bing News or Solitaire).
                      Removing one frees clutter; you can reinstall from Microsoft Store.
  SERVICE           : A background program that runs silently with Windows.
                      - 'Disable' turns it off completely (fully reversible).
                      - 'Set to Manual' stops it wasting RAM at startup, while still
                        allowing Windows to start it on demand if an app ever needs it.
  TASK              : A scheduled timer job (like background telemetry scans).
                      Disabling stops it running automatically; never deletes files.
  STARTUP           : An entry that auto-launches a program when you sign in.
                      Removing it only stops auto-start; the program stays installed.
  TWEAK             : An official Windows setting (like turning off Start Menu Bing ads
                      or fixing an OEM power plan). Exact previous values are saved.

WHAT DO THE SAFETY TIERS MEAN?
  [SAFE]            : Recommended for almost everyone (telemetry, ads, promo clutter).
  [OPTIONAL]        : Personal preference — keep it if you use that feature.
                      Tip: Pressing Enter ALWAYS chooses [K]eep (the safest default).
  [PROTECTED]       : Hidden & hard-blocked automatically (Windows core, Store, codecs,
                      antivirus, game controllers, laptop fan/Fn/audio drivers).
```

</details>

---

## Safety guardrails

CleanYourPC enforces **[`catalog/protected.json`](catalog/protected.json)** (`112` hard-blocked rules) twice — once during scanning and again right before applying any change. Even if a profile explicitly lists them, CleanYourPC **refuses** to touch:

- **Core Windows OS, Store, Media Codecs & Utilities:** `Microsoft.WindowsStore`, `WinAppRuntime`, `Winget.Source`, `HEVC`/`HEIF`/`AVC`/`VP9`/`AV1` codecs, Edge WebView, Terminal, Calculator, Notepad, Snipping Tool, Paint, Photos, Camera.
- **Windows Defender & Third-Party Antivirus (Services & Startups):** `WinDefend`, `SecurityHealthService`, `Norton`, `Bitdefender`, `Kaspersky`, `Malwarebytes`, `ESET`, `Avast`, `AVG`.
- **Game Controllers:** `GameInputRedistService`, `GameInputSvc`, and `XboxService` (Microsoft GameInput controller drivers — frequently mistaken for Xbox app bloat!).
- **Multi-Brand Hardware, Fan, Audio, Biometrics & Fn-Key Bridges:** NVIDIA, AMD, Intel DPTF/IPF/Audio (`ipfsvc`, `dptftcs`, `esifsvc`, `IntelAudioService`), Realtek, Conexant SmartAudio (`CxAudMsg`, `SAService`), ASUS SonicMaster & Touchpad (`ICEsoundService`, `ASUS Smart Gesture Launcher`), Dolby, DTS, Windows Hello (`WbioSrvc`), BitLocker (`BDESVC`), Pen (`PenService*`), `AsusSystemControlInterface*`, `LenovoFnAndFunctionKeys`, `LITSSVC`, `DellPowerManager*`, `HPOmenCap`, `HPAudioSwitch`, `HPSEU_Host_Launcher`, `SurfaceService`.
- **Personal Data & Hibernation:** Never deletes local `OneDrive` folders or disables Windows Hibernation.

See **[docs/DOS-AND-DONTS.md](docs/DOS-AND-DONTS.md)** for the full list of hard-won Windows/OEM gotchas.

---

## Tested PCs

Every verified profile under [`examples/`](examples/README.md) improves offline consensus (*"Disabled on X, Kept on Y"*) for everyone else:

| Brand | Model | OS | Measured Result |
|---|---|---|---|
| **HP** | [OMEN 15 (`15-en0010ca`)](examples/hp-omen-15-en0010ca/README.md) | Windows 11 Home | **+5.7 GB** idle RAM freed, **-28** services, **-39** Appx, OEM AC power traps fixed |
| **MSI** | [Z270 Gaming Aegis X3 (`MS-B909`)](examples/msi-aegis-x3-win10/README.md) | Windows 10 Enterprise | **+2.37 GB** idle RAM freed, **+9.16 GB** `C:` freed, **-16** Appx, **35/35** applied (`0` failed) |
| **Microsoft** | [Surface Laptop 3 (Modern Standby S0ix)](examples/microsoft-surface-laptop-3/README.md) | Windows 11 Home | **+1.78 GB** idle RAM freed (`1.80 → 3.58 GB`), **+30.9 GB** `C:` freed, **-35** Appx, Surface/Hello/BitLocker intact |
| **ASUS** | [VivoBook X456UR](examples/asus-x456ur-win10/README.md) | Windows 10 Education | **+1.62 GB** idle RAM freed (`6.33 → 7.95 GB`), **-10** services, **-29** Appx, **-5.0 °C** idle, **59/59** applied (`0` failed) |
| **Dell / Lenovo / Acer / Samsung / Custom** | *Add your PC!* | Win 10 / 11 | Copy [`examples/_template/`](examples/_template/README.md) and open a PR |

---

## Restoring your PC

Every apply run creates a timestamped backup under `backups/backup-YYYYMMDD-HHMMSS/` before modifying anything. To undo everything:

- Double-click **`CleanYourPC.bat`** → **`[5] Restore From Backup`**, or
- Run `.\tools\restore.ps1` in PowerShell (run as Admin if you changed Windows Services, System Tasks, or HKLM/Power tweaks).

See **[docs/RESTORE.md](docs/RESTORE.md)** for full recovery details.

---

## Questions people ask

- **Will this break Windows Update, Wi-Fi, Bluetooth, or my antivirus?**
  No. Windows Update (`wuauserv`), Wi-Fi (`WlanSvc`), Bluetooth (`bthserv`), Defender, and all major third-party antivirus suites are hard-blocked in `catalog/protected.json`.
- **Will my Xbox / PlayStation / USB game controller stop working?**
  No. Unlike many scripts that blindly disable anything named `Xbox*`, CleanYourPC hard-protects `GameInputRedistService`, `GameInputSvc`, and `XboxService`.
- **Why not a one-line `irm ... | iex` command?**
  Piping remote code directly into Admin PowerShell requires internet and blind trust. CleanYourPC is plain, readable PowerShell + Python you can inspect, put on a USB stick, and run 100% offline.
- **Does disabling OneDrive tasks delete my files?**
  Never. CleanYourPC never deletes files inside `C:\Users\<name>\OneDrive`.

---

## Developer & CLI Reference

```powershell
# PowerShell 5.1 (Windows 10 & 11 — zero Python required)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\cleanyourpc.ps1 -HelpGuide
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\audit.ps1 -OutFile .\snapshots\before.json -Json
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\cleanyourpc.ps1 -FromSnapshot .\snapshots\before.json -NonInteractive -IncludeUnknown -Json
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\cleanyourpc.ps1 -ProfilePath .\my-pc.plan.txt -ApplyProfile -CreateRestorePoint
.\tools\run-plan.bat .\my-pc.plan.txt
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\compare.ps1 -Before .\snapshots\before.json -After .\snapshots\after.json -Markdown
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\cpu-boost.ps1 -Mode Status
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\cleanup-storage.ps1 -DryRun
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\usb-wifi-tune.ps1 -DryRun -BenchmarkDns -DnsMode AutoBest -EnableDoH
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\driver-backup.ps1 -Action List
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\system-repair.ps1 -Mode Check -DryRun
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\restore.ps1 -ListBackups
```

Also see **[docs/GPU-UNDERVOLT.md](docs/GPU-UNDERVOLT.md)** (safe MSI Afterburner undervolting guide) and **[docs/USB-AND-WIFI-HEALTH.md](docs/USB-AND-WIFI-HEALTH.md)** (offline USB dropout, Wi-Fi 7/6 interop, mesh ping-pong, DNS benchmark/DoH, YouTube AV1 decode & driver rollback guide).

```bash
# Zero-dependency Python 3 parity (use 'python' on Windows, 'python3' on macOS/Linux)
python tools/cleanyourpc.py validate
python tools/cleanyourpc.py guide
python tools/cleanyourpc.py match snapshots/before.json --include-unknown
python tools/cleanyourpc.py compare snapshots/before.json snapshots/after.json --markdown
python tools/cleanyourpc.py report snapshots/before.json snapshots/after.json --out report.html
python -m unittest discover -s tests -v
```

See **[CONTRIBUTING.md](CONTRIBUTING.md)** and **[CHANGELOG.md](CHANGELOG.md)**.

---

## Acknowledgments & Inspiration

CleanYourPC was directly inspired by Gathin's **CleanYourTV** ([Gathin23/cleanyourtv](https://github.com/Gathin23/cleanyourtv), MIT) — whose offline consensus matcher, hard-blocked safety guardrails, tested device `examples/`, and `PROMPT.md` showed how empowering a safe, transparent, agent-assisted cleaner can be.

We also gratefully draw inspiration from these outstanding MIT-licensed open-source Windows projects:
- **[farag2/Sophia-Script-for-Windows](https://github.com/farag2/Sophia-Script-for-Windows)** & **[Sophia-Community/SophiApp](https://github.com/Sophia-Community/SophiApp)** — Microsoft-supported privacy policies, Explorer QoL tweaks, and Windows telemetry scheduled tasks (`CompatTelRunner`, `Consolidator`, `ProgramDataUpdater`, `UsbCeip`).
- **[ChrisTitusTech/winutil](https://github.com/ChrisTitusTech/winutil)** — `Automatic → Manual` service optimization philosophy, data-driven JSON tweaks, and native Windows System Restore Point checkpoints.
- **[Raphire/Win11Debloat](https://github.com/Raphire/Win11Debloat)** — curated Windows 10/11 consumer & OEM UWP package taxonomy and portable list workflows.

---

## Disclaimer & Safety Notice

CleanYourPC is provided **"AS IS"**, without warranty of any kind, under the [MIT License](LICENSE). Although CleanYourPC includes strict safety guardrails (`catalog/protected.json`), dry-run previews, offline `[I]nfo` explanations, automatic JSON backups, optional Windows System Restore Points, and 1-click rollback (`tools/restore.ps1`), modifying operating system apps, services, scheduled tasks, or registry settings always carries some risk across diverse hardware and future Windows updates.

**You choose every single item that gets changed, and you run this tool at your own discretion and responsibility.** The authors and contributors assume no liability for data loss, broken apps, or system instability. Always review items carefully (and try **Dry-Run** first!) before applying changes.
