"""Offline CLI UI components: Beginner's Guide, Info Cards, and interactive review loop."""

from __future__ import annotations

from pathlib import Path
from typing import Any

from . import VERSION


def print_beginners_guide(version: str = VERSION) -> None:
    print("=" * 72)
    print(f"CleanYourPC v{version} — Offline Beginner's Guide & Plain-English Glossary")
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


def run_interactive_session(
    matches: list[dict[str, Any]],
    out_path: Path | None = None,
    version: str = VERSION,
) -> list[dict[str, Any]]:
    """Walk 1-by-1 through matched items offline and optionally write a debloat.txt profile."""
    if not matches:
        print("No active catalog bloat items found in this snapshot!")
        return []

    print("=" * 72)
    print(f"CleanYourPC v{version} Interactive 1-by-1 Offline Plan Builder")
    print("=" * 72)
    print(
        f"Found {len(matches)} items. Controls: [D]isable (or Y)  [K]eep (Enter)  [I]nfo  [A]ll Safe  [S]kip cat  [H]elp  [Q]uit"
    )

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
            ans = (
                input(
                    "  Action? [D]isable / [K]eep (Enter) / [I]nfo / [A]ll Safe / [S]kip cat / [H]elp / [Q]uit: "
                )
                .strip()
                .lower()
            )
            if ans in ("", "k"):
                break
            if ans in ("i", "?"):
                print_item_info_card(item)
                continue
            if ans == "h":
                print_beginners_guide(version=version)
                continue
            if ans in ("d", "y", "yes"):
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
                print("  Please enter D (or Y), K, I (more info), A, S, H (glossary), or Q.")
        if ans == "q":
            break

    print(f"\nSelected {len(selected)} item(s).")
    if out_path and selected:
        lines = [
            "# Generated offline by CleanYourPC interactive planner",
            "# Apply on Windows via: .\\tools\\cleanyourpc.ps1 -ProfilePath <this-file>",
            "",
        ]
        for s in selected:
            lines.append(f"{s['type']}:{s['target']}  # {s['name']}")
        out_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
        print(f"Saved selection profile to: {out_path}")
    return selected
