# HP OMEN 15 (`15-en0010ca` / Board `8786`) — Windows 11

Tested on an **HP OMEN Laptop 15-en0010ca** (AMD Ryzen 7 4800H, NVIDIA GeForce GTX 1660 Ti Mobile 80W, 16 GB DDR4-3200, Windows 11 Home).

## Measured Before vs. After

| Metric | Before | After | Delta |
|---|---:|---:|---|
| **Idle Free RAM** | `3.07 GB` | `8.75–8.89 GB` | **+5.7 GB free** |
| **Running Services** | `148` | `120–121` | **-28 services** |
| **Non-Framework Appx** | `95` | `56` | **-39 apps** |
| **C: Drive Free Space** | `249.3 GB` | `262.1 GB` | **+12.8 GB** (with `%TEMP%` + DISM) |

## Hardware-Specific Guardrails (Kept Intact)

- **`HPOmenCap`** — OMEN Gaming Hub fan, thermal, and performance-mode bridge.
- **`HPAudioSwitch`**, **`AD2F1837.OMENAudioControl`**, **`AD2F1837.HPSystemEventUtility`** — headphone jack switching, audio tuning, and Fn hotkeys.
- **`GameInputRedistService`** & **`XboxService`** — Microsoft GameInput controller drivers.
- **Antivirus & Hibernation** — left completely untouched.

## Hidden OEM Performance Traps Found on This Model

1. **HP Recommended Power Plan (AC):** Shipped with AC PCIe ASPM set to *Maximum Power Savings (`2`)* and AC Minimum Processor State locked at `80%`. Fixing AC ASPM to `Off (0)` and AC Min CPU to `5%` reduced idle heat and latency.
2. **Outdated Factory BIOS & iGPU Driver:** Upgrading BIOS from `F.07` (2020) → `F.26` (2025) and AMD Radeon iGPU with **Driver Only** eliminated legacy ACPI/driver overhead without adding AMD tray bloat.
3. **HDMI 2.0 Refresh Cap:** Connecting a `3440×1440` `160 Hz` ultrawide monitor over HDMI capped it at `84 Hz`; Mini-DisplayPort → DisplayPort 1.4 is required for full `160 Hz` + G-Sync Compatible.

See [debloat.txt](debloat.txt) for the exact disabled and kept items.
