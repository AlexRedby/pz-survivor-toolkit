"""Paired isolated SP driving cadence measurement, using one sealed seed world."""
from pathlib import Path
import csv
import hashlib
import json
import math
import re
import shutil
import subprocess
import tempfile
import zipfile
import optimizer_profile
from queue_checks.provenance import digest


# Reviewed native B42.21 inputs for disposable stage-timing hooks only.
STAGE_PROFILE_INPUTS = {'zombie/GameWindow.class': 'c3a3583923191b6aea23a74e6b05e2b53302bbcded7f89cae930e364a409dfb2',
 'zombie/iso/IsoChunk.class': '5048becc3f46f746686513d4dcadb137e6e11bfd44617075f41923b3db11650a',
 'zombie/util/CappedConcurrentQueue.class': 'c8a224cd7ee47b4611adbfc9717411951edc4921f9ce8fe3a14bd8277638c2db',
 'zombie/inventory/ItemPickerJava.class': '5c8cf626e46a52cdbd9d73e9de10766dece3388ee3e4f4d8d071df5e44d68522',
 'se/krka/kahlua/vm/KahluaThread.class': '25f4c0dea91800dcb3fadd3d482ed5f7d5cf17908bf167afd308b85c99856bb6',
 'zombie/iso/fboRenderChunk/FBORenderCell.class': 'd5c46201d60cff36397ee46c56b53dbaee6e26e8733836f27bf56ad871eedf94',
 'zombie/ui/UIManager.class': 'fa9a2ec9388573f74082a22f3f357c08f3b0e662325ba4ea587b03a5de005704',
 'org/lwjglx/opengl/Display.class': '15a0c0a3646d4340cd96c47d143a5605bfbae7543410ddaa018e83f45ae1a578'}


# Exact clean B42.23.0 JAR and native inputs for the standalone SP observer.
NATIVE_4223_JAR_SHA256 = '88987df1947615122ef2e565f16ea61ad8c090e32107efed7511416ca45e436f'
NATIVE_4223_DISPLAY_SHA256 = '3b49c8639b52dcfe11daa70c3d397ea8b55c22fb09b9ede2f7b523fee3b7b525'
NATIVE_4223_INPUTS = {
    'org/lwjglx/opengl/Display.class': NATIVE_4223_DISPLAY_SHA256,
    'se/krka/kahlua/integration/LuaCaller.class': '0443930027e8f312ae9cb192c628f4b6c10743204597c508f8693cfd7bd79d0b',
    'se/krka/kahlua/vm/KahluaThread.class': '8586dd96bf2f71d9b28d5dd75e01a21d4616fc8556503d79133289379859821c',
    'zombie/GameWindow.class': '96b23027e1959d92a71ab8cc6e5510a1746664b9453030c0a8461264ae0bd336',
    'zombie/core/Core.class': '920a9545a41d1897a4e70d32facdbba8c51c7b9896c96d3531895f934dbcfbb5',
    'zombie/core/Translator.class': 'd0db9f5a998d1c0725d5c3f45baea2a8be5c4d4ec81aba129b415f95b6b19e7c',
    'zombie/core/physics/CarController.class': '00eb444ba6937d24a768b8e9a3a4e188991b9b9976bc510a0ce7536d36fb013d',
    'zombie/inventory/InventoryItemFactory.class': 'c01e3b21b9c764d426c1522307f3174363195d5a5a2980b349d70e9e080608f4',
    'zombie/inventory/ItemContainer.class': 'b96555d28d018fbe576e53fd3908f9ebaf674ad6534fb607980339840908d409',
    'zombie/inventory/ItemPickerJava.class': '94567bc99e6359152e77f48b9958cd56ee58b1f311445662a524bc44f147019a',
    'zombie/iso/IsoChunk.class': '257abf277d84885a96ed6afba03788fa4743ff7088a984d996bef2eacac76bad',
    'zombie/iso/IsoGridSquare.class': '18df2aee0b4ddadc394acd6ff2e6ed036210d1c671531312282c1b0154fa2ad7',
    'zombie/iso/fboRenderChunk/FBORenderCell.class': 'b119aee7b0850a2d9d711c65e778b64fdf1be036aa4d3d153ebee05de32c2a33',
    'zombie/iso/fboRenderChunk/FBORenderChunkManager.class': '2da4ff72a539f8d6825de5e29c530c6ae76081d598d8d8f8d0f987f8cb819009',
    'zombie/ui/UIManager.class': '47fe016c884735dbb87b4b3e398b7d92e02bf5bd4e348a987f2bc5dc42caacab',
    'zombie/util/CappedConcurrentQueue.class': 'c8a224cd7ee47b4611adbfc9717411951edc4921f9ce8fe3a14bd8277638c2db',
    'zombie/vehicles/BaseVehicle.class': 'd26e15d4a0be400591b6b3de6b35f91fe10ce68fb48bd2000a73d7cd122fdb6e',
}


def uses_native_4223(selection):
    return (selection.get('suite') == 'optimizer-benchmark'
            and 'optimizer_archive' not in selection.get('options', {}))


def require_native_4223_jar(game_jar):
    if digest(game_jar) != NATIVE_4223_JAR_SHA256:
        raise ValueError('Native stage benchmark requires the exact clean B42.23.0 game JAR')
    with zipfile.ZipFile(game_jar) as jar:
        for name, expected in NATIVE_4223_INPUTS.items():
            if hashlib.sha256(jar.read(name)).hexdigest() != expected:
                raise ValueError('Unsupported B42.23.0 native stage input: ' + name)


def definitions():
    return {'optimizer-benchmark': {'status': 'ready', 'clients': 1,
        'default_mods': ['ZombieBuddy', 'PZToolkitJavaPatches', 'PZSurvivorToolkit', 'PZDrivingBench'],
        'cases': [dict(id=name, producer='fixture', capability='capture' if name == 'drive' else 'effect',
                       kinds=['sp'], languages=['EN'], modes=['native']) for name in ('seed', 'drive')]}}


def validate(selection):
    options = selection.get('options', {})
    if (selection['kind'] != 'sp' or selection['clients'] != 1 or selection['mode'] != 'native'
            or selection['languages'] != ['EN'] or selection['cases'] not in (['seed'], ['drive'])
            or not {'ZombieBuddy','PZToolkitJavaPatches','PZSurvivorToolkit','PZDrivingBench'} <= set(selection['mods'])
            or type(options.get('optimizer_enabled')) is not bool or options.get('mp_host')
            or not selection.get('resources', {}).get('exclusive')):
        raise ValueError('Requires exclusive native EN SP, one seed/drive case and explicit optimizer_enabled')
    if selection['cases'] == ['drive'] and not options.get('world_template'):
        raise ValueError('Measured drive requires a sealed seed world')
    if selection['cases'] == ['seed'] and (options.get('world_template') or options['optimizer_enabled']):
        raise ValueError('Seed must be fresh and unoptimized')
    profile = options.get('stage_profile', False)
    if type(profile) is not bool or profile and selection['cases'] != ['drive']:
        raise ValueError('stage_profile must be an explicit boolean and is only supported for a drive')
    callbacks = options.get('callback_profile', False)
    if type(callbacks) is not bool or callbacks and not profile:
        raise ValueError('callback_profile must be an explicit boolean and requires stage_profile')
    details = options.get('callback_detail_profile', False)
    if type(details) is not bool or details and not callbacks:
        raise ValueError('callback_detail_profile must be an explicit boolean and requires callback_profile')
    chain = options.get('callback_chain_profile', False)
    if type(chain) is not bool or chain and not details:
        raise ValueError('callback_chain_profile must be an explicit boolean and requires callback_detail_profile')
    perf = options.get('driving_perf', {})
    if perf.get('scenario', 'highway') not in ('highway', 'west-point-extinction', 'muldraugh-extinction'):
        raise ValueError('Unknown driving scenario')
    if perf.get('scenario') in ('west-point-extinction', 'muldraugh-extinction') and (
            perf.get('vehicle_script') != 'Base.SportsCar' or perf.get('full_throttle') is not True):
        raise ValueError('Urban stress requires the native sports car at full throttle')
    if perf.get('population_mode', 'scripted') not in ('native', 'scripted'):
        raise ValueError('Unknown population mode')
    if perf.get('scenario') == 'muldraugh-extinction' and perf.get('population_mode') != 'native':
        raise ValueError('Muldraugh scenario requires native population without corridor preloading')
    if 'optimizer_archive' not in options:
        if (options['optimizer_enabled'] or options.get('optimizer_prewarm', False) is not False
                or 'PZDrivingOptimizerBridge' in selection['mods']):
            raise ValueError('Native B42.23.0 stage benchmark requires an unoptimized selection')
        if selection['cases'] == ['drive'] and not profile:
            raise ValueError('Native B42.23.0 drive requires stage_profile')
    else:
        archive = options['optimizer_archive']
        if not isinstance(archive, (str, Path)) or not Path(archive).is_absolute() or not Path(archive).is_file():
            raise ValueError('Explicit official optimizer_archive required')


def sources(project, selection):
    root = Path(project)
    inputs = [*sorted((root / 'tests/native_queue/optimizer-benchmark/java').glob('*')),
            root / 'tests/native_queue/optimizer-benchmark/CallbackDetails.lua',
            root / 'tests/native_queue/optimizer-benchmark/ApproachLane.lua',
            root / 'tools/queue_checks/callback_chain.py',
            *sorted((root / 'tests/driving_benchmark/mods').rglob('*.lua')),
            root / 'tools/optimizer_profile.py', root / 'tools/check_optimizer_compatibility.py',
            root / 'tests/native_queue/support/viewport/Main.java',
            root / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/VehicleDashboardTextures.lua']
    if 'optimizer_archive' in selection['options']:
        inputs.extend([root / 'tests/optimizer_trial/java/Main.java',
                       root / 'tests/optimizer_trial/java/mod.info.template',
                       root / 'tests/optimizer_trial/candidate-manifest.json',
                       root / 'tools/prepare_optimizer_trial.py', Path(selection['options']['optimizer_archive'])])
    return inputs


def stage_callback_details(project, cache, mod):
    """Instrument only the owned snapshot; atomic replacement cannot write through a hard link."""
    project, cache, mod = map(Path, (project, cache, mod))
    target = cache / 'mods/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/VehicleLightDashboard.lua'
    if target.is_symlink() or not target.is_file() or not target.resolve().is_relative_to(cache.resolve()):
        raise ValueError('Callback details require the owned Toolkit dashboard snapshot')
    if not mod.resolve().is_relative_to(cache.resolve()):
        raise ValueError('Callback details require the owned probe mod')
    before = hashlib.sha256(target.read_bytes()).hexdigest()
    text = target.read_text()
    anchor = '        original(self, ...)\n        D.bind(self)'
    if text.count(anchor) != 1:
        raise ValueError('Callback details Toolkit dashboard boundary changed')
    replacement = '        PZDrivingCallbackCall(original, self, ...)\n        D.bind(self)'
    temporary = target.with_name(target.name + '.callback-details.tmp')
    if temporary.exists():
        raise ValueError('Callback details temporary file already exists')
    temporary.write_text(text.replace(anchor, replacement))
    temporary.replace(target)
    destination = mod / 'media/lua/client/ZZZDrivingCallbackDetails.lua'
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(project / 'tests/native_queue/optimizer-benchmark/CallbackDetails.lua', destination)
    receipt = dict(format=1, replacements=1, source=target.relative_to(cache).as_posix(),
                   before_sha256=before, after_sha256=hashlib.sha256(target.read_bytes()).hexdigest(),
                   helper=destination.relative_to(cache).as_posix(),
                   helper_sha256=hashlib.sha256(destination.read_bytes()).hexdigest())
    (cache / 'callback-details-staging.json').write_text(json.dumps(receipt, sort_keys=True) + '\n')
    return receipt


def verify_callback_details(cache):
    cache = Path(cache)
    receipt = json.loads((cache / 'callback-details-staging.json').read_text())
    expected = {'format', 'replacements', 'source', 'before_sha256', 'after_sha256', 'helper', 'helper_sha256'}
    if (not isinstance(receipt, dict) or set(receipt) != expected or receipt['format'] != 1
            or receipt['replacements'] != 1 or any(not isinstance(receipt[key], str)
            or re.fullmatch('[0-9a-f]{64}', receipt[key]) is None
            for key in ('before_sha256', 'after_sha256', 'helper_sha256'))):
        raise ValueError('Invalid callback detail staging receipt')
    paths = dict(source='mods/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/VehicleLightDashboard.lua',
                 helper='mods/PZDrivingPerfProbe/42/media/lua/client/ZZZDrivingCallbackDetails.lua')
    for key, expected_path in paths.items():
        path = cache / expected_path
        if (receipt[key] != expected_path or path.is_symlink() or not path.is_file()
                or not path.resolve().is_relative_to(cache.resolve())
                or hashlib.sha256(path.read_bytes()).hexdigest() != receipt['after_sha256' if key == 'source' else 'helper_sha256']):
            raise ValueError('Callback detail staged source changed: ' + key)
    source = (cache / paths['source']).read_text()
    if source.count('        PZDrivingCallbackCall(original, self, ...)\n        D.bind(self)') != 1:
        raise ValueError('Callback detail staged source boundary changed')
    return receipt


def route_source(text, scenario):
    """Transform only the disposable starter; Muldraugh keeps its original footprint search."""
    original = text
    urban = scenario in ('west-point-extinction', 'muldraugh-extinction')
    if urban:
        text = text.replace('START_X=10818, START_Y=10118', 'START_X=11050, START_Y=6902')
        start, end = text.index('local function spawnSquare(player)'), text.index('local function initialize(vehicle)')
        text = text[:start] + """local function spawnSquare(player)
    assert(math.abs(player:getX()-F.START_X)<3 and math.abs(player:getY()-F.START_Y)<3,
        "Urban seed did not restore its exact start")
    for ahead=-4,4 do for side=-1,1 do
        if not street(F.START_X+ahead,F.START_Y+side) then return end
    end end
    return street(F.START_X,F.START_Y), "E", 90
end

""" + text[end:]
        text = text.replace('Base.CarNormal', 'Base.SportsCar')
        if scenario == 'muldraugh-extinction':
            text = original.replace('START_X=10818, START_Y=10118', 'START_X=10594, START_Y=10650')
            text = text.replace('Base.CarNormal', 'Base.SportsCar')
            directions = '{{0,1,"N",180},{1,0,"E",90}}'
            entry, boundary = 'local function spawnSquare(player)', 'local function initialize(vehicle)'
            if text.count(directions)!=1 or text.count(entry)!=1 or text.count(boundary)!=1:
                raise ValueError('Muldraugh starter footprint boundary changed')
            text = text.replace(directions, '{{0,1,"N",180}}').replace(entry, 'local function originalSpawnSquare(player)')
            replacement = """local function spawnSquare(player)
    local config = require "QueueTestSelection"
    local options = config.options and config.options.driving_perf or {}
    local lane = require("DrivingApproachLane")
    local approach = lane.distances(options)
    return lane.choose(player, originalSpawnSquare, street, approach)
end

""" + boundary
            text = text.replace(boundary, replacement)
    else:
        text = text.replace('START_X=10818, START_Y=10118', 'START_X=10590, START_Y=11680')
    return text


def stage(project, output, game, jdk, selection, locations, runtime):
    project, output, game, jdk = map(Path, (project, output, game, jdk))
    validate(selection)
    cache = output / 'client1'; classes = cache / 'classes'
    options = selection['options']
    enabled = options['optimizer_enabled']
    native_4223 = 'optimizer_archive' not in options
    if native_4223:
        require_native_4223_jar(game / 'projectzomboid.jar')
        native_guards = NATIVE_4223_INPUTS
    else:
        archive = Path(options['optimizer_archive'])
        manifest = json.loads((project / 'tests/optimizer_trial/candidate-manifest.json').read_text())
        if archive.is_symlink() or hashlib.sha256(archive.read_bytes()).hexdigest() != manifest['release_sha256']:
            raise ValueError('Official archive differs from pinned input')
        native_guards = manifest['native_guards']
        guards = dict(native_guards)
        if options.get('stage_profile', False):
            guards.update(STAGE_PROFILE_INPUTS)
        if options.get('callback_profile', False):
            guards['se/krka/kahlua/integration/LuaCaller.class'] = '0443930027e8f312ae9cb192c628f4b6c10743204597c508f8693cfd7bd79d0b'
        with zipfile.ZipFile(game / 'projectzomboid.jar') as jar:
            for name, expected in guards.items():
                if hashlib.sha256(jar.read(name)).hexdigest() != expected:
                    raise ValueError('Unsupported native input: ' + name)
    optimizer_profile.stage_viewport(project, output / 'optimizer-benchmark-inputs', game, jdk, runtime, native_guards)
    if not native_4223:
        from prepare_optimizer_trial import build_bridge
        build_bridge(cache / 'mods', game, jdk, project)
        runtime['fixture']['mods'].append('PZDrivingOptimizerBridge')
    if enabled:
        with zipfile.ZipFile(archive) as z:
            for name, expected in manifest['selected_files'].items():
                data = z.read(name)
                if hashlib.sha256(data).hexdigest() != expected or '..' in Path(name).parts or Path(name).is_absolute():
                    raise ValueError('Changed optimizer resource: ' + name)
                target = classes / name; target.parent.mkdir(parents=True, exist_ok=True); target.write_bytes(data)
    # The same generated probe mod and input controller are in both arms and the seed.
    source = project / 'tests/native_queue/optimizer-benchmark/java'
    mod = cache / 'mods/PZDrivingPerfProbe/42'
    (mod / 'media/java').mkdir(parents=True)
    metadata = source / 'mod.info.template'
    if native_4223:
        contents = metadata.read_text()
        for key in ('versionMin', 'versionMax'):
            anchor = key + '=42.21\n'
            if contents.count(anchor) != 1:
                raise ValueError('Shared driving probe version metadata changed')
            contents = contents.replace(anchor, key + '=42.23\n')
        (mod / 'mod.info').write_text(contents)
    else:
        shutil.copy2(metadata, mod / 'mod.info')
    with tempfile.TemporaryDirectory(prefix='pz-driving-probe-build-') as temporary:
        build = Path(temporary)
        subprocess.run([str(jdk / 'bin/javac'), '--release', '25', '-cp',
                        str(game / 'projectzomboid.jar') + ':' + str(game / 'ZombieBuddy.jar'),
                        '-d', str(build), *map(str, sorted(source.glob('*.java')))], check=True, capture_output=True)
        with zipfile.ZipFile(mod / 'media/java/PZDrivingPerfProbe.jar', 'w', zipfile.ZIP_DEFLATED) as jar:
            jar.writestr('META-INF/MANIFEST.MF', 'Manifest-Version: 1.0\n\n')
            for path in sorted(build.rglob('*.class')): jar.write(path, path.relative_to(build).as_posix())
    if selection['options'].get('callback_detail_profile', False):
        runtime['fixture']['callback_details'] = stage_callback_details(project, cache, mod)
    if selection['options'].get('callback_chain_profile', False):
        from queue_checks import callback_chain
        runtime['fixture']['callback_chain'] = callback_chain.stage(cache)
    runtime['fixture']['mods'].append('PZDrivingPerfProbe')
    # Only the copied test starter changes: the fixture owns native create/load below.
    (cache / 'mods/PZDrivingBench/42/media/lua/client/DrivingBenchStart.lua').write_text('-- World lifecycle owned by isolated benchmark fixture.\n')
    client = cache / 'mods/PZDrivingBench/42/media/lua/client/DrivingBenchClient.lua'
    text = client.read_text()
    anchor = 'if C.ready or C.stage=="failed" or not isIngameState() or not F.allowed() then return end'
    if text.count(anchor) != 1: raise ValueError('Starter preparation guard changed')
    client.write_text(text.replace(anchor, 'if PZDrivingPerfSeeding then return end\n    ' + anchor))
    route = cache / 'mods/PZDrivingBench/42/media/lua/shared/DrivingBenchFixture.lua'
    scenario = selection['options'].get('driving_perf', {}).get('scenario')
    replacement = route.with_name(route.name + '.approach.tmp')
    replacement.write_text(route_source(route.read_text(), scenario))
    replacement.replace(route)
    if scenario == 'muldraugh-extinction':
        helper = mod / 'media/lua/shared/DrivingApproachLane.lua'
        helper.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(project / 'tests/native_queue/optimizer-benchmark/ApproachLane.lua', helper)
    (cache / 'Lua/DrivingBench-run.txt').write_text('PZDrivingBench-Perf\n')
    settings = cache / 'options.ini'
    settings.write_text(settings.read_text() + 'vsync=false\nframeRate=144\nautozoom=false,false,false,false\n')
    launcher = classes / 'ToolkitSmokeLauncher.java'
    text = launcher.read_text(); anchor = 'public static void main(String[] args) throws Exception {'
    if text.count(anchor) != 1: raise ValueError('Native launcher signature changed')
    props = {'pz.drivingPerf.cachedir': str(cache)}
    if selection['options'].get('stage_profile', False):
        props['pz.drivingPerf.stageProfile'] = 'true'
    if selection['options'].get('callback_profile', False):
        props['pz.drivingPerf.callbackProfile'] = 'true'
    if selection['options'].get('callback_detail_profile', False):
        props['pz.drivingPerf.callbackDetailProfile'] = 'true'
    if enabled:
        props.update({'pz.optimizerTrial.prewarm': 'true', 'pz.optimizerTrial.sourceZip': str(archive),
             'pz.optimizerTrial.cachedir': str(cache), 'pz.optimizerTrial.profile': manifest['profile']['id'],
             **{'pzopt.' + key: value for key, value in manifest['profile']['properties'].items()}})
    assignments = '\n'.join('System.setProperty(' + json.dumps(k) + ', ' + json.dumps(v) + ');' for k,v in props.items())
    launcher.write_text(text.replace(anchor, anchor + '\n' + assignments))
    subprocess.run([str(jdk / 'bin/javac'), '--release', '25', '-cp', str(classes) + ':' + str(game / 'projectzomboid.jar'),
                    str(classes / 'ToolkitWindowBootstrap.java'), str(launcher)], check=True, capture_output=True)
    runtime['fixture']['failure_markers'] = ['[DRIVING_PERF] FAIL ', '[PZDrivingBench] FAIL ', '[DRIVING_PERF_WORLD] FAIL ']
    if enabled: runtime['fixture']['failure_markers'] += ['[OptimizerTrial] prewarm disabled:', '[OptimizerTrial] FAIL']


def complete(selection, role, text):
    marker = '[DRIVING_PERF_WORLD] SEED_SAVED' if selection['cases'] == ['seed'] else '[DRIVING_PERF] LUA_COMPLETE'
    return role == 'client1' and text.count(marker) == 1


def metrics(path):
    buckets = {}
    with path.open() as f:
        for row in csv.DictReader(f):
            key = row['channel'] + '-phase' + row['phase']
            sample = (int(row['nano_time']), int(row['cpu_work_ns']))
            buckets.setdefault(key, []).append(sample)
            if row['phase'] in ('2', '3'):
                buckets.setdefault(row['channel'] + '-moving', []).append(sample)
    result = {}
    for key, samples in buckets.items():
        values = [(b[0]-a[0])/1e6 for a,b in zip(samples, samples[1:])]
        minimum = 1 if key.endswith('-phase2') else 100
        if len(values) < minimum or min(values) <= 0: raise ValueError('Missing or unordered timing samples: ' + key)
        sorted_values = sorted(values)
        def percentile(p): return sorted_values[round((len(sorted_values)-1)*p)]
        result[key] = dict(intervals=len(values), seconds=sum(values)/1000, mean_ms=sum(values)/len(values),
            cadence_hz=1000*len(values)/sum(values), p50_ms=percentile(.5), p95_ms=percentile(.95),
            p99_ms=percentile(.99), max_ms=max(values), over33_ms=sum(v>33.333 for v in values),
            over50_ms=sum(v>50 for v in values), over100_ms=sum(v>100 for v in values))
    if set(result) != {channel + '-' + phase for channel in ('swap', 'game')
                       for phase in ('phase1', 'phase2', 'phase3', 'moving')}:
        raise ValueError('Missing stationary/approach/driving swap/game channels')
    return result



STAGES = ('logic', 'render', 'chunk', 'loot', 'lua', 'tiles', 'ui')
DETAILS = ('fog', 'translucent_total', 'translucent_merge', 'translucent_sort')
STAGE_COLUMNS = ('frame_id', 'phase', 'contacts', 'speed_kmh', 'nano_start', 'nano_end', 'wall_ns', 'cpu_ns') + tuple(
    stage + suffix for stage in STAGES for suffix in ('_inclusive_ns', '_exclusive_ns', '_calls')) + (
    'other_exclusive_ns',) + tuple(stage + suffix for stage in DETAILS
                                 for suffix in ('_inclusive_ns', '_exclusive_ns', '_calls'))
STAGE_CAPACITY = 120000


def _stage_integer(value, label, minimum=None, maximum=(1 << 63) - 1):
    if not isinstance(value, str) or not re.fullmatch(r'-?(?:0|[1-9][0-9]*)', value):
        raise ValueError('Invalid stage integer: ' + label)
    parsed = int(value)
    if parsed < (-(1 << 63) if minimum is None else minimum) or parsed > maximum:
        raise ValueError('Out-of-range stage integer: ' + label)
    return parsed


def _stage_jfr_chunks(path):
    # Validate complete JFR chunk bounds without loading the recording or depending on
    # a locally configured JDK CLI. Event payloads/counts are not decoded here.
    size = path.stat().st_size
    chunks, offset = 0, 0
    with path.open('rb') as stream:
        while offset < size:
            stream.seek(offset)
            header = stream.read(68)
            if len(header) != 68 or header[:4] != b'FLR\0' or int.from_bytes(header[4:6], 'big') != 2:
                raise ValueError('Invalid stage JFR chunk header')
            length = int.from_bytes(header[8:16], 'big')
            if length <= 68 or length > size - offset:
                raise ValueError('Incomplete stage JFR chunk')
            offset += length
            chunks += 1
    if not chunks:
        raise ValueError('Empty stage JFR recording')
    return chunks


def _motion_value(value, name):
    if not value or not math.isfinite(number := float(value)):
        raise ValueError('Missing or nonfinite route value: ' + name)
    return number


def _route_motion(status, rows, approach_contacts, omitted):
    from queue_checks.drive_motion import summarize_motion

    def snapshot(name):
        speed = _motion_value(status.get(name + '_kmh'), name)
        if speed < 0:
            raise ValueError('Negative route speed: ' + name)
        return dict(progress_tiles=_motion_value(status.get(name + '_tiles'), name),
                    speed_kmh=speed, contacts=_stage_integer(status.get(name + '_contacts'), name, 0, (1 << 31) - 1))

    entry, pending, terminal = map(snapshot, ('entry', 'pending', 'terminal'))
    distance = _motion_value(status.get('distance_tiles'), 'distance')
    if not rows or omitted != 1 or approach_contacts is None:
        raise ValueError('Incomplete route frames or missing approach')
    if not 20 <= distance <= 1500 or not 0 <= entry['progress_tiles'] < distance or terminal['progress_tiles'] < distance:
        raise ValueError('Inconsistent measured route boundaries')
    if not (approach_contacts <= entry['contacts'] <= rows[0]['contacts']
            and rows[-1]['contacts'] <= pending['contacts'] <= terminal['contacts']):
        raise ValueError('Decreasing route contact count')
    return summarize_motion(rows, terminal, distance, entry=entry, pending=pending)


def stage_metrics(cache, *, native_4223=None):
    """Validate bounded completed-frame diagnostics; these are wall attribution, not an A/B result."""
    cache = Path(cache)
    paths = {name: cache / ('driving-stages.' + name) for name in ('csv', 'jfr')}
    status_path = cache / 'driving-stages-status.txt'
    for path in (*paths.values(), status_path):
        if not path.is_file():
            raise ValueError('Missing stage profile artifact: ' + path.name)
    status_text = status_path.read_text()
    status = {}
    if len(status_text.splitlines()) != 1:
        raise ValueError('Invalid stage status record')
    for token in status_text.split():
        if token.count('=') != 1:
            raise ValueError('Invalid stage status field')
        key, value = token.split('=')
        if not key or not value or key in status:
            raise ValueError('Duplicate/empty stage status field')
        status[key] = value
    required_status = {
        'diagnostic': 'none', 'phase_contacts_speed': 'snapshot-at-frame-begin',
        'exclusive_plus_other': 'wall', 'inclusive': 'category-union-nonadditive',
        'detail': 'independent-nonadditive', 'fog': 'renderFog-whole',
        'translucent_total': 'whole-method', 'partial-details-on-throwable': 'included'}
    historical_sort = ('after-tempSquares-clear-to-doSort-including-profiler-and-sort-arguments', 'TimSort.doSort-call')
    current_sort = ('after-tempSquares-clear-to-ArrayList.sort-including-profiler-and-sort-arguments', 'ArrayList.sort-call')
    boundaries = (status.get('translucent_merge'), status.get('translucent_sort'))
    if (any(status.get(key) != value for key, value in required_status.items())
            or boundaries not in (historical_sort, current_sort)
            or (native_4223 is not None and (boundaries == current_sort) != native_4223)):
        raise ValueError('Incomplete/invalid stage profile status or detail boundaries')
    chunk_details = status.get('chunk_details')
    if chunk_details is not None and chunk_details != 'invocations-v1':
        raise ValueError('Invalid chunk detail declaration')
    if chunk_details is None and any((cache / name).exists() for name in
                                     ('driving-chunks.csv', 'driving-chunks-status.txt')):
        raise ValueError('Undeclared chunk detail artifacts')
    loot_details = status.get('loot_details')
    if loot_details is not None and loot_details != 'invocations-v1':
        raise ValueError('Invalid loot detail declaration')
    if loot_details is None and any((cache / name).exists() for name in
                                    ('driving-loot.csv', 'driving-loot-status.txt')):
        raise ValueError('Undeclared loot detail artifacts')
    tile_details = status.get('tile_details')
    tile_profile = status.get('tile_profile')
    if (tile_details is not None or tile_profile is not None) and (
            tile_details != 'method-boundaries-v1' or tile_profile not in ('native', 'official')):
        raise ValueError('Invalid tile detail declaration/profile')
    if tile_details is None and any((cache / name).exists() for name in
                                    ('driving-tiles.csv', 'driving-tiles-status.txt')):
        raise ValueError('Undeclared tile detail artifacts')
    if boundaries == current_sort and (tile_profile != 'native' or chunk_details is None or loot_details is None):
        raise ValueError('B42.23.0 stage profile requires native tile, chunk and loot details')
    if status.get('cpu_supported_and_enabled') not in ('true', 'false'):
        raise ValueError('Invalid stage CPU availability status')
    completed = _stage_integer(status.get('complete_frames'), 'complete_frames', 1, STAGE_CAPACITY)
    omitted = _stage_integer(status.get('omitted_incomplete_frames'), 'omitted_incomplete_frames', 0)
    jfr_chunks = _stage_jfr_chunks(paths['jfr'])

    def empty_group():
        return {'frames': 0, 'frame_wall_ms': 0, 'detail_wall': {
            stage: {'inclusive_ms': 0, 'exclusive_ms': 0, 'calls': 0, 'max_frame_inclusive_ms': 0}
            for stage in DETAILS}}

    motion = status.get('motion')
    if motion not in (None, 'full-throttle-v1'):
        raise ValueError('Unknown stage motion profile')
    columns = STAGE_COLUMNS + (('progress_tiles',) if motion else ())
    route_rows = []
    approach_contacts = None
    groups = {name: empty_group() for name in ('overall', 'phase1', 'phase2', 'phase3')}
    previous = None
    with paths['csv'].open(newline='') as source:
        reader = csv.DictReader(source, strict=True)
        if reader.fieldnames != list(columns):
            raise ValueError('Invalid stage CSV columns/order')
        for index, raw in enumerate(reader, 1):
            if index > STAGE_CAPACITY or set(raw) != set(columns) or any(value is None for value in raw.values()):
                raise ValueError('Stage CSV row shape/capacity mismatch')
            if motion:
                progress = _motion_value(raw.pop('progress_tiles'), 'frame progress')
            row = {key: _stage_integer(value, key) for key, value in raw.items() if key != 'speed_kmh'}
            try:
                speed = float(raw['speed_kmh'])
            except (ValueError, TypeError) as error:
                raise ValueError('Invalid stage speed') from error
            if not math.isfinite(speed) or speed < 0:
                raise ValueError('Nonfinite/negative stage speed')
            if not 1 <= row['frame_id'] <= STAGE_CAPACITY or row['phase'] not in (1, 2, 3) or not 0 <= row['contacts'] <= (1 << 31) - 1:
                raise ValueError('Invalid stage frame identity/phase/contacts')
            if row['wall_ns'] <= 0 or row['nano_end'] - row['nano_start'] != row['wall_ns'] or row['cpu_ns'] < -1:
                raise ValueError('Invalid stage frame wall/CPU timing')
            if status['cpu_supported_and_enabled'] == 'false' and row['cpu_ns'] != -1:
                raise ValueError('Stage CPU timing contradicts unavailable status')
            if previous and (row['frame_id'] <= previous['frame_id'] or row['nano_start'] < previous['nano_end']
                             or row['phase'] < previous['phase'] or row['contacts'] < previous['contacts']):
                raise ValueError('Unordered stage frames/timestamps/phase/contacts')
            if motion:
                if row['frame_id'] != index:
                    raise ValueError('Missing route frame')
                if row['phase'] == 2:
                    approach_contacts = row['contacts']
                if row['phase'] == 3:
                    route_rows.append(dict(frame_id=index, progress_tiles=progress, speed_kmh=speed,
                                           contacts=row['contacts'], wall_ns=row['wall_ns']))
            for stage in (*STAGES, *DETAILS):
                inclusive, exclusive, calls = (row[stage + suffix] for suffix in ('_inclusive_ns', '_exclusive_ns', '_calls'))
                if not 0 <= exclusive <= inclusive <= row['wall_ns'] or not 0 <= calls <= (1 << 31) - 1:
                    raise ValueError('Invalid stage timing/call bounds: ' + stage)
                if calls == 0 and (inclusive or exclusive):
                    raise ValueError('Stage timing without a call: ' + stage)
            if row['other_exclusive_ns'] < 0 or sum(row[stage + '_exclusive_ns'] for stage in STAGES) + row['other_exclusive_ns'] != row['wall_ns']:
                raise ValueError('Stage exclusive partition does not equal frame wall')
            total = row['translucent_total_inclusive_ns']
            if (total != row['translucent_total_exclusive_ns'] + row['translucent_merge_inclusive_ns'] + row['translucent_sort_inclusive_ns']
                    or row['translucent_merge_exclusive_ns'] != row['translucent_merge_inclusive_ns']
                    or row['translucent_sort_exclusive_ns'] != row['translucent_sort_inclusive_ns']
                    or row['translucent_sort_calls'] > row['translucent_merge_calls']
                    or row['translucent_merge_calls'] > row['translucent_total_calls']):
                raise ValueError('Invalid translucent detail nesting/counts')
            for name in ('overall', 'phase' + str(row['phase'])):
                group = groups[name]
                group['frames'] += 1
                group['frame_wall_ms'] += row['wall_ns'] / 1e6
                for stage, values in group['detail_wall'].items():
                    values['inclusive_ms'] += row[stage + '_inclusive_ns'] / 1e6
                    values['exclusive_ms'] += row[stage + '_exclusive_ns'] / 1e6
                    values['calls'] += row[stage + '_calls']
                    values['max_frame_inclusive_ms'] = max(values['max_frame_inclusive_ms'], row[stage + '_inclusive_ns'] / 1e6)
            previous = row
    if groups['overall']['frames'] != completed:
        raise ValueError('Stage CSV/status complete frame count mismatch')
    for group in groups.values():
        for values in group['detail_wall'].values():
            values['mean_per_frame_inclusive_ms'] = values['inclusive_ms'] / group['frames'] if group['frames'] else None
    result = {'complete_frames': completed, 'omitted_incomplete_frames': omitted, 'jfr_chunks': jfr_chunks,
            'attribution': 'Owner-thread elapsed wall time. Detail timers use an independent stack; inclusive totals are nonadditive.',
            'groups': groups,
            'limits': ['Fog is the whole renderFog method, including its early exits; timing does not establish visible fog.',
                       'Translucent total includes preparation and drawing. Merge includes native profiler and sort argument preparation; sort measures ' + boundaries[1] + '.',
                       'Instrumentation/JFR add overhead. These timings do not establish per-stage CPU cost or optimization gain.',
                       'JFR chunk bounds are validated; JFR event payloads/counts are not decoded. CSV counts agree with the completed-frame status.']}
    if motion:
        result['route_motion'] = _route_motion(status, route_rows, approach_contacts, omitted)
    if tile_details is not None:
        from queue_checks.tile_metrics import tile_metrics
        result['tile_profile'] = tile_profile
        result['tile_timings'] = tile_metrics(cache, result)
    if chunk_details is not None:
        from queue_checks.chunk_metrics import chunk_metrics
        result['chunk_timings'] = chunk_metrics(cache, result)
    if loot_details is not None:
        from queue_checks.loot_metrics import loot_metrics
        result['loot_timings'] = loot_metrics(cache, result)
    return result



def verify(root, selection, catalog):
    root = Path(root); text = (root / 'client1-launch.log').read_text(errors='replace'); issues=[]; evidence={}
    if not complete(selection, 'client1', text): issues.append('Missing seed or measured-route completion')
    if re.search(r'\[(?:DRIVING_PERF(?:_WORLD)?|PZDrivingBench)\] FAIL ', text): issues.append('Fixture failed')
    native_4223 = uses_native_4223(selection)
    patch_marker = '[PZToolkitJavaPatches] Experimental B42.23.0 patch:' if native_4223 else '[PZToolkitJavaPatches] Experimental B42.21 patch:'
    if patch_marker not in text: issues.append('Toolkit Java patches did not activate')
    if selection['options'].get('callback_detail_profile') is True:
        functions = 17 if selection['options'].get('callback_chain_profile') is True else 6
        if text.count('[DRIVING_PERF] CALLBACK_DETAILS_INSTALLED functions=' + str(functions)) != 1:
            issues.append('Missing/duplicate diagnostic callback detail installation')
        try: evidence['callback_detail_staging'] = verify_callback_details(root / 'client1')
        except (OSError, ValueError, KeyError): issues.append('Missing/invalid callback detail staging receipt')
    if selection['options'].get('callback_chain_profile') is True:
        from queue_checks import callback_chain
        try: evidence['callback_chain_staging'] = callback_chain.verify(root / 'client1')
        except (OSError, ValueError, KeyError): issues.append('Missing/invalid callback chain staging receipt')
    if selection['options'].get('driving_perf', {}).get('scenario') == 'muldraugh-extinction':
        marker = '[DRIVING_APPROACH] SELECTED ' if selection['cases'] == ['seed'] else '[DRIVING_APPROACH] RESTORED '
        if text.count(marker) != 1:
            issues.append('Missing/duplicate lane-qualified seed/restore receipt')
    if selection['options']['optimizer_enabled']:
        for marker in ('[OptimizerTrial] official cache and preload active', 'anim sets preloaded in ', 'action groups handed to the game'):
            if marker not in text: issues.append('Missing optimizer activation: ' + marker)
    elif '[OptimizerTrial] official cache and preload active' in text:
        issues.append('Control unexpectedly enabled optimizer')
    if selection['cases'] == ['drive']:
        try: evidence['timings'] = metrics(root / 'client1/driving-perf.csv')
        except (OSError,ValueError,KeyError) as error: issues.append(str(error))
        if selection['options'].get('stage_profile') is True:
            try:
                stages = stage_metrics(root / 'client1', native_4223=native_4223)
                evidence['stage_timings'] = stages
                perf = selection['options'].get('driving_perf', {})
                if perf.get('full_throttle') is True:
                    motion = stages.get('route_motion')
                    if not motion or motion['distance_tiles'] != perf.get('measured_tiles', motion['distance_tiles']):
                        raise ValueError('Missing full-throttle motion or incorrect measured distance')
            except (OSError, ValueError, KeyError, csv.Error) as error: issues.append('Stage profile: ' + str(error))
        if selection['options'].get('callback_profile') is True:
            from queue_checks.callback_metrics import callback_metrics
            try:
                evidence['callback_timings'] = callback_metrics(root / 'client1')
                expected_details = 'enabled' if selection['options'].get('callback_detail_profile') is True else 'disabled'
                if evidence['callback_timings']['detail_spans'] != expected_details:
                    raise ValueError('Callback detail status differs from requested profile')
            except (OSError, ValueError, KeyError, csv.Error) as error: issues.append('Callback profile: ' + str(error))
        for marker in ('[DRIVING_PERF] BEGIN ', '[DRIVING_PERF] MEASURE ', '[DRIVING_PERF] END ', '[DRIVING_PERF] COMPLETE '):
            if text.count(marker) != 1: issues.append('Missing/duplicate actual route marker: ' + marker)
    evidence['limits']=['macOS swap-completion cadence, not compositor presentation or Windows FPS.',
        'Same saved starting world; distant new chunks and stochastic NPC simulation may diverge. Inspect manifest for available mod subset.']
    return dict(issues=issues, outcomes=[dict(actor='client1',case=selection['cases'][0],
        status='failed' if issues else 'captured' if selection['cases']==['drive'] else 'passed', reason='; '.join(issues))],evidence=evidence)
