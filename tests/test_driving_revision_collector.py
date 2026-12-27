"""Exercise the Windows collector's repository revision evidence gates without launching the game."""

import copy
import hashlib
import json
import shutil
import subprocess
import unittest
import zipfile

from tests import test_collect_trial_results as fixtures


def sha256(value):
    return hashlib.sha256(value).hexdigest()


def snapshot_digest(sources):
    # Each fixture field fits in the single-byte length form of .NET BinaryWriter.Write(string).
    fields = ((source[name] or "").encode() for source in sources for name in ("Id", "Kind", "WorkshopId", "sha256"))
    return sha256(b"".join(bytes([len(field)]) + field for field in fields))


@unittest.skipUnless(fixtures.PWSH, "PowerShell is unavailable")
class DrivingRevisionCollectorTests(unittest.TestCase):
    def setUp(self):
        fixture = fixtures.TrialResultsTests()
        fixture.setUp()
        self.addCleanup(fixture.tearDown)
        self.package = fixture.root
        self.runs = fixture.runs
        self.captures = fixture.control, fixture.optimized
        self.script = self.package / fixtures.SCRIPT.name
        shutil.copyfile(fixtures.SCRIPT, self.script)
        shutil.copyfile(fixtures.SCRIPT.with_name("TrialComparison.ps1"), self.package / "TrialComparison.ps1")
        (self.package / "candidate-manifest.json").rename(self.package / "current-trial-manifest.json")

        mod_ids = ["ZombieBuddy", "PZToolkitJavaPatches", "PZSurvivorToolkit", "FixtureWorkshop"]
        declaration = {"format": 1, "kind": "RepositoryRevisions", "mod_ids": mod_ids}
        self.receipts = {}
        for mode, directory, revision, digest in (
            ("Control", "Control", "a" * 40, "c" * 64),
            ("Optimized", "", "b" * 40, "d" * 64),
        ):
            manifest = self.package / directory / "pack-manifest.json"
            manifest.parent.mkdir(exist_ok=True)
            manifest.write_text(json.dumps({"main_revision": revision, "source_revision": revision, "mod_ids": mod_ids}))
            declaration[mode] = {
                "revision": revision,
                "manifest_sha256": sha256(manifest.read_bytes()),
                "packaged": {"PZSurvivorToolkit": digest, "PZToolkitJavaPatches": digest,
                             "PZDrivingBench": "e" * 64, "PZDrivingOptimizerBridge": "f" * 64},
            }
        declaration["Control"]["required_java_patches"] = []
        declaration["Optimized"]["required_java_patches"] = ["kidsRoomTiles", "worldGenRules"]
        self.declaration = self.package / "comparison.json"
        self.declaration.write_text(json.dumps(declaration))
        comparison_sha = sha256(self.declaration.read_bytes())
        (self.package / "build-receipt.json").write_text(json.dumps({
            "diagnostics_revision": "3.9",
            "comparison_sha256": comparison_sha,
            "base_revision": declaration["Control"]["revision"],
            "base_ref_revision": declaration["Control"]["revision"],
            "source_revision": declaration["Optimized"]["revision"],
            "optimizer_candidate": None,
        }))

        for mode in ("Control", "Optimized"):
            arm = declaration[mode]
            path = self.receipt_path(mode)
            receipt = json.loads(path.read_text())
            sources = []
            for mod in [*mod_ids, "PZDrivingBench", "PZDrivingOptimizerBridge"]:
                digest = arm["packaged"].get(mod)
                sources.append({"Id": mod, "Kind": "Package" if digest else "Workshop",
                                "WorkshopId": None if digest else "123", "sha256": digest or "1" * 64})
            snapshot = {"format": 1, "status": "Complete", "sources": sources, "sha256": snapshot_digest(sources)}
            receipt.update(Session="SinglePlayer", CurrentRuntime={"Kind": "RepositoryRevisions", "Enabled": False},
                           WorldInput={"kind": "Clone", "sha256": "f" * 64}, modContentPolicy="BeforeAfterSha256V1",
                           Pack={"MainRevision": arm["revision"], "ManifestSha256": arm["manifest_sha256"],
                                 "ComparisonSha256": comparison_sha,
                                 "ContentBefore": snapshot, "ContentAfter": copy.deepcopy(snapshot)})
            if mode == "Optimized":
                receipt["Readiness"] = {"ActiveJavaPatches": arm["required_java_patches"]}
            self.receipts[mode] = receipt
            self.write_receipt(mode, receipt)

    def receipt_path(self, mode):
        return self.runs / (mode.lower() + "-run") / "launch.json"

    def write_receipt(self, mode, receipt):
        self.receipt_path(mode).write_text(json.dumps(receipt))

    def collect(self, *, run_mode="Comparison", exit_code=0, archive=True):
        output = self.package / "Diagnostics"
        prior = set(output.glob("*.zip"))
        result = subprocess.run([fixtures.PWSH, "-NoProfile", "-NonInteractive", "-File", str(self.script),
                                 "-PackageRoot", str(self.package), "-RunMode", run_mode,
                                 "-ControlCapture", str(self.captures[0]), "-OptimizedCapture", str(self.captures[1])],
                                text=True, capture_output=True, timeout=30)
        self.assertEqual(result.returncode, exit_code, result.stdout + result.stderr)
        created = set(output.glob("*.zip")) - prior
        if not archive:
            self.assertFalse(created)
            self.assertIn("Collection failed", result.stderr)
            return None
        self.assertEqual(len(created), 1)
        path = created.pop()
        self.assertIn(str(path), result.stdout)
        return path

    @staticmethod
    def summary(path):
        with zipfile.ZipFile(path) as archive:
            return json.loads(archive.read("comparison.json"))

    def test_step_warning_is_per_arm_and_keeps_other_diagnostics(self):
        build_path = self.package / "build-receipt.json"
        build = json.loads(build_path.read_bytes())
        build["diagnostics_revision"] = "3.10"
        build_path.write_text(json.dumps(build))
        path = self.receipt_path("Control").with_name("diagnostics.json")
        receipt = json.loads(path.read_bytes())
        receipt["driveEvents"] = {"status": "Observed", "steps": 215, "assetCalls": 0, "dataLossEvents": 0}
        path.write_text(json.dumps(receipt))
        summary = self.summary(self.collect())
        by_mode = {run["mode"]: run["driveEvents"] for run in summary["runs"]}
        self.assertEqual(by_mode, {"Control": receipt["driveEvents"], "Optimized": None})
        warnings = [w for w in summary["comparisonWarnings"] if "game-step" in w]
        self.assertEqual(len(warnings), 1)
        self.assertTrue(warnings[0].startswith("Optimized "))

    def test_matched_revisions_retain_distinct_fingerprints_and_both_manifests(self):
        path = self.collect()
        summary = self.summary(path)
        self.assertEqual(summary["status"], "Complete")
        self.assertEqual(summary["modContentComparison"]["status"], "MatchedRevisions")
        self.assertFalse(summary["modContentComparison"]["equivalent"])
        self.assertFalse(any("mod contents are not established equivalent" in warning
                             for warning in summary["comparisonWarnings"]))
        for run in summary["runs"]:
            expected = self.receipts[run["mode"]]["Pack"]
            self.assertEqual(run["modContent"]["revision"], expected["MainRevision"])
            self.assertEqual(run["modContent"]["sha256"], expected["ContentBefore"]["sha256"])
            self.assertEqual(run["modContent"]["manifestSha256"], expected["ManifestSha256"])
        with zipfile.ZipFile(path) as archive:
            self.assertEqual(archive.read(summary["repositoryComparison"]["declaration"]), self.declaration.read_bytes())
            for name in ("pack-manifest.json", "Control/pack-manifest.json"):
                self.assertEqual(archive.read(name), (self.package / name).read_bytes())

    def test_only_older_comparisons_may_omit_the_patch_declaration(self):
        pair = json.loads(self.declaration.read_bytes())
        for mode, receipt in self.receipts.items():
            del pair[mode]["required_java_patches"]
            receipt.pop("Readiness", None)
        self.declaration.write_text(json.dumps(pair))
        digest = sha256(self.declaration.read_bytes())
        for mode, receipt in self.receipts.items():
            receipt["Pack"]["ComparisonSha256"] = digest
            self.write_receipt(mode, receipt)
        path = self.package / "build-receipt.json"
        build = json.loads(path.read_bytes())
        build["comparison_sha256"] = digest
        path.write_text(json.dumps(build))
        self.collect(exit_code=1, archive=False)
        build["diagnostics_revision"] = "3.8"
        path.write_text(json.dumps(build))
        self.assertEqual("Complete", self.summary(self.collect())["status"])

    def test_unverified_patch_keeps_the_log_but_invalidates_the_result(self):
        receipt = self.receipts["Optimized"]
        receipt["Readiness"]["ActiveJavaPatches"] = ["kidsRoomTiles"]
        self.write_receipt("Optimized", receipt)
        result = self.summary(self.collect(exit_code=1))
        self.assertEqual("Incomplete", result["status"])
        run = next(run for run in result["runs"] if run["mode"] == "Optimized")
        self.assertIn("launch.json", run["files"])
        self.assertIn("Required Java patches", " ".join(run["issues"]))

    def test_an_explicit_single_run_stays_a_single_run(self):
        summary = self.summary(self.collect(run_mode="Optimized"))
        self.assertEqual(summary["status"], "Complete")
        self.assertEqual(summary["scope"], "SingleRun")
        self.assertEqual(summary["modContentComparison"]["status"], "NotApplicable")
        self.assertEqual(summary["runs"][0]["modContent"]["status"], "Complete")

    def test_reversed_or_mixed_runs_and_invalid_snapshots_fail_closed(self):
        original = self.receipts["Optimized"]
        reversed_arm = dict(original, Pack=self.receipts["Control"]["Pack"])
        mixed = dict(original, CurrentRuntime={"Kind": "JavaAgent", "Enabled": True})
        native_flag_missing = dict(original, CurrentRuntime={"Kind": "RepositoryRevisions"})
        wrong_invariant = copy.deepcopy(original)
        wrong_invariant["Pack"]["SharedContentSha256"] = "0" * 64
        invalid_after = copy.deepcopy(original)
        invalid_after["Pack"]["ContentAfter"]["sources"][3]["sha256"] = "2" * 64
        for receipt in (reversed_arm, mixed, native_flag_missing, wrong_invariant, invalid_after):
            with self.subTest(runtime=receipt["CurrentRuntime"], pack=receipt["Pack"]["MainRevision"]):
                self.write_receipt("Optimized", receipt)
                summary = self.summary(self.collect(exit_code=1))
                self.assertEqual(summary["status"], "Incomplete")
                self.assertEqual(summary["modContentComparison"]["status"], "Incomplete")

    def test_workshop_drift_between_valid_runs_fails_shared_input_check(self):
        receipt = self.receipts["Optimized"]
        for side in ("ContentBefore", "ContentAfter"):
            snapshot = receipt["Pack"][side]
            snapshot["sources"][3]["sha256"] = "2" * 64
            snapshot["sha256"] = snapshot_digest(snapshot["sources"])
        self.write_receipt("Optimized", receipt)
        summary = self.summary(self.collect(exit_code=1))
        self.assertEqual(summary["status"], "Incomplete")
        self.assertEqual(summary["modContentComparison"]["status"], "Mismatch")
        self.assertTrue(all(run["modContent"]["status"] == "Complete" for run in summary["runs"]))

    def test_repository_receipts_cannot_fall_back_to_legacy_comparison(self):
        self.declaration.unlink()
        (self.package / "Control/pack-manifest.json").unlink()
        self.collect(exit_code=1, archive=False)

    def test_an_altered_pack_manifest_cannot_be_bundled_as_the_declared_input(self):
        (self.package / "Control/pack-manifest.json").write_text("{}")
        self.collect(exit_code=1, archive=False)
