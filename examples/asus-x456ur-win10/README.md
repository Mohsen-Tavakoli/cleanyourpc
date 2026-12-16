# ASUS VivoBook X456UR — Windows 10 Education (Build 19045 / 22H2)

Tested on an **ASUS VivoBook X456UR** (Intel Core i5-6200U 2C/4T Skylake, 12 GB RAM / `11.7 GB` usable, Intel HD Graphics 520 + NVIDIA GeForce 930MX, Kingston SA400 480 GB SATA SSD, Qualcomm Atheros AR956x Wi-Fi, Windows 10 Education Build `19045`, classic Standby `S3`).

Cleaned 100% offline via `CleanYourPC.bat` (`v0.8.0`): **`59/59` applied (`0` failed)**, **`9/9` OEM `.inf` drivers backed up** via `[9]`, **`7/7` USB/Wi-Fi `MSPower_DeviceEnable` power-off flags disabled** via `[8]`, automatic JSON backups + native Windows System Restore Points created before every pass, and bundled `WaveBrowser` (`Wavesor`) PUP cleanly removed.

## Measured Before vs. After (Rebooted)

| Metric | Before | After Reboot | Delta |
|---|---:|---:|---|
| **Idle Free RAM** | `6.33 GB` | `7.95 GB` | **+1.62 GB** (`68%` free even with Chrome open) |
| **Running Services** | `132` | `122` | **-10 services** |
| **Total Processes** | `209` | `188` | **-21 processes** |
| **Non-Framework Appx** | `59` | `30` | **-29 apps** |
| **Enabled Startup Entries** | `7` | `3` | **-4 startups** |
| **C: Drive Free Space** | `32.04 GB` | `34.59 GB` | **+2.55 GB** |
| **Idle ACPI Temperature** | `59.1 °C` | `54.1 °C` | **-5.0 °C** |
| **Actionable Performance Traps** | `6` | `0` | **All 6 fixed** |

## ASUS, Audio & Security Guardrails (Kept Intact)

- **`CxAudMsg` & `SAService`** — Conexant SmartAudio hardware services (hard-protected in `catalog/protected.json`).
- **`ICEsoundService`** — ASUS SonicMaster / ICEpower audio enhancement service (hard-protected).
- **`ASUS Smart Gesture Launcher`** — ASUS touchpad gesture scheduled task (hard-protected).
- **`AtherosSvc`** — Qualcomm/Atheros Wi-Fi driver service (hard-protected).
- **`NVDisplay.ContainerLocalSystem`** — NVIDIA Display driver container (hard-protected).
- **`esifsvc`** — Intel Dynamic Tuning thermal/power service (hard-protected).
- **Third-Party Antivirus (`AVG` services & `AVGUI.exe` startup)** — Untouched by CleanYourPC.
- **Work / User Services & Apps** — Kept user VPN (`WatchGuard`, `Windscribe` service), `Chrome Remote Desktop`, `WhatsApp`, `iTunes`, `Acrobat Reader`, `Microsoft Office`, and Windows display language packs.

## ASUS X456UR-Specific Notes Discovered During Testing

1. **AC Min CPU `100%` & PCIe ASPM `2` Traps:** Stock AC power settings pinned the dual-core i5-6200U at `~2.74 GHz` (`114%` perf, `59.1 °C` at `3%` idle load) and forced PCIe Max Power Savings on wall power. Applying `tweak:fix-ac-min-cpu` (`100% -> 5%`) and `tweak:fix-ac-pcie-aspm` (`2 -> 0`) dropped idle ACPI temp by `5 °C` after reboot.
2. **Bundled `WaveBrowser` (`Wavesor`) PUP Cleanup:** Uninstalling `WaveBrowser` and disabling `Wavesor SWUpdater` + its 3 scheduled tasks removed persistent sign-in bloat completely.
3. **Classic S3 USB & Wi-Fi Low-Jitter Tuning:** Unlike Modern Standby (`S0ix`) ultrabooks, this S3 laptop safely disabled `MSPower_DeviceEnable` across `7` USB/Wi-Fi devices (`usb-wifi-tune.ps1`, backed up to `usb-wifi.json`) plus `tweak:disable-ac-usb-selective-suspend`.
4. **No Hardware AV1 Decode (`HD 520` + `930MX`):** Blocking AV1 only (preserving hardware-decoded VP9) in Chrome prevents 1080p60 YouTube streams from saturating the 2-core CPU.
5. **Dual-AV WMI Registration:** Windows Security Center reported two active antivirus entries (`Kaspersky Security Cloud` + `AVG Antivirus`) even though no Kaspersky service was running — CleanYourPC `v0.8.1+` now flags multi-AV / orphaned WMI registrations read-only in `security_hygiene`.

See [debloat.txt](debloat.txt) for the exact disabled, removed, and kept items.
