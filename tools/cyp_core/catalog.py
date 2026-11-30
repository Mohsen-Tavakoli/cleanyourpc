"""Catalog, guardrail, tweaks, example consensus, and repo schema validation."""

from __future__ import annotations

import fnmatch
import json
from pathlib import Path
from typing import Any

from . import CATALOG_DIR, EXAMPLES_DIR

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
