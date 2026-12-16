#!/usr/bin/env python3
"""Automated unit & CLI integration tests for CleanYourPC (cross-platform, zero dependencies)."""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
TOOLS_DIR = REPO_ROOT / "tools"
CLI_SCRIPT = TOOLS_DIR / "cleanyourpc.py"
sys.path.insert(0, str(TOOLS_DIR))

import cleanyourpc  # noqa: E402


class TestCleanYourPCCatalogAndGuardrails(unittest.TestCase):
    def test_repo_catalog_tweaks_and_examples_validate_cleanly(self) -> None:
        errors = cleanyourpc.validate_repo()
        self.assertEqual(errors, [], f"Unexpected validation errors: {errors}")

    def test_dual_flow_required_files_exist(self) -> None:
        required = [
            "VERSION",
            "CleanYourPC.bat",
            "README.md",
            "CHANGELOG.md",
            "PROMPT.md",
            "AGENTS.md",
            "CLAUDE.md",
            "GEMINI.md",
            "docs/DOS-AND-DONTS.md",
            "docs/RESTORE.md",
            "docs/GPU-UNDERVOLT.md",
            "docs/USB-AND-WIFI-HEALTH.md",
            "examples/README.md",
            "examples/_template/README.md",
            "examples/_template/debloat.txt",
            "catalog/protected.json",
            "catalog/tweaks.json",
            "catalog/oems/samsung.json",
            "tools/cleanyourpc.ps1",
            "tools/audit.ps1",
            "tools/restore.ps1",
            "tools/cpu-boost.ps1",
            "tools/cleanup-storage.ps1",
            "tools/driver-backup.ps1",
            "tools/usb-wifi-tune.ps1",
            "tools/system-repair.ps1",
            "tools/lib/common.ps1",
            "tools/lib/ui.ps1",
            "tools/lib/engine.ps1",
            "tools/lib/audit-checks.ps1",
            "tools/cleanyourpc.py",
            "tools/cyp_core/__init__.py",
            "tools/cyp_core/catalog.py",
            "tools/cyp_core/matcher.py",
            "tools/cyp_core/compare.py",
            "tools/cyp_core/report.py",
            "tools/cyp_core/ui.py",
        ]
        for rel in required:
            self.assertTrue((REPO_ROOT / rel).is_file(), f"Missing required project file: {rel}")
        readme_text = (REPO_ROOT / "README.md").read_text(encoding="utf-8")
        self.assertIn("CleanYourTV", readme_text)
        self.assertIn("Disclaimer", readme_text)

    def test_multi_oem_protected_guardrails_block_critical_targets(self) -> None:
        rules = cleanyourpc.load_protected_rules()
        must_block = [
            # Core Windows & Security
            ("service", "WinDefend"),
            ("service", "RpcSs"),
            ("service", "Norton Antivirus"),
            ("service", "Bitdefender Agent"),
            ("service", "ESET Service"),
            # Controllers
            ("service", "GameInputRedistService"),
            ("service", "XboxService"),
            # Multi-OEM hardware bridges (HP, ASUS, Lenovo, Dell, Surface, Intel/AMD/NVIDIA)
            ("service", "HPOmenCap"),
            ("service", "HPAudioSwitch"),
            ("service", "AsusSystemControlInterfaceV3"),
            ("service", "LenovoFnAndFunctionKeys"),
            ("service", "LITSSVC"),
            ("service", "DellPowerManagerService"),
            ("service", "SurfaceService"),
            ("service", "QcomWlanSrv"),
            ("service", "AtherosSvc"),
            ("service", "AdskLicensingService"),
            ("service", "FlexNet Licensing Service 64"),
            ("service", "ipfsvc"),
            ("service", "NVDisplay.ContainerLocalSystem"),
            # Protected Store & Hardware Apps
            ("appx", "Microsoft.WindowsStore"),
            ("appx", "Microsoft.LanguageExperiencePacken-US"),
            ("appx", "Microsoft.Paint"),
            ("appx", "Microsoft.Windows.Photos"),
            ("appx", "NVIDIACorp.NVIDIAControlPanel"),
            ("appx", "AdvancedMicroDevicesInc-RSXCM"),
            ("appx", "AppUp.IntelGraphicsExperience"),
            ("appx", "AD2F1837.HPSystemEventUtility"),
            ("appx", "MicrosoftCorporationII.WinAppRuntime.Main.1.8"),
            ("appx", "Microsoft.HEIFImageExtension"),
            ("appx", "Microsoft.Winget.Source"),
            ("startup", "HPSEU_Host_Launcher"),
            ("startup", "RTHDVCPL"),
        ]
        for item_type, target in must_block:
            reason = cleanyourpc.is_protected(item_type, target, rules)
            self.assertIsNotNone(reason, f"Expected {item_type}:{target} to be hard-protected!")

    def test_known_multi_oem_bloat_is_not_protected(self) -> None:
        rules = cleanyourpc.load_protected_rules()
        for item_type, target in [
            ("appx", "Microsoft.BingNews"),
            ("appx", "AD2F1837.HPSupportAssistant"),
            ("appx", "DellInc.DellCustomerConnect"),
            ("appx", "B9ECED6F.ASUSGiftBox"),
            ("appx", "AcerIncorporated.AcerCollectionS"),
            ("service", "DiagTrack"),
            ("service", "HpTouchpointAnalyticsService"),
            ("service", "DellDigitalDeliverySvc"),
            ("service", "Killer Network Service"),
            ("service", "xTendUtilityService"),
            ("service", "Razer Game Manager Service 3"),
            ("task", "MSI_Help_Desk_Agent"),
            ("task", "Intel Telemetry 2 (x86)"),
            ("startup", "MicrosoftEdgeAutoLaunch_12345"),
        ]:
            self.assertIsNone(cleanyourpc.is_protected(item_type, target, rules))

    def test_tweaks_catalog_loads_and_covers_win10_and_win11(self) -> None:
        tweaks = cleanyourpc.load_tweaks_catalog()
        self.assertGreaterEqual(len(tweaks), 19)
        by_id = {t["id"]: t for t in tweaks}
        self.assertIn("tweak:disable-bing-start-search", by_id)
        self.assertIn("tweak:disable-gamedvr", by_id)
        self.assertIn("tweak:fix-ac-pcie-aspm", by_id)
        self.assertIn("tweak:fix-ac-min-cpu", by_id)
        self.assertIn("tweak:disable-ac-usb-selective-suspend", by_id)
        self.assertEqual(by_id["tweak:disable-ac-usb-selective-suspend"]["kind"], "power_ac")
        self.assertIn("tweak:disable-advertising-id", by_id)
        self.assertIn("tweak:show-file-extensions", by_id)
        self.assertIn("tweak:unhide-cpu-boost-mode", by_id)
        self.assertIn("tweak:enable-hags", by_id)
        self.assertIn("GTX 10-series", by_id["tweak:enable-hags"].get("learn_more", ""))
        self.assertIn("tweak:disable-onedrive-sync-policy", by_id)

    def test_single_source_version_matches_across_repo(self) -> None:
        import cyp_core

        version_text = (REPO_ROOT / "VERSION").read_text(encoding="utf-8").strip()
        self.assertRegex(version_text, r"^\d+\.\d+\.\d+$", f"Invalid VERSION format: {version_text}")
        self.assertEqual(cleanyourpc.VERSION, version_text)
        self.assertEqual(cyp_core.VERSION, version_text)
        bat_text = (REPO_ROOT / "CleanYourPC.bat").read_text(encoding="utf-8")
        self.assertIn("VERSION", bat_text, "CleanYourPC.bat must read from VERSION file")
        common_ps = (TOOLS_DIR / "lib" / "common.ps1").read_text(encoding="utf-8")
        self.assertIn("'VERSION'", common_ps, "tools/lib/common.ps1 must read from shared VERSION file")
        for ps_file in sorted(TOOLS_DIR.glob("*.ps1")):
            ps_text = ps_file.read_text(encoding="utf-8")
            self.assertTrue(
                "'VERSION'" in ps_text or "lib\\common.ps1" in ps_text,
                f"{ps_file.name} must read from shared VERSION file or dot-source lib\\common.ps1",
            )

    def test_cyp_core_modular_exports_are_aligned(self) -> None:
        from cyp_core import catalog, compare, matcher, ui

        self.assertIs(cleanyourpc.validate_repo, catalog.validate_repo)
        self.assertIs(cleanyourpc.match_snapshot, matcher.match_snapshot)
        self.assertIs(cleanyourpc.compare_snapshots, compare.compare_snapshots)
        self.assertIs(cleanyourpc.print_beginners_guide, ui.print_beginners_guide)

    def test_ucpd_protected_tweaks_are_build_gated(self) -> None:
        tweaks = {t["id"]: t for t in cleanyourpc.load_tweaks_catalog()}
        widgets = tweaks["tweak:disable-taskbar-widgets"]
        self.assertIn("max_build", widgets, "TaskbarDa tweak must be build-gated for Win11 24H2+ UCPD")
        self.assertLessEqual(widgets["max_build"], 26099)

    def test_template_excluded_from_examples_consensus(self) -> None:
        _, total_profiles = cleanyourpc.load_examples_consensus()
        self.assertEqual(total_profiles, 4, "Expected 4 verified profiles with examples/_template excluded")


class TestCleanYourPCNegativeValidation(unittest.TestCase):
    """Ensure validate_repo() catches broken catalogs, duplicate IDs, and protected collisions."""

    def _make_temp_repo(self, tmp: Path) -> tuple[Path, Path]:
        cat = tmp / "catalog"
        ex = tmp / "examples"
        cat.mkdir()
        ex.mkdir()
        (cat / "protected.json").write_text(
            json.dumps(
                {
                    "schema_version": 1,
                    "rules": [
                        {"type": "service", "pattern": "WinDefend", "reason": "Defender"},
                        {"type": "service", "pattern": "GameInputRedistService", "reason": "Controllers"},
                    ],
                }
            ),
            encoding="utf-8",
        )
        return cat, ex

    def test_validator_rejects_catalog_collision_with_protected(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            cat, ex = self._make_temp_repo(Path(td))
            (cat / "bad.json").write_text(
                json.dumps(
                    {
                        "schema_version": 1,
                        "items": [
                            {
                                "id": "service:GameInputRedistService",
                                "type": "service",
                                "pattern": "GameInputRedistService",
                                "name": "Bad Entry",
                                "category": "Test",
                                "tier": "safe",
                                "os": ["win11"],
                                "description": "Should fail validation",
                                "impact": "Breaks gamepads",
                            }
                        ],
                    }
                ),
                encoding="utf-8",
            )
            errors = cleanyourpc.validate_repo(cat, ex)
            self.assertTrue(any("collides with protected.json" in e for e in errors), f"Got: {errors}")

    def test_validator_rejects_duplicate_ids_and_bad_tweaks(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            cat, ex = self._make_temp_repo(Path(td))
            dup_item = {
                "id": "appx:Example.Dup",
                "type": "appx",
                "pattern": "Example.Dup",
                "name": "Dup",
                "category": "Test",
                "tier": "safe",
                "os": ["win10"],
                "description": "Desc",
                "impact": "None",
            }
            (cat / "dup.json").write_text(json.dumps({"items": [dup_item, dup_item]}), encoding="utf-8")
            (cat / "tweaks.json").write_text(
                json.dumps(
                    {
                        "tweaks": [
                            {
                                "id": "bad-prefix",
                                "name": "Broken",
                                "category": "Test",
                                "tier": "safe",
                                "os": ["win11"],
                                "kind": "registry",
                                "description": "Desc",
                                "impact": "None",
                                "actions": [],
                            }
                        ]
                    }
                ),
                encoding="utf-8",
            )
            errors = cleanyourpc.validate_repo(cat, ex)
            self.assertTrue(any("duplicate id" in e for e in errors), f"Got: {errors}")
            self.assertTrue(any("must start with 'tweak:'" in e for e in errors), f"Got: {errors}")
            self.assertTrue(any("non-empty 'actions'" in e for e in errors), f"Got: {errors}")

    def test_validator_rejects_example_disabling_protected_service(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            cat, ex = self._make_temp_repo(Path(td))
            pc = ex / "bad-pc"
            pc.mkdir()
            (pc / "debloat.txt").write_text("service:WinDefend  # bad idea\n", encoding="utf-8")
            errors = cleanyourpc.validate_repo(cat, ex)
            self.assertTrue(any("disables protected target" in e for e in errors), f"Got: {errors}")

    def test_validator_rejects_example_disabling_space_named_protected_service(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            cat, ex = self._make_temp_repo(Path(td))
            (cat / "protected.json").write_text(
                json.dumps(
                    {
                        "schema_version": 1,
                        "rules": [
                            {"type": "service", "pattern": "FlexNet Licensing Service*", "reason": "CAD license"},
                            {"type": "service", "pattern": "AMD External Events Utility", "reason": "AMD display"},
                        ],
                    }
                ),
                encoding="utf-8",
            )
            pc = ex / "bad-space-pc"
            pc.mkdir()
            (pc / "debloat.txt").write_text(
                "service:FlexNet Licensing Service 64  # bad\n"
                "service:AMD External Events Utility   # bad\n",
                encoding="utf-8",
            )
            errors = cleanyourpc.validate_repo(cat, ex)
            self.assertTrue(any("flexnet licensing service 64" in e for e in errors), f"Got: {errors}")
            self.assertTrue(any("amd external events utility" in e for e in errors), f"Got: {errors}")

    def test_validator_rejects_invalid_service_action(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            cat, ex = self._make_temp_repo(Path(td))
            (cat / "bad_action.json").write_text(
                json.dumps(
                    {
                        "items": [
                            {
                                "id": "service:TestSvc",
                                "type": "service",
                                "pattern": "TestSvc",
                                "service_action": "nuke",
                                "name": "Bad Action",
                                "category": "Test",
                                "tier": "safe",
                                "os": ["win11"],
                                "description": "Desc",
                                "impact": "None",
                            }
                        ]
                    }
                ),
                encoding="utf-8",
            )
            errors = cleanyourpc.validate_repo(cat, ex)
            self.assertTrue(any("invalid service_action" in e for e in errors), f"Got: {errors}")

    def test_validator_rejects_invalid_build_bounds(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            cat, ex = self._make_temp_repo(Path(td))
            (cat / "tweaks.json").write_text(
                json.dumps(
                    {
                        "tweaks": [
                            {
                                "id": "tweak:bad-build",
                                "name": "Bad Build",
                                "category": "Test",
                                "tier": "safe",
                                "os": ["win11"],
                                "max_build": "26099",
                                "kind": "registry",
                                "description": "Desc",
                                "impact": "None",
                                "actions": [{"path": "HKCU:\\Test", "name": "Val", "type": "DWord", "value": 0}],
                            }
                        ]
                    }
                ),
                encoding="utf-8",
            )
            errors = cleanyourpc.validate_repo(cat, ex)
            self.assertTrue(any("'max_build' must be a positive integer" in e for e in errors), f"Got: {errors}")


class TestCleanYourPCMatcherAndCLI(unittest.TestCase):
    SAMPLE_SNAPSHOT = {
        "schema_version": 1,
        "os": {"caption": "Windows 10 Pro", "build": 19045, "tag": "win10"},
        "hardware": {"vendor": "Dell", "model": "XPS 15", "ram_gb": 16},
        "appx": [
            "Microsoft.BingNews",
            "DellInc.DellCustomerConnect",
            "Microsoft.WindowsStore",          # Must stay shielded
            "Microsoft.PowerAutomateDesktop",  # Win11-only -> skipped on Win10
            "MicrosoftWindows.Client.CBS",     # Core shell -> skipped in unknown discovery
            "SomeRandomOEM.PromoWidget",       # Uncataloged app -> surfaced only with include_unknown
        ],
        "services": [
            {"name": "DiagTrack", "display_name": "Telemetry", "start_mode": "Auto", "state": "Running"},
            {"name": "DellPowerManagerService", "display_name": "Dell PM", "start_mode": "Auto", "state": "Running"},
            {"name": "GameInputRedistService", "display_name": "GameInput", "start_mode": "Manual", "state": "Running"},
        ],
        "tasks": [],
        "startup": [
            {"name": "SecurityHealth", "scope": "HKLM", "enabled": True},
            {"name": "RtkAudUService", "scope": "HKLM", "enabled": True},
            {"name": "RandomUpdaterTray", "scope": "HKCU", "enabled": True},
            {"name": "DisabledInTaskMgrApp", "scope": "HKCU", "enabled": False},
        ],
        "traps": [],
    }

    def test_offline_snapshot_matching_and_deep_discovery(self) -> None:
        standard = cleanyourpc.match_snapshot(self.SAMPLE_SNAPSHOT, include_unknown=False)
        std_keys = {f"{m['type']}:{m['target']}" for m in standard["matches"]}
        self.assertIn("appx:Microsoft.BingNews", std_keys)
        self.assertIn("appx:DellInc.DellCustomerConnect", std_keys)
        self.assertIn("service:DiagTrack", std_keys)
        self.assertNotIn("appx:SomeRandomOEM.PromoWidget", std_keys)
        self.assertNotIn("startup:RandomUpdaterTray", std_keys)
        self.assertNotIn("service:DellPowerManagerService", std_keys)
        self.assertNotIn("appx:Microsoft.PowerAutomateDesktop", std_keys)

        deep = cleanyourpc.match_snapshot(self.SAMPLE_SNAPSHOT, include_unknown=True)
        deep_keys = {f"{m['type']}:{m['target']}" for m in deep["matches"]}
        self.assertIn("appx:SomeRandomOEM.PromoWidget", deep_keys)
        self.assertIn("startup:RandomUpdaterTray", deep_keys)
        self.assertNotIn("startup:DisabledInTaskMgrApp", deep_keys)
        self.assertNotIn("appx:Microsoft.WindowsStore", deep_keys)
        self.assertNotIn("appx:MicrosoftWindows.Client.CBS", deep_keys)
        self.assertNotIn("startup:SecurityHealth", deep_keys)
        self.assertNotIn("startup:RtkAudUService", deep_keys)

    def test_manual_service_action_skips_already_manual_and_matches_auto(self) -> None:
        snap_auto = {
            "os": {"tag": "win11"},
            "hardware": {},
            "appx": [],
            "services": [
                {"name": "MapsBroker", "start_mode": "Auto", "state": "Running"},
                {"name": "WerSvc", "start_mode": "Manual", "state": "Stopped"},
            ],
            "tasks": [{"name": "Microsoft Compatibility Appraiser", "state": "Ready"}],
            "startup": [],
        }
        res = cleanyourpc.match_snapshot(snap_auto)
        by_target = {m["target"]: m for m in res["matches"]}
        self.assertIn("MapsBroker", by_target)
        self.assertEqual(by_target["MapsBroker"]["service_action"], "manual")
        self.assertNotIn("WerSvc", by_target, "Already-Manual service should be skipped")
        self.assertIn("Microsoft Compatibility Appraiser", by_target)

    def test_parse_debloat_list_supports_tweaks_and_kept(self) -> None:
        sample = """
        appx:Microsoft.BingNews                   # Bing News
        service:Killer Network Service            # Space-named service
        task:Microsoft Compatibility Appraiser    # Space-named task
        tweak:disable-bing-start-search           # Local search only
        # service:AsusSystemControlInterfaceV3    # KEPT: ASUS Fn/fan driver
        # service:FlexNet Licensing Service 64    # KEPT: CAD licensing
        """
        disabled, kept = cleanyourpc.parse_debloat_list(sample)
        self.assertIn("appx:microsoft.bingnews", disabled)
        self.assertIn("service:killer network service", disabled)
        self.assertIn("task:microsoft compatibility appraiser", disabled)
        self.assertIn("tweak:disable-bing-start-search", disabled)
        self.assertIn("service:asussystemcontrolinterfacev3", kept)
        self.assertIn("service:flexnet licensing service 64", kept)

    def test_compare_and_match_handle_disabled_startup_and_null_fields(self) -> None:
        before = {
            "os": {"tag": "win11"},
            "hardware": None,
            "appx": None,
            "services": None,
            "tasks": None,
            "startup": [
                {"name": "UpdaterA", "enabled": True},
                {"name": "AlreadyOff", "enabled": False},
            ],
            "traps": None,
        }
        after = {
            "os": {"tag": "win11"},
            "appx": [],
            "services": [],
            "tasks": [],
            "startup": [
                {"name": "UpdaterA", "enabled": False},
                {"name": "AlreadyOff", "enabled": False},
            ],
        }
        matched = cleanyourpc.match_snapshot(before, include_unknown=True)
        self.assertEqual([m["target"] for m in matched["matches"]], ["UpdaterA"])

        diff = cleanyourpc.compare_snapshots(before, after)
        self.assertEqual(diff["deltas"]["startup_count"], -1)
        self.assertEqual(diff["removed_startup"], ["UpdaterA"])

    def test_cli_validate_and_match_json_and_interactive_export(self) -> None:
        val = subprocess.run([sys.executable, str(CLI_SCRIPT), "validate"], capture_output=True, text=True)
        self.assertEqual(val.returncode, 0, val.stderr)
        self.assertIn("OK:", val.stdout)

        with tempfile.TemporaryDirectory() as td:
            snap_file = Path(td) / "snap.json"
            plan_file = Path(td) / "custom.plan.txt"
            snap_file.write_text(json.dumps(self.SAMPLE_SNAPSHOT), encoding="utf-8")

            match_res = subprocess.run(
                [sys.executable, str(CLI_SCRIPT), "match", str(snap_file), "--include-unknown", "--json"],
                capture_output=True,
                text=True,
            )
            self.assertEqual(match_res.returncode, 0, match_res.stderr)
            payload = json.loads(match_res.stdout)
            targets = {m["target"] for m in payload["matches"]}
            self.assertIn("Microsoft.BingNews", targets)
            self.assertIn("SomeRandomOEM.PromoWidget", targets)

            # Simulate interactive 1-by-1: press [I]nfo and [H]elp on 1st item, queue 1st via Y alias, keep 2nd, quit
            int_res = subprocess.run(
                [sys.executable, str(CLI_SCRIPT), "interactive", str(snap_file), "--out", str(plan_file)],
                input="i\nh\ny\nk\nq\n",
                capture_output=True,
                text=True,
            )
            self.assertEqual(int_res.returncode, 0, int_res.stderr)
            self.assertIn("OFFLINE INFO CARD", int_res.stdout)
            self.assertIn("How to undo", int_res.stdout)
            self.assertIn("Offline Beginner's Guide", int_res.stdout)
            self.assertTrue(plan_file.is_file(), "Expected interactive mode to export plan file")
            plan_text = plan_file.read_text(encoding="utf-8")
            disabled, _ = cleanyourpc.parse_debloat_list(plan_text)
            self.assertEqual(len(disabled), 1)

            guide_res = subprocess.run([sys.executable, str(CLI_SCRIPT), "guide"], capture_output=True, text=True)
            self.assertEqual(guide_res.returncode, 0, guide_res.stderr)
            self.assertIn("Offline Beginner's Guide", guide_res.stdout)

    def test_compare_snapshots_unit_and_cli_markdown_json(self) -> None:
        before = {
            "schema_version": 2,
            "metrics": {
                "ram_free_gb": 3.1,
                "c_free_gb": 249.3,
                "running_services": 148,
                "appx_count": 95,
                "startup_count": 15,
            },
            "appx": ["Microsoft.BingNews", "Microsoft.WindowsStore"],
            "services": [
                {"name": "DiagTrack", "start_mode": "Auto", "state": "Running"},
                {"name": "MapsBroker", "start_mode": "Auto", "state": "Running"},
            ],
            "tasks": [{"name": "Consolidator", "state": "Ready"}],
            "startup": [{"name": "BingSvc"}],
            "traps": ["AC PCIe ASPM enabled", "HDMI cap"],
        }
        after = {
            "schema_version": 2,
            "metrics": {
                "ram_free_gb": 8.8,
                "c_free_gb": 262.1,
                "running_services": 120,
                "appx_count": 56,
                "startup_count": 13,
            },
            "appx": ["Microsoft.WindowsStore"],
            "services": [
                {"name": "DiagTrack", "start_mode": "Disabled", "state": "Stopped"},
                {"name": "MapsBroker", "start_mode": "Manual", "state": "Stopped"},
            ],
            "tasks": [{"name": "Consolidator", "state": "Disabled"}],
            "startup": [],
            "traps": ["HDMI cap"],
        }

        diff = cleanyourpc.compare_snapshots(before, after)
        self.assertEqual(diff["deltas"]["ram_free_gb"], 5.7)
        self.assertEqual(diff["deltas"]["running_services"], -28)
        self.assertEqual(diff["deltas"]["appx_count"], -39)
        self.assertEqual(diff["removed_appx"], ["Microsoft.BingNews"])
        self.assertEqual(diff["disabled_services"], ["DiagTrack"])
        self.assertEqual(diff["manual_services"], ["MapsBroker"])
        self.assertEqual(diff["disabled_tasks"], ["Consolidator"])
        self.assertEqual(diff["removed_startup"], ["BingSvc"])
        self.assertEqual(diff["resolved_traps"], ["AC PCIe ASPM enabled"])

        with tempfile.TemporaryDirectory() as td:
            bf = Path(td) / "before.json"
            af = Path(td) / "after.json"
            bf.write_text(json.dumps(before), encoding="utf-8")
            af.write_text(json.dumps(after), encoding="utf-8")

            md_res = subprocess.run(
                [sys.executable, str(CLI_SCRIPT), "compare", str(bf), str(af), "--markdown"],
                capture_output=True,
                text=True,
            )
            self.assertEqual(md_res.returncode, 0, md_res.stderr)
            self.assertIn("| **Idle Free RAM** | `3.1 GB` | `8.8 GB` | **+5.7 GB** |", md_res.stdout)

            js_res = subprocess.run(
                [sys.executable, str(CLI_SCRIPT), "compare", str(bf), str(af), "--json"],
                capture_output=True,
                text=True,
            )
            self.assertEqual(js_res.returncode, 0, js_res.stderr)
            parsed = json.loads(js_res.stdout)
            self.assertEqual(parsed["deltas"]["c_free_gb"], 12.8)

    def test_v070_win11_qol_tweaks_and_build_gating(self) -> None:
        tweaks = {tw["id"]: tw for tw in cleanyourpc.load_tweaks_catalog()}
        expected_ids = [
            "tweak:disable-windows-recall",
            "tweak:disable-edge-background-boost",
            "tweak:classic-right-click-menu",
            "tweak:explorer-open-to-this-pc",
            "tweak:disable-mouse-acceleration",
            "tweak:disable-sticky-keys-popup",
            "tweak:disable-fast-startup",
        ]
        for tid in expected_ids:
            self.assertIn(tid, tweaks, f"Missing expected v0.7.0 tweak: {tid}")
        self.assertGreaterEqual(tweaks["tweak:disable-windows-recall"].get("min_build", 0), 26100)
        self.assertEqual(tweaks["tweak:disable-fast-startup"]["actions"][0]["name"], "HiberbootEnabled")

    def test_offline_html_health_scorecard_unit_and_cli_with_xss_escape(self) -> None:
        before = {
            "schema_version": 4,
            "captured_at": "2026-12-04T10:00:00Z",
            "os": {"caption": "Windows 11 Home", "build": 26300, "tag": "win11"},
            "hardware": {"vendor": "TestOEM", "model": "<script>alert(1)</script>Laptop", "ram_gb": 16, "modern_standby": True},
            "metrics": {"ram_total_gb": 16, "ram_free_gb": 4.2, "c_free_gb": 120.5, "c_free_pct": 25.0, "running_services": 140, "appx_count": 80, "startup_count": 12},
            "storage_health": {"disks": [{"friendly_name": "NVMe SSD", "media_type": "SSD", "size_gb": 500, "health_status": "Healthy", "wear_pct": 12, "temperature_c": 38, "read_errors_total": 0, "write_errors_total": 0}], "requires_admin": False},
            "battery_health": {"present": True, "charge_pct": 95, "design_capacity_mwh": 70000, "full_charge_capacity_mwh": 45000, "health_pct": 64.3, "requires_admin": False},
            "gpu_codec_advisory": {"av1_hw_decode": False, "vp9_hw_decode": True, "gpus_checked": ["GTX 1660 Ti"], "recommendation": "Block AV1 only to keep VP9 hardware decode."},
            "cpu_telemetry": {"name": "Intel Core i7-7700K", "cores": 4, "logical_processors": 8, "load_pct": 18, "base_clock_mhz": 4200, "est_clock_mhz": 4410, "acpi_temp_c": 52.5},
            "nvidia_smi": {"name": "NVIDIA GeForce GTX 1080", "temp_c": "58", "fan_speed_pct": "45", "power_draw_w": "50.10", "power_limit_w": "240.00", "utilization_pct": "4", "pstate": "P0", "thermal_throttl": "Not Active"},
            "drivers": [{"role": "GPU", "device": "GTX 1660 Ti", "driver_version": "610.91", "driver_date": "2026-10-01", "status": "OK"}],
            "pnp_errors": [],
            "usb_wifi_health": {"usb_hub_power_off_count": 0, "oem_ndis_filters": []},
            "wifi_event_health": {"window_hours": 72, "wlan_4003_count": 2, "firmware_crash_count": 0},
            "process_summary": {"total_processes": 110, "top_ram": [{"name": "chrome", "instances": 10, "ram_mb": 1200, "cpu_sec": 300}], "top_cpu": [{"name": "chrome", "instances": 10, "ram_mb": 1200, "cpu_sec": 300}]},
            "security_hygiene": {"alert_count": 0, "masquerading_bins": [], "unsigned_staging": [], "suspicious_scripts": [], "defender": {"active_antivirus": ["Windows Defender"]}, "defender_warnings": []},
            "traps": ["Degraded battery <script>bad()</script>"],
            "appx": ["Microsoft.BingNews"],
            "services": [{"name": "DiagTrack", "start_mode": "Auto", "state": "Running"}],
            "tasks": [],
            "startup": [],
        }
        after = json.loads(json.dumps(before))
        after["metrics"]["ram_free_gb"] = 8.9
        after["metrics"]["running_services"] = 118
        after["traps"] = []
        after["wifi_event_health"]["wlan_4003_count"] = 0
        after["appx"] = []
        after["services"] = [{"name": "DiagTrack", "start_mode": "Disabled", "state": "Stopped"}]

        score_before = cleanyourpc.compute_health_score(before)
        score_after = cleanyourpc.compute_health_score(after)
        self.assertLess(score_before["score"], score_after["score"])
        self.assertEqual(score_after["grade"], "Healthy")

        # Multi-disk check: unhealthy disk 2 must still trigger -20 even if disk 1 has high wear
        multi_disk = json.loads(json.dumps(after))
        multi_disk["storage_health"] = {
            "disks": [
                {"friendly_name": "SSD1", "health_status": "Healthy", "wear_pct": 85},
                {"friendly_name": "SSD2", "health_status": "Warning", "wear_pct": 10},
            ],
            "requires_admin": False,
        }
        md_score = cleanyourpc.compute_health_score(multi_disk)
        self.assertTrue(any("-20 (unhealthy storage disk)" in d for d in md_score["deductions"]))

        html_single = cleanyourpc.render_html_report(before)
        self.assertIn("CleanYourPC Health Scorecard", html_single)
        self.assertIn("Modern Standby (S0ix)", html_single)
        self.assertIn("Video Decode Advisory (AV1)", html_single)
        self.assertIn("Live CPU Telemetry", html_single)
        self.assertIn("4410 MHz", html_single)
        self.assertIn("NVIDIA GPU Telemetry", html_single)
        self.assertIn("Fan: <code>45%</code>", html_single)
        self.assertIn("HWiNFO64", html_single)
        self.assertNotIn("<script>alert(1)</script>", html_single, "HTML report must escape untrusted strings")
        self.assertNotIn("<script>bad()</script>", html_single, "HTML report must escape trap strings")

        # Legacy v2/v3 snapshot with raw [N/A] / [Not Supported] fields must strip placeholders cleanly
        legacy_nv = json.loads(json.dumps(after))
        legacy_nv.pop("cpu_telemetry", None)
        legacy_nv["nvidia_smi"] = {
            "name": "NVIDIA GeForce GTX 1660 Ti",
            "temp_c": "[N/A]",
            "power_draw_w": "[N/A]",
            "power_limit_w": "[Not Supported]",
            "thermal_throttl": "[Not Supported]",
        }
        legacy_html = cleanyourpc.render_html_report(legacy_nv)
        self.assertIn("NVIDIA GeForce GTX 1660 Ti", legacy_html)
        self.assertNotIn("[N/A]", legacy_html)
        self.assertNotIn("[Not Supported]", legacy_html)

        # Absent telemetry omits HWiNFO64 note; new NVIDIA trap scores -4 once
        no_tel = json.loads(json.dumps(after))
        no_tel.pop("cpu_telemetry", None)
        no_tel.pop("nvidia_smi", None)
        no_tel["traps"] = ["NVIDIA GPU fan is running high (85%) despite low GPU load (3%, 58 C)."]
        self.assertNotIn("HWiNFO64", cleanyourpc.render_html_report(no_tel))
        no_tel_score = cleanyourpc.compute_health_score(no_tel)
        self.assertEqual(no_tel_score["score"], score_after["score"] - 4)

        # Degraded snapshot banner, battery unavailable_reason, and OEM-Managed/Stub driver guidance
        deg = json.loads(json.dumps(after))
        deg["degraded"] = True
        deg["battery_health"] = {"present": True, "charge_pct": 100, "health_pct": None, "unavailable_reason": "Firmware does not expose mWh."}
        deg["drivers"] = [
            {"role": "Chipset", "device": "Intel LPC", "driver_version": "10.1.12.2", "driver_date": "1968-07-17", "status": "Stub (Chipset)", "guidance": "Vendor INF placeholder date."},
            {"role": "GPU", "device": "Intel Iris Plus", "driver_version": "31.0.101.2125", "driver_date": "2023-05-23", "status": "OEM-Managed (Windows Update)", "guidance": "Surface drivers ship via Windows Update."},
        ]
        deg_html = cleanyourpc.render_html_report(deg)
        self.assertIn("Degraded Snapshot:", deg_html)
        self.assertIn("Firmware does not expose mWh.", deg_html)
        self.assertIn("Vendor INF placeholder date.", deg_html)
        self.assertIn("Surface drivers ship via Windows Update.", deg_html)

        with tempfile.TemporaryDirectory() as td:
            bf = Path(td) / "before.json"
            af = Path(td) / "after.json"
            out_html = Path(td) / "scorecard.html"
            bf.write_text(json.dumps(before), encoding="utf-8")
            af.write_text(json.dumps(after), encoding="utf-8")

            res = subprocess.run(
                [sys.executable, str(CLI_SCRIPT), "report", str(bf), str(af), "--out", str(out_html)],
                capture_output=True,
                text=True,
            )
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertTrue(out_html.is_file())
            rendered = out_html.read_text(encoding="utf-8")
            self.assertIn("Before vs. After Cleanup", rendered)
            self.assertIn("+4.7 GB", rendered)

    def test_v080_surface_guardrails_catalog_and_per_user_service_compare(self) -> None:
        rules = cleanyourpc.load_protected_rules()
        for svc in ("esifsvc", "IntelAudioService", "WbioSrvc", "BDESVC", "PenService_41c40", "SurfaceService"):
            self.assertIsNotNone(cleanyourpc.is_protected("service", svc, rules), f"Expected protected service: {svc}")

        cat_ids = {it["id"] for it in cleanyourpc.load_catalog_items()}
        for expected in (
            "appx:Microsoft.M365Companions",
            "appx:Microsoft.OneConnect",
            "appx:Microsoft.Messaging",
            "appx:Microsoft.SurfaceHub",
            "appx:Microsoft.Whiteboard",
            "appx:MicrosoftTeams",
            "appx:MSTeams",
            "appx:Microsoft.ZuneMusic",
            "appx:Microsoft.ZuneVideo",
        ):
            self.assertIn(expected, cat_ids, f"Missing expected v0.8.0 catalog entry: {expected}")

        # Per-user service suffix normalization prevents false diffs across sessions
        before = {
            "services": [
                {"name": "AarSvc_41c40", "start_mode": "Manual", "state": "Stopped"},
                {"name": "CDPUserSvc_41c40", "start_mode": "Auto", "state": "Running"},
            ],
            "appx": [],
            "tasks": [],
            "startup": [],
            "traps": [],
        }
        after = {
            "services": [
                {"name": "AarSvc_99ff1", "start_mode": "Manual", "state": "Running"},
                {"name": "CDPUserSvc_99ff1", "start_mode": "Disabled", "state": "Stopped"},
            ],
            "appx": [],
            "tasks": [],
            "startup": [],
            "traps": [],
        }
        diff = cleanyourpc.compare_snapshots(before, after)
        self.assertEqual(diff["disabled_services"], ["CDPUserSvc_<session>"])
        self.assertEqual(diff["manual_services"], [])
        self.assertFalse(diff["degraded_warning"])

        # Degraded before-snapshot surfaces warning in compare.py & before/after report.py
        before_deg = json.loads(json.dumps(before))
        before_deg["degraded"] = True
        deg_diff = cleanyourpc.compare_snapshots(before_deg, after)
        self.assertTrue(deg_diff["degraded_warning"])
        self.assertIn("degraded", cleanyourpc.render_compare_markdown(deg_diff))
        self.assertIn("degraded", cleanyourpc.render_compare_text(deg_diff))
        self.assertIn("Degraded Snapshot:", cleanyourpc.render_html_report(before_deg, after))

    def test_v081_asus_guardrails_thirdparty_catalog_and_profile(self) -> None:
        rules = cleanyourpc.load_protected_rules()
        for item_type, target in [
            ("service", "CxAudMsg"),
            ("service", "SAService"),
            ("service", "ICEsoundService"),
            ("task", "ASUS Smart Gesture Launcher"),
            ("startup", "AVGUI.exe"),
            ("startup", "AvastUI.exe"),
            ("startup", "KasperskyUI"),
            ("startup", "NortonSecurity"),
            ("startup", "BitdefenderAgent"),
            ("startup", "ESETGui"),
            ("startup", "egui"),
            ("startup", "MalwarebytesTray"),
        ]:
            self.assertIsNotNone(
                cleanyourpc.is_protected(item_type, target, rules),
                f"Expected {item_type}:{target} to be hard-protected in v0.8.1",
            )

        cat_ids = {it["id"] for it in cleanyourpc.load_catalog_items()}
        for expected in (
            "service:NvTelemetryContainer",
            "task:NvTmRep_CrashReport",
            "startup:GoogleChromeAutoLaunch",
            "startup:Adobe Acrobat Synchronizer",
            "startup:Logitech Download Assistant",
            "startup:Wavesor SWUpdater",
            "task:WaveBrowser-AutoStart",
            "task:WavesorSWUpdaterTaskUser",
            "startup:Web Companion",
        ):
            self.assertIn(expected, cat_ids, f"Missing expected v0.8.1 catalog entry: {expected}")

        # Negative collision checks: new catalog targets & unrelated startups must not be blocked by protected.json
        for item_type, target in [
            ("service", "NvTelemetryContainer"),
            ("task", "NvTmRep_CrashReport1_{B2FE1952-0186-46C3-BAEC-A80AA35AC5B8}"),
            ("startup", "GoogleChromeAutoLaunch_0123456789ABCDEF0123456789ABCDEF"),
            ("startup", "Adobe Acrobat Synchronizer"),
            ("startup", "Adobe Acrobat Synchronizer 2020"),
            ("startup", "Logitech Download Assistant"),
            ("startup", "Wavesor SWUpdater"),
            ("task", "WaveBrowser-AutoStart"),
            ("task", "WavesorSWUpdaterTaskUser<USER-SID>Core"),
            ("startup", "Web Companion"),
            ("startup", "ColorPreset"),
            ("startup", "AudioReset"),
            ("startup", "LoadAvg"),
        ]:
            self.assertIsNone(
                cleanyourpc.is_protected(item_type, target, rules),
                f"Unexpected protected collision for {item_type}:{target}",
            )

        # End-to-end matcher check on an ASUS-like snapshot
        snap = {
            "os": {"tag": "win10", "build": 19045},
            "appx": [],
            "services": [
                {"name": "CxAudMsg", "start_mode": "Auto", "state": "Running"},
                {"name": "SAService", "start_mode": "Auto", "state": "Running"},
                {"name": "ICEsoundService", "start_mode": "Auto", "state": "Running"},
                {"name": "NvTelemetryContainer", "start_mode": "Auto", "state": "Running"},
                {"name": "NVDisplay.ContainerLocalSystem", "start_mode": "Auto", "state": "Running"},
            ],
            "tasks": [
                {"name": "ASUS Smart Gesture Launcher", "path": "\\", "state": "Ready"},
                {"name": "NvTmRep_CrashReport1_{B2FE1952}", "path": "\\", "state": "Ready"},
                {"name": "WaveBrowser-AutoStart", "path": "\\Wavesor\\", "state": "Ready"},
                {"name": "WavesorSWUpdaterTaskUser<USER-SID>Core", "path": "\\", "state": "Ready"},
            ],
            "startup": [
                {"name": "AVGUI.exe", "scope": "HKLM", "enabled": True},
                {"name": "egui", "scope": "HKLM", "enabled": True},
                {"name": "Wavesor SWUpdater", "scope": "HKCU", "enabled": True},
                {"name": "Web Companion", "scope": "HKCU", "enabled": True},
                {"name": "Logitech Download Assistant", "scope": "HKLM", "enabled": True},
                {"name": "Adobe Acrobat Synchronizer 2020", "scope": "HKCU", "enabled": True},
                {"name": "GoogleChromeAutoLaunch_0123456789ABCDEF0123456789ABCDEF", "scope": "HKCU", "enabled": True},
                {"name": "ColorPreset", "scope": "HKCU", "enabled": True},
            ],
        }
        result = cleanyourpc.match_snapshot(snap, include_unknown=True)
        matched_by_target = {m["target"]: m for m in result["matches"]}
        for expected_target, expected_cat in [
            ("NvTelemetryContainer", "Third-Party Telemetry"),
            ("NvTmRep_CrashReport1_{B2FE1952}", "Third-Party Telemetry"),
            ("Wavesor SWUpdater", "Bundled PUP & Adware"),
            ("WaveBrowser-AutoStart", "Bundled PUP & Adware"),
            ("WavesorSWUpdaterTaskUser<USER-SID>Core", "Bundled PUP & Adware"),
            ("Web Companion", "Bundled PUP & Adware"),
            ("Logitech Download Assistant", "Third-Party Updaters"),
            ("Adobe Acrobat Synchronizer 2020", "Third-Party Updaters"),
            ("GoogleChromeAutoLaunch_0123456789ABCDEF0123456789ABCDEF", "Third-Party Updaters"),
            ("ColorPreset", "Uncataloged Startup Entries (Review Carefully)"),
        ]:
            self.assertIn(expected_target, matched_by_target)
            self.assertEqual(matched_by_target[expected_target]["category"], expected_cat)
        for shielded in ("CxAudMsg", "SAService", "ICEsoundService", "ASUS Smart Gesture Launcher", "AVGUI.exe", "egui", "NVDisplay.ContainerLocalSystem"):
            self.assertNotIn(shielded, matched_by_target, f"Protected item {shielded} leaked into matches!")

        # Multi-AV warning renders cleanly in HTML report without double deduction
        multi_av_snap = {
            "schema_version": 4,
            "os": {"caption": "Windows 10", "build": 19045},
            "hardware": {"vendor": "ASUSTeK", "model": "X456UR", "ram_gb": 11.7},
            "metrics": {"ram_free_gb": 7.95, "c_free_gb": 34.59, "c_free_pct": 35.7, "running_services": 122, "appx_count": 30, "startup_count": 3},
            "security_hygiene": {
                "alert_count": 1,
                "defender": {"active_antivirus": ["Kaspersky Security Cloud", "AVG Antivirus"], "third_party_av": True},
                "defender_warnings": ["Multiple active antivirus products reported by Windows Security Center (Kaspersky Security Cloud, AVG Antivirus)."],
            },
            "traps": ["[SECURITY HYGIENE] Multiple active antivirus products reported by Windows Security Center (Kaspersky Security Cloud, AVG Antivirus)."],
        }
        multi_av_html = cleanyourpc.render_html_report(multi_av_snap)
        self.assertIn("Multiple active antivirus products reported", multi_av_html)
        multi_av_score = cleanyourpc.compute_health_score(multi_av_snap)
        self.assertEqual(multi_av_score["score"], 90, f"Expected single -10 security deduction (no double-deduction): {multi_av_score}")

        # Verified 4th PC profile exists
        asus_dir = REPO_ROOT / "examples" / "asus-x456ur-win10"
        self.assertTrue((asus_dir / "README.md").is_file())
        self.assertTrue((asus_dir / "debloat.txt").is_file())


if __name__ == "__main__":
    unittest.main()
