"""Offline PC audit snapshot matcher against catalog, guardrails, and examples."""

from __future__ import annotations

import fnmatch
from pathlib import Path
from typing import Any

from . import CATALOG_DIR, EXAMPLES_DIR
from .catalog import (
    is_protected,
    load_catalog_items,
    load_examples_consensus,
    load_protected_rules,
    lookup_consensus,
)


def match_snapshot(
    snapshot: dict[str, Any],
    catalog_dir: Path = CATALOG_DIR,
    examples_dir: Path = EXAMPLES_DIR,
    include_unknown: bool = False,
) -> dict[str, Any]:
    """Match an offline PC snapshot against protected rules, catalog items, and examples."""
    protected_rules = load_protected_rules(catalog_dir)
    catalog_items = load_catalog_items(catalog_dir)
    consensus_stats, total_profiles = load_examples_consensus(examples_dir)
    os_tag = snapshot.get("os", {}).get("tag", "win11")

    services_list = snapshot.get("services") or []
    tasks_list = snapshot.get("tasks") or []
    startup_list = snapshot.get("startup") or []
    appx_list = snapshot.get("appx") or []

    service_modes = {
        str(s["name"]).lower(): str(s.get("start_mode", "")).lower()
        for s in services_list
        if s and s.get("name")
    }
    live_targets: dict[str, list[str]] = {
        "appx": [str(x) for x in appx_list if x],
        "service": [
            str(s["name"])
            for s in services_list
            if s and s.get("name") and str(s.get("start_mode", "")).lower() != "disabled"
        ],
        "task": [
            str(t["name"])
            for t in tasks_list
            if t and t.get("name") and str(t.get("state", "")).lower() != "disabled"
        ],
        "startup": [
            str(r["name"])
            for r in startup_list
            if r and r.get("name") and r.get("enabled", True) is not False
        ],
    }

    matches: list[dict[str, Any]] = []
    protected_hits: list[dict[str, str]] = []
    seen: set[str] = set()
    matched_appx: set[str] = set()
    matched_startup: set[str] = set()

    for item_type, names in live_targets.items():
        for name in names:
            prot_reason = is_protected(item_type, name, protected_rules)
            if prot_reason:
                protected_hits.append({"type": item_type, "target": name, "reason": prot_reason})

    for cat in catalog_items:
        cat_os = cat.get("os", ["win10", "win11"])
        if os_tag not in cat_os:
            continue
        ctype = cat["type"].lower()
        pat = cat["pattern"].lower()
        svc_action = str(cat.get("service_action", "disable")).lower() if ctype == "service" else "disable"
        for target in live_targets.get(ctype, []):
            if not fnmatch.fnmatchcase(target.lower(), pat):
                continue
            if ctype == "service" and svc_action == "manual":
                if service_modes.get(target.lower(), "") not in {"auto", "automatic"}:
                    continue
            dedup = f"{ctype}:{target.lower()}"
            if dedup in seen:
                continue
            seen.add(dedup)
            if ctype == "appx":
                matched_appx.add(target.lower())
            elif ctype == "startup":
                matched_startup.add(target.lower())

            if is_protected(ctype, target, protected_rules):
                continue

            dis_cnt, kept_cnt, note = lookup_consensus(ctype, target, consensus_stats)
            matches.append(
                {
                    "type": ctype,
                    "target": target,
                    "service_action": svc_action,
                    "name": cat["name"],
                    "category": cat["category"],
                    "tier": cat["tier"],
                    "description": cat["description"],
                    "impact": cat["impact"],
                    "learn_more": cat.get("learn_more", ""),
                    "needs_admin": bool(cat.get("needs_admin", False)),
                    "disabled_in_profiles": dis_cnt,
                    "kept_in_profiles": kept_cnt,
                    "total_profiles": total_profiles,
                    "profile_note": note,
                }
            )

    if include_unknown:
        for app_name in live_targets["appx"]:
            low = app_name.lower()
            if low in matched_appx:
                continue
            if low.startswith(("microsoftwindows.", "windows.")):
                continue
            if is_protected("appx", app_name, protected_rules):
                continue
            matches.append(
                {
                    "type": "appx",
                    "target": app_name,
                    "name": f"Uncataloged App: {app_name}",
                    "category": "Uncataloged Installed Apps (Review Carefully)",
                    "tier": "optional",
                    "description": "Installed Store app not yet listed in CleanYourPC catalog.",
                    "impact": "Only remove if you recognize this app and do not use it.",
                    "needs_admin": False,
                    "disabled_in_profiles": 0,
                    "kept_in_profiles": 0,
                    "total_profiles": total_profiles,
                    "profile_note": "",
                }
            )

        for st_name in live_targets["startup"]:
            low = st_name.lower()
            if low in matched_startup:
                continue
            if any(
                k in low
                for k in (
                    "securityhealth",
                    "rtkaud",
                    "norton",
                    "bitdefender",
                    "kaspersky",
                    "defender",
                    "eset",
                    "malwarebytes",
                )
            ):
                continue
            if is_protected("startup", st_name, protected_rules):
                continue
            matches.append(
                {
                    "type": "startup",
                    "target": st_name,
                    "name": f"Uncataloged Startup: {st_name}",
                    "category": "Uncataloged Startup Entries (Review Carefully)",
                    "tier": "optional",
                    "description": "Auto-start registry entry not yet listed in CleanYourPC catalog.",
                    "impact": "Disables auto-start only; does not uninstall the program.",
                    "needs_admin": False,
                    "disabled_in_profiles": 0,
                    "kept_in_profiles": 0,
                    "total_profiles": total_profiles,
                    "profile_note": "",
                }
            )

    matches.sort(
        key=lambda m: (
            2 if m["category"].startswith("Uncataloged") else (0 if m["tier"] == "safe" else 1),
            m["category"],
            m["name"],
            m["target"],
        )
    )
    return {
        "os": snapshot.get("os") or {},
        "hardware": snapshot.get("hardware") or {},
        "total_profiles": total_profiles,
        "matches": matches,
        "protected_hits": protected_hits,
        "traps": snapshot.get("traps") or [],
    }
