# CleanYourPC — Agent Instructions (`AGENTS.md`)

Instructions for AI coding assistants (Antigravity, Claude Code, Codex, Cursor, etc.) working inside this repository — both when **optimizing a user's PC** and when **developing/expanding CleanYourPC**.

## Project Principles
1. **100% Offline-First & Zero Dependencies:**
   - All Windows runtime scripts (`CleanYourPC.bat`, `tools/*.ps1`) MUST work on stock Windows 10 & 11 PowerShell 5.1 with zero internet access and zero external modules.
   - All Python tooling (`tools/cleanyourpc.py`, `tests/*.py`) MUST use Python 3 standard library only (cross-platform parity on Windows, macOS, and Linux).
2. **Brand-Agnostic & Data-Driven:**
   - Never hardcode brand-specific assumptions in `tools/*.ps1` or `tools/cleanyourpc.py`.
   - New vendor bloat belongs in `catalog/oems/<vendor>.json`; universal tweaks belong in `catalog/tweaks.json`; hard-blocked OS/hardware/AV/controller rules belong in `catalog/protected.json`; tested PCs belong in `examples/<brand-model>/`.
3. **Non-Negotiable Safety Guardrails:**
   - Every apply path MUST enforce `catalog/protected.json` and create a timestamped backup under `backups/` before making changes.
   - Never touch third-party antivirus suites, `GameInputRedistService`/`XboxService`, OEM fan/Fn/thermal/audio drivers, local `OneDrive` user files, or Hibernation.
   - When acting as an AI assistant tuning a user's PC, follow `PROMPT.md`: audit read-only first, research unknown items, get explicit user approval, write a `.plan.txt` file, and apply via `.\tools\cleanyourpc.ps1 -ProfilePath <file> -ApplyProfile` (never bypass the engine with raw unbacked commands).

## Required Verification Before Any Commit or PR
Always run both commands and confirm 100% pass:
```bash
python3 tools/cleanyourpc.py validate
python3 -m unittest discover -s tests -v
```

## Privacy & Sanitization Guardrail
Never commit `backups/`, `snapshots/`, `logs/`, `*.plan.txt`, usernames, SIDs, local paths, LAN IPs, MAC addresses, or hardware serial numbers into `examples/` or docs.
