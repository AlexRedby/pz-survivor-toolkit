"""Stock vehicle part effects and exact waiting repair identity."""
from pathlib import Path
import shutil
from .. import placement, receipts
from .razor_restoration import MODS, audit_bridge

SUITE = 'vehicle-part-restoration'
PREFIX = '[VEHICLE_PART_RESTORATION] '
REPAIR_IDENTITY = 'repair-installed-identity'
REPEATED_EQUIP = 'equip-repeated-wrench'
RESTORATION_CASES = ['uninstall-bag', 'install-bag', 'uninstall-ground', 'uninstall-nearby', 'install-failed-host']
ISOLATED_CASES = [REPAIR_IDENTITY, REPEATED_EQUIP]
CASES = [*RESTORATION_CASES, *ISOLATED_CASES]
REPAIR_SOURCE = 'vehicle_repair_source'
REPAIR_EXCLUSIONS = {'VehicleRepairOverhaul', 'VehicleSalvageOverhaulB42'}
# VRO hides Fix Hood Welding unconditionally. Keep the two original repair
# producers in separate stands and keep the ordinary restoration pack intact.
REPAIR_MODS = {
    'cleanui': [identifier for identifier in MODS if identifier not in REPAIR_EXCLUSIONS],
    'stock': [identifier for identifier in MODS if identifier not in REPAIR_EXCLUSIONS | {'CleanUI'}],
}


def _repair_scenario(source):
    profile = {REPAIR_SOURCE: source}
    return dict(mods=list(REPAIR_MODS[source]), option_values=profile,
        scope=(f'{source} hood welding callback with the overhaul menus disabled. Move the waiting repair across '
               'an unrelated reader and back. Reject a conflicting donor and a stale move after a real hood swap. '
               'Remove the unpaid repair before execution and finish the separate approach and reader. '
               'The native control removes the probes directly. No grouped repair or paid welding claim.'),
        checks={
            'move-independent': {REPAIR_IDENTITY: dict(fittedMoveReversed=True, readerCompleted=True)},
            'move-dependent': {REPAIR_IDENTITY: dict(donorMoveDenied=True, staleMoveDenied=True)},
            'replaced-target': {REPAIR_IDENTITY: dict(replacementUntouched=True, unpaidRepairRemoved=True,
                                                      staleMoveDenied=True, approachCompleted=True)},
            'server-authority': {REPAIR_IDENTITY: dict(authoritySwapVerified=True, inputsPreserved=True)},
        }, toolkit_only=['replaced-target'])


def definitions():
    repeated = dict(mods=list(MODS), checks={
        'repeat-same': {REPEATED_EQUIP: dict(effectsVerified=True, exactPrimary=True, repeatDeclined=True)},
        'success-queued': {REPEATED_EQUIP: dict(effectsVerified=True, tailDelivered=True)},
        'server-authority': {REPEATED_EQUIP: dict(firstReceipt='completed', repeatReceipt='rejected', authorityMatched=True)},
    }, scope='The stock menu requests the same wrench twice between independent transfers. '
             'The second request returns false in single player or receives a distinct Host rejection. '
             'Both transfers complete with the exact wrench still held.')
    scenarios = {REPEATED_EQUIP: repeated}
    scenarios.update({REPAIR_IDENTITY + '-' + source: _repair_scenario(source) for source in REPAIR_MODS})
    return {SUITE: dict(status='ready', clients=1, default_mods=list(MODS),
                        scenario_actions=scenarios, cases=[
        dict(id=case, kinds=['mp'] if case == 'install-failed-host' else ['sp', 'mp'], modes=['toolkit'], languages=['EN'], producer='fixture', capability='effect')
        for case in RESTORATION_CASES] + [
        dict(id=case, kinds=['sp', 'mp'], modes=['native', 'toolkit'], languages=['EN'], producer='fixture',
             capability='effect')
        for case in ISOLATED_CASES
    ])}


def validate(selection):
    cases = selection.get('cases')
    identity = cases == [REPAIR_IDENTITY]
    isolated = identity or cases == [REPEATED_EQUIP]
    options = selection.get('options', {})
    repair_source = options.get(REPAIR_SOURCE)
    if identity:
        if (not isinstance(repair_source, str) or repair_source not in REPAIR_MODS
                or selection.get('mods') != REPAIR_MODS[repair_source]):
            raise ValueError('Repair identity requires the exact stock or cleanui vehicle_repair_source pack')
    elif REPAIR_SOURCE in options or selection.get('mods') != MODS:
        raise ValueError('Vehicle part restoration requires the selected pack without P4')
    if (not isinstance(cases, list) or not cases or any(case not in CASES for case in cases)
            or len(cases) != len(set(cases))
            or ('uninstall-bag' in cases and 'install-bag' in cases and cases[:2] != ['uninstall-bag', 'install-bag'])
            or any(case in ISOLATED_CASES for case in cases) and not isolated
            or selection.get('kind') not in ('sp', 'mp')
            or selection.get('mode') not in (('native', 'toolkit') if isolated else ('toolkit',))
            or 'install-failed-host' in cases and selection.get('kind') != 'mp'
            or selection.get('clients') != 1 or selection.get('languages') != ['EN']
            or options.get('world_template') or selection['kind'] == 'mp' and options.get('mp_host') is not True):
        raise ValueError('Vehicle part restoration requires ordered fresh SP/menu Host cases')


def locked_mods(selection):
    """The isolated producers still require the complete selected source lock."""
    validate(selection)
    return MODS


def verifier_pair(selection):
    if selection['cases'] == [REPAIR_IDENTITY]:
        return 'vehicle_repair_identity_verifier.py', 'test_queue_vehicle_repair_identity.py'
    if selection['cases'] == [REPEATED_EQUIP]:
        return 'vehicle_equip_repeat_verifier.py', 'test_queue_vehicle_equip_repeat.py'
    return 'vehicle_part_restoration_verifier.py', 'test_queue_vehicle_part_restoration.py'


def verifier_sources(project, selection):
    verifier, test = verifier_pair(selection)
    return [Path(project) / 'tests' / test, Path(__file__).with_name(verifier), Path(placement.__file__), Path(receipts.__file__)]


def sources(project, selection):
    root = Path(project) / 'tests/native_queue'
    return [*sorted((root / SUITE).rglob('*.lua')), *sorted((root / 'startup').rglob('*.lua')),
            root / 'support/QueueVehicleServiceLayout.lua', root / 'support/QueueEnergyPlacement.lua', root / 'support/QueuePreflight.lua',
            root / 'health/shared/QueueHealthEvents.lua', Path(__file__), *verifier_sources(project, selection)]


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    audit_bridge(locations)
    root = Path(project) / 'tests/native_queue'
    for role in runtime['roles'].values():
        lua = Path(role['cache']) / 'mods/ActionQueueTest/42/media/lua'
        shutil.copy2(root / 'support/QueueVehicleServiceLayout.lua', lua / 'shared')
        for relative in ('startup/client/ZZStartup.lua', 'startup/server/ZZStartupServer.lua', 'health/shared/QueueHealthEvents.lua'):
            source = root / relative
            shutil.copy2(source, lua / source.parent.name / source.name)
    runtime.setdefault('fixture', {}).update(server_ready='[STARTUP_TEST] SERVER_READY',
        failure_markers=['[QUEUE_TEST] FAIL vehicle-part-restoration'], sandbox={'Zombies': 6, 'MinutesPerPage': 2.0})


def complete(selection, role, text):
    try:
        return role == 'client1' and receipts.records(text, PREFIX, 'COMPLETE') == [dict(cases=selection['cases'])]
    except (ValueError, TypeError):
        return False


def verify(root, selection, catalog):
    from ..provenance import run_verifier
    verifier, _ = verifier_pair(selection)
    return run_verifier(Path(__file__).with_name(verifier), __package__, root, selection, catalog)
