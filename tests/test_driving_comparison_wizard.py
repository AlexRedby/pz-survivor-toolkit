"""Foreground comparison wizard checks with synthetic PowerShell children."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


WIZARD = Path(__file__).resolve().parent / "optimizer_trial/comparison/Run-Comparison.ps1"
PWSH = shutil.which("pwsh") or shutil.which("powershell.exe")
CONTROL = "c" * 40
OPTIMIZED = "d" * 40

LAUNCHER = r"""
param(
 [string]$Mode, [string]$Session, [switch]$PrepareWorld, [string]$GameDir,
 [string]$JdkDir, [string]$CapFrameXDir, [int]$CapFrameXPort,
 [string]$OptimizerZip, [switch]$EnableWpr
)
$ErrorActionPreference = 'Stop'
$root = Join-Path $PSScriptRoot 'Profiles/OptimizerTrial'
$step = if ($PrepareWorld) { 'Starter' } else { $Mode }
@{step=$step;pid=$PID;session=$Session;game=$GameDir;jdk=$JdkDir;portable=$CapFrameXDir;
  port=$CapFrameXPort;optimizer=$OptimizerZip;wpr=[bool]$EnableWpr} |
  ConvertTo-Json -Compress | Add-Content -LiteralPath (Join-Path $PSScriptRoot 'calls.jsonl') -Encoding UTF8
if ($env:PZ_WIZARD_TEST_BEHAVIOR -eq "Exit$step") { exit 17 }
if ($PrepareWorld) {
    $starter = Join-Path $root 'Starter'
    [IO.Directory]::CreateDirectory((Join-Path $starter 'World')) | Out-Null
    @{format=2;sha256='a'*64} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $starter 'starter.json')
    Write-Host 'STARTER SAVED'
    exit 0
}
if ($env:PZ_WIZARD_TEST_BEHAVIOR -eq "Missing$step") { exit 0 }
$spec = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'comparison.json') -Raw | ConvertFrom-Json
$activation = if ($Mode -eq 'Control') { 'ControlVerified' } else { 'Verified' }
$status = if ($env:PZ_WIZARD_TEST_BEHAVIOR -eq "Partial$step") { 'Incomplete' } else { 'Complete' }
$revision = if ($env:PZ_WIZARD_TEST_BEHAVIOR -eq "Wrong$step") { 'f'*40 } else { $spec.$Mode.revision }
$run = Join-Path $root ('TrialRuns/' + [Guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($run) | Out-Null
@{Mode=$Mode;Session=$Session;Pid=$PID;ProcessStartUtc=[DateTime]::UtcNow.ToString('o');
  FinishedUtc=[DateTime]::UtcNow.ToString('o');JavaExitCode=0;Activation=$activation;
  Pack=@{MainRevision=$revision};CurrentRuntime=@{Kind='RepositoryRevisions';Enabled=$false};
  WorldInput=@{kind='Clone';sha256='a'*64};
  Diagnostics=@{status=$status;mode=$Mode;targetPid=$PID;wprRequested=$false}} |
  ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $run 'launch.json')
Write-Host 'RUN SAVED'
"""

COLLECTOR = r"""
param([string]$PackageRoot, [string]$RunMode)
@{step='Collect';pid=$PID;root=$PackageRoot;mode=$RunMode} |
    ConvertTo-Json -Compress | Add-Content -LiteralPath (Join-Path $PSScriptRoot 'calls.jsonl') -Encoding UTF8
if ($env:PZ_WIZARD_TEST_BEHAVIOR -eq 'ExitCollect') { exit 17 }
Write-Host 'Collected the comparison ZIP'
"""

DRIVER = r"""
param([string]$Wizard, [string]$Shell, [string]$Root,
      [string]$GameDir, [string]$JdkDir, [string]$CapFrameXDir, [int]$CapFrameXPort)
. $Wizard
$options = @{}
foreach ($key in @('GameDir', 'JdkDir', 'CapFrameXDir', 'CapFrameXPort')) {
    if ($PSBoundParameters.ContainsKey($key)) { $options[$key] = $PSBoundParameters[$key] }
}
exit (Invoke-DrivingComparison -Root $Root -Shell $Shell @options)
"""


@unittest.skipUnless(PWSH, "PowerShell required")
class DrivingComparisonWizardTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix="pz trial & (wizard) ")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        (self.root / "comparison.json").write_text(json.dumps({
            "format": 1, "kind": "RepositoryRevisions",
            "Control": {"revision": CONTROL}, "Optimized": {"revision": OPTIMIZED},
        }))
        (self.root / "Launch-Trial.ps1").write_text(LAUNCHER)
        (self.root / "Collect-TrialResults.ps1").write_text(COLLECTOR)
        self.driver = self.root / "driver.ps1"
        self.driver.write_text(DRIVER)
        self.events = self.root / "calls.jsonl"

    def run_wizard(self, answers, *, behavior="", **options):
        command = [PWSH, "-NoProfile", "-File", str(self.driver),
                   "-Wizard", str(WIZARD), "-Shell", PWSH, "-Root", str(self.root)]
        for key, value in options.items():
            command.extend((f"-{key}", str(value)))
        return subprocess.run(command, input="\n".join(answers) + "\n", text=True,
                              capture_output=True, timeout=30,
                              env={**os.environ, "PZ_WIZARD_TEST_BEHAVIOR": behavior})

    def calls(self):
        if not self.events.exists():
            return []
        return [json.loads(line) for line in self.events.read_text(encoding="utf-8-sig").splitlines()]

    def test_enter_workflow_runs_stock_arms_and_collects_in_separate_processes(self):
        result = self.run_wizard(["", "", "", "", ""])
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        calls = self.calls()
        self.assertEqual([call["step"] for call in calls], ["Starter", "Control", "Optimized", "Collect"])
        self.assertEqual(len({call["pid"] for call in calls}), len(calls))
        for call in calls[:3]:
            self.assertEqual(call["session"], "SinglePlayer")
            self.assertEqual(call["port"], 0)
            self.assertFalse(call["wpr"])
            self.assertFalse(call["optimizer"])
        self.assertEqual(calls[-1]["mode"], "Comparison")
        self.assertEqual(Path(calls[-1]["root"]), self.root)

    def test_confirmations_allow_resuming_without_repeating_main(self):
        result = self.run_wizard(["1", "", "", "", "q"])
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        self.assertEqual([call["step"] for call in self.calls()], ["Starter", "Control"])
        result = self.run_wizard(["2", ""], CapFrameXPort=0)
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        self.assertEqual([call["step"] for call in self.calls()], ["Starter", "Control", "Optimized", "Collect"])
        result = self.run_wizard(["3"])
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        self.assertEqual([call["step"] for call in self.calls()][-2:], ["Collect", "Collect"])

    def test_manual_port_and_windows_paths_reach_both_arms_unchanged(self):
        game = "D:\\Steam Library\\Project Zomboid\\"
        jdk = "C:\\JDK's tools\\jdk-25"
        portable = "E:\\Tools & kits\\CapFrameX\\"
        result = self.run_wizard(["1", "70000", "4242", "", "", ""],
                                 GameDir=game, JdkDir=jdk, CapFrameXDir=portable)
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        self.assertIn("Enter a port between", result.stdout)
        starter, main, benchmark, _ = self.calls()
        self.assertEqual(starter["game"], game)
        self.assertFalse(starter["jdk"])
        for call in (main, benchmark):
            self.assertEqual((call["game"], call["jdk"], call["portable"], call["port"]),
                             (game, jdk, portable, 4242))

    def test_child_error_preserves_code_and_stops_before_next_game(self):
        result = self.run_wizard(["1", "", "", "", ""], behavior="ExitControl")
        self.assertEqual(result.returncode, 17, result.stderr + result.stdout)
        self.assertEqual([call["step"] for call in self.calls()], ["Starter", "Control"])
        self.assertIn("Keep this trial folder", result.stdout)
        self.assertTrue((self.root / "Profiles/OptimizerTrial/Starter/starter.json").is_file())

    def test_partial_wrong_revision_or_missing_receipt_cannot_advance(self):
        for behavior in ("PartialControl", "WrongControl", "MissingControl"):
            with self.subTest(behavior=behavior):
                shutil.rmtree(self.root / "Profiles", ignore_errors=True)
                self.events.unlink(missing_ok=True)
                result = self.run_wizard(["1", "", "", "", ""], behavior=behavior)
                self.assertEqual(result.returncode, 1, result.stderr + result.stdout)
                self.assertEqual([call["step"] for call in self.calls()], ["Starter", "Control"])

    def test_resume_without_control_stops_before_launch(self):
        result = self.run_wizard(["2"])
        self.assertEqual(result.returncode, 1, result.stderr + result.stdout)
        self.assertIn("prepare the common starter and record Main first", result.stderr)
        self.assertEqual(self.calls(), [])

    def test_collector_exit_is_returned_after_both_recordings(self):
        result = self.run_wizard(["1", "", "", "", ""], behavior="ExitCollect")
        self.assertEqual(result.returncode, 17, result.stderr + result.stdout)
        self.assertEqual([call["step"] for call in self.calls()], ["Starter", "Control", "Optimized", "Collect"])
