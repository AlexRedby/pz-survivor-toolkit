"""Disposable native VM observer; stages no gameplay implementation changes."""
import hashlib
import json
import math
import os
from pathlib import Path
import shutil
import subprocess
from .. import preparation_process
import tempfile
import zipfile

MOD_ID = 'PZWarehouseWalkingProfile'
# Reviewed installed B42.23.0 revision bda9fe80f6; no version fallback.
NATIVE_HASHES = {
    'se/krka/kahlua/vm/LuaCallFrame.class': '5262c43f69d463803a0dc1605e4e0edb8a6ae4d768b62c58feaab141a1c3c890',
    'se/krka/kahlua/vm/Coroutine.class': 'b0ecb5f6f004ed43e356d5177403fee4b190e58f659709cc34b9bc89beb6dfa4',
    'se/krka/kahlua/vm/KahluaThread.class': '8586dd96bf2f71d9b28d5dd75e01a21d4616fc8556503d79133289379859821c',
    'zombie/network/GameClient.class': '08c052bf05be12d688eab22215ce0d10514296a5e76c0a553e7975f717cd5ec1',
    'zombie/network/GameServer.class': 'd984675913b7b4e65734f6ff44cbbee9733ec1aa2f8855dc0fdc39eeb8fc9f9c',
    'zombie/network/PacketTypes$PacketType.class': 'c1de02024a0266cc138d88bf09af11adc441f7f02140200505328272c988551a',
    'zombie/core/raknet/UdpConnection.class': '7ba6e858dae572c91d23b1ce9c2825ff8c155e95115650734782771ae756b097',
    'zombie/network/IConnection.class': 'dbb3bf66fd3c64aa74ba57ec774606bb8101645f9ebdd0adae791d86c97acdd9',
    'zombie/network/PacketsCache.class': 'e3c50b9d34c6d109d8e7709e775a4e78675edacf35f5e3ec6fdf734ea37c8949',
    'zombie/network/anticheats/Result.class': '7ca6f4c12dd74aeecc6f5820ff7e931ecb1c66fb9119b8fb6b4539d2494ad84c',
    'zombie/core/network/ByteBufferWriter.class': 'b8f4a1aeace9d91b7b252965a52afe6dfaa32bd2569fbd875eaf5aeb89470b6a',
    'zombie/core/network/ByteBufferReader.class': '1c2731f2a49b57d2ad895069d499705f8492e3cb6ac275a8f1163b4940e370ff',
    'zombie/network/TableNetworkUtils.class': 'fcb9a858322f2604ce8717f41043fe428535b72d717386f7b2d9ee399a01283a',
    'zombie/network/packets/SyncClothingPacket.class': '3d1b919ba7e7d5043e0f651fc3c6307780c0a2426b6cdeaa8065a4e911bc0500',
    'zombie/network/packets/INetworkPacket.class': 'af36db0879cbb5baefa20e83e9588ea37ce22398f1da601da565621902935fee',
    'zombie/network/packets/AddInventoryItemToContainerPacket.class': '8504c7054d10c39c125bc8318daa13bba7313f8052c6b577a63049b77a5aa105',
    'zombie/network/packets/RemoveInventoryItemFromContainerPacket.class': '8ada34b5a01230daedf61bfe5db725e6705acd1ea3d4f325b6d3409d86cd10e7',
    'zombie/network/packets/AddItemToMapPacket.class': '5d4063f11363d087813f0a650aca808aa6251433a902c6c0746fd83749868829',
    'zombie/network/packets/ObjectModDataPacket.class': 'a97a999f4772f9d5bea657bf9683ef07989ee0c5cbb8e3dcaeaebfd4504b7a8c',
    'zombie/network/packets/RemoveItemFromSquarePacket.class': '1ed0acef92debd7b150879cfa49ba4f6ddcecd88ceae9ea983b1cd93d99e2b27',
}
JAVA_SOURCES = {'Main.java', 'Profile.java', 'ProfileChecks.java', 'OrderedCommands.java', 'OrderedCommandChecks.java'}
ORDERED_TRANSPORT = {'scope': 'warehouse-setup-and-owned-cleanup-only', 'reliability': 3,
                     'client_commands': {'Prepare': 0, 'Baseline': 0, 'Normalized': 0},
                     'server_commands': {'CaptureBaseline': 0, 'Normalize': 0, 'Prepared': 1, 'Abortd': 1, 'Done': 1},
                     'priority': 1, 'packet_type': 'ClientCommand', 'serializer': 'native-TableNetworkUtils',
                     'global_packet_settings_changed': False}
# Absolute tolerance of one nanosecond after nanosecond-to-millisecond conversion
# and JSON/float summation; it does not scale with measured work or call count.
TIMING_EPSILON_MS = 1e-6
SCOPE_DETAILS = {'tail_calls': 'separate-frame-spans', 'exclusive_scope': 'registered-children',
                 'registration': 'public-roots-direct-upvalues-and-nested-prototypes', 'receiver_scope': 'shared-prototypes'}
PASS = 'WAREHOUSE_WALKING_PROFILE_NATIVE_PASS nested_lua_calls=true tail_calls=true exceptions=true native_returns=true thread_guard=true bounds=true'
ORDERED_PASS = 'WAREHOUSE_WALKING_ORDERED_COMMANDS_PASS native_payload=true reliability=3 channels=0,1 gated=true no_partial_send=true explicit_success=true native_rate_gate=true'


def sources(project, selection=None):
    fixture = Path(project) / 'tests/native_queue/warehouse-walking'
    return [*sorted((fixture / 'java').glob('*.java')), fixture / 'client/WarehouseWalkingProfile.lua']


def _env():
    return {key: value for key, value in os.environ.items()
            if key not in ('JAVA_TOOL_OPTIONS', 'JDK_JAVA_OPTIONS', '_JAVA_OPTIONS')}


def _run(command):
    try:
        return preparation_process.run(list(map(str, command)), check=True, capture_output=True,
                              text=True, timeout=60, env=_env())
    except subprocess.CalledProcessError as error:
        raise ValueError('Warehouse observer native command failed: '
                         + (error.stdout + '\n' + error.stderr)[-6000:]) from error


def validate_native(game):
    """Read-only preflight for the reviewed native VM and ordered transport inputs."""
    try:
        with zipfile.ZipFile(Path(game) / 'projectzomboid.jar') as jar:
            for name, expected in NATIVE_HASHES.items():
                try:
                    actual = hashlib.sha256(jar.read(name)).hexdigest()
                except KeyError as error:
                    raise ValueError('Missing warehouse native observer input: ' + name) from error
                if actual != expected:
                    raise ValueError('Unsupported warehouse native observer input: ' + name)
    except (OSError, zipfile.BadZipFile) as error:
        raise ValueError('Invalid warehouse native observer JAR: ' + str(error)) from error


def compile_check(project, game, jdk, build):
    project, game, jdk, build = map(Path, (project, game, jdk, build))
    validate_native(game)
    java = sorted((project / 'tests/native_queue/warehouse-walking/java').glob('*.java'))
    if {path.name for path in java} != JAVA_SOURCES:
        raise ValueError('Warehouse native observer/check source missing')
    classpath = os.pathsep.join(str(game / name) for name in ('projectzomboid.jar', 'ZombieBuddy.jar'))
    _run([jdk / 'bin/javac', '--release', '25', '-cp', classpath, '-d', build, *java])
    result = _run([jdk / 'bin/java', '-javaagent:' + str(game / 'ZombieBuddy.jar')
                   + '=config_dir=' + str(build / 'check-cache') + ',policy=deny-new,verbosity=0',
                   '-cp', str(build) + os.pathsep + str(game / '*'),
                   'toolkit.warehousewalking.ProfileChecks', project])
    if PASS not in result.stdout or ORDERED_PASS not in result.stdout or '[!] Failed' in result.stdout:
        raise ValueError('Native warehouse observer invocation check failed: ' + result.stdout[-4000:])
    return java


def stage(project, output, game, jdk, selection, locations, runtime):
    project, output, game, jdk = map(Path, (project, output, game, jdk))
    receipt = {**SCOPE_DETAILS, 'test_only': True, 'observer_mod': MOD_ID, 'native_hashes': NATIVE_HASHES,
               'scope': 'registered-native-lua-calls', 'callback_replacement': False,
               'native_jvm_check': PASS, 'ordered_jvm_check': ORDERED_PASS, 'client_properties': {}, 'ordered_transport': ORDERED_TRANSPORT,
               'ordered_cache_markers': {}, 'java_entries': {}}
    with tempfile.TemporaryDirectory(prefix='pz-warehouse-observer-') as temporary:
        build = Path(temporary)
        java = compile_check(project, game, jdk, build)
        receipt['java_sources'] = {path.name: hashlib.sha256(path.read_bytes()).hexdigest() for path in java}
        entries = [path for path in sorted((build / 'toolkit').rglob('*.class')) if 'Checks' not in path.name]
        receipt['java_entries'] = {path.relative_to(build).as_posix(): hashlib.sha256(path.read_bytes()).hexdigest() for path in entries}
        for role, settings in runtime['roles'].items():
            cache = Path(settings['cache'])
            mod = cache / 'mods' / MOD_ID
            (mod / 'common').mkdir(parents=True)
            version = mod / '42'
            (version / 'media/java').mkdir(parents=True)
            (version / 'mod.info').write_text('name=Disposable warehouse native call observer\n'
                'id=' + MOD_ID + '\nversion=0.0.1\nversionMin=42.23.0\nversionMax=42.23.0\n'
                'require=\\ZombieBuddy\nZBVersionMin=2.3.4\njavaPkgName=toolkit.warehousewalking\n'
                'javaJarFile=media/java/' + MOD_ID + '.jar\n')
            with zipfile.ZipFile(version / 'media/java' / (MOD_ID + '.jar'), 'w', zipfile.ZIP_DEFLATED) as jar:
                for path in entries:
                    jar.write(path, path.relative_to(build).as_posix())
            marker = cache / 'Lua/warehouse-walking-ordered.txt'
            marker_text = ('PZWarehouseWalkingProfile/ordered-command-v1\n' + str(cache.resolve()) + '\n' + role + '\n'
                           + receipt['java_entries']['toolkit/warehousewalking/OrderedCommands.class'] + '\n')
            marker.write_text(marker_text)
            receipt['ordered_cache_markers'][role] = hashlib.sha256(marker_text.encode()).hexdigest()
            lua = cache / 'mods/ActionQueueTest/42/media/lua/client'
            lua.mkdir(parents=True, exist_ok=True)
            shutil.copy2(project / 'tests/native_queue/warehouse-walking/client/WarehouseWalkingProfile.lua', lua)
            if role == 'server':
                continue
            classes = Path(settings['classes'])
            launcher = classes / 'ToolkitSmokeLauncher.java'
            text = launcher.read_text()
            anchor = 'public static void main(String[] args) throws Exception {'
            if text.count(anchor) != 1 or 'pz.warehouseWalking.cache' in text:
                raise ValueError('Private client launcher changed or warehouse observer already staged')
            props = {'pz.warehouseWalking.cache': str(cache.resolve())}
            assignments = '\n'.join('System.setProperty(' + json.dumps(key) + ', ' + json.dumps(value) + ');'
                                    for key, value in props.items())
            launcher.write_text(text.replace(anchor, anchor + '\n' + assignments))
            _run([jdk / 'bin/javac', '--release', '25', '-cp', game / 'projectzomboid.jar',
                  classes / 'ToolkitWindowBootstrap.java', classes / 'ToolkitHostChildDiagnostics.java',
                  classes / 'ToolkitHostOutput.java', launcher])
            receipt['client_properties'][role] = props
    runtime.setdefault('fixture', {}).setdefault('mods', []).append(MOD_ID)
    (output / 'warehouse-walking-observer-inputs.json').write_text(json.dumps(receipt, indent=2) + '\n')


def verify_profile(value, phase=None):
    """Reject malformed/incompatible captures, retaining source-separated consumer rows."""
    if (not isinstance(value, dict) or (phase is not None and value.get('phase') != phase) or value.get('clock') != 'nanoTime'
            or value.get('scope') != 'registered-native-lua-calls' or value.get('identities_unchanged') is not True
            or value.get('observer_overhead_included') is not True
            or any(value.get(key) != expected for key, expected in SCOPE_DETAILS.items())):
        raise ValueError('Missing warehouse native observer ownership/scope receipt')
    if (type(value.get('phase')) is not int or type(value.get('index')) is not int or not 1 <= value['index'] <= 16
            or value['index'] != value.get('phase')
            or type(value.get('elapsed_ms')) not in (int, float)
            or not math.isfinite(value['elapsed_ms']) or value['elapsed_ms'] <= 0):
        raise ValueError('Invalid warehouse native observer interval')
    hooks = value.get('hooks', {})
    if not isinstance(hooks, dict) or any(type(hooks.get(key)) is not int or hooks[key] <= 0 for key in ('init', 'shrink')):
        raise ValueError('Warehouse native observer hooks were not invoked')
    allocation = value.get('allocation')
    if (not isinstance(allocation, dict) or type(allocation.get('available')) is not bool
            or allocation.get('scope') != 'owner-thread-whole-interval' or allocation.get('includes_observer') is not True
            or (allocation['available'] and (type(allocation.get('bytes')) is not int or allocation['bytes'] < 0))
            or (not allocation['available'] and 'bytes' in allocation)):
        raise ValueError('Invalid whole-interval native allocation receipt')
    metrics = value.get('metrics')
    if not isinstance(metrics, list) or not 1 <= len(metrics) <= 2048:
        raise ValueError('Warehouse native observer metrics missing or unbounded')
    identities = set()
    exclusive_total = 0.0
    for row in metrics:
        if (not isinstance(row, dict) or not isinstance(row.get('name'), str) or not row['name']
                or not isinstance(row.get('source'), str) or not row['source']
                or type(row.get('first_line')) is not int or row['first_line'] < 0
                or type(row.get('calls')) is not int or row['calls'] < 0):
            raise ValueError('Invalid warehouse native observer identity/counter')
        key = row['name'], row['source'], row['first_line']
        if key in identities:
            raise ValueError('Duplicate warehouse native observer identity')
        identities.add(key)
        aliases = row.get('aliases')
        if (not isinstance(aliases, list) or not 1 <= len(aliases) <= 128
                or any(not isinstance(alias, str) or not alias for alias in aliases)
                or len(set(aliases)) != len(aliases) or row['name'] not in aliases):
            raise ValueError('Invalid warehouse native observer aliases')
        if any(type(row.get(key)) not in (int, float) or not math.isfinite(row[key]) or row[key] < 0
               for key in ('inclusive_ms', 'exclusive_ms', 'max_ms')):
            raise ValueError('Nonfinite warehouse native observer duration')
        if row['exclusive_ms'] > row['inclusive_ms'] or row['max_ms'] > row['inclusive_ms']:
            raise ValueError('Invalid warehouse native observer nesting')
        if row['max_ms'] > value['elapsed_ms'] + TIMING_EPSILON_MS:
            raise ValueError('Native invocation exceeds observer wall interval')
        try:
            inclusive_bound = row['calls'] * row['max_ms']
        except OverflowError as error:
            raise ValueError('Invalid native invocation count/duration product') from error
        if row['inclusive_ms'] > inclusive_bound + TIMING_EPSILON_MS:
            raise ValueError('Inclusive duration exceeds native calls times maximum')
        exclusive_total += row['exclusive_ms']
        if not math.isfinite(exclusive_total) or exclusive_total > value['elapsed_ms'] + TIMING_EPSILON_MS:
            raise ValueError('Registered exclusive durations exceed observer wall interval')
        if row['calls'] == 0 and any(row[key] != 0 for key in ('inclusive_ms', 'exclusive_ms', 'max_ms')):
            raise ValueError('Timing without native invocation')
    for prefix in ('page.refreshBackpacks', 'pane.refreshContainer', 'pane.restoreSelection', 'pane.itemSortFunc',
                   'rows.', 'filter.', 'categoryRules.', 'categories.', 'categoryGroups.split',
                   'tags.forItem', 'tags.automaticForItem', 'tags.signature', 'retention.isRetained', 'recipeCatalog.newContext'):
        if not any(any(alias.startswith(prefix) for alias in row['aliases']) for row in metrics):
            raise ValueError('Warehouse native observer consumer missing: ' + prefix)
    if not any(row['name'].startswith('page.refreshBackpacks') and row['calls'] > 0 for row in metrics):
        raise ValueError('Warehouse discovery was never invoked during the interval')
    return value
