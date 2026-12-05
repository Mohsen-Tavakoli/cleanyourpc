# Microsoft Surface Laptop 3 — Windows 11 Home (Modern Standby S0ix)

Tested on a **Microsoft Surface Laptop 3** (Intel Core i5-1035G7 4C/8T, Intel Iris Plus Graphics, Intel Wi-Fi 6 AX201, 8 GB RAM / `7.6 GB` usable, 128 GB NVMe SSD, Windows 11 Home Build `26300`, Modern Standby `S0ix`).

Cleaned cleanly across offline & AI-agentic passes (**0 failed**, automatic JSON backups + native Windows System Restore Points created before every run).

## Measured Day-0 vs. Post-Cleanup (Rebooted)

| Metric | Day-0 Before | After Cleanup | Delta |
|---|---:|---:|---|
| **Idle Free RAM** | `1.80 GB` | `3.58 GB` | **+1.78 GB** (doubled free RAM on an 8 GB ultrabook) |
| **Running Services** | `131` | `119` | **-12 services** |
| **Non-Framework Appx** | `80` | `45` | **-35 apps** |
| **Active Startup Entries** | `3` | `2` | **-1 startup** |
| **C: Drive Free Space** | `7.07 GB` | `37.97 GB` | **+30.90 GB** (with Safe Storage Cleanup) |

## Surface & Modern Standby Guardrails (Kept Intact)

- **`SurfaceService`** — Microsoft Surface hardware integration bridge (hard-protected in `catalog/protected.json`).
- **`esifsvc`** — Intel Dynamic Tuning thermal/power management service used on Surface laptops (hard-protected in `catalog/protected.json`).
- **`IntelAudioService`** — Intel Smart Sound / Audio hardware service (hard-protected).
- **`WbioSrvc`** — Windows Biometric Service for Windows Hello facial/fingerprint sign-in (hard-protected).
- **`BDESVC`** — BitLocker Drive Encryption Service (hard-protected).
- **`PenService*`** — Windows Pen & Ink hardware service (hard-protected).
- **Third-Party Antivirus (`Norton`)** & **Hibernation** — Completely untouched.
- **USB Hub Power-Off (`MSPower_DeviceEnable`)** — Left alone because this laptop uses **Modern Standby (`S0ix`)** (disabling USB power-off can increase sleep battery drain).

## Surface-Specific Notes Discovered During Testing

1. **Firmware & Drivers Come via Windows Update:** Surface UEFI and Intel chipset/Iris Plus/AX201 drivers ship through *Settings → Windows Update → Optional updates* and the Surface app — ignore generic date-only aging warnings if Windows Update shows no optional driver updates.
2. **Intel `1968-07-17` Chipset Stub Date:** Intel's chipset INF stubs intentionally report `1968-07-17` (Intel's founding date); CleanYourPC `v0.8.0+` classifies pre-1990 dates as `Stub (Chipset)` rather than aging.
3. **Tight 128 GB SSD & 8 GB RAM:** Keeping C: above `20–25 GB` free via `[7] Safe Storage Cleanup` and keeping Edge Startup Boost + Windows Recall + unused consumer Teams/M365 apps disabled delivered the biggest everyday snappiness jump.
4. **Healthy Wi-Fi 6 Link (`-42 dBm`, `0%` loss):** Left Wi-Fi band/roaming properties at stock defaults; optional Cloudflare DNS (`15 ms` median) remains opt-in.

See [debloat.txt](debloat.txt) for the exact disabled, removed, and kept items.
