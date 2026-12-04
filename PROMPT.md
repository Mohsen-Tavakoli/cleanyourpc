# CleanYourPC — AI Assistant Runbook (`PROMPT.md`)

Paste this prompt into **Antigravity**, **Claude Code**, **Codex**, **Gemini CLI**, or **Cursor** with shell access on any **Windows 10 or Windows 11** PC (Dell, Lenovo, ASUS, Acer, HP, MSI, Microsoft Surface, or custom desktop).

Prefer running completely offline with zero AI? Double-click **[CleanYourPC.bat](CleanYourPC.bat)**.

---

I want to audit and safely clean/optimize my Windows PC (Windows 10 or 11), step by step, with a full backup and 1-click rollback plan. Work on the real machine, explain every detected item in plain English, and ask me before changing anything optional or hardware-related.

If this repo is not cloned yet, clone it first so `catalog/protected.json`, `catalog/tweaks.json`, `tools/audit.ps1`, `tools/cleanyourpc.ps1`, and `tools/restore.ps1` keep their safety guardrails.

> **Windows Shell Note:** Always invoke PowerShell scripts with `powershell.exe -NoProfile -ExecutionPolicy Bypass -File ...` so fresh Windows PCs with default `Restricted` ExecutionPolicy work on the first try. **Zero Python is required on Windows** (avoid calling `python3` on stock Windows, where it opens the Microsoft Store stub) — both `audit.ps1` and `cleanyourpc.ps1` emit structured JSON natively via `-Json`.

### 1. Single-Pass Read-Only Audit & Discovery (No Redundant Re-Scans!)
- **Step 1a — Capture one read-only snapshot** (prints a concise ~60-line summary while saving the complete sanitized JSON to disk — hardware, Modern Standby S0ix status, SSD SMART & laptop battery wear, offline GPU AV1 hardware-decode advisory, driver age, 72h Wi-Fi reset events, Task Manager top RAM/CPU, read-only Security Hygiene anomalies, and performance traps; add `-Json` only if you want the full JSON streamed to stdout):
  ```powershell
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\audit.ps1 -OutFile .\snapshots\before.json
  ```
  *(Note: if `storage_health.requires_admin` or `battery_health.requires_admin` is `true` on a non-Admin run, tell the user SMART wear % / battery mWh requires running elevated rather than reporting those sensors as absent.)*
- **Step 1b — Match against `catalog/` & `tweaks.json` by reusing that snapshot** (instant, zero OS re-scan, machine-readable JSON):
  ```powershell
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\cleanyourpc.ps1 -FromSnapshot .\snapshots\before.json -NonInteractive -IncludeUnknown -Json
  ```
  Each returned item already includes its exact `plan_line` (e.g., `appx:Microsoft.BingNews`, `service:MapsBroker`, `tweak:disable-bing-start-search`).
- **When you have internet access (Online Agentic Superpowers):**
  - Research any **uncataloged** OEM apps, services, or startup entries surfaced by `-IncludeUnknown` so you can tell me with confidence whether each one is bloat or load-bearing hardware software.
  - Check whether my motherboard/laptop **BIOS** or **AMD/Intel/NVIDIA drivers** are severely outdated (e.g., 2+ years behind) and share official vendor links only.
  - If `audit.ps1` flagged an external monitor over HDMI, look up its model code to check if it supports a higher refresh rate (e.g., 120–240 Hz / G-Sync / FreeSync) over DisplayPort 1.4 / Mini-DP / USB-C DP.

### 2. Respect Non-Negotiable Guardrails (`catalog/protected.json`)
- **NEVER** disable or remove:
  - Core Windows OS, Microsoft Store, codecs, Windows Terminal, Calculator, Notepad, Snipping Tool, Photos, Paint.
  - Windows Defender or any third-party antivirus (`Norton`, `Bitdefender`, `Kaspersky`, `Malwarebytes`, `ESET`, `Avast`, `AVG`).
  - Controller drivers: `GameInputRedistService`, `GameInputSvc`, and `XboxService` (Microsoft GameInput support — NOT Xbox app bloat!).
  - Multi-vendor hardware/fan/thermal/audio/Fn bridges (`AsusSystemControlInterface*`, `LenovoFnAndFunctionKeys`, `LITSSVC`, `DellPowerManager*`, `HPOmenCap`, `HPAudioSwitch`, `HPSystemEventUtility`, `SurfaceService`, `ipfsvc`, `dptftcs`, `RtkAudioUniversalService`, `DolbyDAXAPI`, `DtsApo4Service`, `NVDisplay.ContainerLocalSystem`, `AMD External Events Utility`).
  - User data folders (never delete `C:\Users\<user>\OneDrive` files) or Windows Hibernation.
- **Read-Only Security Hygiene:** If `security_hygiene.alert_count > 0`, report findings clearly to the user — never auto-kill processes and remind the user it does not replace dedicated antivirus.

### 3. Walk Through Choices & Apply Through the Guardrailed Engine
- Present detected items grouped into:
  1. **Safe Bloat & Safe Universal Tweaks** (telemetry, promo apps, Bing search, Edge Startup Boost, GameDVR, Sticky Keys popup, detected OEM AC power traps)
  2. **Optional / User Choice** (OneDrive, Phone Link, Outlook/Mail, Xbox Game Pass, OEM hubs, Snappy UI, Win11 Recall / Classic Right-Click / Fast Startup / Mouse Acceleration)
  3. **Uncataloged Apps / Startup Items** (with your plain-English findings for each)
- Wait for my explicit confirmation of which items to disable/apply.
- Write my approved `plan_line` entries to a local plan file (`my-pc.plan.txt`) using this exact format (one target per line; `#` comments are ignored; spaces in service/task names are supported):
  ```text
  # Approved CleanYourPC plan (generated from audit snapshot)
  appx:Microsoft.BingNews
  service:MapsBroker
  task:Microsoft Compatibility Appraiser
  startup:OneDrive
  tweak:disable-bing-start-search
  tweak:disable-edge-background-boost
  ```
- Apply **through CleanYourPC's engine** (uses fast targeted lookups for only the items in the plan — no redundant full-PC re-scan, automatic JSON backup, double-checked `protected.json`):
  ```powershell
  # Preview first (zero changes):
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\cleanyourpc.ps1 -ProfilePath .\my-pc.plan.txt -ApplyProfile -DryRun

  # Apply (if Administrator privileges are needed for Services, System Tasks, or HKLM/Power tweaks, give me this single command for an Admin Terminal):
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\cleanyourpc.ps1 -ProfilePath .\my-pc.plan.txt -ApplyProfile -CreateRestorePoint
  ```

### 4. Optional Power, Storage, USB/Wi-Fi/DoH, Integrity & Driver Tuning (Ask First)
- **CPU Boost Mode:** `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\cpu-boost.ps1 -Mode Status` (offer `EfficientAggressive` or `Disabled` for cooler/quieter laptop fans).
- **Safe Storage Cleanup:** `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\cleanup-storage.ps1 -DryRun` before offering `%TEMP%` or Admin `DISM /StartComponentCleanup`.
- **USB Dropouts, Wi-Fi Jitter, DNS Benchmark & Native Win11 DoH:** Preview with `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\usb-wifi-tune.ps1 -DryRun -BenchmarkDns` (reversible via `tools\restore.ps1`; supports `-DnsMode AutoBest -EnableDoH` on Windows 11). See `docs/USB-AND-WIFI-HEALTH.md`.
- **Pre-Update Driver Backup:** Before recommending GPU/Wi-Fi/BT/Chipset updates, advise `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\driver-backup.ps1 -Action Backup -CreateRestorePoint`.
- **Safe Windows Integrity Check/Repair (DISM + SFC):** Preview with `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\system-repair.ps1 -Mode Check -DryRun` (or `-Mode Repair` in Admin PowerShell if component corruption is suspected).
- **GPU Undervolting:** Never auto-edit MSI Afterburner configs. Follow `docs/GPU-UNDERVOLT.md` and use read-only `nvidia-smi`.

### 5. Verify & Optional Offline HTML Scorecard / Community Profile
- After rebooting, capture an after snapshot:
  ```powershell
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\audit.ps1 -OutFile .\snapshots\after.json
  ```
- If Python 3 is installed, generate a Before vs. After Markdown summary and offline HTML scorecard:
  ```powershell
  python .\tools\cleanyourpc.py compare .\snapshots\before.json .\snapshots\after.json --markdown
  python .\tools\cleanyourpc.py report .\snapshots\before.json .\snapshots\after.json --out .\snapshots\scorecard.html
  ```
- If I want to contribute this tested PC to `examples/`, copy `examples/_template/` into `examples/<brand-model>/`, strip **all** personal data (usernames, SIDs, local paths, LAN IPs, MAC addresses, serial numbers), and verify everything passes:
  ```powershell
  python .\tools\cleanyourpc.py validate
  python -m unittest discover -s .\tests -v
  ```
