"""Prepare isolated, immutable inputs for the native queue test runner."""
import hashlib
import json
import math
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile
import uuid
from . import adapters, worlds, pack, admission, report, coop, glfw, preparation_process, provenance, progress, mod_inputs, health_visual_trace
try:
    from .. import lua_compatibility
except ImportError:
    import lua_compatibility
from .mod_selection import (
    MOD_ID, VERSION, metadata as _metadata, local_mod_infos, matching_roots,
    mod_layers, mod_info, selected_mod_version, lua_sources, game_version, runtime_version,
)
from .preflight import setup_timeout


def jdk_binary(jdk, name):
    return Path(jdk) / 'bin' / (name + ('.exe' if os.name == 'nt' else ''))


def sha256(path):
    return progress.hash_file(path)


def mode_mod_options(selection):
    """Adapter-selected startup option, checked before launch like options.ini."""
    adapter = adapters.get(selection['suite'])
    provider = getattr(adapter, 'mode_mod_options', None)
    value = provider(selection) if provider else None
    if value is None:
        return {}
    return {role + '/Lua/ModOptions.ini': value for role in adapters.roles(selection)}


def hashes(root):
    paths = sorted(root.rglob("*"))
    for path in [root, *paths]:
        if path.is_symlink():
            raise ValueError('Hashed input symlinks are unsupported: ' + str(path))
    result = {}
    for path in paths:
        if path.is_file():
            result[path.relative_to(root).as_posix()] = sha256(path)
            progress.file(path)
    return result


def _json(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def _font_preload_enabled(selection):
    enabled = selection.get('options', {}).get('preload_toolkit_fonts', False)
    if type(enabled) is not bool:
        raise ValueError('preload_toolkit_fonts must be boolean')
    if enabled and not {'ZombieBuddy', 'PZToolkitJavaPatches'} <= set(selection['mods']):
        raise ValueError('Font preload requires selected ZombieBuddy and PZToolkitJavaPatches')
    return enabled


def font_preload(cache, selection, game=None, project=None):
    """Explicit local-JAR opt-in; ordinary approvals do not grant signed early loading."""
    loot = selection.get('suite') == 'loot-resolved'
    if loot:
        adapters.get('loot-resolved').validate(selection)
    if not _font_preload_enabled(selection):
        return ''
    layer = Path(cache) / 'mods/PZToolkitJavaPatches/42'
    info = _metadata(layer / 'mod.info')
    package = 'net.alexredby.pztoolkitbootstrap'
    if (info.get('id'), info.get('javaPkgName'), info.get('javaJarFile')) != (
            'PZToolkitJavaPatches', 'net.alexredby.pztoolkitjavapatches', 'media/java/PZToolkitJavaPatches.jar'):
        raise ValueError('Font preload requires the selected early-font bootstrap metadata')
    jar = layer / 'media/bootstrap/PZToolkitFonts.jar'
    # ZombieBuddy splits at the first colon; Windows drive letters need a game-relative path.
    try:
        jar_argument = os.path.relpath(jar, game) if game is not None else str(jar)
    except ValueError as error:
        raise ValueError('Font preload requires the game and snapshot on the same drive') from error
    if any(char in jar_argument for char in (',', ':', ';', '\n', '\r')):
        raise ValueError('Font preload path contains loader separators')
    with zipfile.ZipFile(jar) as archive:
        manifest = archive.read('META-INF/MANIFEST.MF').decode('utf-8')
        if not re.search(r'^ZB-Preload: true\r?$', manifest, re.M):
            raise ValueError('Font preload requires ZB-Preload manifest')
    entries = [jar_argument + ':' + package]
    if loot:
        entries.append(adapters.get('loot-resolved').early_preload(cache, selection, game,
            Path(project) if project is not None else Path(__file__).resolve().parents[2]))
    return ',patches_jar=' + ';'.join(entries)


def _approvals(cache, identifiers):
    return [{'id': id, 'jar_hash': sha256(jar), 'decision': True, 'time': '2026-01-01T00:00:00Z'}
            for id in identifiers for jar in sorted((cache / 'mods' / id).rglob('*.jar'))
            # This separate bootstrap is loaded only by explicit patches_jar, never as the ordinary mod.
            if not (id == 'PZToolkitJavaPatches' and jar.relative_to(cache / 'mods' / id).as_posix()
                    == '42/media/bootstrap/PZToolkitFonts.jar')
            and not (id == 'PZLootResolvedRuntime' and jar.relative_to(cache / 'mods' / id).as_posix()
                     == '42/media/bootstrap/PZLootResolvedBootstrap.jar')]


def _validate_overrides(identifiers, overrides):
    overrides = {} if overrides is None else overrides
    if not isinstance(overrides, dict) or any(not isinstance(id, str) or not isinstance(path, (str, Path))
            or not Path(path).is_absolute() for id, path in overrides.items()):
        raise ValueError('Mod source overrides must map Mod IDs to absolute paths')
    if set(overrides) - set(identifiers):
        raise ValueError('Mod source override is not selected')
    return overrides


def _locations(project, workshop, identifiers, overrides=None, *, version):
    overrides = _validate_overrides(identifiers, overrides)
    local_infos = local_mod_infos(project)
    remote_infos = []
    for root in dict.fromkeys(path.resolve() for path in workshop):
        if not root.is_dir():
            raise ValueError("Workshop root does not exist: " + str(root))
        remote_infos.extend(mod_inputs.infos(root))
    result = {}
    for identifier in identifiers:
        if identifier in overrides:
            explicit = Path(overrides[identifier]).resolve()
            found = matching_roots(mod_inputs.infos(explicit), identifier) if explicit.is_dir() else set()
        else:
            found = matching_roots(local_infos, identifier)
        if not found and identifier not in overrides:
            found = matching_roots(remote_infos, identifier)
        if len(found) != 1:
            raise ValueError("Mod ID must resolve exactly once: " + identifier + ": " + str(sorted(map(str, found))))
        root = next(iter(found))
        if not mod_layers(root, version):
            raise ValueError("No compatible " + ".".join(map(str, version)) + " mod layer: " + identifier)
        info = mod_info(root, version)
        if info is None:
            raise ValueError("Missing B42 version/common mod.info: " + identifier)
        if _metadata(info).get("id") != identifier:
            raise ValueError("Selected version has a different Mod ID: " + identifier)
        result[identifier] = root
    return result


def window_size(selection):
    """Resolve a logical client viewport before any profile or UI is created."""
    adapter = adapters.get(selection.get('suite'))
    default = adapter.definitions()[selection['suite']].get('window_size', [1600, 900]) if adapter else [1600, 900]
    size = selection.get('options', {}).get('window_size', default)
    if (not isinstance(size, list) or len(size) != 2 or any(type(value) is not int for value in size)
            or not 640 <= size[0] <= 7680 or not 480 <= size[1] <= 4320):
        raise ValueError('window_size must be [width, height] integers within 640..7680 and 480..4320')
    return list(size)


def _validate(selection):
    coop.enabled(selection)
    health_visual_trace.enabled(selection)
    setup_timeout(selection)
    suite = selection.get("suite")
    if type(selection.get("schema_version")) is not int or selection["schema_version"] != 1 or not isinstance(suite, str) or not re.fullmatch(r"[a-z][a-z0-9_-]*", suite):
        raise ValueError("Expected schema_version=1 and a valid suite name")
    if selection.get("kind") not in ("sp", "mp") or selection.get("mode") not in ("toolkit", "native"):
        raise ValueError("Expected kind=sp|mp and mode=toolkit|native")
    for key in ("cases", "mods"):
        values = selection.get(key)
        empty_control = key == 'mods' and suite == 'startup' and selection['mode'] == 'native'
        if not isinstance(values, list) or not values and not empty_control or any(not isinstance(value, str) or not MOD_ID.fullmatch(value) or value in ('.', '..') for value in values):
            raise ValueError("Expected nonempty IDs in " + key)
        if len(values) != len(set(values)):
            raise ValueError("Duplicate IDs in " + key)
    if "ActionQueueTest" in selection["mods"]:
        raise ValueError("ActionQueueTest is reserved for the native fixture")
    _validate_overrides(selection['mods'], selection.get('options', {}).get('mod_sources'))
    _font_preload_enabled(selection)
    if selection['suite'] == 'health' and "PZSurvivorToolkit" not in selection["mods"]:
        raise ValueError("Native queue modes require PZSurvivorToolkit with its queue option toggled")
    if suite == 'health' and coop.enabled(selection) and 'remoteRemoved' in selection['cases']:
        raise ValueError('remoteRemoved stops the Host owner; patient disconnect requires a surviving server')
    languages = selection.get("languages")
    clients = selection.get('clients', 2 if selection['kind'] == 'mp' else 1)
    if type(clients) is not int or clients not in (1, 2) or selection['kind'] == 'sp' and clients != 1 or languages not in (["EN"], ["RU"], ["EN", "RU"]) or len(languages) != clients:
        raise ValueError('Provide one language per actual client; SP has one, MP one or two')
    if selection['suite'] == 'health' and selection['kind'] == 'mp' and languages != ['EN', 'RU']:
        raise ValueError('Health MP requires both EN and RU')
    admission.budget(selection)
    ports = selection.get("ports")
    if not isinstance(ports, list) or len(ports) != 2 or len(set(ports)) != 2 or any(type(port) is not int or not 1024 <= port <= 65535 for port in ports):
        raise ValueError("Expected two distinct unprivileged ports")
    if type(selection.get("timeout_seconds")) is not int or selection["timeout_seconds"] <= 0:
        raise ValueError("Expected a positive timeout_seconds")
    if selection.get("expected_checks") != len(selection["cases"]) + 2:
        raise ValueError("expected_checks must equal selected cases plus two setup checks")


def _lua(value):
    if value is None:
        return 'nil'
    if isinstance(value, dict):
        return "{" + ",".join("[" + _lua(key) + "]=" + _lua(item) for key, item in value.items()) + "}"
    if isinstance(value, list):
        return "{" + ",".join(map(_lua, value)) + "}"
    if isinstance(value, str):
        return json.dumps(value, ensure_ascii=False)
    if type(value) is bool:
        return "true" if value else "false"
    if type(value) is int:
        return str(value)
    if type(value) is float and math.isfinite(value):
        return repr(value)
    raise ValueError("Unsupported Lua selection value: " + repr(value))


def source_inputs(project, game, jdk, selection, workshop=(), *, pack_cache=None, validate_adapter=True,
                  resource_wait=300):
    """Check external inputs under the same preparation lease as snapshot creation."""
    with tempfile.TemporaryDirectory(prefix='pz-native-preflight-') as directory:
        with admission.preparing(Path(directory), selection, wait=resource_wait):
            return _source_inputs(project, game, jdk, selection, workshop,
                                  pack_cache=pack_cache, validate_adapter=validate_adapter)


@progress.operation('resolve-inputs')
def _source_inputs(project, game, jdk, selection, workshop=(), *, pack_cache=None, validate_adapter=True):
    """Validate launch inputs and pin build options without writing a profile.

    An invocation-local cache avoids rehashing one pack per job. Preparation
    deliberately calls this without a cache, so a later source edit
    still fails the fresh snapshot even after a successful campaign preflight.
    """
    project, game, jdk = (Path(path).resolve() for path in (project, game, jdk))
    launch_java = game / 'jre64/bin/java.exe' if os.name == 'nt' else jdk_binary(jdk, 'java')
    for path in (game / "projectzomboid.jar", launch_java, jdk_binary(jdk, 'java'), jdk_binary(jdk, 'javac')):
        if not path.is_file():
            raise ValueError("Missing game/JDK file: " + str(path))
    for binary in ("java", "javac"):
        if not os.access(jdk_binary(jdk, binary), os.X_OK):
            raise ValueError("JDK binary is not executable: " + str(jdk / "bin" / binary))
    if not (game / "media/lua").is_dir():
        raise ValueError("Missing native game Lua sources: " + str(game / "media/lua"))
    if "ZombieBuddy" in selection["mods"] and not (game / "ZombieBuddy.jar").is_file():
        raise ValueError("Selected ZombieBuddy requires the installed game/ZombieBuddy.jar agent")
    adapter = adapters.get(selection['suite'])
    if adapter and validate_adapter:
        adapter.validate(selection)
    preflight_native = getattr(adapter, 'preflight_native', None)
    if preflight_native is not None:
        preflight_native(game)
    adapters.preflight(selection)
    overrides = selection.get('options', {}).get('mod_sources', {})
    locked = selection.get('options', {}).get('pack_lock')
    if locked:
        if not isinstance(locked, str) or not Path(locked).is_absolute():
            raise ValueError('pack_lock must be an absolute lock-file path')
        key = (str(project), str(game), str(Path(locked).resolve()), tuple(selection['mods']))
        if pack_cache is not None and key in pack_cache:
            pinned = pack_cache[key]
        else:
            pinned = pack.validate(locked, project, game, selection['mods'])
            if pack_cache is not None:
                pack_cache[key] = pinned
        if any(id not in pinned or Path(path).resolve() != Path(pinned[id]).resolve() for id, path in overrides.items()):
            raise ValueError('Mod override differs from pack lock; regenerate the lock explicitly')
        overrides = pinned
    locations = _locations(project, list(map(Path, workshop)), selection["mods"], overrides, version=game_version(game))
    template = selection.get('options', {}).get('world_template')
    world = None
    if template:
        if not isinstance(template, str) or not Path(template).is_absolute():
            raise ValueError('world_template must be an absolute saved template path')
        if selection.get('options', {}).get('seed_run'):
            raise ValueError('Choose world_template or scenario seed_run, not both')
        world_selection = selection
        if selection.get('ports_auto'):
            ports = report.read_json(Path(template) / 'world.json')['ports']
            world_selection = dict(selection, ports=ports, ports_auto=False)
        template, world = worlds.validate(template, world_selection, game)
    return locations, template, world


def runtime_lua_sources(runtime, selection, *, fixtures_only=False):
    """Effective owned runtime files, including generated fixtures; never offline harnesses."""
    version = runtime_version(runtime)
    owned = {'ActionQueueTest', *runtime['fixture'].get('mods', [])}
    if not fixtures_only:
        owned.update({'PZSurvivorToolkit', 'PZToolkitJavaPatches'}.intersection(selection['mods']))
    sources = set()
    for role in runtime['roles'].values():
        cache = Path(role['cache'])
        for identifier in sorted(owned):
            if fixtures_only and not (cache / 'mods' / identifier).is_dir():
                continue
            sources.update(lua_sources(cache / 'mods' / identifier, version))
        if not fixtures_only:
            sources.update((cache / 'Server').glob('*.lua'))
    return sorted(sources)


@progress.operation('prepare')
def prepare(project: Path, output: Path, game: Path, jdk: Path,
            selection: dict, workshop: list[Path] = (), *, resource_wait=300, retry=None) -> Path:
    """Admit preparation before hashing, copying or compiling any native inputs."""
    output = Path(output).resolve()
    if output.exists():
        raise FileExistsError('Fresh output directory required: ' + str(output))
    adapter = adapters.get(selection['suite'])
    resource_check = getattr(adapter, 'validate_resources', None)
    if resource_check:
        resource_check(selection)
    with admission.preparing(output, selection, wait=resource_wait):
        return _prepare(project, output, game, jdk, selection, workshop, retry=retry)


def _prepare(project: Path, output: Path, game: Path, jdk: Path,
             selection: dict, workshop: list[Path] = (), *, retry=None) -> Path:
    """Return a fresh snapshot directory; never reuse or change an earlier run."""
    project, output, game, jdk = (Path(path).resolve() for path in (project, output, game, jdk))
    launch_java = game / 'jre64/bin/java.exe' if os.name == 'nt' else jdk_binary(jdk, 'java')
    if output.exists():
        raise FileExistsError("Fresh output directory required: " + str(output))
    if selection.get('ports_auto') and selection.get('options', {}).get('world_template'):
        world_ports = json.loads((Path(selection['options']['world_template']) / 'world.json').read_text())['ports']
        # Saved MP client identities require the template endpoint, not a new automatic pair.
        selection = dict(selection, ports=world_ports, ports_auto=False)
    if selection.get('ports_auto') and selection.get('options', {}).get('seed_run'):
        selection = dict(selection, ports=json.loads((Path(selection['options']['seed_run']) / 'selection.json').read_text())['ports'])
    _validate(selection)
    selection = dict(selection, window_size=window_size(selection))
    if retry is not None:
        selection = retry.select(selection, output)
        _validate(selection)
    locations, template, world = _source_inputs(project, game, jdk, selection, workshop)
    version = game_version(game)
    locked = selection.get('options', {}).get('pack_lock')
    adapter = adapters.get(selection['suite'])
    if world and output.is_relative_to(template):
        raise ValueError('Run output must be outside the world template')
    if any(output.is_relative_to(source) for source in [game, jdk, *locations.values()]):
        raise ValueError("Output must be outside game, JDK and source mod directories")
    if any(char in str(path)[len(path.drive):] for path in (output, game, jdk) for char in (",", ":", "\n", "\r")):
        raise ValueError("Runtime paths cannot contain loader/classpath separators or newlines")
    support = project / "tests/native_queue/support"
    suite = project / "tests/native_queue" / selection["suite"]
    required = [support / name for name in ("ToolkitHostChildDiagnostics.java", "ToolkitHostOutput.java", "ToolkitSmokeLauncher.java", "ToolkitWindowBootstrap.java", "ZZReleasePreflight.lua", "QueuePreflight.lua", "QueueEnergyPlacement.lua")]
    required += [Path(lua_compatibility.HARNESS), Path(lua_compatibility.__file__).resolve(), game / 'stdlib.lbc']
    required += [project / "tools/check_action_queue.py", project / "tests/native_queue/catalog.json"]
    if not adapter and (not (suite / "client").is_dir() or not (suite / "shared").is_dir() or selection["kind"] == "mp" and not (suite / "server").is_dir()):
        raise ValueError("Native suite is missing its client/shared/server source directories: " + str(suite))
    for path in required:
        if not path.is_file():
            raise ValueError("Missing native support source: " + str(path))
    for source in locations.values():
        if output.is_relative_to(source):
            raise ValueError("Snapshot output cannot be inside a selected mod")
    sources = required + sorted(suite.rglob("*.lua")) + sorted((project / "tools/queue_checks").glob("*.py")) + [Path(__file__).resolve(), game / "projectzomboid.jar", launch_java, jdk_binary(jdk, 'java'), jdk_binary(jdk, 'javac')]
    sources.append(Path(adapters.__file__))
    if adapter:
        sources += [Path(adapter.__file__), *map(Path, adapter.sources(project, selection))]
        for relative in adapter.definitions()[selection['suite']].get('game_inputs', []):
            asset = (game / relative).resolve()
            if not asset.is_relative_to(game):
                raise ValueError('Game input escapes installed game: ' + relative)
            sources.append(asset)
    sources += [Path(provenance.__file__), Path(mod_inputs.__file__), *provenance.verifier_sources(project, selection)]
    if selection['suite'] == 'health':
        sources.append(support / 'QueueScenarioChecks.lua')
    sources += health_visual_trace.sources(project, selection)
    host_bootstrap = project / 'tests/native_queue/startup/client/ZZStartup.lua'
    health_host = selection['suite'] == 'health' and coop.enabled(selection)
    if health_host and host_bootstrap.is_file():
        sources.append(host_bootstrap)
    if coop.enabled(selection) and host_bootstrap not in sources:
        raise ValueError('Host requires a suite using the common startup bootstrap')
    if selection.get('config_source'):
        sources.append(Path(selection['config_source']))
    if "ZombieBuddy" in selection["mods"]:
        sources.append(game / "ZombieBuddy.jar")
    if world:
        sources += [template / 'world.json', *[template / 'state' / name for name in world['files']]]
    if locked:
        sources += [Path(locked), project / 'SurvivorQoL-selected.ini']
    # File membership matters too: newly added Lua/scripts are live game inputs.
    game_input_manifest = report.game_inputs(game)
    sources += [game / tree / name for tree, files in game_input_manifest['trees'].items() for name in files]
    with progress.Phase('hash-source-inputs'):
        source_manifest = {}
        for path in sources:
            source_manifest[str(path)] = sha256(path)
            progress.file(path)
        manifest = [{"id": identifier, "source": str(source), "input_policy": mod_inputs.POLICY, "selected_layer": selected_mod_version(source, version).name, "files": mod_inputs.hashes(source)}
                    for identifier, source in locations.items()]
    for row in manifest:
        source_manifest.update({str(Path(row["source"]) / relative): digest for relative, digest in row["files"].items()})
    source_roles = provenance.source_roles(project, selection, source_manifest)
    roles = adapters.roles(selection)
    # Budget for ordinary-copy fallback and later private writes to clones;
    # allow allocation/metadata overhead, including sparse-file materialization.
    def copy_size(paths):
        return sum(((path.stat().st_size + 4095) // 4096 + 1) * 4096 for path in paths)

    mod_bytes = sum(copy_size(Path(row['source']) / name for name in row['files']) for row in manifest)
    fixture_bytes = copy_size(path for path in sources if path.is_relative_to(project) and path.is_file())
    world_bytes = copy_size(template / 'state' / name for name in world['files']) if world else 0
    admission.require_disk(output, len(roles), len(roles) * (mod_bytes + fixture_bytes) + world_bytes)
    runtime = {"project": str(project), "game": str(game), "game_version": list(version), "jdk": str(jdk), "kind": selection["kind"], 'fixture': {'mods': []},
               "java": str(launch_java), "server_name": "queue-smoke", "window_size": selection["window_size"], "roles": {}}
    preflight_config = {'version': 2, 'token': uuid.uuid4().hex, 'roles': adapters.roles(selection, False),
                        'setup_timeout_seconds': setup_timeout(selection)}
    output.mkdir(parents=True)
    if sys.platform == 'darwin':
        runtime['glfw'] = glfw.prepare(game, output / 'native', launch_java)
    if selection.get('ports_auto'):
        selection = dict(selection, ports=admission.allocate_ports(output, selection) if selection['kind'] == 'mp' else [17343, 17344])
    for index, role in enumerate(roles):
        admission.require_disk(output, len(roles), (len(roles) - index) * (mod_bytes + fixture_bytes) + world_bytes)
        cache = output / role
        for directory in ("mods", "Lua", "classes", "zombie-buddy"):
            (cache / directory).mkdir(parents=True)
        with progress.Phase('copy-mod-snapshots', role=role):
            for identifier, source in locations.items():
                target = cache / "mods" / identifier
                mod_inputs.copy_tree(source, target)
                expected = next(row["files"] for row in manifest if row["id"] == identifier)
                if hashes(target) != expected:
                    raise RuntimeError("Mod changed while copying snapshot: " + identifier)
                versions = [p for p in target.iterdir() if p.is_dir() and VERSION.fullmatch(p.name)]
                layers = [target, target / 'common', *versions]
                selected = selected_mod_version(target, version)
                if selected.name != selected_mod_version(source, version).name:
                    raise RuntimeError("Mod layer alias order changed while copying snapshot: " + identifier)
                if selected not in layers and not selected.exists():
                    # B42 still scans its default 42.0 layer when no branch matches,
                    # including common content alongside future-only versions.
                    # A selected numeric regular file is not a content directory.
                    layers.append(selected)
                for layer in layers:
                    if layer != target or (layer / "media").is_dir():
                        for sub in ("AnimSets", "actiongroups"):
                            (layer / "media" / sub).mkdir(parents=True, exist_ok=True)
            helper = cache / "mods/ActionQueueTest"
            for layer in ("common", "42"):
                for sub in ("AnimSets", "actiongroups"):
                    (helper / layer / "media" / sub).mkdir(parents=True)
            (helper / "42/mod.info").write_text("name=Isolated native queue test\nid=ActionQueueTest\nversionMin=42.21\n", encoding="utf-8")
        lua = helper / "42/media/lua"
        for side in ("shared", "client", "server"):
            (lua / side).mkdir(parents=True, exist_ok=True)
            if (suite / side).is_dir():
                shutil.copytree(suite / side, lua / side, dirs_exist_ok=True)
        shutil.copy2(support / "ZZReleasePreflight.lua", lua / "client")
        shutil.copy2(support / "QueuePreflight.lua", lua / "shared")
        (lua / 'shared/QueuePreflightConfig.lua').write_text('return ' + _lua(preflight_config) + '\n', encoding='utf-8')
        shutil.copy2(support / "QueueEnergyPlacement.lua", lua / "shared")
        if selection['suite'] == 'health':
            shutil.copy2(support / 'QueueScenarioChecks.lua', lua / 'shared')
        if health_host:
            shutil.copy2(host_bootstrap, lua / 'client')
        language = selection["languages"][-1] if role == "client2" else selection["languages"][0]
        # Shared Lua must be byte-identical for native MP checksums; role/language live in cache/Lua.
        config = dict(selection, port=selection["ports"][0], resources=dict(admission.DEFAULTS, **selection.get('resources', {})))
        if selection["suite"] in ("health", "queue-transfer-peers"):
            config["disposable"] = True
        (lua / "shared/QueueTestSelection.lua").write_text("QueueTestSelection=" + _lua(config) + "\nreturn QueueTestSelection\n", encoding="utf-8")
        for name, value in {"smoke-user": role, "queue-mode": selection["mode"], "queue-scenario": selection["suite"],
                            "queue-health-kind": selection["kind"], "queue-health-language": language,
                            "queue-health-start": selection["cases"][0], "queue-expected-mods": "\n".join(selection["mods"])}.items():
            (cache / "Lua" / (name + ".txt")).write_text(value + "\n", encoding="utf-8")
        (cache / "mods/default.txt").write_text("VERSION = 1,\nmods\n{\n" + "".join(" mod = " + mod + ",\n" for mod in [*selection["mods"], "ActionQueueTest"]) + "}\nmaps\n{\n}\n", encoding="utf-8")
        (cache / "mods/reset-mods-42_00.txt").write_text("Keep isolated native queue fixture selection.\n", encoding="utf-8")
        (cache / "options.ini").write_text(f"version=10\nwidth={selection['window_size'][0]}\nheight={selection['window_size'][1]}\nfullScreen=false\nborderless=false\nmusicVolume=0\nsoundVolume=0\njumpScareVolume=0\nvehicleEngineVolume=0\nvoiceEnable=false\npauseOnFocusLoss=false\nlanguage=" + language + "\n", encoding="utf-8")
        approvals = _approvals(cache, locations)
        _json(cache / "zombie-buddy/mod_approvals.json", {"formatVersion": 2, "mods": approvals})
        runtime["roles"][role] = {"cache": str(cache), "language": language}
        if role != "server":
            font_preload(cache, selection, game if os.name == 'nt' else None, project)
            helper_names = ("ToolkitWindowBootstrap.java", "ToolkitHostChildDiagnostics.java", "ToolkitHostOutput.java", "ToolkitSmokeLauncher.java")
            for name in helper_names:
                shutil.copy2(support / name, cache / "classes")
            preparation_process.run([str(jdk_binary(jdk, 'javac')), "--release", "25", "-cp", str(game / "projectzomboid.jar"),
                            *[str(cache / "classes" / name) for name in helper_names]], check=True, capture_output=True, text=True, timeout=60,
                           env={key: value for key, value in os.environ.items() if key not in ("JAVA_TOOL_OPTIONS", "JDK_JAVA_OPTIONS", "_JAVA_OPTIONS")})
            if not (cache / "classes/ToolkitHostOutput.class").is_file():
                raise RuntimeError("javac did not create ToolkitHostOutput.class")
            if not (cache / "classes/ToolkitSmokeLauncher.class").is_file():
                raise RuntimeError("javac did not create ToolkitSmokeLauncher.class")
            if sys.platform == 'darwin':
                helper = cache / 'classes/ToolkitWindowBootstrap.class'
                if not helper.is_file():
                    raise RuntimeError('javac did not create ToolkitWindowBootstrap.class')
                with zipfile.ZipFile(cache / 'classes/test-window-agent.jar', 'w', zipfile.ZIP_DEFLATED) as agent:
                    agent.writestr('META-INF/MANIFEST.MF', 'Manifest-Version: 1.0\nPremain-Class: ToolkitWindowBootstrap\nCan-Retransform-Classes: true\n\n')
                    for path in sorted((cache / 'classes').glob('ToolkitWindowBootstrap*.class')):
                        agent.write(path, path.name)
            runtime["roles"][role]["classes"] = str(cache / "classes")
    if selection["kind"] == "mp":
        server = output / "server/Server"
        server.mkdir()
        (server / "queue-smoke.ini").write_text("Mods=" + ";".join([*selection["mods"], "ActionQueueTest"]) + "\nWorkshopItems=\nMap=Muldraugh, KY\nDefaultPort=" + str(selection["ports"][0]) + "\nUDPPort=" + str(selection["ports"][1]) + "\nPublic=false\nUPnP=false\nOpen=true\nAutoCreateUserInWhiteList=true\nMaxPlayers=4\nPVP=false\nSpawnPoint=10835,10144,0\nPauseEmpty=true\nDoLuaChecksum=true\nSleepAllowed=false\nSleepNeeded=false\nVoiceEnable=false\n", encoding="utf-8")
        (server / "queue-smoke_SandboxVars.lua").write_text("SandboxVars={VERSION=6,Zombies=6,StartMonth=7,StartDay=9,StartTime=2,MinutesPerPage=2.0}\n", encoding="utf-8")
        if locked:
            settings = _metadata(project / 'SurvivorQoL-selected.ini')
            path = server / 'queue-smoke.ini'
            text = path.read_text()
            for key in ('Map', 'PVP', 'DoLuaChecksum', 'SleepAllowed', 'SleepNeeded'):
                if key not in settings:
                    continue
                value = settings[key]
                if not value or key != 'Map' and value not in ('true', 'false'):
                    raise ValueError('Invalid selected-pack setting: ' + key)
                if key == 'DoLuaChecksum' and value != 'true':
                    raise ValueError('Native fixtures require DoLuaChecksum=true')
                text = re.sub(r'^' + key + r'=.*\n?', '', text, flags=re.M).rstrip('\n') + '\n' + key + '=' + value + '\n'
            path.write_text(text)
    if world:
        worlds.restore(template, world, output, runtime)
    health_visual_trace.stage(project, output, game, jdk, selection, runtime)
    if adapter:
        adapter.stage(project, output, game, jdk, selection, locations, runtime)
    runtime['fixture']['preflight'] = preflight_config
    admission.require_disk(output, len(roles))
    for role in roles:
        path = output / role / 'options.ini'
        settings = path.read_text()
        for key, expected in zip(('width', 'height'), selection['window_size']):
            if re.findall(r'^' + key + r'=(.*)$', settings, re.M) != [str(expected)]:
                raise ValueError('Prepared window_size changed during staging: ' + role + '/' + key)
        for key, value in {'soundVolume': '0', 'musicVolume': '0', 'jumpScareVolume': '0',
                           'vehicleEngineVolume': '0', 'voiceEnable': 'false'}.items():
            settings = re.sub(r'^' + key + r'=.*\n?', '', settings, flags=re.M)
            settings = settings.rstrip('\n') + '\n' + key + '=' + value + '\n'
        path.write_text(settings)
    if selection['kind'] == 'mp' and runtime['fixture'].get('sandbox'):
        path = output / 'server/Server/queue-smoke_SandboxVars.lua'
        values = {'VERSION': 6, 'Zombies': 6, 'StartMonth': 7, 'StartDay': 9, 'StartTime': 2, 'MinutesPerPage': 2}
        values.update(runtime['fixture']['sandbox'])
        # Serialize nested options such as ZombieConfig as native Lua tables, sealed below.
        text = ','.join(key + '=' + _lua(value) for key, value in values.items())
        path.write_text('SandboxVars={' + text + '}\n')
    if world:
        worlds.verify_settings(world, output, runtime)
    extra = runtime['fixture'].get('mods', [])
    if not isinstance(extra, list) or len(set(extra)) != len(extra) or any(not isinstance(id, str) or not MOD_ID.fullmatch(id) or id in selection['mods'] or id == 'ActionQueueTest' for id in extra):
        raise ValueError('Invalid or duplicate generated fixture Mod IDs')
    active = [*selection['mods'], 'ActionQueueTest', *extra]
    for role in roles:
        cache = output / role
        for id in extra:
            if not (cache / 'mods' / id).is_dir():
                raise ValueError('Generated fixture mod missing: ' + role + '/' + id)
            for layer in ('common', '42'):
                for directory in ('AnimSets', 'actiongroups'):
                    (cache / 'mods' / id / layer / 'media' / directory).mkdir(parents=True, exist_ok=True)
        (cache / 'mods/default.txt').write_text('VERSION = 1,\nmods\n{\n' + ''.join(' mod = ' + id + ',\n' for id in active) + '}\nmaps\n{\n}\n')
        approvals = _approvals(cache, active)
        _json(cache / 'zombie-buddy/mod_approvals.json', {'formatVersion': 2, 'mods': approvals})
    if selection['kind'] == 'mp':
        path = output / 'server/Server/queue-smoke.ini'
        text = re.sub(r'^Mods=.*$', 'Mods=' + ';'.join(active), path.read_text(), flags=re.M)
        path.write_text(text)
    if coop.enabled(selection):
        coop.stage(output, runtime)
    # Compile the final staged bytes, including generated session chunks. A
    # failure leaves no accepted snapshot/launch manifest. Test-only Lua helpers
    # and third-party mods are deliberately outside this owned-runtime check.
    lua_compatibility.check_sources(runtime_lua_sources(runtime, selection), game=game, jdk=jdk,
                                    output=output / 'lua-compatibility.json')
    _json(output / "selection.json", selection)
    if locked:
        pack.validate(locked, project, game, selection['mods'])
    _json(output / "manifest.json", manifest)
    _json(output / "source-manifest.json", source_manifest)
    _json(output / provenance.SOURCE_ROLES, source_roles)
    _json(output / 'game-inputs.json', game_input_manifest)
    _json(output / "runtime.json", runtime)
    initial_settings = {path.relative_to(output).as_posix(): path.read_bytes().decode("utf-8")
                        for role in roles for path in [output / role / "options.ini", *sorted((output / role / "Server").glob("*"))]
                        if path.is_file()}
    # ModOptions rewrites its INI during play. Keep the exact startup bytes in
    # the sealed manifest. Only options generated solely from the selected mode
    # differ by design in the native/toolkit comparison.
    mode_settings = mode_mod_options(selection)
    for name, value in mode_settings.items():
        path = output / name
        if path.parent.is_symlink() or path.parent.parent.is_symlink():
            raise ValueError('Mode options require an owned settings directory: ' + name)
        with path.open('xb') as handle:
            handle.write(value.encode('utf-8'))
    _json(output / "initial-settings.json", {**initial_settings, **mode_settings})
    comparison = {"selection": {key: value for key, value in selection.items() if key != "mode"},
                  "mods": {row["id"]: row["files"] for row in manifest}, "sources": source_roles['runtime'],
                  "settings": initial_settings, "game_inputs": game_input_manifest}
    if selection.get('config_source'):
        config_path = selection['config_source']
        comparison['selection'] = dict(comparison['selection'], config_source='<suite-config>')
        comparison['sources'] = dict(source_roles['runtime'])
        comparison['sources']['<suite-config>'] = comparison['sources'].pop(config_path)
    if selection.get('ports_auto'):
        comparison['selection']['ports'] = '<automatic-endpoint>'
        comparison['settings'] = {name: re.sub(r'^(DefaultPort|UDPPort)=\d+$', r'\1=<automatic-endpoint>', text, flags=re.M)
                                  for name, text in initial_settings.items()}
    fingerprint = hashlib.sha256(json.dumps(comparison, sort_keys=True).replace(str(output), '<run>').encode()).hexdigest()
    _json(output / "settings-fingerprint.json", {"sha256": fingerprint, "inputs": comparison})
    if report.game_inputs(game) != game_input_manifest:
        raise RuntimeError('Native Lua/script inputs changed while preparing snapshot')
    for path, digest in source_manifest.items():
        if sha256(Path(path)) != digest:
            raise RuntimeError("Source changed while preparing snapshot: " + path)
    symlink_issues = provenance.runtime_symlink_issues(source_roles['runtime'])
    if symlink_issues:
        raise RuntimeError('\n'.join(symlink_issues))
    membership_issues = report.verify_mod_sources(output, source_manifest)
    if membership_issues:
        raise RuntimeError('Mod sources changed while preparing snapshot: ' + '; '.join(membership_issues))
    if retry is not None:
        _json(output / 'retry.json', retry.confirm(runtime, source_manifest, comparison))
    frozen = {path.name: sha256(path) for path in sorted(output.iterdir()) if path.is_file()}
    if sys.platform == 'darwin':
        frozen.update({'native/' + relative: digest for relative, digest in hashes(output / 'native').items()})
    for role in roles:
        for directory in ("mods", "classes", "Lua", "mod_storage"):
            frozen.update({role + "/" + directory + "/" + relative: digest
                           for relative, digest in hashes(output / role / directory).items()
                           if role + "/" + directory + "/" + relative not in mode_settings})
    _json(output / "snapshot-hashes.json", frozen)
    return output
