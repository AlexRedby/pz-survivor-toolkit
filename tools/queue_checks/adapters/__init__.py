"""Suite-specific setup and evidence checks around the shared native lifecycle."""
from collections import Counter
from importlib import import_module

MODULES = {'loot-demand-drive': 'loot_demand_drive', 'loot-demand': 'loot_demand', 'loot-resolved': 'loot_resolved', 'lot-streaming': 'lot_streaming', 'world-render': 'world_render', 'optimizer-benchmark': 'optimizer_benchmark', 'optimizer-trial': 'optimizer_trial', 'driving-benchmark': 'driving_benchmark', 'magazine-unload': 'magazine_unload', 'wring-clothing': 'wring_clothing', 'device-battery-binding': 'device_battery_binding', 'device-binding': 'device_binding', 'device-target-loss': 'device_target_loss', 'queue-transfer-peers': 'queue_transfer_peers', 'base-walking-profile': 'base_walking_profile', 'makeup': 'makeup', 'vehicle-inventory': 'vehicle_inventory', 'vehicle-diagnostics': 'vehicle_diagnostics', 'vehicle-pose': 'vehicle_pose', 'vehicle-lights': 'vehicle_lights', 'vehicle-doors': 'vehicle_doors', 'fitness': 'fitness', 'vehicle-wishlist': 'vehicle_wishlist', 'pinned-items': 'pinned_items', 'startup': 'startup', 'basement-hall': 'basement_hall', 'fire': 'fire', 'engine': 'engine', 'engine-peers': 'engine', 'craft': 'craft', 'equipment': 'equipment', 'animal-fixes': 'animal_fixes', 'crafting-plans': 'craft_wishlist', 'shared-wishlist': 'craft_wishlist',
           'craft-ui': 'craft_ui', 'washing': 'washing', 'fluid': 'fluid', 'food': 'food', 'inventory-grab': 'inventory_grab', 'inventory-transfer': 'inventory_transfer', 'forge': 'forge',
           'container-configuration': 'container_configuration', 'warehouse-manifest': 'warehouse_manifest', 'warehouse-workload': 'warehouse_workload', 'warehouse-walking': 'warehouse_walking',
           'item-retention': 'item_retention', 'torch-refill': 'torch_refill', 'plastic-battery': 'plastic_battery', 'food-cooling': 'food_cooling', 'custom-tags': 'custom_tags',
           'classification-baseline': 'classification_baseline', 'vro-settings': 'vro_settings', 'vro-gameplay': 'vro_gameplay',
           'item-catalog': 'item_catalog',
           'smart-deposit': 'auxiliary',
           'storage-profile': 'auxiliary',
           'inventory-tooltips': 'auxiliary',
           'video-recording': 'auxiliary', 'item-tags': 'auxiliary', 'inventory-presentation': 'auxiliary', 'quartermaster-presets': 'quartermaster', 'quartermaster-transfers': 'quartermaster', 'quartermaster-distribution': 'quartermaster_distribution', 'quartermaster-crafting': 'quartermaster_crafting', 'animal-trailer': 'auxiliary',
           'wooden_cart_motion': 'carts', 'wooden_cart_multiplayer': 'carts',
           'animal-terminal': 'animal_terminal', 'grooming-cancel': 'grooming_cancel', 'grooming-recovery': 'grooming_recovery', 'cleanup-cancel': 'cleanup_cancel', 'book-controls': 'book_controls', 'approach-queue': 'approach_queue', 'queue-recovery': 'queue_recovery', 'tv-controls': 'tv_controls', 'shelf-book-tv': 'shelf_book_tv', 'bulk-reading': 'bulk_reading', 'radio-settings': 'radio_settings'}


MODULES['fridge-sweep'] = 'fridge_sweep'
MODULES['loot-demand-peers'] = 'loot_demand_peers'
MODULES['fire-peers'] = 'fire_peers'
MODULES['clothing-transform'] = 'clothing_transform'
MODULES['claimed-return'] = 'claimed_return'
MODULES['razor-restoration'] = 'razor_restoration'
MODULES['grooming-headwear'] = 'grooming_headwear'
MODULES['wreck-restoration'] = 'wreck_restoration'
MODULES['consumable-restoration'] = 'consumable_restoration'
MODULES['recipe-output-restoration'] = 'recipe_output_restoration'
MODULES['world-scrap'] = 'world_scrap'
MODULES['vro-engine-rebuild'] = 'vro_engine_rebuild'
MODULES['mod-tool-restoration'] = 'mod_tool_restoration'
MODULES['bush-restoration'] = 'bush_restoration'
MODULES['vehicle-fuel-restoration'] = 'vehicle_fuel_restoration'
MODULES['vehicle-tire-restoration'] = 'vehicle_tire_restoration'
MODULES['vehicle-part-restoration'] = 'vehicle_part_restoration'
MODULES['floor-book'] = 'floor_book'
MODULES['generator-drop'] = 'generator_drop'
MODULES['generator-recovery'] = 'generator_recovery'
MODULES['extra-info-join'] = 'extra_info_join'
MODULES['standardized-experience'] = 'standardized_experience'


def get(suite):
    if suite == 'health' or suite not in MODULES:
        return None
    return import_module('.' + MODULES[suite], __name__)


def validate_selection(selection):
    """Check declared contracts without reading native inputs or future seeds."""
    adapter = get(selection['suite'])
    if adapter is None:
        return
    resources = getattr(adapter, 'validate_resources', None)
    if resources:
        resources(selection)
    getattr(adapter, 'validate_selection', adapter.validate)(selection)


def preflight(selection):
    """Resolve and record build inputs without creating profiles or compiling fixtures."""
    adapter = get(selection['suite'])
    check = getattr(adapter, 'preflight', None)
    resolved = check(selection) if check else {}
    if resolved:
        selection.setdefault('options', {}).update(resolved)
    return resolved


def definitions(suites=None):
    """Load declarations for requested suites, or the complete catalog by default."""
    selected = MODULES if suites is None else {suite: MODULES[suite] for suite in suites if suite in MODULES}
    result = {}
    for name in dict.fromkeys(selected.values()):
        result.update(import_module('.' + name, __name__).definitions())
    return result if suites is None else {suite: result[suite] for suite in selected}


def roles(selection, server=True):
    clients = ['client' + str(i + 1) for i in range(selection.get('clients', 2 if selection['kind'] == 'mp' else 1))]
    return (['server'] if server and selection['kind'] == 'mp' else []) + clients


def functional(root, selection, catalog):
    try:
        value = get(selection['suite']).verify(root, selection, catalog)
    except Exception as error:  # A verifier failure must not hide the full native log audit.
        value = {'issues': ['Suite verifier ' + type(error).__name__ + ': ' + str(error)], 'outcomes': [
            {'actor': role, 'case': case, 'status': 'failed', 'reason': str(error)}
            for role in roles(selection, False) for case in selection['cases']]}
    issues, outcomes = list(value['issues']), value['outcomes']
    expected = [(role, case) for role in roles(selection, False) for case in selection['cases']]
    if [(row.get('actor'), row.get('case')) for row in outcomes] != expected:
        issues.append('Adapter outcomes missing, duplicated or out of order')
    specs = {case['id']: case for case in catalog['suites'][selection['suite']]['cases']}
    coverage, clients = [], {}
    for role in roles(selection, False):
        counts = Counter()
        for row in outcomes:
            if row.get('actor') != role:
                continue
            identifier, status = row.get('case'), row.get('status')
            if identifier not in specs or status not in ('passed', 'failed', 'skipped', 'captured'):
                issues.append(role + ': unknown case/status'); continue
            spec = specs[identifier]
            if selection['kind'] not in spec['kinds'] or selection['mode'] not in spec.get('modes', ['toolkit', 'native']):
                issues.append(role + ': unsupported kind/mode')
            if status == 'skipped' and not row.get('reason'):
                issues.append(role + ': skip without reason')
            if status == 'captured' and spec['capability'] != 'capture':
                issues.append(role + ': capture cannot replace a functional pass')
            counts[status] += 1
            coverage.append(dict(row, suite=selection['suite'], kind=selection['kind'], mode=selection['mode'],
                                 producer=spec['producer'], capability=spec['capability']))
        if counts['failed']:
            issues.append(role + ': failed scenarios')
        clients[role] = dict(counts)
        path = root / (role + '-launch.log')
        text = path.read_text(errors='replace') if path.is_file() else ''
        for marker in ('VOICE_DISABLED', 'DISPLAY_READY', 'PREFLIGHT_COMPLETE',
                       'NATIVE_CONNECTED' if selection['kind'] == 'mp' else 'TRUE_SP'):
            if '[QUEUE_TEST] ' + marker not in text:
                issues.append(role + ': missing readiness marker ' + marker)
    status = 'failed' if issues else 'captured' if any(row['status'] == 'captured' for row in coverage) else 'passed'
    return {'status': status, 'issues': issues, 'clients': clients, 'evidence': value.get('evidence')}, coverage
