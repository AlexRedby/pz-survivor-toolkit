"""Verify the Windows comparison package without injecting an external renderer."""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest import mock
import zipfile

from tools.prepare_optimizer_trial import BRIDGE, ROOT, mod_fingerprint, prepare


class RevisionPackage(unittest.TestCase):
    def git(self, *args):
        return subprocess.check_output(['git', '-C', str(self.repo), *args], text=True).strip()

    def write(self, name, text):
        path = self.repo / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.repo = self.root / 'repo'
        self.repo.mkdir()
        self.git('init', '-q')
        self.git('config', 'user.email', 'fixture@example.invalid')
        self.git('config', 'user.name', 'Fixture')
        self.write('PZSurvivorToolkit/42/mod.info', 'id=PZSurvivorToolkit\nmodversion=0.1.1\n')
        self.write('PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/VehicleDashboardTextures.lua', '-- test\n')
        self.write('SurvivorQoL-selected.ini', 'Mods=ZombieBuddy;PZSurvivorToolkit;PZToolkitJavaPatches\nWorkshopItems=123\n')
        self.write('JavaPatches/classes.txt', '')
        self.write('JavaPatches/build.py', """from pathlib import Path
import zipfile
p = Path('JavaPatches/build/PZToolkitJavaPatches/42/mod.info')
p.parent.mkdir(parents=True)
(p.parent / 'media/java').mkdir(parents=True)
with zipfile.ZipFile(p.parent / 'media/java/PZToolkitJavaPatches.jar', 'w') as archive:
    prefix = 'net/alexredby/pztoolkitjavapatches/'
    archive.writestr(prefix + 'WorldGenRules$Target.class', b'inner')
    archive.writestr('other/KidsRoomTiles.class', b'unrelated')
    for name in Path('JavaPatches/classes.txt').read_text().split():
        archive.writestr(prefix + name + '.class', b'present')
p.write_text('id=PZToolkitJavaPatches\\nmodversion=0.1.1\\n')
""")
        self.git('add', '.')
        self.git('commit', '-qm', 'Fixture base')
        self.base = self.git('rev-parse', 'HEAD')
        self.write('PZSurvivorToolkit/42/mod.info', 'id=PZSurvivorToolkit\nmodversion=0.1.2\n')
        self.write('JavaPatches/classes.txt', 'CutawaySouthEdge KidsRoomTiles WorldGenRules')
        self.git('commit', '-qam', 'Fixture candidate')
        self.candidate = self.git('rev-parse', 'HEAD')
        for folder in ('optimizer_trial', 'driving_benchmark'):
            shutil.copytree(ROOT / 'tests' / folder, self.repo / 'tests' / folder)
        self.write('PZSurvivorToolkit/42/mod.info', 'id=PZSurvivorToolkit\nmodversion=9.9.9\n')

    @staticmethod
    def observer(stage, *args, compare_revisions=False):
        if not compare_revisions:
            raise AssertionError('The observer needs native hashes in both arms')
        bridge = stage / 'mods' / BRIDGE
        jar_dir = bridge / '42/media/java'
        jar_dir.mkdir(parents=True)
        (jar_dir / (BRIDGE + '.jar')).write_bytes(b'bridge')
        (stage / 'TrialProbe.jar').write_bytes(b'probe')
        return bridge

    def build(self, base):
        with mock.patch('tools.prepare_optimizer_trial.build_current_bridge', side_effect=self.observer):
            return prepare(self.root / 'PZDrive', self.root / 'game', self.root / 'jdk',
                           root=self.repo, base_ref=base, compare_revisions=True)

    def test_pins_both_commits_and_only_one_native_observer(self):
        output, archive = self.build(self.base)
        with zipfile.ZipFile(archive) as bundle:
            declaration = bundle.read('PZDrive/comparison.json')
            pair = json.loads(declaration)
            receipt = json.loads(bundle.read('PZDrive/build-receipt.json'))
            self.assertEqual(hashlib.sha256(declaration).hexdigest(), receipt['comparison_sha256'])
            self.assertEqual('3.10', receipt['diagnostics_revision'])
            self.assertEqual([], pair['Control']['required_java_patches'])
            self.assertEqual(['cutawaySouthEdge', 'kidsRoomTiles', 'worldGenRules'],
                             pair['Optimized']['required_java_patches'])
            self.assertIsNone(receipt['optimizer_candidate'])
            self.assertIn(b'\r\n', bundle.read('PZDrive/Start.cmd'))
            self.assertIn('PZDrive/Run-Comparison.ps1', bundle.namelist())
            self.assertIn('PZDrive/TrialComparison.ps1', bundle.namelist())
            for mode, folder, rev, version in (('Control', 'Control/', self.base, '0.1.1'),
                                                ('Optimized', '', self.candidate, '0.1.2')):
                raw = bundle.read('PZDrive/' + folder + 'pack-manifest.json')
                self.assertEqual(hashlib.sha256(raw).hexdigest(), pair[mode]['manifest_sha256'])
                self.assertEqual(rev, pair[mode]['revision'])
                self.assertEqual(rev, json.loads(raw)['source_revision'])
                self.assertEqual(version, pair[mode]['repository_versions']['PZSurvivorToolkit'])
                path = 'mods/' + BRIDGE + '/42/media/lua/client/PZOptimizerTrialExpectedMods.lua'
                self.assertIn(rev.encode(), bundle.read('PZDrive/' + folder + path))
                for mod, digest in pair[mode]['packaged'].items():
                    self.assertEqual(mod_fingerprint(output / folder / 'mods' / mod), digest)
            self.assertEqual(pair['Control']['packaged']['PZDrivingBench'], pair['Optimized']['packaged']['PZDrivingBench'])

    def test_windows_powershell_hashtable_syntax_in_all_shipped_scripts(self):
        shell = shutil.which('powershell.exe') or shutil.which('pwsh')
        if not shell:
            self.skipTest('PowerShell required')
        output, _ = self.build(self.base)
        check = self.root / 'syntax.ps1'
        check.write_text(r"""param([string]$Root)
$ErrorActionPreference = 'Stop'
foreach ($file in Get-ChildItem -LiteralPath $Root -File -Recurse -Filter '*.ps1') {
    $tokens = $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$errors)
    if ($errors.Count) { throw "$($file.Name) $($errors[0].Message)" }
    # PowerShell 7 accepts an unwrapped if without else before another key.
    # Windows PowerShell 5.1 can consume the newline and lose the separator.
    foreach ($hash in $ast.FindAll({param($n) $n -is [Management.Automation.Language.HashtableAst]}, $true)) {
        foreach ($entry in $hash.KeyValuePairs) {
            if ($entry.Item2 -is [Management.Automation.Language.IfStatementAst] -and
                $null -eq $entry.Item2.ElseClause) {
                throw "$($file.Name) line $($entry.Item1.Extent.StartLineNumber) - compute $($entry.Item1.Extent.Text) outside the hash for Windows PowerShell"
            }
        }
    }
}
""")
        result = subprocess.run([shell, '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
                                 '-File', str(check), str(output)], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_requires_distinct_rebased_arms(self):
        with self.assertRaisesRegex(ValueError, 'distinct revisions'):
            self.build(self.candidate)
        self.assertFalse((self.root / 'PZDrive.zip').exists())

    @unittest.skipUnless(shutil.which('pwsh'), 'PowerShell required')
    def test_packaged_hash_matches_powershell_for_long_unicode_paths(self):
        files = self.root / 'mods'
        for name in ['Short.txt', 'x/Файл.txt', 'x/' + 'я' * 70 + '.lua']:
            path = files / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(name.encode())
        body = """param([string]$Root,[string]$Mod)
$env:USERPROFILE=$Root
. (Join-Path $Root 'tests/optimizer_trial/Launch-Trial.ps1') -SourceProfile (Join-Path $Root 'source')
Get-TrialFilesDigest (Get-TrialTreeFiles $Mod -AsMap)
"""
        script = self.root / 'digest.ps1'
        script.write_text(body)
        result = subprocess.check_output(['pwsh', '-NoProfile', '-NonInteractive', '-File', str(script),
                                          str(self.repo), str(files)], text=True, timeout=30)
        self.assertEqual(result.strip(), mod_fingerprint(files))
