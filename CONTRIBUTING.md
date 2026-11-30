# Contributing to CleanYourPC

Contributions of **new OEM catalog entries** and **verified PC profiles** are welcome!

## 1. Adding a Tested PC Profile (`examples/<vendor-model>/`)

1. Run `.\tools\audit.ps1 -SaveSnapshot` before and after cleaning your PC.
2. Create `examples/<vendor-model>/README.md` (hardware specs, before/after RAM & service counts, any OEM traps you discovered).
3. Create `examples/<vendor-model>/debloat.txt` listing disabled targets (`appx:...`, `service:...`, `task:...`, `startup:...`) and commented-out hardware-critical targets (`# service:... # KEPT: reason`).
4. **Privacy check:** Never include usernames, SIDs, local paths, LAN IPs, MAC addresses, or serial numbers.
5. Run the validator and test suite before opening a PR:

```bash
python3 tools/cleanyourpc.py validate
python3 -m unittest discover -s tests -v
```

## 2. Adding Catalog Entries (`catalog/`)

- Add entries to `catalog/microsoft.json` or the matching vendor file in `catalog/oems/`.
- Use `"tier": "safe"` only for clear telemetry, promo shortcuts, or retired apps with zero side effects.
- Use `"tier": "optional"` for anything a user might legitimately rely on (e.g., Phone Link, OneDrive, Game Pass, printer apps, battery-limit hubs).
- Never add entries that collide with `catalog/protected.json` (`validate` enforces this automatically).
