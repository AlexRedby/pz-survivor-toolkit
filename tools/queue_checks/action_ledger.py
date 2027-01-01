"""Join source inventory, observed routing and scoped scenario results.

An action can have several competing adapters. A case tests a producer and
state, never every action of that Type. Nothing here grants runtime authority.
"""
from collections import defaultdict
import hashlib
import json
from pathlib import Path

from . import adapters, provenance, report


def _scope(types, contract, capacity, resources, selectors, interrupt, recovery,
           owners, fallback, focused, scenarios, profile=None):
    return dict(types=types.split(), contract=contract, capacity=capacity, dependencies=resources,
                selectors=selectors, interruption_and_cancel=interrupt, recovery=recovery,
                admission=owners[0], outcome=owners[1], cleanup=owners[2], removal_gate=fallback,
                focused_tests=focused.split(), scenarios=scenarios.split(), performance=profile)


# Source review per operation shape, not a blanket rule for the presentation
# family. Keep evidence references explicit even where multiple scopes overlap.
SCOPES = {
    'borrowed-reading': _scope(
        'ISReadABook ISInventoryTransferAction ISWalkToTimedAction', 'bounded retained return', 'external',
        'book identity, pages, approach, source, destination and ancestors',
        'exact container and live location', 'saved page checkpoint, whole or child cancel',
        'verified native reader and untouched transfers',
        ('native transfer and reader', 'physical item and pages', 'ActionQueueSettlement'),
        'Retain native admission for nested, in-flight, shared or uncertain loans.',
        'test_action_queue_active_edit test_action_queue_transfer_outcome',
        'book-controls/source-bound-book-controls queue-transfer-peers/peer-transfers '
        'approach-queue/native-cursor-approach cleanup-cancel/earned-native-cleanup',
        'book-controls'),
    'equipment': _scope(
        'ISEquipWeaponAction ISUnequipAction', 'v1, plain root or verified carried preparation', 'external',
        'exact item, occupied hands, displaced equipment and carried owners',
        'canonical prepared fetch only', 'pending edits, separate native active interruption checks',
        'no inferred equipment reconstruction',
        ('native equipment', 'native equipment events', 'ActionQueueSettlement and provider'),
        'Keep unverified hotbar, activation, drop, proxy and heavy-item effects protected.',
        'test_action_queue_equip test_action_queue_prepared_equip',
        'equipment/equip-hands magazine-unload/native-equip-edit vehicle-part-restoration/equip-repeated-wrench '
        'book-controls/source-bound-book-controls',
        'book-controls'),
    'world-setter': _scope(
        'ISRadioAction', 'v1, adjacent device setter', 'unchanged',
        'world device, state field, position', 'exact device before dispatch',
        'pending move and cancellation', 'untouched supported radio actions',
        ('native radio action', 'native device state', 'native action'),
        'Retain protection for in-flight object replacement and unverified routes.',
        'test_action_queue_device_integration test_action_queue_device_targets',
        'radio-settings/world-radio-settings device-binding/device-binding-controls', 'book-controls'),
    'device-input': _scope(
        'ISDeviceMediaAction ISDeviceBatteryAction', 'v1, reviewed world TV and radio inputs', 'external',
        'device, input item, charge, location and approach', 'exact input, live direct container',
        'pending only', 'reviewed media, no battery history',
        ('native media or battery', 'native device and physical item', 'native action'),
        'Keep vehicle, inventory, loose-floor and unverified media routes protected.',
        'test_action_queue_media test_action_queue_device_admission',
        'tv-controls/tv-eject-controls device-battery-binding/same-square-radio-battery'),
    'consumption': _scope(
        'ISEatFoodAction ISDrinkFluidAction', 'v1, reviewed exact portions', 'external',
        'item, actor, fluid, serving, utensils, replacement and ownership',
        'fixed carried input for recovery', 'active payment remains native',
        'untouched eligible root servings only',
        ('native consumption', 'physical amount on authority', 'native action and owed returns'),
        'Keep changing selectors, replacement effects and already-started servings outside recovery.',
        'test_action_queue_item_edit_adapters test_action_queue_recovery_adapters',
        'food/eat-portions fluid/drink-portions queue-recovery/untouched-consumption'),
    'handcraft': _scope(
        'ISHandcraftAction', 'fixed recovery recipe', 'native',
        'recipe, script, materials, output, crafting UI', 'manual root Sheet for SheetRope',
        'no resume of active craft', 'untouched body with fresh identity checks',
        ('native handcraft', 'native recipe and output', 'native craft and provider'),
        'Require separate proof for replacement, dynamic inputs and loss after enqueue.',
        'test_action_queue_craft test_action_queue_recovery_adapters',
        'queue-recovery/untouched-handcraft queue-recovery/inventory-handcraft '
        'queue-recovery/inventory-handcraft-before-rebind queue-recovery/inventory-handcraft-before-allocation'),
    'magazine': _scope(
        'ISUnloadBulletsFromMagazine', 'v1, pending root magazine', 'external',
        'exact magazine, ammo count, per-round output', 'fixed item',
        'pending edits, paid rounds remain native', 'no replay of paid rounds',
        ('native magazine', 'native bullet events', 'native unload'),
        'Keep active, prepared and alias changes protected until drop and payment are proven.',
        'test_action_queue_magazine', 'magazine-unload/native-magazine-unload magazine-unload/lost-pending-magazine'),
    'wringing': _scope(
        'ISWringClothing', 'v1, canonical carried chain', 'external',
        'clothing identity, location, wetness, borrowed return', 'canonical carried inputs',
        'pending edits, exact active loan only', 'no assumed wetness or capacity credit',
        ('native wring', 'native clothing update', 'ActionQueueRestoration'),
        'Require exact equipment history and physical return for additional storage paths.',
        'test_action_queue_wring', 'wring-clothing/native-wring-clothing'),
    'tire-inflation': _scope(
        'ISInflateTire', 'restoration only', 'native',
        'vehicle, part, pressure, pump and approach', 'exact borrowed pump',
        'move and cancellation protected', 'no inferred resume',
        ('native vehicle action', 'native tire pressure', 'pump restoration'),
        'Qualify missing tires, partial pressure changes and shared tools before edits.',
        'test_action_queue_tire_restoration', 'vehicle-tire-restoration/adjacent-tire-inflate'),
    'pickup-after-rejection': _scope(
        'ISInventoryTransferAction', 'bounded rejection isolation', 'native, no credit',
        'actor, physical item, both containers, dependent suffix and earned returns',
        'exact untouched singleton on a different shelf', 'no editing in-flight transactions',
        'preserve independent work after proven rejection only',
        ('native transfer', 'native transaction and physical disposition', 'ActionQueueSettlement'),
        'Retain the native stop for missing history, uncertain payments and unsupported batches.',
        'test_action_queue_pickup_policy test_action_queue_pickup_failure test_action_queue_pickup_merge',
        'queue-transfer-peers/independent-pickup queue-transfer-peers/peer-transfers', 'queue-transfer-peers'),
    'melting-food': _scope(
        'ISInventoryTransferAction', 'guarded world food', 'native, no future credit',
        'input ID, source, destination, freshness and replacement',
        'no substitution of a new food ID', 'protect transfers sharing the meltable item',
        'no reconstruction of a changed input',
        ('native transfer', 'physical crate and root, native ageing', 'native return'),
        'Retain the guard until hot cookable items and special containers have exact effects.',
        'test_action_queue_item_edit_adapters', 'food-cooling/world-food-replacement'),
    'wash-all': _scope(
        'ISWashClothing WMI_WaitForInvUpdate ISInventoryTransferAction', 'WashFix shared approach', 'native',
        'garment, bandage, soap, live sink, worn bag and replacement output',
        'menu selects inputs, live inventory and water at execution',
        'reset preserves paid work, no inferred continuation', 'no replay of a consumed dirty bandage',
        ('WashFix and native wash', 'authority water, soap and clean item identities', 'native return and WashWaterRule'),
        'Keep changed endpoints and transforming washes outside shared clothing completion.',
        'test_action_queue_hygiene test_action_queue_compat test_wash_water_rule',
        'washing/all-clothing washing/all-bandages washing/all-bandage-competition'),
    'neat-crafting': _scope(
        'ISHandcraftAction ISInventoryTransferAction NC_InputTransferWait NC_ReturnPlacedItemAction',
        'Neat source-bound preparation and return', 'native, no output credit',
        'iteration, exact inputs, Keep selections, craft panel, placed items and borrowing',
        'per-iteration native input choice', 'reviewed pending edits and later iterations',
        'no reconstruction of panel callbacks',
        ('Neat panel', 'native handcraft and final inventory', 'Neat PutBack and ActionQueueNeatCraft'),
        'Protect changed panel bindings, unresolved selections and paid iterations.',
        'test_action_queue_current_craft_providers test_action_queue_neat_pending_panel',
        'craft-ui/neat-batch-returns craft-ui/neat-stock-batch-control craft-ui/neat-waiting-batch-move '
        'craft-ui/neat-waiting-cancel craft-ui/neat-all-later-cancel'),
    'evolved-cooking': _scope(
        'ISAddItemInRecipe PJCK_SequenceWaitAction', 'Project Cook selected chain', 'native',
        'base food, ingredient, consumed spices and return', 'late recipe and exact input selection',
        'protect already-applied ingredients and owed cleanup', 'no replay of applied ingredients',
        ('Project Cook', 'native food and inventory', 'provider and ActionQueueCompat'),
        'Require independent ingredient and cleanup effects before granting additional cancellations.',
        'test_action_queue_current_craft_providers test_action_queue_compat',
        'craft-ui/project-cook-evolved-return craft-ui/project-cook-strict-ingredient craft-ui/project-cook-strict-cancel'),
    'repair-installed': _scope(
        'ISFixVehiclePartAction', 'legacy craft', 'unmodelled outputs',
        'vehicle, part slot, installed reference and main/global fixer types',
        'native choice by type after preparation', 'stale reference prevents reordering, untouched cancel remains',
        'no repair replay',
        ('native repair', 'native part condition and material consumption', 'native preparation and provider'),
        'Require exact preparation, root doses and authoritative part identity before replacing the legacy checks.',
        'test_action_queue_vehicle_repair test_action_queue_repair',
        'vehicle-part-restoration/repair-installed-identity-cleanui vehicle-part-restoration/repair-installed-identity-stock'),
    'carried-repair': _scope(
        'ISFixAction', 'bounded pending carried repair', 'native',
        'broken item, selected donor, preparation and usable remainder',
        'single source-bound donor', 'pending only', 'no replay',
        ('native repair', 'native fixing result and input remainder', 'native provider'),
        'Require separate depletion and replacement contracts for other recipes.',
        'test_action_queue_inventory_repair_pending test_action_queue_repair', ''),
    'patient-bandage': _scope(
        'ISApplyBandage HealthPanelAction', 'reviewed health panel and inventory producers', 'native',
        'patient, body part, dressing, clothing and preparation', 'selected dressing and patient',
        'wound and clothing effects remain authoritative', 'no repeated treatment',
        ('native treatment', 'native wound and supply effects', 'ActionQueueHealth and provider'),
        'Bind world supplies and remaining producers before relaxing treatment order.',
        'test_action_queue_health', 'health/bandage-health-panel health/bandage-inventory'),
    'fitness': _scope(
        'ISFitnessAction ISWaitWhileGettingUp ISWearClothing ISDropWorldItemAction', 'fitness UI', 'native',
        'exercise, space, hands, props and displaced gear', 'live exercise and equipment',
        'respect native exercise stop and owed cleanup', 'no assumed progress replay',
        ('native exercise', 'native exercise effects', 'ActionQueueFitness'),
        'Keep unrelated clothing and drop producers outside the fitness binding.',
        'test_action_queue_fitness', 'fitness/fitness-ui'),
    'grooming': _scope(
        'ISTrimBeard ISCutHair', 'reviewed grooming producers', 'bounded by supply effects',
        'appearance, hands, tool, supplies and return', 'fixed tools or reviewed plain drainable',
        'protected started bodies and cleanup', 'untouched singleton beard trim only',
        ('native grooming', 'native appearance and costs', 'ActionQueueRestoration'),
        'Require separate replacement, equipment-history and active checkpoint proofs.',
        'test_action_queue_grooming test_action_queue_grooming_recovery test_action_queue_razor_restoration',
        'grooming-cancel/native-haircut grooming-recovery/singleton-beard-remainder razor-restoration/borrowed-razor'),
    'primitive-bow-iron-nock': _scope(
        'WPANC_NockArrowAction', 'observed native inventory nock and pre-debit forceStop', 'unmeasured',
        'exact primitive bow, worn bag and quiver, selected iron arrow, root spare and explicit off-hand choice',
        'material bound by the WPANC inventory callback',
        'started native forceStop before arrow debit, with same-queue reset and Host Started revocation',
        'fresh drink after settlement, no replay verified',
        ('WPANC native producer. Toolkit action adapter registration is unverified.',
         'WPANC bow and quiver effects, independent final Host snapshot',
         'native unload after explicit off-hand choice'),
        'Keep edits protected. Shared hand-event tracking is partial and certifies neither item. '
        'Require separate evidence for full callback effects and adapter registration.',
        'test_action_queue_hand_events test_action_queue_hand_effects test_action_queue_hand_effect_facts',
        'mod-tool-restoration/iron-arrow-nock'),
    'makeup': _scope(
        'ISApplyMakeUp', 'bounded makeup producer', 'no transient output credit',
        'kit, appearance packet, equipment, movement', 'reviewed kit and reachability',
        'pending cancellation, native finish after allocation', 'no active reconstruction',
        ('native makeup', 'native appearance and inventory', 'ActionQueueMakeup and provider'),
        'Require exact visual initialization, callback effects and supply debit before extending moves.',
        'test_action_queue_makeup test_action_queue_makeup_sync', 'makeup/native-makeup-ui'),
    'animal-petting': _scope(
        'ISPetAnimal', 'native pet lifecycle', 'not applicable to petting',
        'animal identity, actor, approach and movement writers', 'live animal',
        'native stop and terminal outcome', 'no inference from client flags',
        ('native animal action', 'native animal state', 'ActionQueueAnimalStops'),
        'Do not transfer petting evidence to milking, feeding, vehicle or shearing paths.',
        'test_action_queue_animals test_action_queue_animal_stops', 'animal-terminal/native-pet'),
    'shearing-overlap': _scope(
        'ISShearAnimal ISFeedAnimalFromHand', 'Host shearing and interrupted feeding approach', 'no food consumed',
        'sheep, two actors, shears and food', 'live sheep and original inputs',
        'native walk interruption and shear stop', 'no inferred permission to release movement',
        ('native animal actions', 'server hold and release, local flags', 'native movement writers'),
        'Qualify active feeding and completion separately before changing cleanup.',
        'test_action_queue_animal_care_restoration test_action_queue_animal_stops',
        'mod-tool-restoration/animal-care-peers'),
    'milking-overlap': _scope(
        'ISMilkAnimal', 'observed Host overlap only', 'native vessel and cow quantities',
        'same cow, two actors, original guest vessel and concurrent movement writers', 'original live animals and tools',
        'native stop or completion only', 'no automatic release or replay',
        ('native animal actions', 'server dose and matching milk debit', 'native movement writers'),
        'Prove ownership of the final movement hold before changing cleanup or edit permissions.',
        'test_action_queue_animal_fixture test_action_queue_animal_stops',
        'mod-tool-restoration/milking-full mod-tool-restoration/milking-stop mod-tool-restoration/milking-late'),
    'feeding-during-milking': _scope(
        'ISFeedAnimalFromHand ISMilkAnimal', 'Host feeding during an active guest milking action',
        'native food consumption and vessel gain', 'same cow, two actors, food and original guest vessel',
        'original live cow and inputs', 'native feed completion and milk stop', 'no automatic release or replay',
        ('native animal actions', 'server food and hunger changes, milk dose and debit', 'native movement writers'),
        'Check interrupted feeding and ownership of the final hold separately before changing cleanup.',
        'test_action_queue_animal_care_restoration test_action_queue_animal_fixture test_action_queue_animal_stops',
        'mod-tool-restoration/milking-feed'),
    'cart-transfer': _scope(
        'ISCartTransferAction', 'SaucedCarts family proof', 'special container',
        'cart, holder, exact source and destination, item batch and active provider',
        'only reviewed hooked endpoints', 'active network edits protected', 'no inferred partial-batch recovery',
        ('native cart provider', 'provider and inventory receipts', 'ActionQueueCarts'),
        'Require correlated late, duplicate and partial results, and physical cart identity across resets.',
        'test_action_queue_carts test_action_queue_cart_transfer_binding', ''),
    'integral-firearm': _scope(
        'ISUnloadBulletsFromFirearm', 'legacy bulk with guarded pending equip', 'no future ammunition or space',
        'gun, hands, reload gear, preparation and per-round output', 'pending exact gun',
        'native finish-step, active counts not projected', 'no replay after partial unload',
        ('native firearm', 'native paid bullet events', 'ActionQueueFirearmChain and provider'),
        'Prove intermediate hand and weight peaks, replicated identity and cleanup before expanding edits.',
        'test_action_queue_firearms test_bulk_firearms', ''),
}


def _same(left, right):
    # Outcomes use exact booleans. Python dictionary equality accepts 1 == True.
    return json.dumps(left, sort_keys=True) == json.dumps(right, sort_keys=True)


def read_run(path, catalog):
    """Keep distinct packs separate, even when the visible Mod IDs match."""
    path = Path(path).resolve()
    value = provenance.read_json(path)
    if path.name != 'report.json' or value.get('run') != str(path.parent):
        raise ValueError('Use original run directories and report.json files')
    selection = value['selection']
    sealed = provenance.read_json(path.parent / 'snapshot-hashes.json')
    if (any(provenance.digest(path.parent / f) != sealed[f] for f in ('selection.json', 'settings-fingerprint.json'))
            or not _same(selection, provenance.read_json(path.parent / 'selection.json'))
            or not _same(value['execution'], provenance.read_json(path.parent / 'execution.json'))
            or provenance.observation_issues(path.parent)):
        raise ValueError('Run selection or sealed observations differ in ' + path.parent.name)
    config = provenance.read_json(path.parent / 'settings-fingerprint.json')
    inputs = config['inputs']
    normalized = json.dumps(inputs, sort_keys=True).replace(str(path.parent), '<run>')
    if (hashlib.sha256(normalized.encode()).hexdigest() != config['sha256']
            or config['sha256'] != value['settings_fingerprint']):
        raise ValueError('Settings fingerprint mismatch in ' + path.parent.name)
    # report.json is a derived file outside the execution seal. A changed
    # outcome or registry must not award evidence for a genuine capture.
    if _clean(value):
        functional, coverage = report.functional(path.parent, selection, catalog)
        if (functional['status'] != 'passed' or not _same(coverage, value['coverage'])
                or not _same((functional.get('evidence') or {}).get('queue_registry'),
                             (value['functional'].get('evidence') or {}).get('queue_registry'))):
            raise ValueError('Reported outcomes differ from sealed observations in ' + path.parent.name)
        audits = report.audit_logs(path.parent, adapters.roles(selection),
                                   hosted=selection['options'].get('mp_host') is True)
        if any(not a['available'] or a['issues'] or a['microphone'] for a in audits.values()):
            raise ValueError('Reported clean runtime differs from sealed logs in ' + path.parent.name)
    pack = [selection['mods'], inputs['mods'], inputs['game_inputs']['trees']]
    return hashlib.sha256(json.dumps(pack, sort_keys=True).encode()).hexdigest(), value


def _clean(run):
    return (run.get('status') == 'passed' and run['functional']['status'] == 'passed'
            and run['provenance']['verified'] is True and run['runtime']['status'] == 'clean'
            and run.get('execution_issues') == []
            and (run['selection']['kind'] == 'sp' or run['selection']['options'].get('mp_host') is True)
            and not report.execution_issues(run['run'], run['selection'], run['execution']))


def _observed(runs):
    bindings = {}
    for run in runs:
        selection = run['selection']
        if (selection['suite'] != 'startup' or selection['mode'] != 'toolkit'
                or selection['options'].get('queue_registry') is not True or not _clean(run)):
            continue
        kind = selection['kind']
        adapters_by_id = run['functional']['evidence']['queue_registry']
        if not adapters_by_id or bindings.setdefault(kind, adapters_by_id) != adapters_by_id:
            raise ValueError('Empty or conflicting runtime registry for ' + kind)
    return bindings


def _evidence(catalog, runs):
    # Keep ignored and negative outcomes. A matching declaration, a diagnostic
    # capture or a passing queue-off control cannot replace another mode.
    by_action = {}
    checked = [dict(r, status='needs-review') if r['status'] == 'passed' and not _clean(r) else r for r in runs]
    for row in report.matrix(catalog, checked)['scenarios']:
        if not row['action']:
            continue
        name = row['suite'] + '/' + row['action']
        item = by_action.setdefault(name, dict(scope=row['scope'], option_flags=row.get('option_flags', {}), scenarios={}))
        if 'option_values' in row:
            item['option_values'] = row['option_values']
        scenario = item['scenarios'].setdefault(row['scenario'], {})
        scenario[row['kind'] + '/' + row['mode']] = row['status']
    return by_action


def group(catalog, runs, source_types, presentations, declared):
    bindings = _observed(runs)
    scenarios = _evidence(catalog, runs)
    routed = defaultdict(lambda: defaultdict(list))
    for mode, entries in bindings.items():
        for key, entry in sorted(entries.items()):
            for kind in entry['types']:
                routed[kind][mode].append(key)
    scopes = defaultdict(list)
    for name, spec in SCOPES.items():
        for kind in spec['types']:
            scopes[kind].append(name)
    actions = {}
    for kind in sorted(source_types | set(presentations) | declared | set(routed) | set(scopes)):
        actions[kind] = dict(source=kind in source_types, presentation=presentations.get(kind),
                             declaration_hint=kind in declared, scopes=scopes.get(kind, []),
                             registrations={mode: routed[kind].get(mode, []) if mode in bindings else None
                                            for mode in ('sp', 'mp')},
                             review='scoped' if kind in scopes else 'review-required')
    return dict(actions=actions, adapters=bindings, scenario_evidence=scenarios,
                runs=[dict(suite=r['selection']['suite'], kind=r['selection']['kind'], mode=r['selection']['mode'],
                           cases=r['selection']['cases'], status=r['status'], clean=_clean(r),
                           settings=r['settings_fingerprint']) for r in runs])


def build(project, audit, presentations, declared, paths):
    catalog = report.read_json(project / 'tests/native_queue/catalog.json')
    catalog['suites'].update(adapters.definitions())
    by_pack = defaultdict(list)
    for path in dict.fromkeys(Path(p).resolve() for p in paths):
        fingerprint, value = read_run(path, catalog)
        by_pack[fingerprint].append(value)
    kinds = {row['type'] for row in audit['actions']}
    if not by_pack:
        by_pack['no-run'] = []
    return dict(schema=1, scopes=SCOPES,
                groups={key: group(catalog, runs, kinds, presentations, declared) for key, runs in by_pack.items()},
                limits=['Source and presentation describe the checkout. Each run group has its own game and mod content.',
                        'Registration is an observed route, not a match. Null means no registry observation.',
                        'Named tests and performance profiles are references. Scenario results apply only to their scope.'])
