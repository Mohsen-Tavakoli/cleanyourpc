# CleanYourPC — AI Assistant Runbook (`PROMPT.md`)

Paste this prompt into **Antigravity**, **Claude Code**, **Codex**, or another coding assistant with shell access on any **Windows 10 or Windows 11** PC (Dell, Lenovo, ASUS, Acer, HP, MSI, Surface, or custom desktop).

Prefer running completely offline with zero AI? Just double-click **[CleanYourPC.bat](CleanYourPC.bat)**.

---

I want to audit and safely clean/optimize my Windows PC (Windows 10 or 11), step by step, with a full backup and 1-click rollback plan. Work on the real machine, explain every detected item in plain English, and ask me before changing anything optional or hardware-related.

If this repo is not cloned yet, clone it first so `catalog/protected.json`, `catalog/tweaks.json`, `tools/audit.ps1`, `tools/cleanyourpc.ps1`, and `tools/restore.ps1` keep their safety guardrails.

### 1. Read-Only Audit & Discovery (Offline + Online)
- Run `.\tools\audit.ps1 -SaveSnapshot` to capture OS build, hardware model, BIOS version/date, RAM, running services, Appx count, and hidden performance traps (AC PCIe ASPM, locked AC Min CPU %, GameDVR, Bing Start Search, external monitor over HDMI).
- Run `.\tools\cleanyourpc.ps1 -NonInteractive -IncludeUnknown` (or `python tools/cleanyourpc.py match <snapshot.json> --include-unknown --json`) to cross-reference what is actually installed on this PC against `catalog/`, `catalog/tweaks.json`, and `examples/`.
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

### 3. Walk Through Choices & Apply Through the Guardrailed Engine
- Present detected items grouped into:
  1. **Safe Bloat & Safe Universal Tweaks** (telemetry, promo apps, Bing search, GameDVR, detected OEM AC power traps)
  2. **Optional / User Choice** (OneDrive, Phone Link, Outlook/Mail, Xbox Game Pass, OEM hubs, Snappy UI animations)
  3. **Uncataloged Apps / Startup Items** (with your plain-English findings for each)
- Wait for my explicit confirmation of which items to disable/apply.
- Write my approved items to a local plan file (e.g., `my-pc.plan.txt`) and apply it **through CleanYourPC's engine** so automatic backups and double-checked `protected.json` guardrails stay enforced:
  - Preview first: `.\tools\cleanyourpc.ps1 -ProfilePath .\my-pc.plan.txt -ApplyProfile -DryRun`
  - Apply user-scope items (or all items if elevated): `.\tools\cleanyourpc.ps1 -ProfilePath .\my-pc.plan.txt -ApplyProfile`
  - If Administrator privileges are needed for Windows Services, System Tasks, or HKLM/Power tweaks, give me that single copy-pasteable command to run in an Admin Terminal.

### 4. Optional Power, Storage, USB/Wi-Fi & Driver Tuning (Ask First)
- **CPU Boost Mode:** Check current state with `.\tools\cpu-boost.ps1 -Mode Status`. If the user wants cooler/quieter fans on a laptop, offer `EfficientAggressive` or `Disabled` (instant, zero third-party tools, reversible via `-Mode Aggressive`).
- **Safe Storage Cleanup:** Preview recoverable space with `.\tools\cleanup-storage.ps1 -DryRun` before offering `%TEMP%` or Admin `DISM /StartComponentCleanup`.
- **USB Dropouts & Wi-Fi Jitter:** Preview changes with `.\tools\usb-wifi-tune.ps1 -DryRun` (reversible via `.\tools\restore.ps1`) and consult `docs/USB-AND-WIFI-HEALTH.md` for physical USB controller splitting, Wi-Fi 7/6 interop, and mesh/browser checks.
- **Pre-Update Driver Backup:** Before recommending any GPU, Wi-Fi, Bluetooth, or Chipset driver update, advise running `.\tools\driver-backup.ps1 -Action Backup -CreateRestorePoint` (100% offline `pnputil` backup & rollback).
- **GPU Undervolting:** Never auto-edit MSI Afterburner configs. If the user asks about GPU heat/noise, follow `docs/GPU-UNDERVOLT.md` and run read-only `nvidia-smi` telemetry checks to distinguish power throttling from thermal throttling.

### 5. Verify & Optional Community Profile
- After rebooting, re-run `.\tools\audit.ps1 -SaveSnapshot` and run `python3 tools/cleanyourpc.py compare <before.json> <after.json> --markdown` to generate an exact Before vs. After summary.
- If I want to contribute this tested PC to `examples/`, copy `examples/_template/` into `examples/<brand-model>/`, strip **all** personal data (usernames, SIDs, local paths, LAN IPs, MAC addresses, serial numbers), and verify everything passes:
  ```bash
  python3 tools/cleanyourpc.py validate
  python3 -m unittest discover -s tests -v
  ```
