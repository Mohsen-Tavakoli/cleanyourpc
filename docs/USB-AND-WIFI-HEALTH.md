# Offline USB Dropout & Wi-Fi Health Troubleshooting Guide

> **Why this guide exists alongside CleanYourPC:** Software tweaks (`tools\usb-wifi-tune.ps1` and `tweak:disable-ac-usb-selective-suspend`) fix Windows power-saving and orphaned OEM filter bugs, but many real-world USB disconnects and Wi-Fi lag spikes are caused by **physical USB port budgeting, router/mesh settings, browser extensions, or outdated drivers** that a cleaner should never silently guess at.

---

## 1. Stopping Random USB Mouse, Keyboard & Audio DAC Dropouts

### Symptoms
- Mouse or RGB keyboard randomly freezes, disconnects, or pops up **"USB device not recognized"** (`VID_0000` / `Code 43` in Device Manager).
- Often happens on laptops when two high-draw USB devices share the same side of the chassis or an unpowered USB hub.

### Step-by-Step Fixes
1. **Split high-draw peripherals across separate USB host controllers:**
   - Most laptops have **two independent USB root hubs/controllers** — typically one serving the **left side** and one serving the **right side** (or USB-A vs. USB-C).
   - Plug your **RGB keyboard** into one side and your **mouse / USB audio DAC** into the opposite side, or use a **powered USB hub** with its own wall adapter.
2. **Disable Windows USB power-off on AC power (reversible):**
   - Run `CleanYourPC.bat` → **`[2]` Interactive Clean & Tune** and select **`tweak:disable-ac-usb-selective-suspend`** (leaves laptop battery/DC power saving untouched).
   - Run `CleanYourPC.bat` → **`[8]` USB & Wi-Fi Low-Jitter Tuner** to disable *"Allow the computer to turn off this device to save power"* (`MSPower_DeviceEnable`) on USB Root Hubs, Host Controllers, and HID peripherals — backed up automatically so **`[5]` Restore** reverts it in one click.
3. **Update Motherboard / Laptop Chipset Drivers:**
   - Outdated AMD (`GPIO / SMBus / I2C / PSP`) or Intel (`Chipset / Serial IO / Management Engine`) drivers often cause USB sleep/resume hangs. Back up your current drivers first (see **Section 5** below).

---

## 2. Fixing Wi-Fi Jitter, Orphaned OEM Filters & Wi-Fi 7 / Wi-Fi 6 Interop

### A. Check for Orphaned OEM Packet-Shaping Filters
Many gaming laptops and motherboards bundle traffic-shaping NDIS lightweight filters (such as **Realtek LightWeight Filter `nt_rtf64`**, **Killer Network Prioritization Engine / xTend**, **cFosSpeed**, or **SmartByte**). Even if the companion app is closed or disabled, the filter can stay bound to your Wi-Fi adapter and cause erratic ping spikes or capped throughput.
- Run `CleanYourPC.bat` → **`[4]` Read-Only PC Audit** to detect bound OEM NDIS filters automatically.
- Use **`[8]` USB & Wi-Fi Low-Jitter Tuner** to safely unbind orphaned filters (fully reversible via **`[5]` Restore**), or disable **Prioritization Engine / Auto Bandwidth / xTend** inside Killer Control Center.
- **Never disable your actual Wi-Fi driver services** (e.g., `WlanSvc`, `QcomWlanSrv`, `AtherosSvc` — CleanYourPC protects these automatically).

### B. Wi-Fi 7 (`802.11be`) Router + Wi-Fi 6 (`802.11ax`) Adapter Interoperability
Older Wi-Fi 6 cards (such as Intel AX200 / AX201 with 2020–2022 factory drivers) can experience random disconnects (`Netwtw*` Event ID `5002`/`5005` or `WLAN-AutoConfig` `4003`/`10002`) when connected to newer **Wi-Fi 7 (`802.11be`)** or multi-link (MLO) routers:
1. Run `CleanYourPC.bat` → **`[4]` Read-Only PC Audit** and inspect the **Offline Driver Health** table.
2. Update your Wi-Fi card to the latest official vendor driver (for example, Intel AX200's recommended final Wi-Fi branch is **`24.20.2.1`**, while AX200 Bluetooth reached EOL at **`24.10.0.4`**).
3. If disconnects persist on a Wi-Fi 7 router with an older Wi-Fi 6 client, test disabling **MLO** or creating a dedicated **5 GHz Wi-Fi 6 (`802.11ax`)** SSID on your router.

### C. Low-Jitter Wi-Fi Adapter Properties
For online gaming and stable video calls, **`[8]` USB & Wi-Fi Low-Jitter Tuner** checks each adapter's supported `ValidRegistryValues` and safely tunes:
- **MIMO Power Save Mode** → `No SMPS`
- **Packet Coalescing** → `Disabled`
- **Preferred Band** → `Prefer 5 GHz`
- **Roaming Aggressiveness** → `Lowest` (prevents unnecessary node hopping on a stationary PC)

---

## 3. Diagnosing Mesh Wi-Fi Backhaul Ping-Pong & 5 GHz Congestion

Run two quick read-only ping checks in PowerShell to isolate **home Wi-Fi** vs. **ISP / internet** lag:

```powershell
# 1. Find your router gateway IP and ping it 20 times
$gw = (Get-NetRoute -DestinationPrefix '0.0.0.0/0' | Sort-Object RouteMetric | Select-Object -First 1).NextHop
ping -n 20 $gw

# 2. Ping a fast public resolver 20 times
ping -n 20 1.1.1.1
```

- **Gateway ping spikes (`50 ms–500 ms+` or timeouts):** Problem is **local Wi-Fi** (weak signal, congested 5 GHz channel, wireless mesh backhaul hopping between nodes, or Wi-Fi power saving).
  - Set **Roaming Aggressiveness** to `Lowest` on stationary desktops/laptops.
  - If using a mesh system, bind the PC to the nearest mesh node or wire the mesh node via Ethernet backhaul if possible.
  - Avoid DFS radar channels if your router drops 5 GHz periodically.
- **Gateway ping is rock-solid (`1–4 ms`), but `1.1.1.1` spikes or websites stall:** Problem is **ISP congestion, router DNS stalls, or active background uploads/downloads** (cloud sync, torrent clients, VPN tunnels).
  - Test switching DNS cleanly via `CleanYourPC.bat` → **`[8]`** (Cloudflare `1.1.1.1` / Google `8.8.8.8`, 1-click reversible back to DHCP).

---

## 4. Spotting Duplicate Browser Ad-Blocker & Filter Stalls

If your ping and download speed are fast, yet **YouTube, Twitch, or web apps pause for 5–10 seconds before loading**:
- **Never stack multiple content blockers** (e.g., running **uBlock Origin + AdBlock Plus + Ghostery + built-in browser shield + antivirus web-shield extension** all at once). Duplicate filter lists fight over the same DOM/network requests and stall video players.
- **Keep exactly ONE well-maintained blocker** (such as uBlock Origin alone) and disable redundant filter extensions.
- Test in a clean Private/Incognito window with extensions off to confirm in 10 seconds whether an extension is the culprit.

---

## 5. Safe 100% Offline Driver Update & Rollback Workflow

Before updating **GPU, Wi-Fi, Bluetooth, or Chipset** drivers, always take a 2-layer offline backup so you never need internet access to recover if a new driver misbehaves:

1. **Back up current drivers + System Restore Point (as Administrator):**
   - Run `CleanYourPC.bat` → **`[9]` Pre-Update Driver Backup & Rollback** → **`[1]` Backup Core Drivers Offline + System Restore Point**
   - *(Or in Admin PowerShell: `.\tools\driver-backup.ps1 -Action Backup -CreateRestorePoint`)*
   - This exports every installed OEM `.inf` package via Windows' built-in `pnputil /export-driver` into `backups\drivers-YYYYMMDD-HHmmss\` along with a `drivers-manifest.json` inventory.
2. **Install the official vendor driver** (NVIDIA / AMD / Intel / OEM support site) and reboot.
3. **Need to roll back 100% offline?**
   - Run `CleanYourPC.bat` → **`[9]`** → **`[2]` Restore Latest Offline Driver Backup**
   - *(Or in Admin PowerShell: `.\tools\driver-backup.ps1 -Action Restore -OpenSystemRestore`)*
   - Re-installs the exact backed-up `.inf` packages via `pnputil /add-driver ... /install` and optionally opens Windows System Restore (`rstrui.exe`).

---

## 7. DNS Latency Benchmarking, Native Windows 11 DoH & YouTube AV1 Stutter

### DNS Resolver Peering Matters (`-BenchmarkDns` + `-EnableDoH`)
- Even on the same ISP, one public DNS resolver can have local edge peering (`10–15 ms`) while another spikes to `300–500+ ms`.
- Run `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\usb-wifi-tune.ps1 -DryRun -BenchmarkDns` to benchmark **Cloudflare (`1.1.1.1`)**, **Google (`8.8.8.8`)**, and **Quad9 (`9.9.9.9`)** on your connection (IPv4 & IPv6) before applying.
- On **Windows 11 (Build ≥ 22000)**, pass **`-DnsMode AutoBest -EnableDoH`** to automatically pick the fastest resolver and turn on Windows' built-in encrypted **DNS-over-HTTPS (AutoUpgrade)** — backed up to `usb-wifi.json` and 1-click reversible via `tools\restore.ps1`.

### Live Stream Jitter on Good Wi-Fi? Check Video Codec (`av01` vs `vp09`)!
- If your gateway ping is clean (`< 10 ms`, `0%` loss) yet YouTube 1080p60/4K streams still jitter and drop thousands of frames, right-click the video → **Stats for nerds** and check **Codecs**.
- GPUs older than NVIDIA RTX 30 / AMD RX 6000 / Intel 11th Gen (e.g., GTX 10/16, RTX 20, Ryzen 4000/5000 Vega iGPUs) hardware-decode **VP9** and **H.264**, **not AV1 (`av01`)** — forcing Chrome to software-decode AV1 on the CPU.
- `tools\audit.ps1` automatically checks for this 100% offline. Blocking **AV1 only** (leaving VP9 enabled for 1440p60/4K60, e.g. via open-source `enhanced-h264ify` with only **Block AV1** checked) shifts decoding back to your GPU's hardware video decoder and drops CPU load dramatically.

