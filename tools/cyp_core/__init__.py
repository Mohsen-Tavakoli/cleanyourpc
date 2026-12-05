"""CleanYourPC shared Python 3 core package (zero external dependencies)."""

from __future__ import annotations

from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
CATALOG_DIR = REPO_ROOT / "catalog"
EXAMPLES_DIR = REPO_ROOT / "examples"
_VERSION_FILE = REPO_ROOT / "VERSION"
VERSION = _VERSION_FILE.read_text(encoding="utf-8").strip() if _VERSION_FILE.is_file() else "0.7.1"

from .catalog import (  # noqa: E402
    VALID_ITEM_TYPES,
    VALID_OS,
    VALID_PROFILE_TYPES,
    VALID_SERVICE_ACTIONS,
    VALID_TIERS,
    VALID_TWEAK_KINDS,
    is_protected,
    load_catalog_items,
    load_examples_consensus,
    load_protected_rules,
    load_tweaks_catalog,
    lookup_consensus,
    parse_debloat_list,
    validate_repo,
)
from .compare import (  # noqa: E402
    compare_snapshots,
    format_delta,
    render_compare_markdown,
    render_compare_text,
)
from .matcher import match_snapshot  # noqa: E402
from .report import compute_health_score, render_html_report  # noqa: E402
from .ui import (  # noqa: E402
    print_beginners_guide,
    print_item_info_card,
    run_interactive_session,
)

__all__ = [
    "REPO_ROOT",
    "CATALOG_DIR",
    "EXAMPLES_DIR",
    "VERSION",
    "VALID_ITEM_TYPES",
    "VALID_PROFILE_TYPES",
    "VALID_TIERS",
    "VALID_OS",
    "VALID_TWEAK_KINDS",
    "VALID_SERVICE_ACTIONS",
    "load_protected_rules",
    "is_protected",
    "load_catalog_items",
    "load_tweaks_catalog",
    "parse_debloat_list",
    "load_examples_consensus",
    "lookup_consensus",
    "validate_repo",
    "match_snapshot",
    "compare_snapshots",
    "format_delta",
    "render_compare_markdown",
    "render_compare_text",
    "compute_health_score",
    "render_html_report",
    "print_beginners_guide",
    "print_item_info_card",
    "run_interactive_session",
]
