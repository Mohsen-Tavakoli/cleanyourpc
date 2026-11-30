# CleanYourPC

**100% offline, interactive 1-by-1 Windows 10 & 11 cleaner and tuner — works on any PC brand (Dell, Lenovo, ASUS, Acer, HP, MSI, Surface, or custom desktops) with hard-blocked safety guardrails and 1-click rollback.**

Hand it to a friend on a USB stick: no internet connection, no `irm | iex` remote code execution, no opaque `.exe` binaries, and no blind batch deletions.

## Why CleanYourPC?

| Feature | CleanYourPC | Typical Online Debloaters |
|---|---|---|
| **Works 100% offline (USB-stick ready)** | Yes — built-in PowerShell 5.1, zero downloads | Usually requires `irm ... \| iex` or Store access |
| **Brand-agnostic & organic discovery** | Scans *this* PC against modular OEM catalogs **plus** optional Deep Discovery for uncataloged apps/startup items | Fixed lists that miss new OEM preloads or show irrelevant items |
| **Interactive 1-by-1 walkthrough** | Plain-English explanation, impact, and community profile counts per item (`[D]isable / [K]eep`) | Mostly presets or dense checkbox grids |
| **Hard-blocked safety guardrails** | Physically refuses to touch OS core, AV, GameInput controllers, or OEM fan/audio/Fn drivers | Easy to accidentally break gamepads or laptop hotkeys |
| **Universal Windows 10/11 tweaks** | Data-driven privacy, UI, GameDVR, and conditional AC power-trap fixes (`catalog/tweaks.json`) | Hardcoded scripts with partial undo |
| **Automatic backup + 1-click rollback** | Saves exact pre-change services, tasks, startup keys, registry values, and power settings | Often missing or incomplete |
| **AI-agent ready (`PROMPT.md`)** | Works standalone offline **or** guided by an AI coding assistant | Standalone only |

---

## Quick Start (For Friends — Zero Internet Needed)

1. Download or copy the `cleanyourpc` folder onto a USB drive or your PC.
2. Double-click **[CleanYourPC.bat](CleanYourPC.bat)** (or right-click → **Run as administrator** if you also want to disable Windows Services, System Tasks, or HKLM/Power tweaks).
3. Choose an option:
   - **`[1]` Interactive 1-by-1 Preview (Dry-Run)** — safe rehearsal; changes **nothing**.
   - **`[2]` Interactive 1-by-1 Clean & Tune** — review detected bloat & universal tweaks 1-by-1, confirm summary, auto-backup, apply.
   - **`[3]` Deep Discovery Mode** — also surfaces uncataloged Store apps and Startup items on *any* PC brand (still shielding protected OS/AV/hardware items).
   - **`[4]` Read-Only PC Audit & Hidden Traps Report** — inspects your PC and saves a sanitized offline snapshot.
   - **`[5]` Restore From Backup** — 1-click full rollback.

### Command-Line Usage (PowerShell 5.1 & Python 3)

```powershell
# Preview detected bloat & tweaks without changing anything
.\tools\cleanyourpc.ps1 -DryRun

# Deep Discovery: also review uncataloged apps/startup items & export a reusable debloat.txt
.\tools\cleanyourpc.ps1 -IncludeUnknown -ExportProfile .\my-pc.txt

# Non-interactive read-only preview of what CleanYourPC sees on this PC
.\tools\cleanyourpc.ps1 -NonInteractive

# Run read-only hardware/power/display traps audit + save sanitized snapshot
.\tools\audit.ps1 -SaveSnapshot

# Roll back the latest backup (services, tasks, startup, registry, power plan, Store apps)
.\tools\restore.ps1
```

**Zero-dependency Python 3 CLI (Windows / macOS / Linux):**

```bash
# Validate all catalog JSONs, tweaks.json, guardrails, and example profiles
python3 tools/cleanyourpc.py validate

# Match a saved PC audit snapshot completely offline (add --include-unknown for Deep Discovery)
python3 tools/cleanyourpc.py match snapshots/snapshot-YYYYMMDD-HHMMSS.json

# Build a custom debloat.txt interactively from a friend's snapshot offline
python3 tools/cleanyourpc.py interactive snapshots/snapshot-YYYYMMDD-HHMMSS.json --out my-plan.txt
```

---

## Expandable Modular Architecture

```text
cleanyourpc/
├── CleanYourPC.bat            # Double-click offline launcher (Win 10 & 11)
├── catalog/
│   ├── protected.json         # Hard-blocked NEVER-disable guardrails (OS, AV, GameInput, multi-OEM drivers)
│   ├── microsoft.json         # Universal Windows 10 & 11 consumer apps, telemetry, tasks
│   ├── tweaks.json            # Data-driven privacy, gaming, UI & conditional AC power tweaks
│   └── oems/                  # Drop-in vendor files: dell, lenovo, asus, acer, hp, msi, thirdparty
├── examples/                  # Real community-tested PC profiles + _template/ starter
├── tools/                     # Zero-dependency PowerShell 5.1 + Python 3 parity engines
├── docs/                      # DOS-AND-DONTS.md & RESTORE.md
└── tests/                     # Automated unit tests for schema, matcher & safety guardrails
```

Adding support for a new PC brand or model requires **zero code changes** — just drop a JSON file under `catalog/oems/` or a verified profile under `examples/<brand-model>/` and run `python3 tools/cleanyourpc.py validate`.

---

## Safety Promise

CleanYourPC enforces **`catalog/protected.json`** twice — during scanning and again right before applying any change. Even if a profile requests them, CleanYourPC **refuses** to touch:

- **Core Windows OS, Store, Media Codecs & Built-in Utilities** (`Microsoft.WindowsStore`, Terminal, Calculator, Notepad, Snipping Tool, Photos, Paint, codecs)
- **Windows Defender & Third-Party Antivirus Suites** (`WinDefend`, `Norton`, `Bitdefender`, `Kaspersky`, `Malwarebytes`, `ESET`, `Avast`, `AVG`)
- **Controller Drivers** (`GameInputRedistService`, `GameInputSvc`, `XboxService` — frequently misidentified as Xbox app bloat!)
- **Multi-Vendor Hardware, Fan, Audio & Hotkey Drivers** (NVIDIA, AMD, Intel DPTF/IPF, Realtek, Dolby, DTS, `AsusSystemControlInterface`, `LenovoFnAndFunctionKeys`, `LITSSVC`, `DellPowerManager`, `HPOmenCap`, `HPAudioSwitch`, `SurfaceService`)
- **Personal Files & Hibernation** (never deletes local `OneDrive` folders or disables Hibernation)

See [docs/DOS-AND-DONTS.md](docs/DOS-AND-DONTS.md), [docs/RESTORE.md](docs/RESTORE.md), [examples/README.md](examples/README.md), and [CONTRIBUTING.md](CONTRIBUTING.md).

---

## License

MIT — see [LICENSE](LICENSE).
