#!/usr/bin/env python3
"""CleanYourPC — Zero-Dependency Python 3 Offline Matcher, Validator & Interactive CLI.

Works completely offline with Python 3 standard library only (Windows, macOS, Linux).

Subcommands:
    validate                 Validate catalog JSONs, tweaks.json, examples profiles, and guardrails.
    match <snapshot.json>    Cross-reference a saved PC audit snapshot against catalog/ and examples/.
    interactive <snap.json>  Walk 1-by-1 through bloat found in a snapshot and export a custom debloat.txt.
    compare <b.json> <a.json> Compare before/after snapshots (text, --markdown, or --json).
    report <snap.json> [after] Generate a zero-dependency offline HTML health scorecard.
    guide                    Print the offline Beginner's Guide & Plain-English Glossary.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

# Ensure tools/ is importable when invoked from any working directory.
_TOOLS_DIR = Path(__file__).resolve().parent
if str(_TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(_TOOLS_DIR))

from cyp_core import (  # noqa: E402,F401
    CATALOG_DIR,
    EXAMPLES_DIR,
    REPO_ROOT,
    VALID_ITEM_TYPES,
    VALID_OS,
    VALID_PROFILE_TYPES,
    VALID_SERVICE_ACTIONS,
    VALID_TIERS,
    VALID_TWEAK_KINDS,
    VERSION,
    compare_snapshots,
    compute_health_score,
    format_delta,
    is_protected,
    load_catalog_items,
    load_examples_consensus,
    load_protected_rules,
    load_tweaks_catalog,
    lookup_consensus,
    match_snapshot,
    parse_debloat_list,
    print_beginners_guide,
    print_item_info_card,
    render_compare_markdown,
    render_compare_text,
    render_html_report,
    run_interactive_session,
    validate_repo,
)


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
    if args.markdown:
        print(render_compare_markdown(diff))
        return 0
    print(render_compare_text(diff, version=VERSION))
    return 0


def cmd_report(args: argparse.Namespace) -> int:
    snap_path = Path(args.snapshot)
    if not snap_path.is_file():
        print(f"Snapshot file not found: {snap_path}", file=sys.stderr)
        return 2
    snap = json.loads(snap_path.read_text(encoding="utf-8-sig"))

    after = None
    if args.after:
        after_path = Path(args.after)
        if not after_path.is_file():
            print(f"After snapshot file not found: {after_path}", file=sys.stderr)
            return 2
        after = json.loads(after_path.read_text(encoding="utf-8-sig"))

    html_doc = render_html_report(snap, after=after, version=VERSION)
    if args.out:
        out_path = Path(args.out)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(html_doc, encoding="utf-8")
        score_info = compute_health_score(after if after is not None else snap)
        print(f"Saved offline HTML health scorecard to: {out_path} (Score: {score_info['score']}/100 - {score_info['grade']})")
    else:
        if hasattr(sys.stdout, "buffer"):
            sys.stdout.buffer.write((html_doc + "\n").encode("utf-8"))
        else:
            print(html_doc)
    return 0


def cmd_guide(_args: argparse.Namespace) -> int:
    print_beginners_guide(version=VERSION)
    return 0


def cmd_interactive(args: argparse.Namespace) -> int:
    snap_path = Path(args.snapshot)
    if not snap_path.is_file():
        print(f"Snapshot file not found: {snap_path}", file=sys.stderr)
        return 2

    snapshot = json.loads(snap_path.read_text(encoding="utf-8-sig"))
    result = match_snapshot(snapshot, include_unknown=args.include_unknown)
    out_path = Path(args.out) if args.out else None
    run_interactive_session(result["matches"], out_path=out_path, version=VERSION)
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

    p_rep = sub.add_parser("report", help="Generate a zero-dependency offline HTML health scorecard.")
    p_rep.add_argument("snapshot", help="Path to audit snapshot JSON (or 'before' snapshot)")
    p_rep.add_argument("after", nargs="?", help="Optional 'after' snapshot JSON for before-vs-after deltas")
    p_rep.add_argument("--out", help="Output path for generated HTML report (prints to stdout if omitted)")
    p_rep.set_defaults(func=cmd_report)

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
