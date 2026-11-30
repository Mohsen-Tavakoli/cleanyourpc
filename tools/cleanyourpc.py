#!/usr/bin/env python3
"""CleanYourPC — Zero-Dependency Python 3 Offline Matcher, Validator & Interactive CLI.

Works completely offline with Python 3 standard library only (Windows, macOS, Linux).

Subcommands:
    validate                 Validate catalog JSONs, tweaks.json, examples profiles, and guardrails.
    match <snapshot.json>    Cross-reference a saved PC audit snapshot against catalog/ and examples/.
    interactive <snap.json>  Walk 1-by-1 through bloat found in a snapshot and export a custom debloat.txt.
"""

from __future__ import annotations

import argparse
import fnmatch
import json
import sys
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parents[1]
CATALOG_DIR = REPO_ROOT / "catalog"
EXAMPLES_DIR = REPO_ROOT / "examples"
_VERSION_FILE = REPO_ROOT / "VERSION"
VERSION = _VERSION_FILE.read_text(encoding="utf-8").strip() if _VERSION_FILE.is_file() else "0.5.1"

VALID_ITEM_TYPES = {"appx", "service", "task", "startup"}
VALID_PROFILE_TYPES = VALID_ITEM_TYPES | {"tweak"}
VALID_TIERS = {"safe", "optional"}
VALID_OS = {"win10", "win11"}
VALID_TWEAK_KINDS = {"registry", "power_ac"}
VALID_SERVICE_ACTIONS = {"disable", "manual"}


def load_protected_rules(catalog_dir: Path = CATALOG_DIR) -> list[dict[str, str]]:
    """Load hard-blocked safety guardrail rules from catalog/protected.json."""
    path = catalog_dir / "protected.json"
    if not path.is_file():
        raise FileNotFoundError(f"Missing required safety guardrails file: {path}")
    data = json.loads(path.read_text(encoding="utf-8"))
    rules = data.get("rules", [])
    if not isinstance(rules, list) or not rules:
        raise ValueError(f"{path}: 'rules' must be a non-empty list")
    return rules


def is_protected(item_type: str, target_name: str, rules: list[dict[str, str]]) -> str | None:
    """Return the protection reason if target_name matches any protected rule, else None."""
    t_norm = item_type.strip().lower()
    name_norm = target_name.strip().lower()
    for rule in rules:
        if rule.get("type", "").strip().lower() != t_norm:
            continue
        pat = rule.get("pattern", "").strip().lower()
        if pat and fnmatch.fnmatchcase(name_norm, pat):
            return rule.get("reason", "Protected by CleanYourPC safety guardrails.")
    return None


def load_catalog_items(catalog_dir: Path = CATALOG_DIR) -> list[dict[str, Any]]:
    """Load all catalog bloat entries from catalog/**/*.json (excluding protected/tweaks)."""
    items: list[dict[str, Any]] = []
    for path in sorted(catalog_dir.rglob("*.json")):
        if path.name in {"protected.json", "tweaks.json"}:
            continue
        data = json.loads(path.read_text(encoding="utf-8"))
        for entry in data.get("items", []):
            entry_copy = dict(entry)
            entry_copy["_source"] = str(path.relative_to(catalog_dir))
            items.append(entry_copy)
    return items


def load_tweaks_catalog(catalog_dir: Path = CATALOG_DIR) -> list[dict[str, Any]]:
    """Load universal Windows tweaks from catalog/tweaks.json."""
    path = catalog_dir / "tweaks.json"
    if not path.is_file():
        return []
    data = json.loads(path.read_text(encoding="utf-8"))
    return list(data.get("tweaks", []))


def parse_debloat_list(text: str) -> tuple[dict[str, str], dict[str, str]]:
    """Parse a CleanYourPC debloat.txt into (disabled_map, kept_map)."""
    disabled: dict[str, str] = {}
    kept: dict[str, str] = {}

    for raw in text.splitlines():
        line = raw.strip()
        if not line:
            continue
        commented = False
        if line.startswith("#"):
            commented = True
            line = line[1:].strip()

        note = ""
        if "#" in line:
            left, right = line.split("#", 1)
            line = left.strip()
            note = right.strip()

        if ":" not in line or " " in line:
            continue
        item_type, target = line.split(":", 1)
        item_type = item_type.strip().lower()
        target = target.strip()
        if item_type not in VALID_PROFILE_TYPES or not target:
            continue

        key = f"{item_type}:{target.lower()}"
        bucket = kept if commented else disabled
        if key not in bucket:
            bucket[key] = note

    return disabled, kept


def load_examples_consensus(examples_dir: Path = EXAMPLES_DIR) -> tuple[dict[str, dict[str, Any]], int]:
    """Read all examples/**/debloat*.txt (excluding _template) and aggregate offline consensus."""
    stats: dict[str, dict[str, Any]] = {}
    if not examples_dir.is_dir():
        return stats, 0
    files = sorted(
        p for p in examples_dir.rglob("debloat*.txt") if "_template" not in p.parts
    )

    for path in files:
        disabled, kept = parse_debloat_list(path.read_text(encoding="utf-8-sig"))
        for key, note in disabled.items():
            rec = stats.setdefault(key, {"disabled": 0, "kept": 0, "note": note})
            rec["disabled"] += 1
            if not rec["note"] and note:
                rec["note"] = note
        for key, note in kept.items():
            rec = stats.setdefault(key, {"disabled": 0, "kept": 0, "note": note})
            rec["kept"] += 1
            if not rec["note"] and note:
                rec["note"] = note

    return stats, len(files)


def lookup_consensus(
    item_type: str,
    target_name: str,
    stats: dict[str, dict[str, Any]],
) -> tuple[int, int, str]:
    """Return (disabled_count, kept_count, note) for a given type + target name."""
    prefix = f"{item_type.lower()}:"
    exact_key = f"{prefix}{target_name.lower()}"
    if exact_key in stats:
        rec = stats[exact_key]
        return rec["disabled"], rec["kept"], rec["note"]

    for key, rec in stats.items():
        if not key.startswith(prefix):
            continue
        pat = key[len(prefix):]
        if fnmatch.fnmatchcase(target_name.lower(), pat):
            return rec["disabled"], rec["kept"], rec["note"]

    return 0, 0, ""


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

    service_modes = {
        str(s["name"]).lower(): str(s.get("start_mode", "")).lower()
        for s in snapshot.get("services", [])
        if s.get("name")
    }
    live_targets: dict[str, list[str]] = {
        "appx": [str(x) for x in snapshot.get("appx", [])],
        "service": [
            str(s["name"])
            for s in snapshot.get("services", [])
            if str(s.get("start_mode", "")).lower() != "disabled"
        ],
        "task": [
            str(t["name"])
            for t in snapshot.get("tasks", [])
            if str(t.get("state", "")).lower() != "disabled"
        ],
        "startup": [str(r["name"]) for r in snapshot.get("startup", [])],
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
            if any(k in low for k in ("securityhealth", "rtkaud", "norton", "bitdefender", "kaspersky", "defender", "eset", "malwarebytes")):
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
        "os": snapshot.get("os", {}),
        "hardware": snapshot.get("hardware", {}),
        "total_profiles": total_profiles,
        "matches": matches,
        "protected_hits": protected_hits,
        "traps": snapshot.get("traps", []),
    }


def validate_repo(catalog_dir: Path = CATALOG_DIR, examples_dir: Path = EXAMPLES_DIR) -> list[str]:
    """Validate all catalog JSONs, tweaks.json, and example profiles; return error strings."""
    errors: list[str] = []

    try:
        protected_rules = load_protected_rules(catalog_dir)
    except Exception as exc:
        return [f"protected.json error: {exc}"]

    for idx, rule in enumerate(protected_rules):
        if rule.get("type") not in VALID_ITEM_TYPES:
            errors.append(f"protected.json rule #{idx}: invalid type '{rule.get('type')}'")
        if not rule.get("pattern") or not rule.get("reason"):
            errors.append(f"protected.json rule #{idx}: pattern and reason are required")

    seen_ids: set[str] = set()
    for path in sorted(catalog_dir.rglob("*.json")):
        if path.name in {"protected.json", "tweaks.json"}:
            continue
        rel = path.relative_to(catalog_dir)
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except Exception as exc:
            errors.append(f"{rel}: invalid JSON ({exc})")
            continue

        items = data.get("items")
        if not isinstance(items, list):
            errors.append(f"{rel}: 'items' must be a list")
            continue

        for idx, it in enumerate(items):
            item_id = it.get("id", "")
            if not item_id:
                errors.append(f"{rel} item #{idx}: missing 'id'")
            elif item_id in seen_ids:
                errors.append(f"{rel} item #{idx}: duplicate id '{item_id}'")
            else:
                seen_ids.add(item_id)

            itype = it.get("type")
            if itype not in VALID_ITEM_TYPES:
                errors.append(f"{rel} ({item_id}): invalid type '{itype}'")
            if "service_action" in it:
                if itype != "service":
                    errors.append(f"{rel} ({item_id}): 'service_action' is only valid for type 'service'")
                elif it.get("service_action") not in VALID_SERVICE_ACTIONS:
                    errors.append(f"{rel} ({item_id}): invalid service_action '{it.get('service_action')}'")
            if it.get("tier") not in VALID_TIERS:
                errors.append(f"{rel} ({item_id}): invalid tier '{it.get('tier')}'")
            for req_field in ("pattern", "name", "category", "description", "impact"):
                if not it.get(req_field):
                    errors.append(f"{rel} ({item_id}): missing required field '{req_field}'")
            if "learn_more" in it and (not isinstance(it["learn_more"], str) or not it["learn_more"].strip()):
                errors.append(f"{rel} ({item_id}): 'learn_more' must be a non-empty string")
            os_list = it.get("os", [])
            if not isinstance(os_list, list) or not os_list or not set(os_list).issubset(VALID_OS):
                errors.append(f"{rel} ({item_id}): invalid os list '{os_list}'")

            if itype in VALID_ITEM_TYPES and it.get("pattern"):
                prot = is_protected(itype, it["pattern"].replace("*", ""), protected_rules)
                if prot:
                    errors.append(f"{rel} ({item_id}): collides with protected.json ({prot})")

    # Validate catalog/tweaks.json
    tweaks_path = catalog_dir / "tweaks.json"
    if tweaks_path.is_file():
        try:
            tweaks = load_tweaks_catalog(catalog_dir)
        except Exception as exc:
            errors.append(f"tweaks.json: invalid JSON ({exc})")
            tweaks = []
        for idx, tw in enumerate(tweaks):
            tid = tw.get("id", "")
            if not tid or not tid.startswith("tweak:"):
                errors.append(f"tweaks.json #{idx}: id must start with 'tweak:'")
            elif tid in seen_ids:
                errors.append(f"tweaks.json #{idx}: duplicate id '{tid}'")
            else:
                seen_ids.add(tid)

            if tw.get("tier") not in VALID_TIERS:
                errors.append(f"tweaks.json ({tid}): invalid tier '{tw.get('tier')}'")
            os_list = tw.get("os", [])
            if not isinstance(os_list, list) or not os_list or not set(os_list).issubset(VALID_OS):
                errors.append(f"tweaks.json ({tid}): invalid os list '{os_list}'")
            kind = tw.get("kind")
            if kind not in VALID_TWEAK_KINDS:
                errors.append(f"tweaks.json ({tid}): invalid kind '{kind}'")
            for req_field in ("name", "category", "description", "impact"):
                if not tw.get(req_field):
                    errors.append(f"tweaks.json ({tid}): missing '{req_field}'")
            if "learn_more" in tw and (not isinstance(tw["learn_more"], str) or not tw["learn_more"].strip()):
                errors.append(f"tweaks.json ({tid}): 'learn_more' must be a non-empty string")
            for bfield in ("min_build", "max_build"):
                if bfield in tw and (not isinstance(tw[bfield], int) or isinstance(tw[bfield], bool) or tw[bfield] <= 0):
                    errors.append(f"tweaks.json ({tid}): '{bfield}' must be a positive integer")
            if kind == "registry":
                actions = tw.get("actions", [])
                if not isinstance(actions, list) or not actions:
                    errors.append(f"tweaks.json ({tid}): registry tweak must have non-empty 'actions'")
            elif kind == "power_ac":
                for f in ("subgroup", "setting"):
                    if not tw.get(f):
                        errors.append(f"tweaks.json ({tid}): power_ac tweak missing '{f}'")

    # Validate examples/**/debloat*.txt (excluding _template) do not disable protected targets
    if examples_dir.is_dir():
        for ex_file in sorted(examples_dir.rglob("debloat*.txt")):
            if "_template" in ex_file.parts:
                continue
            disabled, _ = parse_debloat_list(ex_file.read_text(encoding="utf-8-sig"))
            for key in disabled:
                itype, target = key.split(":", 1)
                if itype == "tweak":
                    continue
                prot = is_protected(itype, target, protected_rules)
                if prot:
                    errors.append(
                        f"{ex_file.relative_to(examples_dir)}: disables protected target '{key}' ({prot})"
                    )

    return errors


def cmd_validate(_args: argparse.Namespace) -> int:
    errors = validate_repo()
    if errors:
        print(f"VALIDATION FAILED ({len(errors)} error(s)):", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1
    items = load_catalog_items()
    tweaks = load_tweaks_catalog()
    rules = load_protected_rules()
    _, total_profiles = load_examples_consensus()
    print(
        f"OK: {len(items)} catalog items, {len(tweaks)} universal tweaks, "
        f"{len(rules)} hard-protected rules, {total_profiles} example profile(s) validated cleanly."
    )
    return 0


def cmd_match(args: argparse.Namespace) -> int:
    snap_path = Path(args.snapshot)
    if not snap_path.is_file():
        print(f"Snapshot file not found: {snap_path}", file=sys.stderr)
        return 2
    snapshot = json.loads(snap_path.read_text(encoding="utf-8-sig"))
    result = match_snapshot(snapshot, include_unknown=args.include_unknown)

    if args.json:
        print(json.dumps(result, indent=2))
        return 0

    hw = result["hardware"]
    os_info = result["os"]
    print("=" * 72)
    print("CleanYourPC Offline Snapshot Match Report")
    print("=" * 72)
    print(f"OS       : {os_info.get('caption', 'Windows')} (Build {os_info.get('build', '?')})")
    print(f"Hardware : {hw.get('vendor', '?')} {hw.get('model', '?')} ({hw.get('ram_gb', '?')} GB RAM)")
    print(f"Shielded : {len(result['protected_hits'])} protected OS/AV/hardware/controller items")
    print(f"Matches  : {len(result['matches'])} actionable items")
    print("-" * 72)

    if not result["matches"]:
        print("No active catalog bloat items found in this snapshot!")
    else:
        for idx, m in enumerate(result["matches"], 1):
            tier = m["tier"].upper()
            adm = " [ADMIN]" if m["needs_admin"] else ""
            prof = f"profiles={m['disabled_in_profiles']}d/{m['kept_in_profiles']}k"
            print(f"{idx:2d}. [{tier:<8}] [{m['type'].upper():<7}] {m['name']} ({m['target']}){adm}")
            print(f"    Category: {m['category']} | {prof}")
            print(f"    Impact  : {m['impact']}")

    if result["traps"]:
        print("\nHidden Performance Traps Detected:")
        for trap in result["traps"]:
            print(f"  [TIP] {trap}")

    return 0


def print_beginners_guide() -> None:
    print("=" * 72)
    print(f"CleanYourPC v{VERSION} — Offline Beginner's Guide & Plain-English Glossary")
    print("=" * 72)
    print("ITEM TYPES:")
    print("  APPX     : Preinstalled Windows Store app (reinstallable from Microsoft Store).")
    print("  SERVICE  : Background Windows program ('Manual' = starts only on demand).")
    print("  TASK     : Scheduled timer job (disabling stops background runs; deletes nothing).")
    print("  STARTUP  : Auto-launch entry at sign-in (removing does not uninstall the app).")
    print("  TWEAK    : Official Windows setting or AC power fix (exact prior state saved).")
    print("\nSAFETY TIERS:")
    print("  [SAFE]      : Recommended for most PCs (telemetry, ads, promo clutter).")
    print("  [OPTIONAL]  : Personal preference — press Enter to safely Keep.")
    print("  [PROTECTED] : Hard-blocked automatically (OS core, AV, controllers, OEM drivers).")
    print("\nUNDO ANYTIME:")
    print("  Run CleanYourPC.bat -> [5] Restore From Backup (or .\\tools\\restore.ps1).")
    print("=" * 72)


def print_item_info_card(item: dict[str, Any]) -> None:
    itype = item.get("type", "")
    svc_act = item.get("service_action", "disable")
    if itype == "appx":
        type_text = "Store App (Appx): Preinstalled Store app; removing frees clutter without touching personal files."
        undo_text = "Restore From Backup (offline re-register if cached) or reinstall from Microsoft Store."
    elif itype == "service" and svc_act == "manual":
        type_text = "Windows Service (Set to Manual): Stops wasting RAM at boot, but starts on demand if needed."
        undo_text = "Restore From Backup (as Admin) restores exact original startup mode."
    elif itype == "service":
        type_text = "Windows Service (Disable): Background component; stays installed and 1-click reversible."
        undo_text = "Restore From Backup (as Admin) restores exact original startup mode."
    elif itype == "task":
        type_text = "Scheduled Task: Background timer job; disabling stops automatic runs without deleting files."
        undo_text = "Restore From Backup automatically re-enables the task."
    elif itype == "startup":
        type_text = "Startup Entry: Auto-launches at sign-in; removing only stops auto-start."
        undo_text = "Restore From Backup restores the exact Registry Run entry."
    else:
        type_text = "Windows Setting / Tweak: Official setting with exact previous value saved."
        undo_text = "Restore From Backup reverts exact previous registry/power values."

    guidance = (
        "SAFE (Recommended for most PCs) — low risk, no impact on core Windows, Wi-Fi, or hardware."
        if item.get("tier") == "safe"
        else "OPTIONAL (Personal preference) — keep if you use this app/feature; press Enter to safely Keep."
    )
    print("\n  +--- OFFLINE INFO CARD ----------------------------------------------+")
    print(f"  | Item        : {item['name']}")
    print(f"  | What type?  : {type_text}")
    print(f"  | Guidance    : {guidance}")
    if item.get("learn_more"):
        print(f"  | Good to know: {item['learn_more']}")
    print(f"  | How to undo : {undo_text}")
    print(f"  | Technical   : {item['type']}:{item['target']}")
    print("  +--------------------------------------------------------------------+\n")


def compare_snapshots(before: dict[str, Any], after: dict[str, Any]) -> dict[str, Any]:
    """Compare a before and after audit snapshot JSON and compute metric & inventory deltas."""
    def _extract_metrics(snap: dict[str, Any]) -> dict[str, float | int | None]:
        m = snap.get("metrics") or {}
        running_svcs = m.get("running_services")
        if running_svcs is None:
            running_svcs = sum(
                1 for s in snap.get("services", []) if str(s.get("state", "")).lower() == "running"
            )
        appx_cnt = m.get("appx_count")
        if appx_cnt is None:
            appx_cnt = len(snap.get("appx", []))
        startup_cnt = m.get("startup_count")
        if startup_cnt is None:
            startup_cnt = len(snap.get("startup", []))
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

    b_appx = set(str(x) for x in before.get("appx", []))
    a_appx = set(str(x) for x in after.get("appx", []))
    removed_appx = sorted(b_appx - a_appx)

    b_svcs = {str(s["name"]): str(s.get("start_mode", "")).lower() for s in before.get("services", []) if s.get("name")}
    a_svcs = {str(s["name"]): str(s.get("start_mode", "")).lower() for s in after.get("services", []) if s.get("name")}
    disabled_services = sorted(
        name for name, prev_mode in b_svcs.items()
        if prev_mode != "disabled" and a_svcs.get(name) == "disabled"
    )
    manual_services = sorted(
        name for name, prev_mode in b_svcs.items()
        if prev_mode in {"auto", "automatic"} and a_svcs.get(name) == "manual"
    )

    b_tasks = {str(t["name"]): str(t.get("state", "")).lower() for t in before.get("tasks", []) if t.get("name")}
    a_tasks = {str(t["name"]): str(t.get("state", "")).lower() for t in after.get("tasks", []) if t.get("name")}
    disabled_tasks = sorted(
        name for name, prev_state in b_tasks.items()
        if prev_state != "disabled" and a_tasks.get(name) == "disabled"
    )

    b_startup = {str(r["name"]) for r in before.get("startup", []) if r.get("name")}
    a_startup = {str(r["name"]) for r in after.get("startup", []) if r.get("name")}
    removed_startup = sorted(b_startup - a_startup)

    b_traps = set(str(t) for t in before.get("traps", []))
    a_traps = set(str(t) for t in after.get("traps", []))
    resolved_traps = sorted(b_traps - a_traps)

    return {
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


def cmd_compare(args: argparse.Namespace) -> int:
    b_path = Path(args.before)
    a_path = Path(args.after)
    for p in (b_path, a_path):
        if not p.is_file():
            print(f"Snapshot file not found: {p}", file=sys.stderr)
            return 2

    before = json.loads(b_path.read_text(encoding="utf-8-sig"))
    after = json.loads(a_path.read_text(encoding="utf-8-sig"))
    diff = compare_snapshots(before, after)

    if args.json:
        print(json.dumps(diff, indent=2))
        return 0

    bm, am, d = diff["before_metrics"], diff["after_metrics"], diff["deltas"]

    def _fmt_delta(val: float | int | None, unit: str = "") -> str:
        if val is None:
            return "—"
        sign = "+" if val > 0 else ""
        return f"{sign}{val}{unit}"

    if args.markdown:
        print("## Measured Before vs. After\n")
        print("| Metric | Before | After | Delta |")
        print("|---|---:|---:|---|")
        if bm["ram_free_gb"] is not None and am["ram_free_gb"] is not None:
            print(f"| **Idle Free RAM** | `{bm['ram_free_gb']} GB` | `{am['ram_free_gb']} GB` | **{_fmt_delta(d['ram_free_gb'], ' GB')}** |")
        print(f"| **Running Services** | `{bm['running_services']}` | `{am['running_services']}` | **{_fmt_delta(d['running_services'])}** |")
        print(f"| **Non-Framework Appx** | `{bm['appx_count']}` | `{am['appx_count']}` | **{_fmt_delta(d['appx_count'])}** |")
        print(f"| **Startup Entries** | `{bm['startup_count']}` | `{am['startup_count']}` | **{_fmt_delta(d['startup_count'])}** |")
        if bm["c_free_gb"] is not None and am["c_free_gb"] is not None:
            print(f"| **C: Drive Free Space** | `{bm['c_free_gb']} GB` | `{am['c_free_gb']} GB` | **{_fmt_delta(d['c_free_gb'], ' GB')}** |")
        return 0

    print("=" * 72)
    print(f"CleanYourPC v{VERSION} — Before vs. After Snapshot Comparison")
    print("=" * 72)
    if bm["ram_free_gb"] is not None and am["ram_free_gb"] is not None:
        print(f"  Idle Free RAM     : {bm['ram_free_gb']} GB -> {am['ram_free_gb']} GB ({_fmt_delta(d['ram_free_gb'], ' GB')})")
    print(f"  Running Services  : {bm['running_services']} -> {am['running_services']} ({_fmt_delta(d['running_services'])})")
    print(f"  Store Apps (Appx) : {bm['appx_count']} -> {am['appx_count']} ({_fmt_delta(d['appx_count'])})")
    print(f"  Startup Entries   : {bm['startup_count']} -> {am['startup_count']} ({_fmt_delta(d['startup_count'])})")
    if bm["c_free_gb"] is not None and am["c_free_gb"] is not None:
        print(f"  C: Free Space     : {bm['c_free_gb']} GB -> {am['c_free_gb']} GB ({_fmt_delta(d['c_free_gb'], ' GB')})")
    print("-" * 72)
    print(f"  Removed Appx      : {len(diff['removed_appx'])}")
    print(f"  Disabled Services : {len(diff['disabled_services'])}  |  Set to Manual: {len(diff['manual_services'])}")
    print(f"  Disabled Tasks    : {len(diff['disabled_tasks'])}")
    print(f"  Removed Startup   : {len(diff['removed_startup'])}")
    print(f"  Resolved Traps    : {len(diff['resolved_traps'])}")
    return 0


def cmd_guide(_args: argparse.Namespace) -> int:
    print_beginners_guide()
    return 0


def cmd_interactive(args: argparse.Namespace) -> int:
    snap_path = Path(args.snapshot)
    if not snap_path.is_file():
        print(f"Snapshot file not found: {snap_path}", file=sys.stderr)
        return 2

    snapshot = json.loads(snap_path.read_text(encoding="utf-8-sig"))
    result = match_snapshot(snapshot, include_unknown=args.include_unknown)
    matches = result["matches"]

    if not matches:
        print("No active catalog bloat items found in this snapshot!")
        return 0

    print("=" * 72)
    print(f"CleanYourPC v{VERSION} Interactive 1-by-1 Offline Plan Builder")
    print("=" * 72)
    print(f"Found {len(matches)} items. Controls: [D]isable  [K]eep (Enter)  [I]nfo  [A]ll Safe  [S]kip cat  [H]elp  [Q]uit")

    selected: list[dict[str, Any]] = []
    auto_safe = False
    skipped_cats: set[str] = set()

    for idx, item in enumerate(matches, 1):
        if item["category"] in skipped_cats:
            continue
        if auto_safe and item["tier"] == "safe":
            selected.append(item)
            continue

        print("\n" + "-" * 72)
        print(f"[{idx}/{len(matches)}] {item['name']}")
        print(f"  Type     : {item['type'].upper()}  |  Target: {item['target']}")
        print(f"  Category : {item['category']}  |  Tier: {item['tier'].upper()}")
        print(f"  What     : {item['description']}")
        print(f"  Impact   : {item['impact']}")

        ans = ""
        while True:
            ans = input("  Action? [D]isable / [K]eep (Enter) / [I]nfo / [A]ll Safe / [S]kip cat / [H]elp / [Q]uit: ").strip().lower()
            if ans in ("", "k"):
                break
            if ans in ("i", "?"):
                print_item_info_card(item)
                continue
            if ans == "h":
                print_beginners_guide()
                continue
            if ans == "d":
                selected.append(item)
                print("  -> Queued to DISABLE.")
                break
            if ans == "a":
                if item["tier"] == "safe":
                    auto_safe = True
                    selected.append(item)
                    print("  -> Queued all remaining SAFE items.")
                    break
                print("  [INFO] [A]ll Safe only applies to SAFE items.")
            elif ans == "s":
                skipped_cats.add(item["category"])
                print(f"  -> Skipping remaining items in '{item['category']}'.")
                break
            elif ans == "q":
                print("  -> Stopping review early.")
                break
            else:
                print("  Please enter D, K, I (more info), A, S, H (glossary), or Q.")
        if ans == "q":
            break

    print(f"\nSelected {len(selected)} item(s).")
    if args.out and selected:
        out_path = Path(args.out)
        lines = [
            "# Generated offline by CleanYourPC interactive planner",
            "# Apply on Windows via: .\\tools\\cleanyourpc.ps1 -ProfilePath <this-file>",
            "",
        ]
        for s in selected:
            lines.append(f"{s['type']}:{s['target']}  # {s['name']}")
        out_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
        print(f"Saved selection profile to: {out_path}")
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="cleanyourpc",
        description="CleanYourPC — 100% offline Windows 10/11 bloat matcher, validator, and interactive planner.",
    )
    sub = parser.add_subparsers(dest="command", required=True)

    p_val = sub.add_parser("validate", help="Validate catalog JSONs, tweaks, guardrails, and example profiles.")
    p_val.set_defaults(func=cmd_validate)

    p_guide = sub.add_parser("guide", help="Show the offline Beginner's Guide & Plain-English Glossary.")
    p_guide.set_defaults(func=cmd_guide)

    p_match = sub.add_parser("match", help="Match a saved PC audit snapshot offline against catalog and examples.")
    p_match.add_argument("snapshot", help="Path to snapshot JSON produced by tools/audit.ps1 -SaveSnapshot")
    p_match.add_argument("--include-unknown", action="store_true", help="Also surface uncataloged Store apps and startup items")
    p_match.add_argument("--json", action="store_true", help="Output machine-readable JSON")
    p_match.set_defaults(func=cmd_match)

    p_int = sub.add_parser("interactive", help="Walk 1-by-1 through a snapshot offline and write a custom debloat.txt.")
    p_int.add_argument("snapshot", help="Path to snapshot JSON produced by tools/audit.ps1 -SaveSnapshot")
    p_int.add_argument("--include-unknown", action="store_true", help="Also review uncataloged Store apps and startup items")
    p_int.add_argument("--out", help="Output path for generated debloat.txt profile")
    p_int.set_defaults(func=cmd_interactive)

    p_cmp = sub.add_parser("compare", help="Compare before and after PC audit snapshots (text, --markdown, or --json).")
    p_cmp.add_argument("before", help="Path to before snapshot JSON")
    p_cmp.add_argument("after", help="Path to after snapshot JSON")
    p_cmp.add_argument("--markdown", action="store_true", help="Print ready-to-paste Markdown table for examples/")
    p_cmp.add_argument("--json", action="store_true", help="Output machine-readable JSON")
    p_cmp.set_defaults(func=cmd_compare)

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
