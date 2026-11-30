# CleanYourPC

**Reversible, guardrail-enforced Windows 10 & 11 cleaner and tuner — works both as an AI-agentic workflow (online) and a 100% offline USB-stick interactive tool, across any PC brand (Dell, Lenovo, ASUS, Acer, HP, MSI, Samsung, Surface, or custom desktops).**

Inspired by Gathin's [CleanYourTV](https://github.com/Gathin23/cleanyourtv), CleanYourPC brings the same **audit-first, explain-everything, never-brick-hardware, 1-click-rollback** philosophy to Windows PCs — unlocking idle RAM, cutting background CPU/disk spikes, and surfacing hidden OEM traps without ever nuking someone's computer.

---

## Two Ways to Use CleanYourPC

### 1. Online AI-Agent Flow (Antigravity, Claude Code, Codex, Cursor)
Clone the repo and open it with your AI coding assistant (or paste **[PROMPT.md](PROMPT.md)** directly — **[AGENTS.md](AGENTS.md)** auto-loads in supported tools):
- Audits your PC read-only (`.\tools\audit.ps1 -SaveSnapshot`) and runs Deep Discovery (`-IncludeUnknown`).
- Uses internet access to research any **uncataloged** OEM apps/services on your exact PC, check whether your BIOS/drivers are years out of date, and verify external monitor refresh-rate caps.
- Explains every Safe & Optional choice in plain English, writes your approved plan to `my-pc.plan.txt`, and executes through our guardrailed engine (`.\tools\cleanyourpc.ps1 -ProfilePath .\my-pc.plan.txt -ApplyProfile`) — with automatic backup + `protected.json` safety checks!

### 2. 100% Offline USB-Stick Flow (Zero Internet, Zero AI Needed)
Copy the `cleanyourpc` folder onto a USB drive and double-click **[CleanYourPC.bat](CleanYourPC.bat)** (or right-click → **Run as administrator** for Windows Services, System Tasks, and Power/HKLM tweaks):
- **`[1]` Interactive 1-by-1 Preview (Dry-Run)** — safe rehearsal; changes **nothing**.
- **`[2]` Interactive 1-by-1 Clean & Tune** — review detected bloat, telemetry tasks, `Automatic → Manual` service optimizations, and universal Windows tweaks 1-by-1 (`[D]isable / [K]eep / [A]ll Safe / [S]kip / [Q]uit`) → automatic JSON backup + optional Windows System Restore Point → apply.
- **`[3]` Deep Discovery Mode** — also inspects uncataloged Store apps and Startup entries on *any* PC brand (still shielding all `90` hard-protected OS/AV/hardware rules).
- **`[4]` Read-Only PC Audit & Hidden Traps Report** — checks OEM AC PCIe ASPM, locked AC Min CPU %, GameDVR, Bing Search, HDMI refresh caps, and classic Win32 trialware.
- **`[5]` Restore From Backup** — 1-click full rollback via **[restore.ps1](tools/restore.ps1)**.

---

## Why CleanYourPC?

| Feature | CleanYourPC | Typical Online Debloaters |
|---|---|---|
| **Online AI-agentic *and* 100% offline USB-ready** | Yes — `PROMPT.md`/`AGENTS.md` + offline `CleanYourPC.bat` | Usually one or the other (or `irm \| iex` only) |
| **Brand-agnostic + Deep Discovery** | Modular OEM catalogs (`catalog/oems/`) + `-IncludeUnknown` | Static lists that miss new OEM preloads |
| **Every change user-selected & reversible** | 1-by-1 opt-in, auto JSON backup, optional System Restore Point, 1-click `restore.ps1` | Batch presets with partial undo |
| **Hard-blocked safety guardrails (`90` rules)** | Physically refuses to touch OS core, AV, GameInput controllers, or multi-OEM fan/Fn/audio drivers | Easy to break gamepads or laptop hotkeys |
| **Hidden OEM traps & Win32 trialware audit** | Flags AC PCIe ASPM, locked AC Min CPU, HDMI caps, and classic `.exe`/`.msi` trialware | Rarely checked |

---

## Command-Line & Developer Reference

```powershell
# Preview everything CleanYourPC detects on this PC (read-only)
.\tools\cleanyourpc.ps1 -NonInteractive

# Interactive dry-run + export your choices as a reusable debloat.txt
.\tools\cleanyourpc.ps1 -DryRun -IncludeUnknown -ExportProfile .\my-pc.plan.txt

# Apply a user-approved plan non-interactively (with auto-backup + optional Restore Point)
.\tools\cleanyourpc.ps1 -ProfilePath .\my-pc.plan.txt -ApplyProfile -CreateRestorePoint

# Read-only hardware, traps & Win32 trialware audit + sanitized snapshot
.\tools\audit.ps1 -SaveSnapshot

# 1-click full rollback (services, tasks, startup, registry, AC power, Store apps)
.\tools\restore.ps1
```

**Zero-dependency Python 3 CLI & Regression Test Suite (Windows / macOS / Linux):**

```bash
# Validate all catalogs, tweaks, guardrails, and example profiles
python3 tools/cleanyourpc.py validate

# Match a saved PC snapshot offline (--include-unknown for Deep Discovery, --json for agents)
python3 tools/cleanyourpc.py match snapshots/snapshot-YYYYMMDD-HHMMSS.json --include-unknown

# Run the full automated unit & PowerShell guardrail test suite
python3 -m unittest discover -s tests -v
```

---

## Expandable Modular Architecture

```text
cleanyourpc/
├── CleanYourPC.bat            # Double-click offline launcher (Win 10 & 11)
├── PROMPT.md                  # AI-agent runbook (online + offline)
├── AGENTS.md                  # Auto-loaded agent rules (+ CLAUDE.md / GEMINI.md pointers)
├── CHANGELOG.md               # Versioned release history
├── catalog/
│   ├── protected.json         # 90 hard-blocked NEVER-disable guardrails (OS, AV, GameInput, multi-OEM drivers)
│   ├── microsoft.json         # Win 10/11 consumer apps, telemetry tasks (CompatTelRunner, CEIP), manual services
│   ├── tweaks.json            # 15 universal reversible privacy, gaming, Explorer QoL & AC power tweaks
│   └── oems/                  # Drop-in vendor files: acer, asus, dell, hp, lenovo, msi, samsung, thirdparty
├── examples/                  # Community-tested PC profiles + _template/ starter
├── tools/                     # Zero-dependency PowerShell 5.1 + Python 3 parity engines
├── docs/                      # DOS-AND-DONTS.md & RESTORE.md
└── tests/                     # Automated cross-platform Python & Windows PowerShell regression tests
```

See [examples/README.md](examples/README.md), [docs/DOS-AND-DONTS.md](docs/DOS-AND-DONTS.md), [docs/RESTORE.md](docs/RESTORE.md), and [CONTRIBUTING.md](CONTRIBUTING.md).

---

## Acknowledgments & Inspiration

CleanYourPC was directly inspired by **[Gathin23/cleanyourtv](https://github.com/Gathin23/cleanyourtv)** (MIT) — whose offline consensus matcher, hard-blocked safety rails, tested device `examples/`, and `PROMPT.md` showed how liberating a safe, transparent, agent-assisted cleaner can be.

We also gratefully draw inspiration from these outstanding MIT-licensed open-source Windows projects:
- **[farag2/Sophia-Script-for-Windows](https://github.com/farag2/Sophia-Script-for-Windows)** & **[Sophia-Community/SophiApp](https://github.com/Sophia-Community/SophiApp)** — Microsoft-supported privacy policies, Explorer QoL tweaks, and telemetry scheduled task identification (`CompatTelRunner`, `Consolidator`, `ProgramDataUpdater`, `UsbCeip`).
- **[ChrisTitusTech/winutil](https://github.com/ChrisTitusTech/winutil)** — `Automatic → Manual` service optimization philosophy, data-driven JSON tweaks, and native Windows System Restore Point checkpoints.
- **[Raphire/Win11Debloat](https://github.com/Raphire/Win11Debloat)** — curated Windows 10/11 consumer & OEM UWP package taxonomy and portable list workflows.

---

## Disclaimer & Safety Notice

CleanYourPC is provided **"AS IS"**, without warranty of any kind, under the [MIT License](LICENSE). Although CleanYourPC includes strict safety guardrails (`catalog/protected.json`), dry-run previews, automatic JSON backups, optional Windows System Restore Points, and 1-click rollback (`tools/restore.ps1`), modifying operating system apps, services, scheduled tasks, or registry settings always carries some risk — especially across diverse OEM hardware and future Windows updates.

**You choose every single item that gets changed, and you run this tool at your own discretion and responsibility.** The authors and contributors assume no liability for data loss, broken apps, or system instability. Always review items carefully (and try **Dry-Run** first!) before applying changes.
