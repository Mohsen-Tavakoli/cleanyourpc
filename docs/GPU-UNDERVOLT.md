# Safe GPU Undervolting Guide (MSI Afterburner)

> **Why CleanYourPC never auto-applies GPU voltage curves:** Every GPU chip has slightly different voltage tolerance (*silicon lottery*). A curve that is rock-solid on one laptop can crash another identical laptop. Undervolting should **always** be tested step-by-step by you.

## Why Undervolt?
Modern laptop and desktop GPUs often run higher stock voltage than necessary to guarantee stability across every chip. Lowering peak voltage slightly while flattening the frequency curve can:
- Cut GPU power draw by **10–25%**
- Lower temperatures and fan noise noticeably
- **Maintain or even improve FPS** by reducing power-limit throttling!

---

## Step 1: Check Whether You Are Power-Throttling or Thermal-Throttling (NVIDIA)

While running a real game, open PowerShell and run this read-only command (uses `nvidia-smi`, already bundled with NVIDIA drivers):

```powershell
nvidia-smi --query-gpu=temperature.gpu,clocks.gr,power.draw,clocks_throttle_reasons.sw_power_cap,clocks_throttle_reasons.sw_thermal_slowdown --format=csv -l 2
```

- **`sw_power_cap = Active`:** Undervolting helps a lot — your GPU can hold higher clocks within the same wattage budget.
- **`sw_thermal_slowdown = Active`:** Your GPU is hitting its thermal ceiling (e.g., `86°C` on many laptops). Undervolting helps lower heat, and if the laptop is 3+ years old, a **compressed-air dust cleanout** (hold fan blades still!) or fresh thermal paste/pad (e.g., Honeywell **PTM7950** or **Arctic MX-6**) will deliver the biggest drop.

---

## Step 2: Safe Step-by-Step MSI Afterburner Walkthrough

1. Download **MSI Afterburner** only from the official site (`msi.com/Landing/afterburner`).
2. Open Settings → check **Unlock voltage monitoring** (optional) and leave **Apply at Windows startup** **UNCHECKED** until fully tested!
3. Press **`Ctrl + F`** to open the **Voltage/Frequency Curve Editor**.
4. Pick a conservative target voltage (examples below — every chip varies!):

| GPU Class | Conservative Starting Target | Notes |
|---|---|---|
| **GTX 16-series Mobile** *(e.g. 1660 Ti 80W)* | `850–875 mV` @ `1750–1830 MHz` | Tested `1830 MHz @ 850 mV` + `+400 MHz` VRAM at `62–69 W` on an OMEN 15 |
| **RTX 30-series Mobile** *(3060 / 3070 / 3080)* | `800–850 mV` @ `1650–1800 MHz` | Start higher voltage (`850 mV`) and step down `25 mV` at a time |
| **RTX 40-series Mobile / Desktop** | `900–950 mV` @ `2400–2650 MHz` | Very efficient; modest undervolt drops fan noise significantly |

5. Drag the dot at your target voltage up to your target MHz, then **flatten every dot to the right** of it to the same MHz (hold `Shift` + drag right to highlight, press `Shift + Enter` twice, then click **Apply** ✓).
6. Save to **Profile 1**, play your real games for **30+ minutes**:
   - If a game crashes/freezes: reboot (or reset to stock in Afterburner), lower target MHz by `30–45 MHz` or raise voltage by `+25 mV`, and re-test.
   - **Only after** 30+ minutes crash-free across multiple games should you enable *"Apply at Windows startup"*.

---

## Golden Safety Rules
- **Never** increase voltage sliders or disable thermal limits.
- **Never** enable *"Apply at Windows startup"* on an untested curve.
- If anything feels unstable, click the **Reset** arrow in Afterburner to return to stock instantly.
