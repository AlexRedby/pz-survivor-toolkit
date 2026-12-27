"""Current upstream Windows launch policy, exercised with pwsh on macOS."""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
PWSH = shutil.which('pwsh')


def ps(value):
    return "'" + str(value).replace("'", "''") + "'"


@unittest.skipUnless(PWSH, 'PowerShell required')
class CurrentTrialTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix='pz current trial ')
        self.addCleanup(self.temporary.cleanup)
        self.base = Path(self.temporary.name).resolve()
        self.agent = self.base / 'TrialProbe.jar'
        self.agent.write_bytes(b'comparison probe fixture')
        manifest = ROOT / 'tests/optimizer_trial/current/current-trial-manifest.json'
        self.manifest = json.loads(manifest.read_bytes())
        self.path = self.base / 'current-trial-manifest.json'
        self.path.write_bytes(manifest.read_text().replace('\n', '\r\n').encode())
        (self.base / 'build-receipt.json').write_text(json.dumps({
            'trial_probe_sha256': hashlib.sha256(self.agent.read_bytes()).hexdigest(),
            'candidate_manifest_sha256': hashlib.sha256(self.path.read_bytes()).hexdigest()}))

    def run_ps(self, body):
        script = self.base / 'check.ps1'
        script.write_text(f"$env:USERPROFILE={ps(self.base)}\n"
                          f". {ps(ROOT / 'tests/optimizer_trial/Launch-Trial.ps1')} -SourceProfile {ps(self.base / 'source')}\n"
                          + body)
        result = subprocess.run([PWSH, '-NoProfile', '-NonInteractive', '-File', str(script)],
                                text=True, capture_output=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return json.loads(result.stdout.strip())

    def test_world_is_copied_after_exit_and_bound_to_modpack(self):
        world = self.base / 'prepared' / 'Sandbox' / 'Starter'
        (world / 'map').mkdir(parents=True)
        for name in ('map_ver.bin', 'players.db', 'vehicles.db', 'map/001.bin'):
            (world / name).write_bytes(name.encode())
        body = "$root=" + ps(self.base) + "\n$world=" + ps(world) + r"""
$seed=Join-Path $root 'starter'
$plan=[pscustomobject]@{
  CurrentRuntime=@{GameVersion='42.23.0'}; JavaExitCode=1; Activation='ControlVerified'
  LogCapture=@{Status='Complete'}
  Pack=@{ContentBefore=@{sha256='a'*64};ContentAfter=@{status='Complete';sha256='a'*64};ManifestSha256='b'*64}
}
function MustFail([scriptblock]$Block) {
    try { & $Block } catch { return }
    throw "Accepted an invalid starter: $Block"
}
MustFail { Save-TrialStarter $seed $world $plan }
$plan.JavaExitCode=0
Save-TrialStarter $seed $world $plan
MustFail { Save-TrialStarter $seed $world $plan }
$hash=Get-TrialStarter $seed $plan
$source=Join-Path $seed 'World'
$one=Join-Path $root 'Control/One'
$two=Join-Path $root 'Optimized/Two'
Copy-TrialWorld $source $one $hash
[IO.File]::WriteAllText((Join-Path $one 'map/001.bin'),'changed by first game')
MustFail { Copy-TrialWorld $source $one $hash }
Copy-TrialWorld $source $two $hash
$plan.Pack.ContentBefore.sha256='b'*64
MustFail { Get-TrialStarter $seed $plan }
$plan.Pack.ContentBefore.sha256='a'*64
[IO.File]::WriteAllText((Join-Path $source 'map/001.bin'),'tampered')
MustFail { Get-TrialStarter $seed $plan }
MustFail { Copy-TrialWorld $source (Join-Path $root 'bad') $hash }
@{hash=$hash;first=(Get-TrialWorldHash $one);second=(Get-TrialWorldHash $two);published=(Test-Path (Join-Path $root 'bad'))} | ConvertTo-Json
"""
        data = self.run_ps(body)
        self.assertNotEqual(data['first'], data['hash'])
        self.assertEqual(data['second'], data['hash'])
        self.assertFalse(data['published'])

    def test_shared_world_requires_actual_saved_car_and_requested_world(self):
        result = self.run_ps(r"""
$log = @'
[OptimizerTrial] pack active revision=rev count=3
[PZToolkitJavaPatches] Experimental B42.23.0 patch: ok
[OptimizerTrial] current bridge ready mode=Control
[OptimizerTrial] effective classes verified mode=Control
[PZDrivingBench] READY driver=true engine=true x=1 y=2 world=PZDrivingBench-test reused=true
'@
function Ready($Text) {
    return (Get-CurrentTrialReadiness $Text Control rev 3 SinglePlayer 'PZDrivingBench-test' -RequireRestored -PreviousFailure $false -Manifest @{}).Ready
}
@{match=(Ready $log);wrong=(Ready ($log.Replace('Bench-test','Bench-other')));newCar=(Ready ($log.Replace('reused=true','reused=false')))} | ConvertTo-Json
""")
        self.assertEqual(result, {'match': True, 'wrong': False, 'newCar': False})

    def test_pinned_manifest_selects_current_mod_layer(self):
        mod = self.base / 'mod'
        for layer in ('42', '42.21', '42.22', '42.23', '42.24'):
            info = mod / layer / 'mod.info'
            info.parent.mkdir(parents=True)
            info.write_text(f'id=Current\nmodversion={layer}\n')
        result = self.run_ps(f"$m=Read-CurrentTrialManifest {ps(self.path)}; (Get-TrialModInfo {ps(mod)}).Info | ConvertTo-Json")
        self.assertEqual(Path(result), mod / '42.23/mod.info')

    def test_rejects_old_or_unsafe_runtime_manifest(self):
        runtime = self.manifest['runtime']
        cases = [dict(game_version='42.22.2'), dict(upstream_revision='d1bbdcf'),
                 dict(runtime={**runtime, 'properties': {**runtime['properties'], 'worldExitClean': 'true'}}),
                 dict(selected_files={**self.manifest['selected_files'],
                                      'pzopt/overrides/zombie/GameWindow.class': 'a' * 64}),
                 dict(selected_files={'../pzopt/Config.class': 'a' * 64}),
                 dict(runtime={**self.manifest['runtime'], 'properties': {'java.class.path': 'evil'}})]
        for changes in cases:
            with self.subTest(changes=changes):
                self.path.write_text(json.dumps({**self.manifest, **changes}, indent=2) + '\n')
                self.assertTrue(self.run_ps(f"$rejected=$false; try {{ Read-CurrentTrialManifest {ps(self.path)} | Out-Null }} catch {{ $rejected=$true }}; $rejected | ConvertTo-Json"))

    def test_optimized_premain_order_control_native_classpath_and_isolated_home(self):
        result = self.run_ps(fr"""
$m=Read-CurrentTrialManifest {ps(self.path)}
$c=[pscustomobject]@{{VmArgs=@('-Xmx4g','-agentlib:zbNative=retained=option');Classpath=@('.','projectzomboid.jar');MainClass='zombie.gameStates.MainScreenState';WindowsVersion='10.0'}}
$candidate=[pscustomobject]@{{Agent='C:\Trial Runtime\pzopt\agent\pzopt-agent.jar';Root='C:\Trial Runtime';Zip='C:\official.zip'}}
$root={ps(self.base / 'Profiles/OptimizerTrial')}
$a=New-CurrentTrialPlan {ps(self.base / 'Game')} (Get-CurrentTrialCache $root Optimized) Optimized $c $candidate SinglePlayer $m {ps(self.base)}
$b=New-CurrentTrialPlan {ps(self.base / 'Game')} (Get-CurrentTrialCache $root Control Multiplayer) Control $c $null Multiplayer $m {ps(self.base)}
@{{Optimized=$a;Control=$b;Original=$c;JavaToolOptions=$env:JAVA_TOOL_OPTIONS}} | ConvertTo-Json -Depth 12
""")
        a, b = result['Optimized'], result['Control']
        for plan in (a, b):
            self.assertFalse(any('optimizerTrial.fridge' in arg for arg in plan['VmArgs']))
            self.assertNotIn('FridgeArm', plan['CurrentRuntime'])
            runtime = plan['CurrentRuntime']
            self.assertEqual(self.manifest['runtime']['kind'], runtime['Kind'])
            self.assertEqual(self.manifest['upstream_revision'], runtime['UpstreamRevision'])
            self.assertEqual(self.manifest['selected_files'][self.manifest['runtime']['path']], runtime['AgentSha256'])
        self.assertNotEqual(a['Cache'], b['Cache'])
        self.assertEqual(Path(a['Cache']).parent.name, 'SinglePlayer')
        self.assertEqual(Path(b['Cache']).parent.name, 'Multiplayer')
        self.assertEqual(a['VmArgs'][0], '-javaagent:C:\\Trial Runtime\\pzopt\\agent\\pzopt-agent.jar')
        self.assertEqual(a['VmArgs'][1], '-javaagent:' + str(self.agent))
        self.assertEqual(b['VmArgs'][0], '-javaagent:' + str(self.agent))
        self.assertIn('-agentlib:zbNative=retained=option', a['VmArgs'])
        self.assertIn('-agentlib:zbNative=retained=option', b['VmArgs'])
        self.assertEqual(b['Classpath'], result['Original']['Classpath'])
        self.assertEqual(a['Classpath'][:-1], b['Classpath'])
        self.assertFalse(any('overrides' in value for value in a['Classpath']))
        self.assertIn('-Dpz.optimizerTrial.arm=Optimized', a['VmArgs'])
        self.assertIn('-Dpz.optimizerTrial.arm=Control', b['VmArgs'])
        self.assertFalse(any(value.startswith('-Dpzopt.') or value.startswith('@') for value in b['VmArgs']))
        arguments = Path(a['OptimizerArguments']).read_text().splitlines()
        properties = dict(arg.removeprefix('-Dpzopt.').split('=', 1) for arg in arguments)
        self.assertEqual(properties, self.manifest['runtime']['properties'])
        self.assertEqual({key for key, value in properties.items() if value == 'true'},
                         {'enabled', 'vboFastQuads', 'catWorldEnabled'})
        self.assertEqual(properties['vboBatchKb'], '4')
        self.assertEqual(properties['worldExitClean'], 'false')
        self.assertIn('-Duser.home=' + str(Path(a['Cache']) / 'RuntimeHome'), a['VmArgs'])
        self.assertIsNone(result['JavaToolOptions'])

    def test_revision_mode_is_native_and_rejects_a_foreign_optimizer_in_the_log(self):
        native_log = '\n'.join(['[OptimizerTrial] pack active revision=' + 'd' * 40 + ' count=4',
                                     '[PZToolkitJavaPatches] Experimental B42.23.0 patch: zombie=true',
                                     '[OptimizerTrial] current bridge ready mode=Optimized',
                                     '[OptimizerTrial] effective classes verified mode=Optimized',
                                     '[PZDrivingBench] READY driver=true engine=true'])
        result = self.run_ps(f"$m=Read-CurrentTrialManifest {ps(self.path)}; $package={ps(self.base)}; "
                             f"$text={ps(native_log)}\n" + r"""
$config=[pscustomobject]@{VmArgs=@('-Xmx4g');Classpath=@('.','projectzomboid.jar');MainClass='Main';WindowsVersion='10.0'}
function Plan($candidate) {
    New-CurrentTrialPlan $package (Join-Path $package 'Cache') Optimized $config $candidate SinglePlayer $m $package -CompareRevisions
}
$rejected=$false
try { Plan ([pscustomobject]@{Agent='other.jar'}) | Out-Null } catch { $rejected=$true }
function Check([string]$log) {
    Get-CurrentTrialReadiness $log Optimized ('d' * 40) 4 SinglePlayer '' -PreviousFailure $false -Manifest $m -CompareRevisions
}
@{Plan=Plan $null; Rejected=$rejected; Clean=Check $text; Mixed=Check ($text+[Environment]::NewLine+$m.runtime.ready_markers[0])} | ConvertTo-Json -Depth 8
""")
        plan = result['Plan']
        self.assertTrue(result['Rejected'])
        self.assertTrue(result['Clean']['Ready'])
        self.assertTrue(result['Mixed']['Failed'])
        self.assertFalse(result['Mixed']['Ready'])
        self.assertEqual('RepositoryRevisions', plan['CurrentRuntime']['Kind'])
        self.assertIsNone(plan['CurrentRuntime']['UpstreamRevision'])
        self.assertIsNone(plan['CurrentRuntime']['AgentSha256'])
        self.assertFalse(plan['CurrentRuntime']['Enabled'])
        self.assertIsNone(plan['OptimizerArguments'])
        self.assertIsNone(plan['OptimizerProfile'])
        self.assertEqual(['.', 'projectzomboid.jar'], plan['Classpath'])
        self.assertEqual(['-javaagent:' + str(self.agent)],
                         [arg for arg in plan['VmArgs'] if arg.startswith('-javaagent:')])

    def test_comparison_requires_one_complete_patch_report_without_failing_during_startup(self):
        result = self.run_ps(f"$m=Read-CurrentTrialManifest {ps(self.path)}\n" + r"""
$prefix='[PZToolkitJavaPatches] Experimental B42.23.0 patch: '
$ready=@('[OptimizerTrial] pack active revision='+('d'*40)+' count=4')
$ready+='[OptimizerTrial] current bridge ready mode=Optimized'
$ready+='[OptimizerTrial] effective classes verified mode=Optimized'
$ready+='[PZDrivingBench] READY driver=true engine=true'
$end=[Environment]::NewLine + ($ready -join [Environment]::NewLine)
$head='LOG > '+$prefix+'zombie=true, kidsRoomTiles=true, '
$full=$head+'worldGenRules=true, hostLoader=true'
function Inspect([string]$log, [bool]$previous=$false) {
    Get-CurrentTrialReadiness $log Optimized ('d' * 40) 4 SinglePlayer '' -PreviousFailure $previous -Manifest $m -CompareRevisions -RequiredJavaPatches @('kidsRoomTiles','worldGenRules')
}
@{
    Partial=Inspect ($head+'worldGen')
    PartialAfterReady=Inspect ($head+'worldGen'+$end)
    Disjoint=Inspect ($head+[Environment]::NewLine+$prefix+'worldGenRules=true'+$end)
    Echo=Inspect ('SERVER: '+$full+$end)
    PartialWithFull=Inspect ($head+[Environment]::NewLine+$full+$end)
    ClientPlusServer=Inspect ($full+[Environment]::NewLine+'SERVER: '+$head+'worldGenRules=false'+$end)
    Complete=Inspect ($full+$end)
    Duplicate=Inspect ($full+[Environment]::NewLine+$full+$end)
    FailedBefore=Inspect ($full+$end) $true
    FalseFlag=Inspect ($head+'worldGenRules=false'+$end)
    Near=Inspect ($head+'otherworldGenRules=true, worldGenRules=trueX, hostLoader=true'+$end)
    FalseFirst=Inspect ($head+'worldGenRules=false'+[Environment]::NewLine+$full+$end)
    FalseLast=Inspect ($full+[Environment]::NewLine+$head+'worldGenRules=false'+$end)
    Split=Inspect ($head+'worldGenRules=false'+[Environment]::NewLine+$prefix+'worldGenRules=true'+$end)
    Server=Inspect ($head+'worldGenRules=false'+[Environment]::NewLine+'SERVER: '+$full+$end)
    Conflict=Inspect ($full+', worldGenRules=false'+$end)
} | ConvertTo-Json -Depth 5
""")
        for key in ('Partial', 'PartialAfterReady', 'Disjoint', 'Echo'):
            self.assertFalse(result[key]['Ready'] or result[key]['Failed'], result[key])
        for key in ('Complete', 'Duplicate', 'PartialWithFull', 'ClientPlusServer'):
            self.assertTrue(result[key]['Ready'], result[key])
        self.assertEqual(['kidsRoomTiles', 'worldGenRules'], result['Complete']['ActiveJavaPatches'])
        self.assertEqual([], result['Split']['ActiveJavaPatches'])
        for key in ('FailedBefore', 'FalseFlag', 'Near', 'Split', 'Server', 'Conflict', 'FalseFirst', 'FalseLast'):
            self.assertTrue(result[key]['Failed'] and not result[key]['Ready'], result[key])
        self.assertIn('worldGenRules', ' '.join(result['FalseFlag']['Missing']))

    def test_starter_allows_declared_build_difference_only_with_unchanged_shared_inputs(self):
        world = self.base / 'prepared'
        world.mkdir()
        for name in ('map_ver.bin', 'players.db', 'vehicles.db'):
            (world / name).write_bytes(name.encode())
        result = self.run_ps(f"$seed={ps(self.base / 'Starter')}; $world={ps(world)}\n" + r"""
$plan=[pscustomobject]@{
  CurrentRuntime=@{GameVersion='42.23.0'}; JavaExitCode=0; Activation='ControlVerified'
  LogCapture=@{Status='Complete'}
  Pack=[pscustomobject]@{ContentBefore=@{sha256='a'*64};ContentAfter=@{status='Complete';sha256='a'*64}
    ManifestSha256='b'*64;ComparisonSha256='c'*64;SharedContentSha256='d'*64}
}
Save-TrialStarter $seed $world $plan
$plan.Pack.ContentBefore.sha256='e'*64
$plan.Pack.ManifestSha256='f'*64
$accepted=Get-TrialStarter $seed $plan
$failures=0
foreach ($key in @('SharedContentSha256','ComparisonSha256')) {
    $old=$plan.Pack.$key
    $plan.Pack.$key='0'*64
    try { Get-TrialStarter $seed $plan | Out-Null } catch { $failures++ }
    $plan.Pack.$key=$old
}
@{accepted=$accepted;failures=$failures} | ConvertTo-Json
""")
        self.assertRegex(result['accepted'], '^[0-9a-f]{64}$')
        self.assertEqual(2, result['failures'])

    def test_current_metadata_admission_rejects_stale_max_but_ignores_patch_suffix(self):
        result = self.run_ps("""
$script:TrialGameVersion=[version]'42.23.0'
$mod=[pscustomobject]@{Id='Fixture';Info='fixture/mod.info';Metadata=@{versionMin='42.23.9';versionMax='42.23'}}
Assert-TrialCurrentModCompatibility $mod
$mod.Metadata.versionMax='42.22'
$rejected=$false; try { Assert-TrialCurrentModCompatibility $mod } catch { $rejected=$true }
$rejected | ConvertTo-Json
""")
        self.assertTrue(result)

    def test_probe_mutation_is_rejected(self):
        self.agent.write_bytes(b'changed')
        self.assertTrue(self.run_ps(f"$rejected=$false; try {{ Get-CurrentTrialProbe {ps(self.base)} | Out-Null }} catch {{ $rejected=$true }}; $rejected | ConvertTo-Json"))

    def test_readiness_requires_effective_classes_bridge_pack_and_session(self):
        log = '\n'.join(['[OptimizerTrial] pack active revision=' + 'd' * 40 + ' count=4',
                         '[PZToolkitJavaPatches] Experimental B42.23.0 patch: zombie=true',
                         '[OptimizerTrial] current bridge ready mode=Optimized',
                         '[OptimizerTrial] effective classes verified mode=Optimized',
                         *self.manifest['runtime']['ready_markers'], '[PZDrivingBench] READY driver=true engine=true'])
        body = f"$m=Read-CurrentTrialManifest {ps(self.path)}; $text={ps(log)}; "
        result = self.run_ps(body + r"""
function Check([string]$Log, [string]$Mode='Optimized', [string]$Session='SinglePlayer') {
    Get-CurrentTrialReadiness $Log $Mode ('d' * 40) 4 $Session '' -PreviousFailure $false -Manifest $m
}
@{
    Ready=Check $text
    MissingProbe=Check ($text.Replace('[OptimizerTrial] effective classes verified mode=Optimized',''))
    WrongMode=Check $text Control
    HostPending=Check $text Optimized Multiplayer
    Failed=Check ($text + '[OptimizerTrial] effective classes failed')
    WrongBuild=Check ($text.Replace('B42.23.0', 'B42.22.2'))
    WrongRevision=Check ($text.Replace('bda9fe80f6', '3d39148846'))
    MissingBridge=Check ($text.Replace('current bridge ready', 'bridge pending'))
    MissingPack=Check ($text.Replace('count=4', 'count=3'))
} | ConvertTo-Json -Depth 6
""")
        self.assertTrue(result['Ready']['Ready'])
        for name in result.keys() - {'Ready'}:
            self.assertFalse(result[name]['Ready'], name)
        self.assertTrue(result['Failed']['Failed'])

    def test_mode_console_remains_isolated_and_receipts_share_collector_root(self):
        cache = self.base / 'Profiles/OptimizerTrial/Optimized'
        cache.mkdir(parents=True)
        (cache / 'console.txt').write_text('previous session')
        root = cache.parent
        result = self.run_ps(f"New-TrialSessionLogs {ps(cache)} -RunRoot {ps(root)} | ConvertTo-Json")
        self.assertEqual(Path(result['Console']), cache / 'console.txt')
        self.assertEqual(Path(result['Directory']).parent, root / 'TrialRuns')
        self.assertEqual((Path(result['Directory']) / 'previous-console.txt').read_text(), 'previous session')


if __name__ == '__main__':
    unittest.main()
