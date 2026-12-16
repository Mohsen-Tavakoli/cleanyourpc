#!/usr/bin/env python3
"""PowerShell syntax & guardrail behavioral regression tests for CleanYourPC.

Runs automatically on Windows (skipped cleanly on macOS/Linux so the full test suite
remains cross-platform). All tests are strictly read-only / -DryRun and make ZERO
changes to the host OS.
"""

from __future__ import annotations

import os
import platform
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
TOOLS_DIR = REPO_ROOT / "tools"
IS_WINDOWS = platform.system() == "Windows"


def run_ps(args: list[str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", *args],
        capture_output=True,
        text=True,
        timeout=45,
    )


@unittest.skipUnless(IS_WINDOWS, "PowerShell engine tests require Windows")
class TestPowerShellEngine(unittest.TestCase):
    def test_all_powershell_scripts_parse_without_syntax_errors(self) -> None:
        ps_files = sorted(TOOLS_DIR.rglob("*.ps1"))
        self.assertGreaterEqual(len(ps_files), 7)
        for ps_file in ps_files:
            cmd = (
                f"$e=$null; "
                f"[System.Management.Automation.Language.Parser]::ParseFile('{ps_file}', [ref]$null, [ref]$e) | Out-Null; "
                f"if ($e.Count -gt 0) {{ $e | ForEach-Object {{ Write-Error $_.Message }}; exit 1 }}"
            )
            res = run_ps(["-Command", cmd])
            self.assertEqual(res.returncode, 0, f"Syntax error in {ps_file.name}:\n{res.stderr}")

    def test_shared_common_library_helpers_work_when_dot_sourced(self) -> None:
        common_ps = TOOLS_DIR / "lib" / "common.ps1"
        ver = (REPO_ROOT / "VERSION").read_text(encoding="utf-8").strip()
        cmd = (
            f". '{common_ps}'; "
            f"$v = Get-CleanYourPCVersion; "
            f"$rules = Load-ProtectedRules; "
            f"$prot = Test-IsProtected -Type 'service' -TargetName 'WinDefend' -ProtectedRules $rules; "
            f"$obj = [ordered]@{{ enabled = $true; task = 'OneDrive Reporting Task-S-1-5-21-123456789-987654321-111222333-1001' }}; "
            f"$cleanJson = (Protect-SanitizedObject -InputObject $obj) | ConvertTo-Json -Compress; "
            f"Write-Output \"VER=$v|PROT=$($null -ne $prot)|JSON=$cleanJson\""
        )
        res = run_ps(["-Command", cmd])
        self.assertEqual(res.returncode, 0, f"common.ps1 dot-source failed:\n{res.stderr}")
        self.assertIn(f"VER={ver}|PROT=True|", res.stdout)
        import json
        json_part = res.stdout.strip().split("JSON=", 1)[1]
        parsed = json.loads(json_part)
        self.assertIs(parsed["enabled"], True)
        self.assertEqual(parsed["task"], "OneDrive Reporting Task-<USER-SID>")

    def test_driver_backup_restore_rejects_missing_and_empty_dirs(self) -> None:
        missing = run_ps(["-File", str(TOOLS_DIR / "driver-backup.ps1"), "-Action", "Restore", "-BackupDir", "C:\\NonExistent\\CleanYourPC\\Drivers"])
        self.assertNotEqual(missing.returncode, 0, "Expected driver-backup Restore to fail for missing dir")

        with tempfile.TemporaryDirectory() as td:
            empty = run_ps(["-File", str(TOOLS_DIR / "driver-backup.ps1"), "-Action", "Restore", "-BackupDir", td])
            self.assertNotEqual(empty.returncode, 0, "Expected driver-backup Restore to fail for dir with no .inf files")

    def test_driver_backup_list_and_dry_run_make_zero_changes(self) -> None:
        backups_dir = REPO_ROOT / "backups"
        before_backups = set(backups_dir.iterdir()) if backups_dir.is_dir() else set()

        list_res = run_ps(["-File", str(TOOLS_DIR / "driver-backup.ps1"), "-Action", "List"])
        self.assertEqual(list_res.returncode, 0, f"driver-backup List failed:\n{list_res.stderr}")
        self.assertIn("Exportable OEM Driver Packages", list_res.stdout)

        dry_res = run_ps(["-File", str(TOOLS_DIR / "driver-backup.ps1"), "-Action", "Backup", "-DryRun"])
        self.assertEqual(dry_res.returncode, 0, f"driver-backup DryRun failed:\n{dry_res.stderr}")
        self.assertIn("[DRY-RUN] Preview complete.", dry_res.stdout)

        after_backups = set(backups_dir.iterdir()) if backups_dir.is_dir() else set()
        self.assertEqual(before_backups, after_backups, "driver-backup -DryRun must not create backup folders")

    def test_apply_profile_without_profile_path_is_refused(self) -> None:
        res = run_ps(["-File", str(TOOLS_DIR / "cleanyourpc.ps1"), "-ApplyProfile", "-DryRun"])
        self.assertNotEqual(res.returncode, 0, "Expected -ApplyProfile without -ProfilePath to fail")
        combined = res.stdout + res.stderr
        self.assertIn("requires -ProfilePath", combined)

    def test_profile_targeting_protected_items_is_hard_blocked(self) -> None:
        backups_dir = REPO_ROOT / "backups"
        before_backups = set(backups_dir.iterdir()) if backups_dir.is_dir() else set()

        with tempfile.TemporaryDirectory() as td:
            malicious_plan = Path(td) / "malicious.plan.txt"
            malicious_plan.write_text(
                "\n".join(
                    [
                        "service:WinDefend",
                        "service:GameInputRedistService",
                        "service:HPOmenCap",
                        "service:AMD External Events Utility",
                        "service:FlexNet Licensing Service 64",
                        "appx:Microsoft.WindowsStore",
                    ]
                )
                + "\n",
                encoding="utf-8",
            )

            res = run_ps(
                [
                    "-File",
                    str(TOOLS_DIR / "cleanyourpc.ps1"),
                    "-ProfilePath",
                    str(malicious_plan),
                    "-ApplyProfile",
                    "-DryRun",
                ]
            )
            self.assertEqual(res.returncode, 0, f"Unexpected failure:\n{res.stdout}\n{res.stderr}")
            self.assertIn("[BLOCKED] Profile requested protected target service:WinDefend", res.stdout)
            self.assertIn("[BLOCKED] Profile requested protected target service:GameInputRedistService", res.stdout)
            self.assertIn("[BLOCKED] Profile requested protected target service:HPOmenCap", res.stdout)
            self.assertIn("[BLOCKED] Profile requested protected target service:AMD External Events Utility", res.stdout)
            self.assertIn("[BLOCKED] Profile requested protected target service:FlexNet Licensing Service 64", res.stdout)
            self.assertIn("[BLOCKED] Profile requested protected target appx:Microsoft.WindowsStore", res.stdout)
            self.assertIn("Found 0 actionable item(s)", res.stdout)

        after_backups = set(backups_dir.iterdir()) if backups_dir.is_dir() else set()
        self.assertEqual(before_backups, after_backups, "Dry-run must not create any backup folders")

    def test_apply_profile_dry_run_makes_zero_changes(self) -> None:
        backups_dir = REPO_ROOT / "backups"
        before_backups = set(backups_dir.iterdir()) if backups_dir.is_dir() else set()

        with tempfile.TemporaryDirectory() as td:
            plan = Path(td) / "benign.plan.txt"
            plan.write_text(
                "\n".join(
                    [
                        "# Non-existent + safe test items",
                        "appx:CleanYourPC.NonExistentTestPackage",
                        "service:RetailDemo",
                        "tweak:disable-taskbar-widgets",
                    ]
                )
                + "\n",
                encoding="utf-8",
            )

            res = run_ps(
                [
                    "-File",
                    str(TOOLS_DIR / "cleanyourpc.ps1"),
                    "-ProfilePath",
                    str(plan),
                    "-ApplyProfile",
                    "-DryRun",
                ]
            )
            self.assertEqual(res.returncode, 0, f"Dry-run failed:\n{res.stdout}\n{res.stderr}")
            self.assertTrue(
                "[DRY-RUN] Preview complete." in res.stdout or "No pending items found" in res.stdout,
                f"Unexpected dry-run output:\n{res.stdout}",
            )

        after_backups = set(backups_dir.iterdir()) if backups_dir.is_dir() else set()
        self.assertEqual(before_backups, after_backups, "Dry-run must not create any backup folders")

    def test_restore_rejects_missing_backup_dir(self) -> None:
        res = run_ps(["-File", str(TOOLS_DIR / "restore.ps1"), "-BackupDir", "C:\\NonExistent\\CleanYourPC\\Backup"])
        self.assertNotEqual(res.returncode, 0, "Expected restore.ps1 to exit non-zero for missing BackupDir")

    def test_help_guide_prints_offline_glossary(self) -> None:
        res = run_ps(["-File", str(TOOLS_DIR / "cleanyourpc.ps1"), "-HelpGuide"])
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("Offline Beginner's Guide", res.stdout)
        self.assertIn("HOW DO BACKUPS & UNDO WORK?", res.stdout)

    def test_interactive_info_card_displays_offline_explanation(self) -> None:
        proc = subprocess.run(
            [
                "powershell.exe",
                "-NoProfile",
                "-ExecutionPolicy",
                "Bypass",
                "-File",
                str(TOOLS_DIR / "cleanyourpc.ps1"),
                "-DryRun",
            ],
            input="i\ny\nq\n",
            capture_output=True,
            text=True,
            timeout=45,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr)
        if "Found 0 actionable" not in proc.stdout:
            self.assertIn("OFFLINE INFO CARD", proc.stdout)
            self.assertIn("What type?", proc.stdout)
            self.assertIn("How to undo", proc.stdout)
            self.assertIn("-> Queued.", proc.stdout)

    def test_sanitized_session_log_writes_and_scrubs_username(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            log_path = Path(td) / "dryrun-session.log"
            res = run_ps(
                [
                    "-File",
                    str(TOOLS_DIR / "cleanyourpc.ps1"),
                    "-NonInteractive",
                    "-LogFile",
                    str(log_path),
                ]
            )
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertTrue(log_path.is_file(), "Expected -LogFile to create a sanitized session log")
            content = log_path.read_text(encoding="utf-8-sig")
            self.assertIn("CleanYourPC v", content)
            user = os.environ.get("USERNAME", "")
            if user and len(user) >= 3:
                self.assertNotIn(user.lower(), content.lower(), "Session log must scrub USERNAME")
            host = os.environ.get("COMPUTERNAME", "")
            if host and len(host) >= 3:
                self.assertNotIn(host.lower(), content.lower(), "Session log must scrub COMPUTERNAME")

    def test_restore_list_backups_exits_cleanly(self) -> None:
        res = run_ps(["-File", str(TOOLS_DIR / "restore.ps1"), "-ListBackups"])
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("Available Backups", res.stdout)

    def test_restore_all_handles_no_backups_cleanly(self) -> None:
        backups_dir = REPO_ROOT / "backups"
        if not backups_dir.is_dir() or not list(backups_dir.glob("backup-*")):
            res = run_ps(["-File", str(TOOLS_DIR / "restore.ps1"), "-RestoreAll"])
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertIn("No CleanYourPC backups found", res.stdout)

    def test_cpu_boost_status_and_dry_run(self) -> None:
        status = run_ps(["-File", str(TOOLS_DIR / "cpu-boost.ps1"), "-Mode", "Status"])
        self.assertEqual(status.returncode, 0, status.stderr)
        self.assertIn("Active Plan", status.stdout)
        self.assertIn("Current AC", status.stdout)

        dry = run_ps(["-File", str(TOOLS_DIR / "cpu-boost.ps1"), "-Mode", "EfficientAggressive", "-DryRun"])
        self.assertEqual(dry.returncode, 0, dry.stderr)
        self.assertIn("[DRY-RUN] Preview complete.", dry.stdout)

    def test_cleanup_storage_dry_run_makes_zero_changes(self) -> None:
        res = run_ps(["-File", str(TOOLS_DIR / "cleanup-storage.ps1"), "-DryRun"])
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("User %TEMP%", res.stdout)
        self.assertIn("[DRY-RUN] Scan complete. Zero files were deleted.", res.stdout)

    def test_audit_read_only_snapshot_includes_v4_health_and_json_stdout(self) -> None:
        import json

        with tempfile.TemporaryDirectory() as td:
            snap_path = Path(td) / "audit-test.json"
            res = run_ps(["-File", str(TOOLS_DIR / "audit.ps1"), "-OutFile", str(snap_path), "-Json"])
            self.assertEqual(res.returncode, 0, f"audit.ps1 failed:\n{res.stderr}")
            self.assertTrue(snap_path.is_file(), "Expected audit.ps1 -OutFile to write JSON snapshot")
            raw = snap_path.read_text(encoding="utf-8-sig")
            data = json.loads(raw)
            stdout_data = json.loads(res.stdout)
            self.assertEqual(data.get("schema_version"), 4)
            self.assertEqual(stdout_data.get("schema_version"), 4)
            for key in (
                "drivers",
                "pnp_errors",
                "usb_wifi_health",
                "wifi_event_health",
                "storage_health",
                "battery_health",
                "gpu_codec_advisory",
                "cpu_telemetry",
                "power_platform",
                "degraded",
                "process_summary",
                "security_hygiene",
                "warnings",
            ):
                self.assertIn(key, data, f"Missing v4 snapshot field: {key}")
            self.assertNotRegex(raw, r"S-1-5-21-\d+-\d+-\d+-\d+", "Snapshot must scrub Windows User SIDs")

    def test_audit_checks_cpu_and_nvidia_telemetry_helpers(self) -> None:
        import json

        checks_ps = TOOLS_DIR / "lib" / "audit-checks.ps1"
        cmd = (
            f". '{checks_ps}'; "
            "$desk = ConvertFrom-NvidiaSmiLine -CsvLine 'NVIDIA GeForce GTX 1080, 58, 85, 50.10, 240.00, 3, P0, Not Active'; "
            "$deskTraps = @(Get-NvidiaGpuTraps -NvidiaTelemetry $desk); "
            "$lap = ConvertFrom-NvidiaSmiLine -CsvLine 'NVIDIA GeForce GTX 1660 Ti, 86, [N/A], 65.00, [Not Supported], 98, P0, Active'; "
            "$lapTraps = @(Get-NvidiaGpuTraps -NvidiaTelemetry $lap); "
            "$hot = ConvertFrom-NvidiaSmiLine -CsvLine 'NVIDIA GeForce RTX 3070, 84, 0, 120.50, 220.00, 0, P0'; "
            "$hotTraps = @(Get-NvidiaGpuTraps -NvidiaTelemetry $hot); "
            "$bad = ConvertFrom-NvidiaSmiLine -CsvLine 'not-enough-columns, 1, 2'; "
            "$origCult = [System.Threading.Thread]::CurrentThread.CurrentCulture; "
            "try { "
            "  [System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::GetCultureInfo('de-DE'); "
            "  $deGpu = ConvertFrom-NvidiaSmiLine -CsvLine 'NVIDIA GeForce GTX 1080, 8.5, 40, 12.50, 240.00, 5, P8, Not Active'; "
            "  $deTraps = @(Get-NvidiaGpuTraps -NvidiaTelemetry $deGpu); "
            "} finally { [System.Threading.Thread]::CurrentThread.CurrentCulture = $origCult }; "
            "$fakeCpu = [PSCustomObject]@{ Name='Intel Core i7-7700K'; NumberOfCores=4; NumberOfLogicalProcessors=8; MaxClockSpeed=4200; CurrentClockSpeed=4200; LoadPercentage=14 }; "
            "$cpuTel = Get-CpuLiveTelemetry -CpuObj $fakeCpu; "
            "$out = [ordered]@{ desk=$desk; desk_traps=$deskTraps; lap=$lap; lap_traps=$lapTraps; hot=$hot; hot_traps=$hotTraps; bad=$bad; de_traps=$deTraps; cpu=$cpuTel }; "
            "$out | ConvertTo-Json -Depth 5 -Compress"
        )
        res = run_ps(["-Command", cmd])
        self.assertEqual(res.returncode, 0, f"audit-checks helper test failed:\n{res.stderr}")
        parsed = json.loads(res.stdout)
        self.assertEqual(parsed["desk"]["fan_speed_pct"], "85")
        self.assertEqual(parsed["desk"]["utilization_pct"], "3")
        self.assertEqual(parsed["desk"]["pstate"], "P0")
        self.assertTrue(any("fan is running high" in t for t in parsed["desk_traps"]), f"Got: {parsed['desk_traps']}")
        self.assertIsNone(parsed["lap"]["fan_speed_pct"])
        self.assertIsNone(parsed["lap"]["power_limit_w"])
        self.assertTrue(any("thermal throttling is ACTIVE" in t for t in parsed["lap_traps"]), f"Got: {parsed['lap_traps']}")
        self.assertEqual(parsed["hot"]["fan_speed_pct"], "0")
        self.assertEqual(parsed["hot"]["utilization_pct"], "0")
        self.assertIsNone(parsed["hot"]["thermal_throttl"])
        self.assertTrue(any("temperature is elevated" in t for t in parsed["hot_traps"]), f"Got: {parsed['hot_traps']}")
        self.assertIsNone(parsed["bad"])
        self.assertEqual(parsed["de_traps"], [], "Comma-decimal locale must parse dot-decimal nvidia-smi temps accurately")
        self.assertEqual(parsed["cpu"]["name"], "Intel Core i7-7700K")
        self.assertEqual(parsed["cpu"]["base_clock_mhz"], 4200)

    def test_cleanyourpc_from_snapshot_and_native_json_output(self) -> None:
        import json

        synthetic_snap = {
            "schema_version": 4,
            "os": {"caption": "Windows 11 Home", "build": 26200, "tag": "win11"},
            "hardware": {"vendor": "Microsoft Corporation", "model": "Surface Laptop", "ram_gb": 16},
            "appx": ["Microsoft.BingNews", "Microsoft.WindowsStore"],
            "services": [
                {"name": "DiagTrack", "display_name": "Connected User Experiences", "start_mode": "Auto", "state": "Running"},
                {"name": "MapsBroker", "display_name": "Downloaded Maps Manager", "start_mode": "Manual", "state": "Stopped"},
                {"name": "WinDefend", "display_name": "Microsoft Defender", "start_mode": "Auto", "state": "Running"},
            ],
            "tasks": [
                {"name": "Consolidator", "path": "\\Microsoft\\Windows\\Customer Experience Improvement Program\\", "state": "Ready"},
                {"name": "OneDrive Reporting Task-<USER-SID>", "path": "\\", "state": "Ready"},
            ],
            "startup": [{"name": "OneDrive", "scope": "HKCU", "enabled": True}],
        }
        with tempfile.TemporaryDirectory() as td:
            snap_file = Path(td) / "synthetic.json"
            plan_file = Path(td) / "manual-svc.plan.txt"
            snap_file.write_text(json.dumps(synthetic_snap), encoding="utf-8")
            plan_file.write_text("service:MapsBroker\n", encoding="utf-8")

            res = run_ps(
                [
                    "-File",
                    str(TOOLS_DIR / "cleanyourpc.ps1"),
                    "-FromSnapshot",
                    str(snap_file),
                    "-NonInteractive",
                    "-SkipTweaks",
                    "-Json",
                ]
            )
            self.assertEqual(res.returncode, 0, f"cleanyourpc -FromSnapshot -Json failed:\n{res.stderr}")
            payload = json.loads(res.stdout)
            self.assertEqual(payload.get("source"), "snapshot")
            plan_lines = {it["plan_line"] for it in payload.get("items", [])}
            self.assertIn("appx:Microsoft.BingNews", plan_lines)
            self.assertIn("service:DiagTrack", plan_lines)
            self.assertIn("task:Consolidator", plan_lines)
            self.assertIn("task:OneDrive Reporting Task-S-1-5-21-*", plan_lines)
            self.assertNotIn("service:MapsBroker", plan_lines)
            self.assertNotIn("appx:Microsoft.WindowsStore", plan_lines)
            self.assertNotIn("service:WinDefend", plan_lines)

            # Already-Manual catalog service passed via -ProfilePath must NOT be downgraded to disable
            man_res = run_ps(
                [
                    "-File",
                    str(TOOLS_DIR / "cleanyourpc.ps1"),
                    "-FromSnapshot",
                    str(snap_file),
                    "-ProfilePath",
                    str(plan_file),
                    "-ApplyProfile",
                    "-DryRun",
                    "-SkipTweaks",
                    "-Json",
                ]
            )
            self.assertEqual(man_res.returncode, 0, man_res.stderr)
            man_payload = json.loads(man_res.stdout)
            self.assertEqual(man_payload["counts"]["total"], 0, "Already-Manual catalog service must not fall back to disable")
            self.assertEqual(man_payload["profile_summary"]["already_compliant"], 1)

            # Verify per-line profile outcomes: already_compliant + not_found + unknown tweak + wildcard runtime-blocked (no double-count)
            mixed_plan = Path(td) / "mixed.plan.txt"
            mixed_plan.write_text(
                "service:MapsBroker\nappx:CleanYourPC.NonExistentApp\ntweak:nonexistent-tweak-id\nservice:*Defend*\n",
                encoding="utf-8",
            )
            mix_res = run_ps(
                [
                    "-File",
                    str(TOOLS_DIR / "cleanyourpc.ps1"),
                    "-FromSnapshot",
                    str(snap_file),
                    "-ProfilePath",
                    str(mixed_plan),
                    "-ApplyProfile",
                    "-DryRun",
                    "-Json",
                ]
            )
            self.assertEqual(mix_res.returncode, 0, mix_res.stderr)
            mix_payload = json.loads(mix_res.stdout)
            self.assertEqual(mix_payload["profile_summary"]["planned"], 4)
            self.assertEqual(mix_payload["profile_summary"]["already_compliant"], 1)
            self.assertEqual(mix_payload["profile_summary"]["not_found"], 2)
            self.assertEqual(mix_payload["profile_summary"]["blocked"], 1)

            # -ApplyProfile -Json without -DryRun must fail fast rather than silently skipping apply
            bad_res = run_ps(
                [
                    "-File",
                    str(TOOLS_DIR / "cleanyourpc.ps1"),
                    "-ProfilePath",
                    str(plan_file),
                    "-ApplyProfile",
                    "-Json",
                ]
            )
            self.assertNotEqual(bad_res.returncode, 0, "Expected -ApplyProfile -Json without -DryRun to fail fast")

    def test_usb_wifi_tune_dry_run_and_doh_make_zero_changes(self) -> None:
        backups_dir = REPO_ROOT / "backups"
        before_backups = set(backups_dir.iterdir()) if backups_dir.is_dir() else set()

        res = run_ps(["-File", str(TOOLS_DIR / "usb-wifi-tune.ps1"), "-DryRun", "-DnsMode", "CloudflareGoogle", "-EnableDoH"])
        self.assertEqual(res.returncode, 0, f"usb-wifi-tune -DryRun -EnableDoH failed:\n{res.stderr}")
        self.assertIn("[DRY-RUN] Preview complete.", res.stdout)

        after_backups = set(backups_dir.iterdir()) if backups_dir.is_dir() else set()
        self.assertEqual(before_backups, after_backups, "usb-wifi-tune -DryRun must not create backup folders")

    def test_system_repair_dry_run_makes_zero_changes(self) -> None:
        chk = run_ps(["-File", str(TOOLS_DIR / "system-repair.ps1"), "-Mode", "Check", "-DryRun"])
        self.assertEqual(chk.returncode, 0, f"system-repair Check -DryRun failed:\n{chk.stderr}")
        self.assertIn("DISM.exe /Online /Cleanup-Image /CheckHealth", chk.stdout)
        self.assertIn("[DRY-RUN] Preview complete.", chk.stdout)

        rep = run_ps(["-File", str(TOOLS_DIR / "system-repair.ps1"), "-Mode", "Repair", "-DryRun"])
        self.assertEqual(rep.returncode, 0, f"system-repair Repair -DryRun failed:\n{rep.stderr}")
        self.assertIn("DISM.exe /Online /Cleanup-Image /RestoreHealth", rep.stdout)
        self.assertIn("sfc.exe /scannow", rep.stdout)

    def test_powershell_banners_match_shared_version_file(self) -> None:
        ver = (REPO_ROOT / "VERSION").read_text(encoding="utf-8").strip()
        expected = f"CleanYourPC v{ver}"
        for args in (
            ["-File", str(TOOLS_DIR / "cleanyourpc.ps1"), "-HelpGuide"],
            ["-File", str(TOOLS_DIR / "restore.ps1"), "-ListBackups"],
            ["-File", str(TOOLS_DIR / "cpu-boost.ps1"), "-Mode", "Status"],
            ["-File", str(TOOLS_DIR / "cleanup-storage.ps1"), "-DryRun"],
            ["-File", str(TOOLS_DIR / "driver-backup.ps1"), "-Action", "List"],
            ["-File", str(TOOLS_DIR / "usb-wifi-tune.ps1"), "-DryRun"],
            ["-File", str(TOOLS_DIR / "system-repair.ps1"), "-Mode", "Check", "-DryRun"],
        ):
            res = run_ps(args)
            self.assertEqual(res.returncode, 0, f"{args} failed:\n{res.stderr}")
            self.assertIn(expected, res.stdout, f"Expected '{expected}' in output of {args}")

    def test_v080_audit_helpers_batteryreport_iris_plus_drivers_wlan_and_json_array(self) -> None:
        import json

        checks_ps = TOOLS_DIR / "lib" / "audit-checks.ps1"
        engine_ps = TOOLS_DIR / "lib" / "engine.ps1"
        cmd = (
            f". '{checks_ps}'; . '{engine_ps}'; "
            "$xml = '<BatteryReport xmlns=\"http://schemas.microsoft.com/battery/2012\"><Batteries>"
            "<Battery><DesignCapacity>45000</DesignCapacity><FullChargeCapacity>36000</FullChargeCapacity><CycleCount>120</CycleCount></Battery>"
            "</Batteries></BatteryReport>'; "
            "$bat = ConvertFrom-BatteryReportXml -XmlText $xml; "
            "$codec = Get-GpuCodecAdvisory -GpuRecords @([ordered]@{ name='Intel(R) Iris(R) Plus Graphics' }) -CpuName 'Intel(R) Core(TM) i5-1035G7'; "
            "$rawDrvs = @("
            "  [PSCustomObject]@{ DeviceName='Intel(R) 495 Series LPC Controller'; DeviceClass='System'; Manufacturer='Intel'; DriverVersion='10.1.12.2'; DriverDate=[datetime]'1968-07-17'; InfName='oem94.inf' },"
            "  [PSCustomObject]@{ DeviceName='Intel(R) Dynamic Tuning Manager'; DeviceClass='System'; Manufacturer='Intel'; DriverVersion='8.7.10802.26924'; DriverDate=[datetime]'2022-04-10'; InfName='oem105.inf' },"
            "  [PSCustomObject]@{ DeviceName='Intel(R) Dynamic Tuning Battery Participant'; DeviceClass='System'; Manufacturer='Intel'; DriverVersion='8.7.10802.26924'; DriverDate=[datetime]'2022-04-10'; InfName='oem105.inf' },"
            "  [PSCustomObject]@{ DeviceName='Intel(R) Dynamic Tuning Processor Participant'; DeviceClass='System'; Manufacturer='Intel'; DriverVersion='8.7.10802.26924'; DriverDate=[datetime]'2022-04-10'; InfName='oem105.inf' }"
            "); "
            "$drvs = Resolve-DriverHealthRecords -RawDrivers $rawDrvs -Now ([datetime]'2026-12-04') -IsSurfaceOem:$true; "
            "$wlan = ConvertFrom-NetshWlanInterfaces -Lines @('    Name                   : Wi-Fi 2', '    State                  : disconnected', '    Name                   : Wi-Fi', '    State                  : connected', '    Channel                : 48', '    Signal                 : 92%') -InterfaceName 'Wi-Fi'; "
            "$emptyArr = ConvertTo-JsonArrayString -Items @(); "
            "$oneArr = ConvertTo-JsonArrayString -Items @([ordered]@{ a = 1 }); "
            "[ordered]@{ bat=$bat; codec=$codec; drvs=$drvs; wlan=$wlan; empty_arr=$emptyArr; one_arr=$oneArr } | ConvertTo-Json -Depth 6 -Compress"
        )
        res = run_ps(["-Command", cmd])
        self.assertEqual(res.returncode, 0, f"v0.8.0 helper test failed:\n{res.stderr}")
        parsed = json.loads(res.stdout)
        self.assertEqual(parsed["bat"]["health_pct"], 80.0)
        self.assertEqual(parsed["bat"]["cycle_count"], 120)
        self.assertIs(parsed["codec"]["av1_hw_decode"], False)
        self.assertIs(parsed["codec"]["vp9_hw_decode"], True)
        self.assertEqual(len(parsed["drvs"]), 2, f"Expected 1 stub + 1 grouped DTT row, got: {parsed['drvs']}")
        statuses = {d["inf_name"]: d["status"] for d in parsed["drvs"]}
        self.assertEqual(statuses["oem94.inf"], "Stub (Chipset)")
        self.assertEqual(statuses["oem105.inf"], "OEM-Managed (Windows Update)")
        dtt = [d for d in parsed["drvs"] if d["inf_name"] == "oem105.inf"][0]
        self.assertEqual(dtt["device_count"], 3)
        self.assertIn("x3 devices", dtt["device"])
        self.assertTrue(parsed["wlan"]["connected"])
        self.assertTrue(parsed["wlan"]["is_high_band"])
        self.assertEqual(parsed["wlan"]["signal_pct"], 92)
        self.assertEqual(parsed["empty_arr"], "[]")
        self.assertEqual(json.loads(parsed["one_arr"]), [{"a": 1}])

    def test_v080_compare_ps1_zero_python_modes_and_service_normalization(self) -> None:
        import json

        before = {
            "schema_version": 4,
            "metrics": {"ram_free_gb": 1.8, "c_free_gb": 7.07, "running_services": 131, "appx_count": 80, "startup_count": 3, "startup_disabled": 2},
            "appx": ["Microsoft.M365Companions", "Microsoft.WindowsStore"],
            "services": [
                {"name": "AarSvc_41c40", "start_mode": "Manual", "state": "Stopped"},
                {"name": "CDPUserSvc_41c40", "start_mode": "Auto", "state": "Running"},
                {"name": "MapsBroker", "start_mode": "Auto", "state": "Running"},
            ],
            "tasks": [{"name": "Consolidator", "state": "Ready"}],
            "startup": [{"name": "OneDrive", "enabled": True}, {"name": "OldApp", "enabled": False}],
            "traps": ["Trap A", "Trap B"],
        }
        after = {
            "schema_version": 4,
            "metrics": {"ram_free_gb": 3.58, "c_free_gb": 37.97, "running_services": 119, "appx_count": 45, "startup_count": 2, "startup_disabled": 2},
            "appx": ["Microsoft.WindowsStore"],
            "services": [
                {"name": "AarSvc_99ff1", "start_mode": "Manual", "state": "Running"},
                {"name": "CDPUserSvc_99ff1", "start_mode": "Disabled", "state": "Stopped"},
                {"name": "MapsBroker", "start_mode": "Manual", "state": "Stopped"},
            ],
            "tasks": [{"name": "Consolidator", "state": "Disabled"}],
            "startup": [{"name": "OldApp", "enabled": False}],
            "traps": ["Trap B"],
        }
        with tempfile.TemporaryDirectory() as td:
            bf = Path(td) / "before.json"
            af = Path(td) / "after.json"
            bf.write_text(json.dumps(before), encoding="utf-8")
            af.write_text(json.dumps(after), encoding="utf-8")

            js_res = run_ps(["-File", str(TOOLS_DIR / "compare.ps1"), "-Before", str(bf), "-After", str(af), "-Json"])
            self.assertEqual(js_res.returncode, 0, js_res.stderr)
            diff = json.loads(js_res.stdout)
            self.assertEqual(diff["deltas"]["ram_free_gb"], 1.78)
            self.assertEqual(diff["deltas"]["appx_count"], -35)
            self.assertEqual(diff["removed_appx"], ["Microsoft.M365Companions"])
            self.assertEqual(diff["disabled_services"], ["CDPUserSvc_<session>"])
            self.assertEqual(diff["manual_services"], ["MapsBroker"])
            self.assertEqual(diff["disabled_tasks"], ["Consolidator"])
            self.assertEqual(diff["removed_startup"], ["OneDrive"])
            self.assertEqual(diff["resolved_traps"], ["Trap A"])

            md_res = run_ps(["-File", str(TOOLS_DIR / "compare.ps1"), "-Before", str(bf), "-After", str(af), "-Markdown"])
            self.assertEqual(md_res.returncode, 0, md_res.stderr)
            self.assertIn("| **Idle Free RAM** | `1.8 GB` | `3.58 GB` | **+1.78 GB** |", md_res.stdout)

            txt_res = run_ps(["-File", str(TOOLS_DIR / "compare.ps1"), "-Before", str(bf), "-After", str(af)])
            self.assertEqual(txt_res.returncode, 0, txt_res.stderr)
            self.assertIn("Before vs. After Snapshot Comparison", txt_res.stdout)
            self.assertIn("(+2 disabled in Task Manager)", txt_res.stdout)

    def test_v081_aging_driver_trap_no_duplicate_and_multi_av_warning(self) -> None:
        import json

        common_ps1 = str(TOOLS_DIR / "lib" / "common.ps1").replace("'", "''")
        checks_ps1 = str(TOOLS_DIR / "lib" / "audit-checks.ps1").replace("'", "''")
        cmd = (
            f". '{common_ps1}'; . '{checks_ps1}'; "
            "Set-StrictMode -Version Latest; "
            "$tGeneric = Format-AgingDriverTrap -DriverRecord ([ordered]@{ role='Wi-Fi'; device='Qualcomm Atheros AR956x'; driver_version='10.0.3.463'; driver_date='2020-12-16'; guidance='Back up drivers via tools\\driver-backup.ps1 before updating from official vendor support.' }); "
            "$tCustom  = Format-AgingDriverTrap -DriverRecord ([ordered]@{ role='Bluetooth'; device='Intel Wireless Bluetooth'; driver_version='22.0.0.1'; driver_date='2020-01-01'; guidance='Intel AX200 Bluetooth: 24.10.0.4 is the final EOL Bluetooth branch for AX200.' }); "
            "$tEmpty   = Format-AgingDriverTrap -DriverRecord ([ordered]@{ role='Chipset'; device='Intel SMBUS'; driver_version='10.1.1.38'; driver_date='2016-10-02'; guidance='' }); "
            "$tMissing = Format-AgingDriverTrap -DriverRecord ([PSCustomObject]@{ role='Chipset'; device='Intel Serial IO'; driver_version='30.100.1816.3'; driver_date='2018-04-18' }); "
            "$avZero   = Get-MultiAntivirusWarning -ActiveAntivirusNames @(); "
            "$avNull   = Get-MultiAntivirusWarning -ActiveAntivirusNames @($null, '   ', 'Windows Defender'); "
            "$avOne    = Get-MultiAntivirusWarning -ActiveAntivirusNames @('Windows Defender'); "
            "$avDup    = Get-MultiAntivirusWarning -ActiveAntivirusNames @('AVG Antivirus', 'avg antivirus'); "
            "$avPass   = Get-MultiAntivirusWarning -ActiveAntivirusNames @('Windows Defender', 'AVG Antivirus') -DefenderRealtimeProtection $false; "
            "$avDual   = Get-MultiAntivirusWarning -ActiveAntivirusNames @('Kaspersky Security Cloud', 'AVG Antivirus') -DefenderRealtimeProtection $false; "
            "[ordered]@{ tGeneric=$tGeneric; tCustom=$tCustom; tEmpty=$tEmpty; tMissing=$tMissing; avZero=$avZero; avNull=$avNull; avOne=$avOne; avDup=$avDup; avPass=$avPass; avDual=$avDual } | ConvertTo-Json -Compress"
        )
        res = run_ps(["-Command", cmd])
        self.assertEqual(res.returncode, 0, f"v0.8.1 audit-checks test failed:\n{res.stderr}")
        parsed = json.loads(res.stdout.strip())

        self.assertEqual(parsed["tGeneric"].count("driver-backup.ps1"), 1, f"Duplicate backup sentence: {parsed['tGeneric']}")
        self.assertIn("official vendor support", parsed["tGeneric"])
        self.assertEqual(parsed["tCustom"].count("driver-backup.ps1"), 1)
        self.assertIn("24.10.0.4", parsed["tCustom"])
        self.assertEqual(parsed["tEmpty"].count("driver-backup.ps1"), 1)
        self.assertEqual(parsed["tMissing"].count("driver-backup.ps1"), 1)

        self.assertIsNone(parsed["avZero"])
        self.assertIsNone(parsed["avNull"])
        self.assertIsNone(parsed["avOne"])
        self.assertIsNone(parsed["avDup"])
        self.assertIsNone(parsed["avPass"])
        self.assertIsNotNone(parsed["avDual"])
        self.assertIn("Kaspersky Security Cloud", parsed["avDual"])
        self.assertIn("AVG Antivirus", parsed["avDual"])


if __name__ == "__main__":
    unittest.main()
