# MSI Z270 Gaming Aegis X3 (`MS-B909`) — Windows 10 Enterprise

Tested on an **MSI Z270 Gaming Aegis X3 (`MS-B909`)** desktop (Intel Core i7-7700K, NVIDIA GeForce GTX 1080 8 GB, 16 GB RAM, Windows 10 Enterprise Build `19045`).

All **35/35** selected items applied cleanly (`0` failed) using CleanYourPC's 100% offline workflow.

## Measured Before vs. After

| Metric | Before | After | Delta |
|---|---:|---:|---|
| **Idle Free RAM** | `10.75 GB` | `13.12 GB` | **+2.37 GB** |
| **Running Services** | `120` | `116` | **-4 services** |
| **Non-Framework Appx** | `42` | `26` | **-16 apps** |
| **C: Drive Free Space** | `13.59 GB` | `22.75 GB` | **+9.16 GB** (with `%TEMP%` + DISM) |

## Hardware-Specific Guardrails (Kept Intact)

- **`QcomWlanSrv` & `AtherosSvc`** — Qualcomm/Atheros Wi-Fi driver services for the Killer 1435 wireless card (hard-protected in `catalog/protected.json`).
- **`AdskLicensingService` & `FlexNet Licensing Service*`** — CAD/engineering license managers (hard-protected so installed productivity suites never break).
- **`Microsoft.LanguageExperiencePack*`** — Windows display language packs.
- **`RTHDVCPL`** — Realtek HD Audio Manager tray launcher.

## Hidden Performance Traps Found on This Model

1. **AC Minimum Processor State Locked at `100%`:** Lowered to `5%` (`tweak:fix-ac-min-cpu`), reducing idle heat and fan noise with zero loss in peak boost.
2. **144 Hz Monitor Running at `60 Hz`:** Audit flagged the GTX 1080 display running at `60 Hz` instead of its `143/144 Hz` max.
3. **NVIDIA GTX 1080 (Pascal) Driver & HAGS Guidance:** Outdated 2023 GPU driver flagged; Pascal (GTX 10-series) users should target the final **R580** branch and leave **HAGS Off**.
4. **Low `C:` Free Space (`13.59 GB` free):** Cleared `+9.16 GB` via `[7] Safe Storage Cleanup` (`%TEMP%` + official DISM component cleanup).
5. **Killer Prioritization Engine & xTend Running 24/7:** Flagged `Killer Network Service`, `xTendUtilityService`, and `xTendSoftAPService` for optional review (disable Prioritization Engine / Auto Bandwidth / xTend while keeping `QcomWlanSrv` & `AtherosSvc`).

See [debloat.txt](debloat.txt) for the exact disabled, set-to-manual, and kept items.
