"""Zero-dependency, single-file offline HTML Health Scorecard generator."""

from __future__ import annotations

import html
from typing import Any

from . import VERSION
from .compare import compare_snapshots, format_delta


def _esc(val: Any) -> str:
    if val is None:
        return "—"
    return html.escape(str(val), quote=True)


def compute_health_score(snapshot: dict[str, Any]) -> dict[str, Any]:
    """Compute a transparent 0-100 offline PC health score from snapshot telemetry."""
    score = 100
    deductions: list[str] = []

    # Exclude advisories and traps already scored in dedicated categories below to prevent double-deduction
    traps = snapshot.get("traps") or []
    already_scored_prefixes = (
        "GPU AV1 hardware decode",
        "External monitor detected over HDMI",
        "[SECURITY HYGIENE]",
        "Detected ",
        "Laptop battery health is degraded",
        "Storage disk '",
        "SSD '",
        "GPU driver for '",
        "Wi-Fi driver '",
        "Bluetooth driver '",
        "Chipset driver '",
    )
    active_traps = [
        t for t in traps
        if not any(str(t).startswith(p) for p in already_scored_prefixes)
        and "present hardware device(s) have a Windows error" not in str(t)
    ]
    if active_traps:
        pen = min(len(active_traps) * 4, 20)
        score -= pen
        deductions.append(f"-{pen} ({len(active_traps)} performance/config trap(s))")

    pnp_errors = snapshot.get("pnp_errors") or []
    if pnp_errors:
        pen = min(len(pnp_errors) * 8, 16)
        score -= pen
        deductions.append(f"-{pen} ({len(pnp_errors)} hardware PnP error(s))")

    drivers = snapshot.get("drivers") or []
    aging = [d for d in drivers if str(d.get("status", "")).startswith("AGING")]
    if aging:
        pen = min(len(aging) * 3, 9)
        score -= pen
        deductions.append(f"-{pen} ({len(aging)} aging driver(s))")

    storage = snapshot.get("storage_health") or {}
    unhealthy_disk = False
    high_wear_pct: int | float | None = None
    for dk in storage.get("disks") or []:
        if str(dk.get("health_status", "Healthy")) != "Healthy":
            unhealthy_disk = True
        wear = dk.get("wear_pct")
        if isinstance(wear, (int, float)) and not isinstance(wear, bool) and wear >= 80:
            if high_wear_pct is None or wear > high_wear_pct:
                high_wear_pct = wear
    if unhealthy_disk:
        score -= 20
        deductions.append("-20 (unhealthy storage disk)")
    elif high_wear_pct is not None:
        score -= 10
        deductions.append(f"-10 (SSD wear {high_wear_pct}%)")

    battery = snapshot.get("battery_health") or {}
    hpct = battery.get("health_pct")
    if battery.get("present") and isinstance(hpct, (int, float)) and not isinstance(hpct, bool) and hpct < 70:
        score -= 8
        deductions.append(f"-8 (degraded battery {hpct}%)")

    sec = snapshot.get("security_hygiene") or {}
    alerts = int(sec.get("alert_count") or 0)
    if alerts > 0:
        pen = min(alerts * 10, 25)
        score -= pen
        deductions.append(f"-{pen} ({alerts} security hygiene alert(s))")

    wifi72 = snapshot.get("wifi_event_health") or {}
    if int(wifi72.get("firmware_crash_count") or 0) > 0:
        score -= 8
        deductions.append("-8 (Wi-Fi firmware crashes in 72h)")
    elif int(wifi72.get("wlan_4003_count") or 0) >= 2:
        score -= 5
        deductions.append("-5 (repeated WLAN 4003 resets in 72h)")

    score = max(0, min(100, score))
    if score >= 85:
        grade, badge_class = "Healthy", "ok"
    elif score >= 65:
        grade, badge_class = "Needs Attention", "warn"
    else:
        grade, badge_class = "Action Recommended", "bad"

    return {
        "score": score,
        "grade": grade,
        "badge_class": badge_class,
        "deductions": deductions,
    }


def render_html_report(
    snapshot: dict[str, Any],
    after: dict[str, Any] | None = None,
    version: str = VERSION,
) -> str:
    """Render a self-contained offline HTML health scorecard (single or before/after)."""
    active = after if after is not None else snapshot
    diff = compare_snapshots(snapshot, after) if after is not None else None
    health = compute_health_score(active)

    os_info = active.get("os") or {}
    hw = active.get("hardware") or {}
    metrics = active.get("metrics") or {}
    storage = active.get("storage_health") or {}
    battery = active.get("battery_health") or {}
    gpu_codec = active.get("gpu_codec_advisory") or {}
    cpu_tel = active.get("cpu_telemetry") or {}
    nv_smi = active.get("nvidia_smi") or {}
    drivers = active.get("drivers") or []
    pnp_errors = active.get("pnp_errors") or []
    usb_wifi = active.get("usb_wifi_health") or {}
    wifi72 = active.get("wifi_event_health") or {}
    proc_sum = active.get("process_summary") or {}
    sec = active.get("security_hygiene") or {}
    traps = active.get("traps") or []

    hw_title = f"{hw.get('vendor', 'Unknown')} {hw.get('model', 'PC')}".strip()
    os_title = f"{os_info.get('caption', 'Windows')} (Build {os_info.get('build', '?')})"
    captured = active.get("captured_at", "Unknown")
    s0ix_badge = '<span class="pill info">Modern Standby (S0ix)</span>' if hw.get("modern_standby") else ""

    # Before vs After Comparison Section
    compare_html = ""
    if diff is not None:
        bm, am, dl = diff["before_metrics"], diff["after_metrics"], diff["deltas"]
        rows = []
        if bm["ram_free_gb"] is not None and am["ram_free_gb"] is not None:
            rows.append(
                f"<tr><td>Idle Free RAM</td><td>{_esc(bm['ram_free_gb'])} GB</td>"
                f"<td>{_esc(am['ram_free_gb'])} GB</td><td><strong>{_esc(format_delta(dl['ram_free_gb'], ' GB'))}</strong></td></tr>"
            )
        rows.append(
            f"<tr><td>Running Services</td><td>{_esc(bm['running_services'])}</td>"
            f"<td>{_esc(am['running_services'])}</td><td><strong>{_esc(format_delta(dl['running_services']))}</strong></td></tr>"
        )
        rows.append(
            f"<tr><td>Store Apps (Appx)</td><td>{_esc(bm['appx_count'])}</td>"
            f"<td>{_esc(am['appx_count'])}</td><td><strong>{_esc(format_delta(dl['appx_count']))}</strong></td></tr>"
        )
        rows.append(
            f"<tr><td>Active Startup Entries</td><td>{_esc(bm['startup_count'])}</td>"
            f"<td>{_esc(am['startup_count'])}</td><td><strong>{_esc(format_delta(dl['startup_count']))}</strong></td></tr>"
        )
        if bm["c_free_gb"] is not None and am["c_free_gb"] is not None:
            rows.append(
                f"<tr><td>C: Free Space</td><td>{_esc(bm['c_free_gb'])} GB</td>"
                f"<td>{_esc(am['c_free_gb'])} GB</td><td><strong>{_esc(format_delta(dl['c_free_gb'], ' GB'))}</strong></td></tr>"
            )
        compare_html = (
            "<section class='card'>"
            "<h2>Before vs. After Cleanup</h2>"
            "<table><thead><tr><th>Metric</th><th>Before</th><th>After</th><th>Delta</th></tr></thead>"
            f"<tbody>{''.join(rows)}</tbody></table>"
            f"<p class='muted'>Removed Appx: {len(diff['removed_appx'])} · Disabled Services: {len(diff['disabled_services'])} "
            f"· Set to Manual: {len(diff['manual_services'])} · Disabled Tasks: {len(diff['disabled_tasks'])} "
            f"· Resolved Traps: {len(diff['resolved_traps'])}</p>"
            "</section>"
        )

    # Hardware Wear & Video Decode Section
    disk_rows = []
    for dk in storage.get("disks") or []:
        wear = f"{dk['wear_pct']}%" if dk.get("wear_pct") is not None else "n/a"
        temp = f"{dk['temperature_c']} °C" if dk.get("temperature_c") is not None else "n/a"
        r_e = dk.get("read_errors_total")
        w_e = dk.get("write_errors_total")
        errs = f"{r_e}r / {w_e}w" if (r_e is not None or w_e is not None) else "n/a"
        st = str(dk.get("health_status", "Unknown"))
        cls = "ok" if st == "Healthy" else "bad"
        disk_rows.append(
            f"<tr><td>{_esc(dk.get('friendly_name'))}</td><td>{_esc(dk.get('media_type'))}</td>"
            f"<td>{_esc(dk.get('size_gb'))} GB</td><td><span class='pill {cls}'>{_esc(st)}</span></td>"
            f"<td>{_esc(wear)}</td><td>{_esc(temp)}</td><td>{_esc(errs)}</td></tr>"
        )
    disks_table = (
        "<table><thead><tr><th>Disk</th><th>Type</th><th>Size</th><th>Health</th><th>Wear</th><th>Temp</th><th>SMART Errors</th></tr></thead>"
        f"<tbody>{''.join(disk_rows)}</tbody></table>"
        if disk_rows
        else "<p class='muted'>No physical disk SMART telemetry recorded in this snapshot.</p>"
    )
    if storage.get("requires_admin"):
        disks_table += "<p class='muted'>Note: Run <code>CleanYourPC.bat</code> as Administrator to read SSD wear %, temperature, and SMART error counters.</p>"

    bat_html = ""
    if battery.get("present"):
        hpct = battery.get("health_pct")
        if isinstance(hpct, (int, float)) and not isinstance(hpct, bool):
            bcls = "ok" if float(hpct) >= 70 else "warn"
            bat_html = (
                f"<p><strong>Laptop Battery:</strong> <span class='pill {bcls}'>{_esc(hpct)}% health</span> "
                f"({_esc(battery.get('full_charge_capacity_mwh'))} / {_esc(battery.get('design_capacity_mwh'))} mWh, "
                f"Charge: {_esc(battery.get('charge_pct'))}%)</p>"
            )
        else:
            b_reason = battery.get("unavailable_reason") or "Run as Administrator to read design vs. full-charge mWh capacity."
            bat_html = (
                f"<p><strong>Laptop Battery:</strong> Present (Charge: {_esc(battery.get('charge_pct'))}%). "
                f"<span class='muted'>{_esc(b_reason)}</span></p>"
            )

    codec_html = ""
    if gpu_codec.get("av1_hw_decode") is False and gpu_codec.get("recommendation"):
        codec_html = f"<div class='callout warn'><strong>Video Decode Advisory (AV1):</strong> {_esc(gpu_codec['recommendation'])}</div>"
    elif gpu_codec.get("av1_hw_decode") is True:
        codec_html = "<p><strong>Video Decode:</strong> <span class='pill ok'>AV1 &amp; VP9 Hardware Decode Supported</span></p>"

    # Live CPU & NVIDIA GPU Telemetry
    telemetry_lines: list[str] = []
    if isinstance(cpu_tel, dict) and any(
        cpu_tel.get(k) is not None for k in ("load_pct", "est_clock_mhz", "acpi_temp_c")
    ):
        c_parts: list[str] = []
        if cpu_tel.get("name"):
            c_parts.append(_esc(cpu_tel["name"]))
        if cpu_tel.get("load_pct") is not None:
            c_parts.append(f"Load: <code>{_esc(cpu_tel['load_pct'])}%</code>")
        if cpu_tel.get("est_clock_mhz") is not None:
            base_mhz = cpu_tel.get("base_clock_mhz")
            if base_mhz is not None and base_mhz != cpu_tel.get("est_clock_mhz"):
                c_parts.append(f"Clock: <code>{_esc(cpu_tel['est_clock_mhz'])} MHz</code> (Base {_esc(base_mhz)} MHz)")
            else:
                c_parts.append(f"Clock: <code>{_esc(cpu_tel['est_clock_mhz'])} MHz</code>")
        if cpu_tel.get("acpi_temp_c") is not None:
            c_parts.append(f"ACPI Thermal: <code>{_esc(cpu_tel['acpi_temp_c'])} °C</code>")
        telemetry_lines.append(f"<p><strong>Live CPU Telemetry:</strong> {' · '.join(c_parts)}</p>")

    def _clean_nv(val: Any) -> str | None:
        if val is None:
            return None
        s = str(val).strip()
        if not s or s.upper() in (
            "N/A",
            "[N/A]",
            "NOT SUPPORTED",
            "[NOT SUPPORTED]",
            "UNKNOWN ERROR",
            "[UNKNOWN ERROR]",
            "INSUFFICIENT PERMISSIONS",
            "[INSUFFICIENT PERMISSIONS]",
        ):
            return None
        return s

    if isinstance(nv_smi, dict):
        nv_name = _clean_nv(nv_smi.get("name"))
        if nv_name:
            nv_parts: list[str] = [_esc(nv_name)]
            nv_temp = _clean_nv(nv_smi.get("temp_c"))
            nv_fan = _clean_nv(nv_smi.get("fan_speed_pct"))
            nv_util = _clean_nv(nv_smi.get("utilization_pct"))
            nv_pstate = _clean_nv(nv_smi.get("pstate"))
            nv_pwr = _clean_nv(nv_smi.get("power_draw_w"))
            nv_lim = _clean_nv(nv_smi.get("power_limit_w"))
            nv_th = _clean_nv(nv_smi.get("thermal_throttl"))

            if nv_temp is not None:
                nv_parts.append(f"Temp: <code>{_esc(nv_temp)} °C</code>")
            if nv_fan is not None:
                nv_parts.append(f"Fan: <code>{_esc(nv_fan)}%</code>")
            if nv_util is not None:
                ps_txt = f" ({_esc(nv_pstate)})" if nv_pstate else ""
                nv_parts.append(f"Util: <code>{_esc(nv_util)}%</code>{ps_txt}")
            elif nv_pstate:
                nv_parts.append(f"State: <code>{_esc(nv_pstate)}</code>")
            if nv_pwr is not None:
                if nv_lim is not None:
                    nv_parts.append(f"Power: <code>{_esc(nv_pwr)}W / {_esc(nv_lim)}W</code>")
                else:
                    nv_parts.append(f"Power: <code>{_esc(nv_pwr)}W</code>")
            if nv_th is not None:
                th_low = nv_th.lower()
                th_cls = "bad" if th_low == "active" else ("ok" if th_low == "not active" else "info")
                nv_parts.append(f"Thermal Throttle: <span class='pill {th_cls}'>{_esc(nv_th)}</span>")
            telemetry_lines.append(f"<p><strong>NVIDIA GPU Telemetry:</strong> {' · '.join(nv_parts)}</p>")

    telemetry_html = ""
    if telemetry_lines:
        telemetry_html = (
            "".join(telemetry_lines)
            + "<p class='muted'>Note: Stock Windows does not expose per-core CPU temps, CPU package wattage (RAPL), or motherboard fan RPMs — use HWiNFO64 (Sensors-only) for deep thermal/wattage logging.</p>"
        )

    # Drivers Table
    drv_rows = []
    for dr in drivers:
        st = str(dr.get("status", "OK"))
        cls = "warn" if st.startswith("AGING") else ("info" if st.startswith(("Inbox", "Stub", "OEM-Managed")) else "ok")
        g_txt = str(dr.get("guidance") or "").strip()
        dev_cell = _esc(dr.get("device"))
        if g_txt:
            dev_cell += f"<div class='muted' style='font-size:0.8rem;'>{_esc(g_txt)}</div>"
        drv_rows.append(
            f"<tr><td>{_esc(dr.get('role'))}</td><td>{dev_cell}</td>"
            f"<td><code>{_esc(dr.get('driver_version'))}</code></td><td>{_esc(dr.get('driver_date'))}</td>"
            f"<td><span class='pill {cls}'>{_esc(st)}</span></td></tr>"
        )
    drivers_html = (
        "<table><thead><tr><th>Role</th><th>Device</th><th>Version</th><th>Date</th><th>Status</th></tr></thead>"
        f"<tbody>{''.join(drv_rows)}</tbody></table>"
        if drv_rows
        else "<p class='muted'>No signed driver inventory recorded in this snapshot.</p>"
    )

    # Wi-Fi & USB Health
    ndis_count = len(usb_wifi.get("oem_ndis_filters") or [])
    wifi_summary = (
        f"<p><strong>USB/Wi-Fi Telemetry:</strong> USB hub power-off count: <code>{_esc(usb_wifi.get('usb_hub_power_off_count', 0))}</code> · "
        f"OEM NDIS filters: <code>{ndis_count}</code> · "
        f"72h WLAN-4003 resets: <code>{_esc(wifi72.get('wlan_4003_count', 0))}</code> · "
        f"72h Wi-Fi firmware crashes: <code>{_esc(wifi72.get('firmware_crash_count', 0))}</code> · "
        f"PnP errors: <code>{len(pnp_errors)}</code></p>"
    )

    # Task Manager & Security Hygiene
    ram_items = "".join(
        f"<li><code>{_esc(p.get('name'))}</code> — {_esc(p.get('ram_mb'))} MB ({_esc(p.get('instances', 1))} proc)</li>"
        for p in (proc_sum.get("top_ram") or [])
    )
    cpu_items = "".join(
        f"<li><code>{_esc(p.get('name'))}</code> — {_esc(p.get('cpu_sec'))}s CPU ({_esc(p.get('ram_mb'))} MB)</li>"
        for p in (proc_sum.get("top_cpu") or [])
    )
    raw_av = (sec.get("defender") or {}).get("active_antivirus")
    if isinstance(raw_av, str):
        av_list = raw_av.strip() or "Not reported"
    elif isinstance(raw_av, list):
        av_list = ", ".join(str(x) for x in raw_av if x) or "Not reported"
    else:
        av_list = "Not reported"

    # Legacy v1 snapshot metric fallbacks when metrics block is absent
    running_svcs_val = metrics.get("running_services")
    if running_svcs_val is None:
        running_svcs_val = sum(1 for s in (active.get("services") or []) if s and str(s.get("state", "")).lower() == "running")
    appx_cnt_val = metrics.get("appx_count")
    if appx_cnt_val is None:
        appx_cnt_val = len(active.get("appx") or [])
    startup_cnt_val = metrics.get("startup_count")
    if startup_cnt_val is None:
        startup_cnt_val = sum(1 for r in (active.get("startup") or []) if r and r.get("enabled", True) is not False)
    sec_alerts = int(sec.get("alert_count") or 0)
    sec_cls = "ok" if sec_alerts == 0 else "bad"
    sec_details = []
    for m in sec.get("masquerading_bins") or []:
        sec_details.append(f"<li><strong>Masquerading system binary:</strong> <code>{_esc(m.get('name'))}</code> at <code>{_esc(m.get('path'))}</code></li>")
    for u in sec.get("unsigned_staging") or []:
        sec_details.append(f"<li><strong>Unsigned staging executable:</strong> <code>{_esc(u.get('name'))}</code> ({_esc(u.get('sig_status'))})</li>")
    for sc in sec.get("suspicious_scripts") or []:
        sec_details.append(f"<li><strong>Encoded/hidden script ({_esc(sc.get('source'))}):</strong> <code>{_esc(sc.get('command'))}</code></li>")
    for dw in sec.get("defender_warnings") or []:
        sec_details.append(f"<li><strong>Antivirus / Defender:</strong> {_esc(dw)}</li>")
    sec_list_html = f"<ul>{''.join(sec_details)}</ul>" if sec_details else "<p class='muted'>No process or persistence anomalies detected.</p>"

    # Traps List
    traps_html = (
        "<ul>" + "".join(f"<li>{_esc(t)}</li>" for t in traps) + "</ul>"
        if traps
        else "<p class='pill ok'>No hidden performance traps or warnings detected!</p>"
    )

    deduction_html = (
        "<p class='muted'>Score factors: " + " · ".join(_esc(d) for d in health["deductions"]) + "</p>"
        if health["deductions"]
        else "<p class='muted'>Zero deductions — clean hardware, drivers, and hygiene checks.</p>"
    )

    any_degraded = bool(active.get("degraded") or (snapshot.get("degraded") if after is not None else False))
    degraded_banner = (
        "<div class='callout warn' style='margin-bottom:16px;'><strong>Degraded Snapshot:</strong> "
        "Core Windows CIM/WMI collectors were unavailable when at least one audit snapshot was captured (e.g., restricted sandbox). "
        "Re-run <code>tools\\audit.ps1</code> in an Administrator PowerShell before comparing or tuning.</div>"
        if any_degraded
        else ""
    )

    return f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>CleanYourPC v{_esc(version)} — Offline PC Health Scorecard</title>
<style>
  :root {{
    --bg: #0f1419; --card: #161d26; --border: #263140; --text: #e6edf3; --muted: #8b949e;
    --accent: #38bdf8; --ok: #2ea44f; --warn: #d29922; --bad: #f85149;
  }}
  * {{ box-sizing: border-box; }}
  body {{ margin: 0; padding: 24px; background: var(--bg); color: var(--text); font-family: system-ui, -apple-system, Segoe UI, Roboto, sans-serif; line-height: 1.5; }}
  .wrap {{ max-width: 1080px; margin: 0 auto; }}
  header {{ display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 16px; margin-bottom: 20px; border-bottom: 1px solid var(--border); padding-bottom: 16px; }}
  h1 {{ margin: 0; font-size: 1.5rem; }}
  h2 {{ margin: 0 0 12px 0; font-size: 1.1rem; color: var(--accent); }}
  .score-box {{ display: flex; align-items: center; gap: 12px; background: var(--card); border: 1px solid var(--border); border-radius: 12px; padding: 10px 16px; }}
  .score-num {{ font-size: 2rem; font-weight: 700; }}
  .grid {{ display: grid; grid-template-columns: repeat(auto-fit, minmax(170px, 1fr)); gap: 12px; margin-bottom: 18px; }}
  .stat {{ background: var(--card); border: 1px solid var(--border); border-radius: 10px; padding: 12px 14px; }}
  .stat .label {{ font-size: 0.78rem; color: var(--muted); text-transform: uppercase; letter-spacing: .04em; }}
  .stat .val {{ font-size: 1.25rem; font-weight: 600; margin-top: 4px; }}
  .card {{ background: var(--card); border: 1px solid var(--border); border-radius: 12px; padding: 16px 18px; margin-bottom: 16px; }}
  .cols {{ display: grid; grid-template-columns: repeat(auto-fit, minmax(280px, 1fr)); gap: 16px; }}
  table {{ width: 100%; border-collapse: collapse; font-size: 0.9rem; }}
  th, td {{ text-align: left; padding: 8px 10px; border-bottom: 1px solid var(--border); }}
  th {{ color: var(--muted); font-weight: 600; }}
  code {{ background: #0b1016; padding: 2px 6px; border-radius: 5px; font-size: 0.85em; }}
  .pill {{ display: inline-block; padding: 2px 9px; border-radius: 999px; font-size: 0.78rem; font-weight: 600; }}
  .pill.ok {{ background: rgba(46,164,79,.18); color: #56d364; border: 1px solid rgba(46,164,79,.4); }}
  .pill.warn {{ background: rgba(210,153,34,.18); color: #e3b341; border: 1px solid rgba(210,153,34,.4); }}
  .pill.bad {{ background: rgba(248,81,73,.18); color: #ff7b72; border: 1px solid rgba(248,81,73,.4); }}
  .pill.info {{ background: rgba(56,189,248,.16); color: #79c0ff; border: 1px solid rgba(56,189,248,.35); }}
  .callout {{ padding: 10px 14px; border-radius: 8px; margin-top: 10px; font-size: 0.92rem; }}
  .callout.warn {{ background: rgba(210,153,34,.12); border: 1px solid rgba(210,153,34,.4); }}
  .muted {{ color: var(--muted); font-size: 0.88rem; }}
  ul {{ margin: 8px 0 0 18px; padding: 0; }}
  li {{ margin-bottom: 6px; }}
  footer {{ text-align: center; color: var(--muted); font-size: 0.82rem; margin-top: 24px; }}
</style>
</head>
<body>
<div class="wrap">
  <header>
    <div>
      <h1>CleanYourPC Health Scorecard</h1>
      <div class="muted">{_esc(hw_title)} {s0ix_badge} · {_esc(os_title)} · Captured {_esc(captured)}</div>
    </div>
    <div class="score-box">
      <div class="score-num">{health['score']}</div>
      <div>
        <span class="pill {health['badge_class']}">{_esc(health['grade'])}</span>
        <div class="muted">Offline Score / 100</div>
      </div>
    </div>
  </header>

  {degraded_banner}
  <div class="grid">
    <div class="stat"><div class="label">Idle Free RAM</div><div class="val">{_esc(metrics.get('ram_free_gb'))} / {_esc(metrics.get('ram_total_gb', hw.get('ram_gb')))} GB</div></div>
    <div class="stat"><div class="label">C: Free Space</div><div class="val">{_esc(metrics.get('c_free_gb'))} GB ({_esc(metrics.get('c_free_pct'))}%)</div></div>
    <div class="stat"><div class="label">Running Services</div><div class="val">{_esc(running_svcs_val)}</div></div>
    <div class="stat"><div class="label">Store Apps (Appx)</div><div class="val">{_esc(appx_cnt_val)}</div></div>
    <div class="stat"><div class="label">Active Startups</div><div class="val">{_esc(startup_cnt_val)}</div></div>
  </div>

  {compare_html}

  <section class="card">
    <h2>Hidden Performance Traps &amp; Advisories ({len(traps)})</h2>
    {traps_html}
    {deduction_html}
  </section>

  <section class="card">
    <h2>Hardware Wear, Thermal Telemetry &amp; Video Decode Health</h2>
    {telemetry_html}
    {disks_table}
    {bat_html}
    {codec_html}
  </section>

  <section class="card">
    <h2>Offline Driver Health &amp; Wi-Fi / USB Telemetry</h2>
    {wifi_summary}
    {drivers_html}
  </section>

  <section class="card">
    <h2>Task Manager Snapshot &amp; Read-Only Security Hygiene</h2>
    <div class="cols">
      <div>
        <strong>Top RAM Processes</strong>
        <ul>{ram_items or "<li class='muted'>Not recorded</li>"}</ul>
      </div>
      <div>
        <strong>Top CPU Processes</strong>
        <ul>{cpu_items or "<li class='muted'>Not recorded</li>"}</ul>
      </div>
    </div>
    <p style="margin-top:14px;"><strong>Active Antivirus:</strong> {_esc(av_list)} · <span class="pill {sec_cls}">{sec_alerts} hygiene alert(s)</span></p>
    {sec_list_html}
    <p class="muted">Note: CleanYourPC's security hygiene check is 100% read-only, never auto-kills processes, and does not replace dedicated antivirus.</p>
  </section>

  <footer>Generated 100% offline by CleanYourPC v{_esc(version)} · Sanitized snapshot (no usernames, SIDs, IPs, MACs, or serials)</footer>
</div>
</body>
</html>
"""
