# Tested PC Profiles (`examples/`)

Every folder here is a real Windows 10 or Windows 11 PC tested with CleanYourPC. When you run CleanYourPC offline, it reads every `debloat.txt` in this directory to show real-world consensus (*"Disabled on X, Kept on Y"*) right in the interactive prompt.

| Brand | Model | OS | Notes |
|---|---|---|---|
| **HP** | [OMEN 15 (`15-en0010ca`)](hp-omen-15-en0010ca/README.md) | Windows 11 Home | +5.7 GB idle RAM freed, -28 services, OEM AC ASPM/Min CPU traps fixed |
| **Dell / Lenovo / ASUS / Acer / MSI / Custom** | *Your PC here!* | Win 10 / 11 | Copy [`_template/`](_template/README.md) to contribute your tested PC |

## Adding a New Machine (Takes ~2 Minutes)

1. Run `.\tools\audit.ps1 -SaveSnapshot` before cleaning.
2. Run `.\tools\cleanyourpc.ps1 -IncludeUnknown -ExportProfile .\examples\<brand-model>\debloat.txt` to clean interactively and auto-export your sanitized `debloat.txt`.
3. Copy [`_template/README.md`](_template/README.md) into `examples/<brand-model>/README.md` and record your before/after RAM, services, and any hardware guardrails you kept.
4. Validate cleanly offline:

```bash
python3 tools/cleanyourpc.py validate
```
