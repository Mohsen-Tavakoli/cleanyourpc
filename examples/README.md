# Tested PC Profiles (`examples/`)

Every folder here is a real Windows 10 or Windows 11 PC tested with CleanYourPC. When you run CleanYourPC offline, it reads every `debloat.txt` in this directory to show real-world consensus (*"Disabled on X, Kept on Y"*) right in the interactive prompt.

| Brand | Model | OS | Notes |
|---|---|---|---|
| **HP** | [OMEN 15 (`15-en0010ca`)](hp-omen-15-en0010ca/README.md) | Windows 11 Home | +5.7 GB idle RAM freed, -28 services, OEM AC ASPM/Min CPU traps fixed |
| **MSI** | [Z270 Gaming Aegis X3 (`MS-B909`)](msi-aegis-x3-win10/README.md) | Windows 10 Enterprise | +2.37 GB idle RAM freed, +9.16 GB C: freed, -16 apps, 35/35 applied (0 failed) |
| **Microsoft** | [Surface Laptop 3 (Modern Standby S0ix)](microsoft-surface-laptop-3/README.md) | Windows 11 Home | +1.78 GB idle RAM freed (1.80 -> 3.58 GB), +30.9 GB C: freed, -35 apps, Surface/Hello/BitLocker intact |
| **ASUS** | [VivoBook X456UR](asus-x456ur-win10/README.md) | Windows 10 Education | +1.62 GB idle RAM freed (6.33 -> 7.95 GB), -10 services, -29 apps, -5.0 °C idle, 59/59 applied (0 failed) |
| **Dell / Lenovo / Acer / Samsung / Custom** | *Your PC here!* | Win 10 / 11 | Copy [`_template/`](_template/README.md) to contribute your tested PC |

## Adding a New Machine (Takes ~2 Minutes)

1. Run `.\tools\audit.ps1 -SaveSnapshot` before cleaning.
2. Run `.\tools\cleanyourpc.ps1 -IncludeUnknown -ExportProfile .\examples\<brand-model>\debloat.txt` to clean interactively and auto-export your sanitized `debloat.txt`.
3. Copy [`_template/README.md`](_template/README.md) into `examples/<brand-model>/README.md` and record your before/after RAM, services, and any hardware guardrails you kept.
4. Validate cleanly offline:

```bash
python3 tools/cleanyourpc.py validate
```
