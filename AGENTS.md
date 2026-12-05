# CleanYourPC — Agent Instructions (`AGENTS.md`)

Instructions for AI coding assistants (Antigravity, Claude Code, Codex, Gemini CLI, Cursor, etc.) working inside this repository — both when **optimizing a user's PC** and when **developing/expanding CleanYourPC**.

## Project Principles
1. **100% Offline-First & Zero Dependencies:**
   - All Windows runtime scripts (`CleanYourPC.bat`, `tools/*.ps1`, `tools/lib/*.ps1`) MUST work on stock Windows 10 & 11 PowerShell 5.1 with zero internet access, zero Python required, and zero external modules.
   - All Python tooling (`tools/cleanyourpc.py`, `tools/cyp_core/*.py`, `tests/*.py`) MUST use Python 3 standard library only (cross-platform parity on Windows, macOS, and Linux).
2. **Brand-Agnostic, Modern-Standby Aware & Data-Driven:**
   - Never hardcode brand-specific assumptions in `tools/*.ps1` or `tools/cyp_core/*.py`.
   - Respect Modern Standby (S0ix) ultrabooks (e.g., Microsoft Surface) — never warn on unavailable classic-S3 gaming-laptop power traps.
   - New vendor bloat belongs in `catalog/oems/<vendor>.json`; universal tweaks belong in `catalog/tweaks.json`; hard-blocked OS/hardware/AV/controller rules belong in `catalog/protected.json`; tested PCs belong in `examples/<brand-model>/`.
3. **Zero Redundant Scans & Machine-Readable Agent DX:**
   - Always invoke PowerShell scripts with `powershell.exe -NoProfile -ExecutionPolicy Bypass -File ...` so fresh PCs with default `Restricted` ExecutionPolicy succeed on step 1.
   - Use the single-pass flow: capture one Admin snapshot (`audit.ps1 -OutFile .\snapshots\before.json`, check `degraded: false`), match against it without rescanning (`cleanyourpc.ps1 -FromSnapshot .\snapshots\before.json -NonInteractive -IncludeUnknown -Json`), write approved `plan_line` targets (`appx:`, `service:`, `task:`, `startup:`, `tweak:`) into a `.plan.txt` file, apply via `-ProfilePath <file> -ApplyProfile` (targeted lookup with explicit per-line `[OK]`/`[SKIP]`/`[WARN]`/`[BLOCKED]` summary), and compare via zero-Python `tools/compare.ps1`.
   - Snapshot schema note: `appx` is a `list[str]` of package names (e.g., `["Microsoft.BingNews"]`), while `services`, `tasks`, `startup`, and `drivers` are lists of structured objects.
   - Never use global `$ErrorActionPreference = 'SilentlyContinue'` in audit scripts; use scoped `try/catch` blocks and explicit `warnings` / `degraded` / `requires_admin` fields.
4. **Non-Negotiable Safety Guardrails:**
   - Every apply path MUST enforce `catalog/protected.json` and create a timestamped backup under `backups/` before making changes.
   - Never touch third-party antivirus suites, `GameInputRedistService`/`XboxService`, OEM fan/Fn/thermal/audio drivers, local `OneDrive` user files, or Windows Hibernation.
   - Read-only Security Hygiene checks (`audit.ps1`) MUST never auto-kill processes and MUST state clearly that they do not replace dedicated antivirus.

## Plan File Format (`.plan.txt` / `debloat.txt`)
One target per line (comments start with `#`; spaces in service/task names are supported):
```text
appx:Microsoft.BingNews
service:MapsBroker
task:Microsoft Compatibility Appraiser
startup:OneDrive
tweak:disable-bing-start-search
```

## Required Verification Before Any Commit or PR
Always run both commands (use `python` on Windows, `python3` on macOS/Linux) and confirm 100% pass:
```bash
python tools/cleanyourpc.py validate
python -m unittest discover -s tests -v
```

## Privacy & Sanitization Guardrail
Never commit `backups/`, `snapshots/`, `logs/`, `*plan*.txt`, `run-*.bat`, `*.html` reports, usernames, SIDs, local paths, LAN IPs, MAC addresses, or hardware serial numbers into `examples/` or docs.
