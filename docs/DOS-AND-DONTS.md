# Windows 10 & 11 Debloating — Do's and Don'ts

Hard-won guardrails gathered across Windows 10 and 11 laptops and desktops of all brands.

## Don'ts (Common Traps That Break PCs)

1. **Don't blindly disable `XboxService` or `GameInputRedistService`.**
   - On Windows 10/11, `GameInputRedistService` and `XboxService` back **Microsoft GameInput**, which drives USB and Bluetooth game controllers. Removing the *Xbox Store App* (`Microsoft.GamingApp`) is fine if you don't use Game Pass, but keep GameInput services intact.
2. **Don't wipe every OEM service from your laptop brand.**
   - OEM telemetry and promo apps (like `DellCustomerConnect`, `AcerCollection`, `ASUSGiftBox`, `HpTouchpointAnalyticsService`, `LenovoID`) are safe to disable, **but** hardware bridge services control fans, thermal limits, battery charge thresholds, audio jacks, and Fn hotkeys:
     - **ASUS:** keep `AsusSystemControlInterface*` (even if you replace Armoury Crate with G-Helper).
     - **Lenovo:** keep `LenovoFnAndFunctionKeys` and `LITSSVC` (thermal service).
     - **Dell:** keep `DellPowerManager*` if you use battery charge limits or thermal profiles.
     - **HP:** keep `HPOmenCap`, `HPAudioSwitch`, and `HPSystemEventUtility`.
     - **Intel / AMD / NVIDIA:** keep `ipfsvc`, `dptftcs`, `AMD External Events Utility`, and `NVDisplay.ContainerLocalSystem`.
3. **Don't silently disable someone's Antivirus or Windows Security.**
   - Whether a PC runs Microsoft Defender, Norton, Bitdefender, Kaspersky, Malwarebytes, or ESET, security software should only be changed deliberately by the owner — never by a debloat script.
4. **Don't delete the local `OneDrive` folder when disabling OneDrive.**
   - Disabling OneDrive startup tasks or uninstalling the sync client is safe; deleting `C:\Users\<name>\OneDrive` can wipe local documents.
5. **Don't disable Windows Hibernation blindly.**
   - Many laptop users rely on Hibernation to preserve open work across power-offs. Keep it untouched unless explicitly requested.
6. **Don't pipe untrusted remote scripts straight into Admin PowerShell (`irm ... | iex`).**
   - Always prefer inspectable, offline scripts with automatic backup and rollback.

## Do's (High-Value Checks Most Debloaters Miss)

1. **Check Factory Power Plans on AC Power.**
   - Several OEM power plans secretly set **AC PCIe Link State Power Management (ASPM)** to *Maximum Power Savings* or lock **AC Minimum Processor State** at `80%+`. CleanYourPC's `audit.ps1` and `catalog/tweaks.json` only surface these fixes when they are actually detected on the machine.
2. **Check Your External Monitor Cable (HDMI vs. DisplayPort).**
   - Many laptops ship with HDMI 2.0, which caps `3440×1440` ultrawides around `84–85 Hz` even on `144–165 Hz` monitors. A **DisplayPort 1.4 / Mini-DP / USB-C DP** cable unlocks full refresh rate and G-Sync/FreeSync.
3. **Use "Driver Only" When Updating Secondary iGPU Drivers.**
   - On hybrid-graphics laptops (e.g., AMD Radeon iGPU + NVIDIA dGPU), choosing **Driver Only** for the secondary iGPU avoids extra background overlay/tray bloat.
4. **Always Snapshot Before Changing Anything.**
   - CleanYourPC automatically saves exact pre-change services, scheduled tasks, startup keys, registry values, AC power indices, and Appx info under `backups/backup-<timestamp>/` before applying changes.
