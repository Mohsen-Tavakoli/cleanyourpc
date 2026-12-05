"""Before-vs-after PC audit snapshot comparison and report rendering."""

from __future__ import annotations

import re
from typing import Any

from . import VERSION

_USER_SVC_SUFFIX_RE = re.compile(r"_[0-9a-fA-F]{4,}$")


def normalize_service_name(name: str) -> str:
    """Normalize per-user Windows service session suffixes (e.g. AarSvc_41c40 -> AarSvc_<session>)."""
    return _USER_SVC_SUFFIX_RE.sub("_<session>", name)


def compare_snapshots(before: dict[str, Any], after: dict[str, Any]) -> dict[str, Any]:
    """Compare a before and after audit snapshot JSON and compute metric & inventory deltas."""
    def _extract_metrics(snap: dict[str, Any]) -> dict[str, float | int | None]:
        m = snap.get("metrics") or {}
        running_svcs = m.get("running_services")
        if running_svcs is None:
            running_svcs = sum(
                1 for s in (snap.get("services") or []) if s and str(s.get("state", "")).lower() == "running"
            )
        appx_cnt = m.get("appx_count")
        if appx_cnt is None:
            appx_cnt = len(snap.get("appx") or [])
        startup_cnt = m.get("startup_count")
        if startup_cnt is None:
            startup_cnt = sum(
                1 for r in (snap.get("startup") or []) if r and r.get("enabled", True) is not False
            )
        return {
            "ram_free_gb": m.get("ram_free_gb"),
            "c_free_gb": m.get("c_free_gb"),
            "running_services": int(running_svcs),
            "appx_count": int(appx_cnt),
            "startup_count": int(startup_cnt),
        }

    bm = _extract_metrics(before)
    am = _extract_metrics(after)

    def _delta(b_val: float | int | None, a_val: float | int | None) -> float | int | None:
        if b_val is None or a_val is None:
            return None
        diff = a_val - b_val
        return round(diff, 2) if isinstance(diff, float) else diff

    b_appx = set(str(x) for x in (before.get("appx") or []) if x)
    a_appx = set(str(x) for x in (after.get("appx") or []) if x)
    removed_appx = sorted(b_appx - a_appx)

    b_svcs = {
        normalize_service_name(str(s["name"])): str(s.get("start_mode", "")).lower()
        for s in (before.get("services") or [])
        if s and s.get("name")
    }
    a_svcs = {
        normalize_service_name(str(s["name"])): str(s.get("start_mode", "")).lower()
        for s in (after.get("services") or [])
        if s and s.get("name")
    }
    disabled_services = sorted(
        name for name, prev_mode in b_svcs.items()
        if prev_mode != "disabled" and a_svcs.get(name) == "disabled"
    )
    manual_services = sorted(
        name for name, prev_mode in b_svcs.items()
        if prev_mode in {"auto", "automatic"} and a_svcs.get(name) == "manual"
    )

    b_tasks = {str(t["name"]): str(t.get("state", "")).lower() for t in (before.get("tasks") or []) if t and t.get("name")}
    a_tasks = {str(t["name"]): str(t.get("state", "")).lower() for t in (after.get("tasks") or []) if t and t.get("name")}
    disabled_tasks = sorted(
        name for name, prev_state in b_tasks.items()
        if prev_state != "disabled" and a_tasks.get(name) == "disabled"
    )

    b_startup = {str(r["name"]) for r in (before.get("startup") or []) if r and r.get("name") and r.get("enabled", True) is not False}
    a_startup = {str(r["name"]) for r in (after.get("startup") or []) if r and r.get("name") and r.get("enabled", True) is not False}
    removed_startup = sorted(b_startup - a_startup)

    b_traps = set(str(t) for t in (before.get("traps") or []) if t)
    a_traps = set(str(t) for t in (after.get("traps") or []) if t)
    resolved_traps = sorted(b_traps - a_traps)

    return {
        "degraded_warning": bool(before.get("degraded") or after.get("degraded")),
        "before_metrics": bm,
        "after_metrics": am,
        "deltas": {
            "ram_free_gb": _delta(bm["ram_free_gb"], am["ram_free_gb"]),
            "c_free_gb": _delta(bm["c_free_gb"], am["c_free_gb"]),
            "running_services": _delta(bm["running_services"], am["running_services"]),
            "appx_count": _delta(bm["appx_count"], am["appx_count"]),
            "startup_count": _delta(bm["startup_count"], am["startup_count"]),
        },
        "removed_appx": removed_appx,
        "disabled_services": disabled_services,
        "manual_services": manual_services,
        "disabled_tasks": disabled_tasks,
        "removed_startup": removed_startup,
        "resolved_traps": resolved_traps,
        "remaining_traps": sorted(a_traps),
    }


def format_delta(val: float | int | None, unit: str = "") -> str:
    if val is None:
        return "—"
    sign = "+" if val > 0 else ""
    return f"{sign}{val}{unit}"


def render_compare_markdown(diff: dict[str, Any]) -> str:
    bm, am, d = diff["before_metrics"], diff["after_metrics"], diff["deltas"]
    lines = [
        "## Measured Before vs. After",
        "",
    ]
    if diff.get("degraded_warning"):
        lines.extend(
            [
                "> **Warning:** One or both snapshots were marked `degraded` (CIM/WMI unavailable). Re-capture in an Administrator PowerShell for reliable deltas.",
                "",
            ]
        )
    lines.extend(
        [
            "| Metric | Before | After | Delta |",
            "|---|---:|---:|---|",
        ]
    )
    if bm["ram_free_gb"] is not None and am["ram_free_gb"] is not None:
        lines.append(
            f"| **Idle Free RAM** | `{bm['ram_free_gb']} GB` | `{am['ram_free_gb']} GB` | **{format_delta(d['ram_free_gb'], ' GB')}** |"
        )
    lines.append(
        f"| **Running Services** | `{bm['running_services']}` | `{am['running_services']}` | **{format_delta(d['running_services'])}** |"
    )
    lines.append(
        f"| **Non-Framework Appx** | `{bm['appx_count']}` | `{am['appx_count']}` | **{format_delta(d['appx_count'])}** |"
    )
    lines.append(
        f"| **Startup Entries** | `{bm['startup_count']}` | `{am['startup_count']}` | **{format_delta(d['startup_count'])}** |"
    )
    if bm["c_free_gb"] is not None and am["c_free_gb"] is not None:
        lines.append(
            f"| **C: Drive Free Space** | `{bm['c_free_gb']} GB` | `{am['c_free_gb']} GB` | **{format_delta(d['c_free_gb'], ' GB')}** |"
        )
    return "\n".join(lines)


def render_compare_text(diff: dict[str, Any], version: str = VERSION) -> str:
    bm, am, d = diff["before_metrics"], diff["after_metrics"], diff["deltas"]
    lines = [
        "=" * 72,
        f"CleanYourPC v{version} — Before vs. After Snapshot Comparison",
        "=" * 72,
    ]
    if diff.get("degraded_warning"):
        lines.append("  [WARN] One or both snapshots were marked degraded (CIM/WMI blocked). Re-capture in Admin PowerShell.")
    if bm["ram_free_gb"] is not None and am["ram_free_gb"] is not None:
        lines.append(
            f"  Idle Free RAM     : {bm['ram_free_gb']} GB -> {am['ram_free_gb']} GB ({format_delta(d['ram_free_gb'], ' GB')})"
        )
    lines.append(
        f"  Running Services  : {bm['running_services']} -> {am['running_services']} ({format_delta(d['running_services'])})"
    )
    lines.append(
        f"  Store Apps (Appx) : {bm['appx_count']} -> {am['appx_count']} ({format_delta(d['appx_count'])})"
    )
    lines.append(
        f"  Startup Entries   : {bm['startup_count']} -> {am['startup_count']} ({format_delta(d['startup_count'])})"
    )
    if bm["c_free_gb"] is not None and am["c_free_gb"] is not None:
        lines.append(
            f"  C: Free Space     : {bm['c_free_gb']} GB -> {am['c_free_gb']} GB ({format_delta(d['c_free_gb'], ' GB')})"
        )
    lines.extend(
        [
            "-" * 72,
            f"  Removed Appx      : {len(diff['removed_appx'])}",
            f"  Disabled Services : {len(diff['disabled_services'])}  |  Set to Manual: {len(diff['manual_services'])}",
            f"  Disabled Tasks    : {len(diff['disabled_tasks'])}",
            f"  Removed Startup   : {len(diff['removed_startup'])}",
            f"  Resolved Traps    : {len(diff['resolved_traps'])}",
        ]
    )
    return "\n".join(lines)
