"""Opt-in native book control bank: exact source, real Panel gesture and authority effects."""
import json
import os
from .. import preparation_process
import zipfile
from pathlib import Path
import re
import shutil

from .tv_controls import MODS


SOURCES = ('root', 'worn-bag', 'world')
CONTROLS = ('header-cancel', 'reader-child-cancel', 'move-equip', 'move-volume')
CASES = tuple(source + '.' + control for source in SOURCES for control in CONTROLS) + tuple(source + '.return-child-cancel' for source in SOURCES if source != 'root')
CAPACITY_CASES = tuple(source + '.' + control + '-capacity-lost' for source in SOURCES if source != 'root' for control in ('header-cancel', 'move-volume'))
FAVORITE_CASES = ('world.header-cancel-favorite', 'world.move-volume-favorite')
PROMOTE_DEVICE_ONLY_CASES = tuple(source + '.move-volume-device-only' for source in SOURCES)
DEMOTE_DEVICE_ONLY_CASES = tuple(source + '.demote-reader-device-only' for source in SOURCES)
DEVICE_ONLY_CASES = PROMOTE_DEVICE_ONLY_CASES + DEMOTE_DEVICE_ONLY_CASES
CASES += CAPACITY_CASES + FAVORITE_CASES
DECLARED_CASES = CASES + DEVICE_ONLY_CASES
RESTORATION_CASES = tuple(case for case in CASES
                          if case.split('.', 1)[0] in ('worn-bag', 'world')
                          and case.split('.', 1)[1] in ('header-cancel', 'reader-child-cancel', 'move-volume', 'return-child-cancel', 'move-volume-capacity-lost'))
PREFIX = '[BOOK_CONTROLS] '
ACTIVE_EDIT_CASES = tuple(source + '.header-cancel' for source in SOURCES)
EQUIPMENT_PROFILE_CASES = ('worn-bag.move-equip', 'world.move-equip')


GAME_INPUTS = (
    'media/lua/client/ISUI/ISInventoryPaneContextMenu.lua',
    'media/lua/shared/TimedActions/ISReadABook.lua',
    'media/lua/shared/TimedActions/ISBaseTimedAction.lua',
    'media/lua/client/TimedActions/ISInventoryTransferAction.lua',
    'media/lua/shared/TimedActions/ISTransferAction.lua',
    'media/lua/shared/TimedActions/ISEquipWeaponAction.lua',
    'media/lua/shared/RadioCom/ISRadioAction.lua',
    'media/lua/client/RadioCom/RadioWindowModules/RWMVolume.lua',
    'media/lua/client/RadioCom/RadioWindowModules/RWMPanel.lua',
    'media/lua/client/ISUI/ISScrollingListBox.lua',
    'media/lua/client/TimedActions/ISTimedActionQueue.lua',
    'media/scripts/generated/items/container.txt',
)


def definitions():
    def effects(cases):
        return {case: dict(effectsVerified=True, serverAuthorityVerified=True) for case in cases}

    # A paid pickup followed by an independent equip verifies both the move
    # and the subsequent return. Whole-group cancellation keeps the book.
    checks = {
        'success-queued': effects(DECLARED_CASES),
        'server-authority': effects(DECLARED_CASES),
        'move-independent': effects(EQUIPMENT_PROFILE_CASES),
        'return-items': effects(EQUIPMENT_PROFILE_CASES),
        'cancel-active': effects((*ACTIVE_EDIT_CASES, 'worn-bag.reader-child-cancel', 'world.reader-child-cancel')),
        'cancel-after-effect': effects(('worn-bag.return-child-cancel', 'world.return-child-cancel')),
    }
    return {'book-controls': dict(status='ready', clients=1, default_mods=list(MODS), game_inputs=list(GAME_INPUTS),
        scenario_actions={'source-bound-book-controls': dict(checks=checks,
            scope='Opt-in ordered source/control bank. Carpentry skillbook from root, worn military bag or direct world shelf, with explicit mode-specific favorite-world probes; native onLiteratureItems/readItem owns pickup/read/return. Real Panel hit-tested singleton/header/reader-child cross: without P4, whole-group cancellation keeps the borrowed book and retires its pending return, while reader-child cancellation preserves the original visible native return; exact optional-return child cancellation that keeps reading and the book carried, or pending native Pen equip/TV RWM SetVolume drag before the progressed active reader. Empty authority hands and exact root Pen expose unrelated equipment/borrowed-return interactions. Queue-off controls run unchanged native producers naturally. Fresh reader and saved page, old Java drain, exact returned item/container, final explicit Pen hand intent, native durations/callback identity, Host equipment/radio outcomes, full inventory/worn/hands/appearance snapshots and independent native reader tail. All functional control denials are collected through normal native clear/drain, then the aggregate fails. One EN actor, full selected pack, disposable macOS SP/menu Host. Programmatic widget gestures, no physical pointer/rendering claim.')},
        cases=[dict(id=case, producer='fixture', capability='effect', kinds=['sp', 'mp'], modes=['native', 'toolkit'], languages=['EN']) for case in DECLARED_CASES])}


def selected_cases(selection):
    cases = selection.get('cases')
    if (not isinstance(cases, list) or not cases or any(not isinstance(case, str) or case not in DECLARED_CASES for case in cases)
            or len(set(cases)) != len(cases) or cases != [case for case in DECLARED_CASES if case in cases]):
        raise ValueError('Book controls require a nonempty unique ordered subset of the declared cases')
    return cases


def validate(selection):
    provider = selection.get('options', {}).get('book_restoration_provider', 'selected')
    if not isinstance(provider, str) or provider not in ('selected', 'native-returns'):
        raise ValueError('book_restoration_provider must be selected or native-returns')
    if type(selection.get('options', {}).get('precise_timing', False)) is not bool:
        raise ValueError('precise_timing must be boolean')
    requests = selection.get('options', {}).get('require_native_requests', False)
    if type(requests) is not bool:
        raise ValueError('require_native_requests must be boolean')
    flag = selection.get('options', {}).get('require_native_bindings', False)
    if type(flag) is not bool:
        raise ValueError('require_native_bindings must be boolean')
    extended = selection.get('options', {}).get('require_extended_native_bindings', False)
    if type(extended) is not bool or extended and flag is not True:
        raise ValueError('require_extended_native_bindings requires boolean true require_native_bindings')
    active = selection.get('options', {}).get('active_edit_observation', False)
    if type(active) is not bool:
        raise ValueError('active_edit_observation must be boolean')
    cases = selected_cases(selection)
    frames = selection.get('options', {}).get('panel_frames', False)
    costs = selection.get('options', {}).get('panel_costs', False)
    if type(costs) is not bool or costs and frames is not True:
        raise ValueError('panel_costs requires the selected panel_frames fixture')
    if type(frames) is not bool or frames and (
            provider != 'selected' or selection.get('mode') != 'toolkit' or cases != ['world.move-volume']
            or selection['options'].get('precise_timing') is not True or selection['options'].get('profileCounts') or active):
        raise ValueError('panel_frames requires precise_timing and the selected Toolkit world.move-volume case alone')
    cold = selection.get('options', {}).get('cold_gesture', False)
    if type(cold) is not bool or cold and (
            selection.get('mode') != 'toolkit' or frames or active
            or (cases, provider) not in ((['world.move-volume'], 'selected'), (['world.header-cancel'], 'native-returns'))
            or selection['options'].get('precise_timing') is not True or selection['options'].get('profileCounts')):
        raise ValueError('cold_gesture requires precise_timing, Toolkit and one isolated case (selected world.move-volume or native-returns world.header-cancel)')
    bindings = selection.get('options', {}).get('native_binding_probe', False)
    if type(bindings) is not bool or bindings and (
            provider != 'selected' or not selection['options'].get('precise_timing') or frames or cold
            or selection['options'].get('profileCounts')):
        raise ValueError('native_binding_probe requires precise_timing and the selected pack without frame, cold-gesture or source profiling')
    equipment = selection.get('options', {}).get('equipment_loan_profile', False)
    if type(equipment) is not bool or equipment and (provider != 'selected'
            or not selection['options'].get('precise_timing') or bindings or frames or cold or active
            or selection['options'].get('profileCounts') or any(case not in EQUIPMENT_PROFILE_CASES for case in cases)):
        raise ValueError('equipment_loan_profile requires precise_timing and selected borrowed-book move-equip cases without other profiling')
    lifetime = selection.get('options', {}).get('priority_lifetime', False)
    if type(lifetime) is not bool or lifetime and (
            provider != 'selected' or selection.get('mode') != 'toolkit' or cases != ['world.move-volume']
            or selection['options'].get('precise_timing') is not True or selection['options'].get('profileCounts')
            or bindings or frames or cold or active or equipment):
        raise ValueError('priority_lifetime requires isolated precise Toolkit world.move-volume with the selected pack')
    gesture = selection.get('options', {}).get('gesture_lifetime', False)
    if type(gesture) is not bool or gesture and (
            provider != 'selected' or selection.get('mode') != 'toolkit'
            or cases not in (['world.move-equip'], ['world.header-cancel'])
            or selection.get('resources', {}).get('exclusive') is not True
            or selection['options'].get('precise_timing') or selection['options'].get('profileCounts')
            or requests or bindings or frames or cold or active or equipment or lifetime):
        raise ValueError('gesture_lifetime requires an exclusive Toolkit shelf gesture without other profiling')
    if provider == 'native-returns' and any(case not in RESTORATION_CASES for case in cases):
        raise ValueError('native-returns requires the ordered carried/shelf-book restoration cases')
    mods = MODS if provider == 'selected' else [mod for mod in MODS if mod != 'P4TidyUpMeister']
    if any(case in DEVICE_ONLY_CASES for case in cases) and not active:
        raise ValueError('device-only variants require active_edit_observation=true')
    if active and (selection.get('options', {}).get('precise_timing') is not True
                   or not any(case in ACTIVE_EDIT_CASES + DEVICE_ONLY_CASES for case in cases)):
        raise ValueError('active_edit_observation requires precise_timing=true and at least one exact header-cancel or device-only case')
    if (selection.get('kind') not in ('sp', 'mp')
            or selection.get('mode') not in ('native', 'toolkit') or selection.get('languages') != ['EN']
            or type(selection.get('clients')) is not int or selection['clients'] != 1
            or selection.get('mods') != mods or selection.get('options', {}).get('book_controls') is not True
            or selection.get('options', {}).get('world_template')
            or selection['kind'] == 'mp' and selection.get('options', {}).get('mp_host') is not True):
        raise ValueError('Book controls require book_controls=true, an ordered nonempty case selection, full selected EN pack, fresh SP/menu Host and one client')


def sources(project, selection):
    root = Path(project) / 'tests/native_queue'
    code = Path(project) / 'PZSurvivorToolkit/42/media/lua'
    return [Path(__file__).with_name('tv_controls.py'), Path(__file__).parents[1] / 'mod_selection.py',
            *sorted(path for path in (root / 'book-controls').rglob('*') if path.suffix in ('.lua', '.java')), *sorted((root / 'startup').rglob('*.lua')),
            root / 'health/shared/QueueHealthEvents.lua', root / 'support/QueueEnergyPlacement.lua',
            code / 'client/PZSurvivorToolkit/ActionQueuePanel.lua', code / 'client/PZSurvivorToolkit/ActionQueueProjection.lua',
            code / 'shared/PZSurvivorToolkit/SourceProof.lua']


def _stop_probe(project, output, game, jdk, *, frames=False, bindings=False, equipment=False, lifetime=False):
    source = Path(project) / 'tests/native_queue/book-controls/java'
    inputs = [source / 'Main.java']
    if frames:
        inputs.append(source / 'FrameProbe.java')
    if frames or lifetime:
        inputs.append(source / 'ThreadCosts.java')
    if lifetime:
        inputs.append(source / 'DecisionLifetime.java')
    if bindings:
        inputs.append(source / 'BindingProbe.java')
    if equipment:
        inputs.append(source / 'EquipmentProfile.java')
    classes = Path(output) / 'book-stop-probe/classes'
    classes.mkdir(parents=True)
    classpath = os.pathsep.join(str(Path(game) / name) for name in ('projectzomboid.jar', 'ZombieBuddy.jar'))
    preparation_process.run([str(Path(jdk) / 'bin/javac'), '--release', '25', '-cp', classpath, '-d', str(classes),
                    *map(str, inputs)],
                   check=True, capture_output=True, text=True, timeout=60)
    compiled = sorted(classes.rglob('*.class'))
    if not compiled:
        raise ValueError('Book stop observation probe compilation produced no classes')
    jar = classes.parent / 'BookControlsStopProbe.jar'
    with zipfile.ZipFile(jar, 'x', zipfile.ZIP_DEFLATED) as archive:
        for path in compiled:
            archive.write(path, path.relative_to(classes).as_posix())
    return jar


def stage_stop_probe(project, output, game, jdk, runtime, *, frames=False, bindings=False, equipment=False, lifetime=False):
    probe = _stop_probe(project, output, game, jdk, frames=frames, bindings=bindings, equipment=equipment, lifetime=lifetime)
    runtime.setdefault('fixture', {}).setdefault('mods', []).append('BookControlsStopProbe')
    for role in runtime['roles'].values():
        layer = Path(role['cache']) / 'mods/BookControlsStopProbe/42'
        (layer / 'media/java').mkdir(parents=True, exist_ok=True)
        (layer / 'mod.info').write_text('name=Disposable book stop observation probe\nid=BookControlsStopProbe\nversionMin=42.21\n'
                                      'require=\\ZombieBuddy\njavaPkgName=net.alexredby.bookcontrolsprobe\n'
                                      'javaJarFile=media/java/BookControlsStopProbe.jar\n')
        shutil.copy2(probe, layer / 'media/java/BookControlsStopProbe.jar')


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    root = Path(project) / 'tests/native_queue'
    frames = selection['options'].get('panel_frames', False)
    stage_stop_probe(project, output, game, jdk, runtime, frames=frames,
                     bindings=selection['options'].get('native_binding_probe', False),
                     lifetime=(selection['options'].get('priority_lifetime', False)
                               or selection['options'].get('gesture_lifetime', False)),
                     equipment=selection['options'].get('equipment_loan_profile', False))
    for role in runtime['roles'].values():
        lua = Path(role['cache']) / 'mods/ActionQueueTest/42/media/lua'
        for package in ('book-controls', 'startup'):
            for path in sorted((root / package).rglob('*.lua')):
                target = lua / path.relative_to(root / package)
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(path, target)
        for path in (root / 'health/shared/QueueHealthEvents.lua', root / 'support/QueueEnergyPlacement.lua'):
            target = lua / 'shared' / path.name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(path, target)
    runtime.setdefault('fixture', {}).update(server_ready='[STARTUP_TEST] SERVER_READY',
        failure_markers=['[QUEUE_TEST] FAIL book-controls'], sandbox={'Zombies': 6, 'MinutesPerPage': 6.0 if frames else 2.0})


def raw(text, marker):
    return [json.loads(m.group(1)) for m in re.finditer(re.escape(PREFIX + marker + ' ') + r'([^\n]+)', text)]


def complete(selection, role, text):
    """A complete diagnostic bank terminates even when feature cases were denied."""
    try:
        values = raw(text, 'COMPLETE')
        return (role == 'client1' and len(values) == 1 and values[0].get('cases') == selected_cases(selection)
                and type(values[0].get('failed')) is int and 0 <= values[0]['failed'] <= len(selected_cases(selection)))
    except (ValueError, TypeError):
        return False


def verifier_sources(project, selection):
    return [Path(__file__).with_name('book_controls_verifier.py'), Path(__file__).parents[1] / 'placement.py',
            Path(__file__).with_name('book_binding_probe.py'), Path(__file__).with_name('book_equipment_profile.py'), Path(project) / 'tests/test_queue_book_controls.py',
            Path(project) / 'tests/test_queue_book_binding_probe.py']


def verify(root, selection, catalog):
    from ..provenance import run_verifier
    return run_verifier(Path(__file__).with_name('book_controls_verifier.py'), __package__, root, selection, catalog)
