"""Build against local PZ, ZombieBuddy and Kotlin compiler inputs; no downloads."""
import argparse, hashlib, json, math, os, re, shutil, subprocess, sys, tempfile
from pathlib import Path
from zipfile import ZipFile, BadZipFile

ROOT = Path(__file__).resolve().parent
KOTLIN_VERSION = '2.4.21'
JVM_TARGET = '25'
KOTLIN_MODULE = 'pz_toolkit_java_patches'
KOTLIN_RUNTIME_PACKAGE = 'net/alexredby/pztoolkitruntime/kotlin'
# Match pinned bin/kotlinc on JDK 24+: Jansi needs native access and fast
# JAR-buffer cleanup uses Unsafe. Its known JVM notice is suppressed only in
# this compiler process; source diagnostics and all runtime JVMs stay unchanged.
KOTLIN_COMPILER_JAVA_OPTIONS = ('--enable-native-access=ALL-UNNAMED', '--sun-misc-unsafe-memory-access=allow')
SOURCE_MANIFEST = 'META-INF/pztoolkit-build-inputs.json'
POSE_RESOURCES = Path('resources/net/alexredby/pztoolkitjavapatches/vehicle-door-pull')


def source_fingerprints(root):
    """Portable fingerprints for the ordinary runtime and its build tools, without local paths."""
    sources = list((root / 'src/net/alexredby/pztoolkitjavapatches').rglob('*'))
    sources = [path for path in sources if path.suffix in ('.java', '.kt') and path.is_file()]
    sources += [path for path in (root / POSE_RESOURCES).glob('*.dpr.gz') if path.is_file()]
    sources += [path for path in (root / 'build.py', root / 'tools/RelocateKotlin.java') if path.is_file()]
    return {path.relative_to(root).as_posix(): hashlib.sha256(path.read_bytes()).hexdigest()
            for path in sorted(sources)}


def write_source_manifest(root, classes, fingerprints=None):
    target = classes / SOURCE_MANIFEST
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(json.dumps({'format': 1, 'sources': source_fingerprints(root) if fingerprints is None else fingerprints},
                                 sort_keys=True, separators=(',', ':')) + '\n', encoding='utf-8')


def require_current_patch_jar(jar, root):
    """Authoring tools must execute the complete current mixed artifact, not partial Java overlays."""
    try:
        with ZipFile(jar) as archive:
            manifest = json.loads(archive.read(SOURCE_MANIFEST))
    except (OSError, BadZipFile, KeyError, ValueError) as error:
        raise ValueError(f'Cannot verify current patch JAR {jar}: {error}. Rebuild JavaPatches/build.py first.') from error
    if not isinstance(manifest, dict) or manifest.get('format') != 1 or manifest.get('sources') != source_fingerprints(root):
        raise ValueError(f'Patch JAR {jar} does not match the current runtime sources/build tools. Rebuild JavaPatches/build.py first.')


def kotlin_toolchain(home, parser):
    """Resolve a matching local compiler/runtime before touching build output."""
    if home is None:
        configured = os.environ.get('KOTLIN_HOME')
        compiler = shutil.which('kotlinc') if not configured else None
        home = Path(configured) if configured else Path(compiler).resolve().parents[1] if compiler else None
    if home is None:
        parser.error(f'Kotlin {KOTLIN_VERSION} compiler distribution is required; pass --kotlin-home or set KOTLIN_HOME.')
    home = home.resolve()
    for name in ('kotlin-compiler.jar', 'kotlin-stdlib.jar'):
        jar = home / 'lib' / name
        try:
            with ZipFile(jar) as archive:
                manifest = archive.read('META-INF/MANIFEST.MF').decode('utf-8')
            version = re.search(r'^Implementation-Version: (\d+\.\d+\.\d+)(?:[-\r\n]|$)', manifest, re.MULTILINE)
            if version is None or version.group(1) != KOTLIN_VERSION:
                raise ValueError(f'{name} must be version {KOTLIN_VERSION}')
        except (OSError, BadZipFile, KeyError, UnicodeError, ValueError) as error:
            parser.error(f'Invalid Kotlin {KOTLIN_VERSION} distribution at "{home}": {error}. Select it with --kotlin-home or KOTLIN_HOME.')
    for name in ('LICENSE.txt', 'NOTICE.txt', 'COPYRIGHT.txt'):
        if not (home / 'license' / name).is_file():
            parser.error(f'Kotlin distribution is missing license/{name}: {home}')
    return home


def stage_kotlin_runtime(home, destination):
    """Bundle stdlib in the ordinary mod only; no compiler or early-font dependency."""
    with ZipFile(home / 'lib/kotlin-stdlib.jar') as archive:
        for entry in archive.infolist():
            # The only multi-release entry is the Java 9 module descriptor, irrelevant on the classpath.
            if entry.is_dir() or not (entry.filename.startswith('kotlin/')
                                     or re.fullmatch(r'META-INF/[^/]+\.kotlin_module', entry.filename)):
                continue
            relative = Path(entry.filename)
            if '..' in relative.parts or relative.is_absolute():
                raise ValueError(f'Invalid Kotlin runtime entry: {entry.filename}')
            target = destination / (KOTLIN_RUNTIME_PACKAGE + entry.filename[len('kotlin'):]
                                    if entry.filename.startswith('kotlin/') else relative)
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(archive.read(entry))
    for name in ('LICENSE.txt', 'NOTICE.txt', 'COPYRIGHT.txt'):
        target = destination / 'META-INF/licenses/kotlin' / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(home / 'license' / name, target)


def _run_compiler(command):
    return subprocess.run(command, check=True)


def compile_kotlin(jdk, home, classpath, destination, sources, *,
                   module_name=KOTLIN_MODULE, options=(), run=None):
    """Share compiler policy while callers retain classpaths, source order and execution policy."""
    command = [str(Path(jdk) / 'bin/java'), *KOTLIN_COMPILER_JAVA_OPTIONS,
               '-jar', str(Path(home) / 'lib/kotlin-compiler.jar'),
               '-kotlin-home', str(home), '-jvm-target', JVM_TARGET, '-module-name', module_name,
               '-no-stdlib', '-no-reflect', *options, '-classpath', classpath,
               '-d', str(destination), *map(str, sources)]
    return (run or _run_compiler)(command)


def build_kotlin_relocator(jdk, home, destination, *, run=None):
    """Compile the build-only tool once and return its invocation prefix for explicit scopes."""
    compiler = str(Path(home) / 'lib/kotlin-compiler.jar')
    (run or _run_compiler)([str(Path(jdk) / 'bin/javac'), '--release', JVM_TARGET,
                           '-cp', compiler, '-d', str(destination), str(ROOT / 'tools/RelocateKotlin.java')])
    return [str(Path(jdk) / 'bin/java'), '-cp', os.pathsep.join([str(destination), compiler]), 'RelocateKotlin']


CHECKS = {'net.alexredby.pztoolkitjavapatches.GeneratorDropObservationChecks': 'GENERATOR_DROP_OBSERVATION_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.ScriptItemPropertiesChecks': 'SCRIPT_ITEM_PROPERTIES_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.GroundHighlightChecks': 'GROUND_HIGHLIGHT_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.ItemLaundryPropertiesChecks': 'ITEM_LAUNDRY_PROPERTIES_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.RecipeItemPropertiesChecks': 'RECIPE_ITEM_PROPERTIES_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.RecipeCatalogRevisionChecks': 'RECIPE_CATALOG_REVISION_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.FluidScriptPropertiesChecks': 'FLUID_SCRIPT_PROPERTIES_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.RadioDeviceLookupChecks': 'RADIO_DEVICE_LOOKUP_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.WormCompostChecks': 'WORM_COMPOST_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.AlarmClockChecks': 'ALARM_CLOCK_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.VehicleInventoryOrderingChecks': 'VEHICLE_INVENTORY_ORDERING_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.RadioInventoryStateChecks': 'RADIO_INVENTORY_STATE_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.ItemStatsChecks': 'ITEM_STATS_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.DrainableChargeChecks': 'DRAINABLE_CHARGE_CHECKS_PASS',
          'net.alexredby.javapatchfixture.KotlinRuntimeChecks': 'KOTLIN_RUNTIME_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.QuartermasterPresetChecks': 'QUARTERMASTER_PRESET_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.SourceProofChecks': 'SOURCE_PROOF_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.HostEquipTransportChecks': 'HOST_EQUIP_TRANSPORT_OBSERVATION_PASS',
          'net.alexredby.pztoolkitjavapatches.FitnessConstructorChecks': 'FITNESS_CONSTRUCTOR_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.UITextFitChecks': 'UI_TEXT_FIT_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.ManifestModelChecks': 'MANIFEST_MODEL_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.DrinkFluidCompletionChecks': 'DRINK_FLUID_COMPLETION_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.WashWaterRuleChecks': 'WASH_WATER_RULE_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.QueueOwnershipChecks': 'QUEUE_OWNERSHIP_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.MakeupAvatarPreviewChecks': 'MAKEUP_AVATAR_PREVIEW_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.QueueMembershipChecks': 'QUEUE_MEMBERSHIP_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.QueueViewChecks': 'QUEUE_VIEW_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.InventoryMembershipChecks': 'INVENTORY_MEMBERSHIP_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.ContextMenuDuplicateChecks': 'CONTEXT_MENU_DUPLICATE_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.NativeChecks': 'NATIVE_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.CraftBenchChecks': 'CRAFT_BENCH_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.VehicleOwnershipChecks': 'VEHICLE_OWNERSHIP_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.VehicleTraceChecks': 'VEHICLE_TRACE_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.MediaChecks': 'MEDIA_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.BuildChecks': 'BUILD_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.QueueManagerChecks': 'QUEUE_MANAGER_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.ItemTransactionClockChecks': 'ITEM_TRANSACTION_CLOCK_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.ItemBatchAdmissionChecks': 'ITEM_BATCH_ADMISSION_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.NativeTransferRequestsChecks': 'NATIVE_TRANSFER_REQUESTS_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.InterruptedPickupChecks': 'INTERRUPTED_PICKUP_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.ActionAcknowledgementChecks': 'ACTION_ACKNOWLEDGEMENT_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.ActionCompletionChecks': 'ACTION_COMPLETION_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.ActionValidityChecks': 'ACTION_VALIDITY_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.AnimalChecks': 'ANIMAL_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.EquipmentChecks': 'EQUIPMENT_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.MedicalBodyDamageChecks': 'MEDICAL_BODY_DAMAGE_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.MedicalVisualChecks': 'MEDICAL_VISUAL_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.MedicineCooldownChecks': 'MEDICINE_COOLDOWN_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.TVVideoPathChecks': 'TV_VIDEO_PATH_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.MedicalTimedActionChecks': 'MEDICAL_TIMED_ACTION_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.HutchChecks': 'HUTCH_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.PropertyChecks': 'PROPERTY_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.PropertyColdChecks': 'PROPERTY_COLD_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.FluidChecks': 'FLUID_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.FoodReplacementOutputChecks': 'FOOD_REPLACEMENT_OUTPUT_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.FluidColdChecks': 'FLUID_COLD_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.PianoChecks': 'PIANO_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.FencePropertyChecks': 'FENCE_PROPERTY_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.BasementRoomLookupChecks': 'BASEMENT_ROOM_LOOKUP_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.BasementHallKeyChecks': 'BASEMENT_HALL_KEY_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.MannequinZoneChecks': 'MANNEQUIN_ZONE_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.FenceChecks': 'FENCE_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.FontChecks': 'FONT_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.FontColdChecks': 'FONT_COLD_CHECKS_PASS',
          'net.alexredby.pztoolkitjavapatches.CartSteeringMathTest': 'CART_STEERING_MATH_PASS',
          'net.alexredby.pztoolkitjavapatches.CartSteeringHooksTest': 'CART_STEERING_HOOKS_PASS',
          'net.alexredby.pztoolkitjavapatches.CartMotionSyncTest': 'CART_MOTION_SYNC_PASS',
          'net.alexredby.pztoolkitjavapatches.CartActionSyncTest': 'CART_ACTION_SYNC_PASS',
          'net.alexredby.pztoolkitjavapatches.CartNetworkHeadingTest': 'CART_NETWORK_HEADING_PASS',
          'net.alexredby.pztoolkitjavapatches.CartFootprintTest': 'CART_FOOTPRINT_PASS',
          'net.alexredby.pztoolkitjavapatches.CartLegPaceTest': 'CART_LEG_PACE_PASS',
          'net.alexredby.pztoolkitjavapatches.CartGripTest': 'CART_GRIP_PASS',
          'net.alexredby.pztoolkitjavapatches.CartShoppingTurnTest': 'CART_SHOPPING_TURN_PASS',
          'net.alexredby.pztoolkitjavapatches.CartShoppingGripTest': 'CART_SHOPPING_GRIP_PASS',
          'net.alexredby.pztoolkitjavapatches.CartMetalGripSurfaceChecks': 'CART_METAL_GRIP_SURFACE_PASS',
          'net.alexredby.pztoolkitjavapatches.CartWheelSpinTest': 'CART_WHEEL_SPIN_PASS',
          'net.alexredby.pztoolkitjavapatches.CartWheelWorldTest': 'CART_WHEEL_WORLD_PASS',
          'net.alexredby.pztoolkitjavapatches.CartGroundingTest': 'CART_GROUNDING_PASS',
          'net.alexredby.pztoolkitjavapatches.CartShoppingTest': 'CART_SHOPPING_PASS',
          'net.alexredby.pztoolkitjavapatches.CartShoppingWheelsTest': 'CART_SHOPPING_WHEELS_PASS',
          'net.alexredby.pztoolkitjavapatches.CartTransitionTest': 'CART_TRANSITION_PASS',
          'net.alexredby.pztoolkitjavapatches.CartTransitionMathTest': 'PASS cart transition world/actor roundtrips',
          'net.alexredby.javapatchfixture.CartBootstrapCheck': 'CART_BOOTSTRAP_PASS'}
CHECKS['net.alexredby.pztoolkitjavapatches.OptimizerCompatibilityChecks'] = 'OPTIMIZER_COMPATIBILITY_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.CutawaySouthEdgeChecks'] = 'CUTAWAY_SOUTH_EDGE_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.TranslucentUnionChecks'] = 'TRANSLUCENT_UNION_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.WorldItemTextureChecks'] = 'WORLD_ITEM_TEXTURE_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.OutlineShaderPreparationChecks'] = 'OUTLINE_SHADER_PREPARATION_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.CartInjuryTest'] = 'CART_INJURY_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.CleanUIFoodAgeChecks'] = 'CLEANUI_FOOD_AGE_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.NativeIgnitionSourceChecks'] = 'NATIVE_IGNITION_SOURCE_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.PumpFuelSourceChecks'] = 'PUMP_FUEL_SOURCE_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.NeatPlacementSourceChecks'] = 'NEAT_PLACEMENT_SOURCE_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.DryTowelReceiptChecks'] = 'DRY_TOWEL_RECEIPT_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.GroundSackSourceChecks'] = 'GROUND_SACK_SOURCE_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.VehicleSalvageSandboxChecks'] = 'VEHICLE_SALVAGE_SANDBOX_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.QueueLeafTransferFactsChecks'] = 'QUEUE_LEAF_TRANSFER_FACTS_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.QueueNativeHandStateChecks'] = 'QUEUE_NATIVE_HAND_STATE_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.QueueSpatialFactsChecks'] = 'QUEUE_SPATIAL_FACTS_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.QueueHandEventFactsChecks'] = 'QUEUE_HAND_EVENT_FACTS_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.EquipEventDispatchChecks'] = 'EQUIP_EVENT_DISPATCH_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.QueueEquipEventRegistryChecks'] = 'QUEUE_EQUIP_EVENT_REGISTRY_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.LuaCaptureFactsChecks'] = 'LUA_CAPTURE_FACTS_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.AnimalMeatDelegateChecks'] = 'ANIMAL_MEAT_DELEGATE_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.HandEventRecipeSourceChecks'] = 'HAND_EVENT_RECIPE_SOURCE_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.QueueBindingCompilerChecks'] = 'QUEUE_BINDING_COMPILER_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.QueueBindingSourceChecks'] = 'QUEUE_BINDING_SOURCE_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.QueueBindingParametricChecks'] = 'QUEUE_BINDING_PARAMETRIC_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.DamnLibraryBatteryRecipeChecks'] = 'DAMN_LIBRARY_BATTERY_RECIPES_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.CartInjuryGripTest'] = 'CART_INJURY_GRIP_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.CartSpeedParityTest'] = 'CART_SPEED_PARITY_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.CartLegClearancePaletteTest'] = 'CART_LEG_CLEARANCE_PALETTE_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.CartLegClearanceTest'] = 'CART_LEG_CLEARANCE_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.CartAnimationBlendTest'] = 'CART_ANIMATION_BLEND_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.CartImpactMotionTest'] = 'CART_IMPACT_MOTION_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.CartImpactPoseTest'] = 'CART_IMPACT_POSE_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.CartEmergencyDropTest'] = 'CART_EMERGENCY_DROP_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.CartPickupApproachTest'] = 'CART_PICKUP_APPROACH_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.CartObserverPoseTest'] = 'CART_OBSERVER_POSE_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.CartObserverRenderTest'] = 'CART_OBSERVER_RENDER_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.CartCapabilityChecks'] = 'CART_CAPABILITY_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.DamnLibraryAnimationChecks'] = 'DAMN_LIBRARY_ANIMATION_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.CutawaySouthEdgeChecks'] = 'CUTAWAY_SOUTH_EDGE_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.HostLoaderChecks'] = 'HOST_LOADER_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.VehicleStepPoseTest'] = 'VEHICLE_STEP_POSE_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.VehicleTransitionRenderTest'] = 'VEHICLE_TRANSITION_RENDER_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.VehicleDoorwayReadinessTest'] = 'VEHICLE_DOORWAY_READINESS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.VehicleDoorDeltaAnimationTest'] = 'VEHICLE_DOOR_DELTA_ANIMATION_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.VehiclePartAdoptionChecks'] = 'vehicle-part-adoption checks passed'
CHECKS['net.alexredby.pztoolkitjavapatches.VehicleTransitionCameraTest'] = 'VEHICLE_TRANSITION_CAMERA_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.VideoChecks'] = 'VIDEO_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.BarricadedDoorPathChecks'] = 'BARRICADED_DOOR_PATH_CHECKS_PASS'
CHECKS['net.alexredby.pztoolkitjavapatches.PlayerJoinExtraInfoChecks'] = 'PLAYER_JOIN_EXTRA_INFO_PASS'
# Workshop-dependent checks require an explicit --test; --check keeps its game-only inputs.
EXPLICIT_ONLY_CHECKS = {'net.alexredby.pztoolkitjavapatches.AnimalMeatDelegateChecks',
                        'net.alexredby.pztoolkitjavapatches.DamnLibraryBatteryRecipeChecks',
                        'net.alexredby.pztoolkitjavapatches.VehicleSalvageSandboxChecks',
                        'net.alexredby.pztoolkitjavapatches.WashWaterRuleChecks',
                        'net.alexredby.pztoolkitjavapatches.QueueOwnershipChecks',
                        'net.alexredby.pztoolkitjavapatches.QueueHandEventFactsChecks',
                        'net.alexredby.pztoolkitjavapatches.HandEventRecipeSourceChecks'}
TEST_NAMES = {name.rsplit('.', 1)[-1]: name for name in CHECKS}
# This umbrella runs all isolated Kahlua ownership variants in one JVM invocation.
CHECK_TIMEOUTS = {'net.alexredby.pztoolkitjavapatches.QueueOwnershipChecks': 240}
TIMING_CHECKS = {'net.alexredby.pztoolkitjavapatches.' + name for name in (
    'GroundHighlightChecks', 'NativeTransferRequestsChecks', 'RadioDeviceLookupChecks',
    'CartLegClearanceTest', 'QueueOwnershipChecks', 'QueueLeafTransferFactsChecks')}

def positive_timeout(value):
    seconds = int(value)
    if seconds <= 0:
        raise argparse.ArgumentTypeError('must be a positive number of seconds')
    return seconds


def resource_wait(value):
    seconds = float(value)
    if not math.isfinite(seconds) or seconds < 0:
        raise argparse.ArgumentTypeError('must be finite and nonnegative')
    return seconds


def timing_modules():
    # Script execution starts with JavaPatches on sys.path; ordinary builds do
    # not import or initialize native resource admission at all.
    project = str(Path(__file__).resolve().parents[1])
    if project not in sys.path:
        sys.path.insert(0, project)
    from tools.queue_checks import timing, preparation_process
    return timing, preparation_process


def redact_timing_command(command):
    def redact(value):
        return re.sub(r'-Dpz\.timing\.token=[0-9a-f]{64}', '-Dpz.timing.token=<redacted>', value)
    if isinstance(command, str):
        return redact(command)
    return [redact(str(part)) for part in command]


def run_check(command, game, log, timeout, *, bank=None, wait=300):
    def execute(args, run):
        with log.open('w') as output:
            return run(args, cwd=game, text=True, stdout=output, stderr=subprocess.STDOUT, timeout=timeout)

    if bank is None:
        return execute(command, subprocess.run)
    timing, processes = timing_modules()
    path = log.with_suffix('.timing.json')
    record = dict(schema_version=1, bank=bank, status='waiting', resource_wait=wait,
                  log=log.name, scope='headless-jvm-only')
    def save():
        path.write_text(json.dumps(record, indent=2, sort_keys=True) + '\n', encoding='utf-8')
    save()
    registration = None
    try:
        with timing.acquire(log.parent / (log.stem + '-timing'), bank, wait=wait) as registration:
            record.update(status='running', registration=registration.evidence())
            save()
            result = execute([command[0], *registration.java_options, *command[1:], '--measure'], processes.run)
            result.check_returncode()
            record.update(status='attested', registration=registration.validate(log.read_text(errors='replace')))
            save()
            return result
    except BaseException as error:
        if registration is not None:
            record['registration'] = registration.evidence()
        reason = re.sub(r'-Dpz\.timing\.token=[0-9a-f]{64}', '-Dpz.timing.token=<redacted>', str(error))
        record.update(status='failed', reason=reason)
        save()
        # Tracebacks and exception.cmd are also public diagnostics; keep the live
        # registration capability out of them, not only out of the JSON report.
        if isinstance(error, subprocess.TimeoutExpired):
            raise subprocess.TimeoutExpired(redact_timing_command(error.cmd), error.timeout,
                                            error.output, error.stderr) from None
        if isinstance(error, subprocess.CalledProcessError):
            raise subprocess.CalledProcessError(error.returncode, redact_timing_command(error.cmd),
                                               error.output, error.stderr) from None
        raise


COVERAGE_PREFIX = 'JVM_COVERAGE\t'
# This registry describes acceptance contracts, not exhaustive branch coverage.
# Checks not enrolled here retain their existing completion-marker validation.
COVERAGE_CONTRACTS = {
    'net.alexredby.pztoolkitjavapatches.CleanUIFoodAgeChecks': (
        'source-ownership', 'unsupported-replay', 'reader-failure',
        'reader-error-order', 'native-scope-cleanup',
        'reviewed-enhanced-renderer', 'reviewed-vanilla-renderer',
        'reviewed-vanilla-dispatch', 'unreviewed-renderer',
    ),
}


def check_coverage(name, output, *, completed):
    """Validate structured receipts independently of human PASS/SKIP messages."""
    expected = COVERAGE_CONTRACTS[name]
    receipts, errors = {}, []
    for line in output.splitlines():
        if not line.startswith('JVM_COVERAGE'):
            continue
        try:
            if not line.startswith(COVERAGE_PREFIX):
                raise ValueError('malformed coverage receipt prefix')
            receipt = json.loads(line[len(COVERAGE_PREFIX):])
            if not isinstance(receipt, dict) or set(receipt) != {'id', 'outcome', 'input', 'reason'}:
                raise ValueError('expected id, outcome, input and reason fields')
            identifier = receipt['id']
            if not isinstance(identifier, str) or identifier not in expected:
                raise ValueError('unknown contract ID')
            if identifier in receipts:
                raise ValueError('duplicate contract ID: ' + identifier)
            if receipt['outcome'] not in ('passed', 'skipped'):
                raise ValueError('invalid contract outcome: ' + identifier)
            if any(not isinstance(receipt[key], str) for key in ('input', 'reason')):
                raise ValueError('input and reason must be strings: ' + identifier)
            if receipt['outcome'] == 'passed' and (not receipt['input'].strip() or receipt['reason']):
                raise ValueError('passed contract requires input and no skip reason: ' + identifier)
            if receipt['outcome'] == 'skipped' and not receipt['reason'].strip():
                raise ValueError('skipped contract requires a reason: ' + identifier)
            receipts[identifier] = receipt
        except (ValueError, TypeError) as error:
            errors.append(str(error))
    checks = []
    for identifier in expected:
        if identifier in receipts:
            checks.append(receipts[identifier])
        else:
            checks.append(dict(id=identifier, outcome='missing', input='',
                               reason='Required completion receipt was not emitted'))
            errors.append('missing contract receipt: ' + identifier)
    status = ('failed' if errors or not completed else
              'partial' if any(check['outcome'] != 'passed' for check in checks) else 'passed')
    return dict(schema_version=1, test=name, status=status, completed=completed,
                scope='registered-acceptance-contracts', checks=checks, errors=errors)


def write_check_coverage(name, log, output, *, completed):
    report = check_coverage(name, output, completed=completed)
    log.with_suffix('.coverage.json').write_text(json.dumps(report, indent=2) + '\n', encoding='utf-8')
    return report


def _without_comments(text, kotlin=False):
    """Mask comments as whitespace; retain literals and reflection references.

    Kotlin block comments nest and its string templates can contain quoted
    expressions. Java block comments stop at the first closer, and Java text
    blocks allow escapes. This only locates comments, not language dependencies.
    """
    tokens = re.compile(r'"""|["\'`]|//[^\r\n]*|/\*')
    blocks = re.compile(r'/\*|\*/')
    comments = []

    def comment_end(start):
        depth, end = 1, start + 2
        while delimiter := blocks.search(text, end):
            end = delimiter.end()
            if delimiter.group() == '*/':
                depth -= 1
            elif kotlin:
                depth += 1
            if not depth:
                return end
        return len(text)

    def quoted_end(start, quote):
        end = start + len(quote)
        while end < len(text):
            if text.startswith(quote, end):
                return end + len(quote)
            if kotlin and quote in ('"', '"""') and text.startswith('${', end):
                end = template_end(end + 2)
            elif text[end] == '\\' and quote != '`' and not (kotlin and quote == '"""'):
                end += 2
            else:
                end += 1
        return len(text)

    def template_end(end):
        depth = 1
        while end < len(text):
            if text.startswith('/*', end):
                stop = comment_end(end)
                comments.append((end, stop))
                end = stop
            elif text.startswith('//', end):
                newline = text.find('\n', end)
                stop = len(text) if newline < 0 else newline + 1
                comments.append((end, stop))
                end = stop
            elif text[end] in ('"', "'", '`'):
                quote = '"""' if text.startswith('"""', end) else text[end]
                end = quoted_end(end, quote)
            else:
                if text[end] == '{':
                    depth += 1
                elif text[end] == '}':
                    depth -= 1
                    if not depth:
                        return end + 1
                end += 1
        return end

    cursor = 0
    while match := tokens.search(text, cursor):
        token = match.group()
        if token.startswith('//') or token == '/*':
            end = comment_end(match.start()) if token == '/*' else match.end()
            comments.append((match.start(), end))
        else:
            end = quoted_end(match.start(), token)
        cursor = end
    parts, cursor = [], 0
    for start, end in comments:
        parts.append(text[cursor:start])
        parts.append(re.sub(r'[^\r\n]', ' ', text[start:end]))
        cursor = end
    parts.append(text[cursor:])
    return ''.join(parts)


def check_sources(names):
    """Select migrated checks and reachable Java/Kotlin helpers without unrelated checks."""
    directory = ROOT / 'tests'
    selected = []
    for name in dict.fromkeys(names):
        source = directory / name.replace('.', '/')
        kotlin = source.with_suffix('.kt')
        selected.append(kotlin if kotlin.is_file() else source.with_suffix('.java'))
    candidates = sorted(path for path in directory.rglob('*') if path.suffix in ('.java', '.kt'))
    texts = {path: _without_comments(path.read_text(encoding="utf-8"), kotlin=path.suffix == ".kt")
             for path in candidates}
    symbols = {}
    for candidate in candidates:
        exported = {candidate.stem}
        if candidate.suffix == '.kt':
            # Tests may use idiomatic top-level helpers whose name differs from their file.
            # Match unindented public/internal declarations; private or object-member helpers
            # must not pull unrelated checks with common names such as verify/main into a run.
            declarations = re.finditer(
                r'^(?:(?:public|internal|inline|tailrec|suspend|operator|infix|const|lateinit|'
                r'data|sealed|enum|value|open|abstract|actual|expect)\s+)*'
                r'(?:(?:class|object|interface|val|var)\s+([A-Za-z_]\w*)|'
                r'fun\s+(?:<[^>\n]+>\s*)?(?:[\w.*?<>]+\.)?([A-Za-z_]\w*)\s*\()',
                texts[candidate], re.MULTILINE)
            exported.update(match.group(1) or match.group(2) for match in declarations)
        symbols[candidate] = exported
    pending, visited = list(selected), set()
    while pending:
        source = pending.pop()
        if source in visited or not source.is_file():
            continue
        visited.add(source)
        text = texts[source]
        identifiers = set(re.findall(r'\b[A-Za-z_]\w*\b', text))
        for candidate in candidates:
            if candidate in visited or not symbols[candidate].intersection(identifiers):
                continue
            qualified = candidate.relative_to(directory).with_suffix('').as_posix().replace('/', '.')
            package = qualified.rsplit('.', 1)[0]
            if (candidate.parent == source.parent or qualified in text
                    or any(package + '.' + symbol in text for symbol in symbols[candidate])
                    or 'import ' + package + '.*' in text):
                pending.append(candidate)
    # kotlinc uses Java sources for symbol analysis but never emits their classes.
    # Include reachable Java helpers explicitly so a Kotlin-only selection still runs javac.
    helpers = sorted(path for path in visited if path not in selected)
    return selected + helpers

# Canonical generated mod metadata; importing this module never starts a build.
MOD_INFO = {
    'name': 'Toolkit Java Patches (Experimental)',
    'id': 'PZToolkitJavaPatches',
    'version': '0.2.31',
    'author': 'AlexRedby',
    'versionMin': '42.22',
    'versionMax': '42.22',
    'require': '\\ZombieBuddy',
    'javaJarFile': 'media/java/PZToolkitJavaPatches.jar',
    'javaPkgName': 'net.alexredby.pztoolkitjavapatches',
    'ZBVersionMin': '2.3.4',
    'description': 'B42.22.2 fixes for barricaded-door pathfinding, skipped alarm-clock triggers and duplicate alarm-setting packets, stale optional item-stat fields in reused network packets, aggregate ordinary container-batch admission, common action completion boundaries and native action outcome acknowledgements, client zombie speed decoding, vehicle interpolation recovery, multiplayer VVA door and hood animations, reappearing uninstalled vehicle panels after a chunk reload, authoritative cassette restart after stopping, multiplayer build cancellation acknowledgements, stale workstation component references after square object-index changes, live-animal trailer location reconciliation, incomplete equipment acknowledgement handling, late medical updates and requests after patient disconnect, the native WindowShape string-property startup exception, two malformed native fluid-container names, premature breakable-fence validation, missing level-three wooden-fence material metadata, the native Piano recipe icon, cross-cell basement room lookup loss, the duplicate stock basement-access hall persistent key, the malformed stock mannequin zone, early native font-page loading and occupied-vehicle authority loss after collision handoff. Requires the ZombieBuddy Java agent on clients for zombie, vehicle, animal and equipment patches and on the server for alarm catch-up, cassette playback, safe queue build interruption, workstation reference recovery and vehicle authority recovery. The native string-property and fluid-name guards apply in clients, single-player and servers. The font startup fix requires explicit early patches_jar activation of the separate local font JAR; enabling the mod alone is insufficient. Includes client cart steering and floor contact for the selected shopping cart and wheelbarrows. Unsupported target bytecode disables the patches.',
}


def main(argv=None):
    parser = argparse.ArgumentParser()
    game_defaults = {
        'darwin': Path.home() / 'Library/Application Support/Steam/steamapps/common/ProjectZomboid/Project Zomboid.app/Contents/Java',
        'win32': Path(os.environ.get('ProgramFiles(x86)', r'C:\Program Files (x86)')) / 'Steam/steamapps/common/ProjectZomboid',
        'linux': Path.home() / '.steam/steam/steamapps/common/ProjectZomboid/projectzomboid',
    }
    parser.add_argument('--game', type=Path, default=game_defaults.get(sys.platform), help='Folder containing projectzomboid.jar and ZombieBuddy.jar')
    parser.add_argument('--jdk', type=Path)
    parser.add_argument('--kotlin-home', type=Path, help=f'Kotlin {KOTLIN_VERSION} compiler distribution (or KOTLIN_HOME / kotlinc on PATH)')
    parser.add_argument('--output', type=Path, help='Build root containing PZToolkitJavaPatches and check logs (default: JavaPatches/build)')
    parser.add_argument('--check', action='store_true', help='Run original-engine versus woven-patch regression')
    parser.add_argument('--check-video', action='store_true', help='Run headless video timeline/FFmpeg regression (PZ_TEST_FFMPEG selects executable)')
    parser.add_argument('--test', action='append', choices=TEST_NAMES, default=[], metavar='NAME', help='Run only selected regressions; repeat for multiple. Workshop checks such as WashWaterRuleChecks, QueueOwnershipChecks and AnimalMeatDelegateChecks accept PZ_TEST_WORKSHOP with the Workshop content root. Names: ' + ', '.join(TEST_NAMES))
    parser.add_argument('--test-timeout', type=positive_timeout, default=None, metavar='SECONDS', help='Override timeout for each Java regression invocation (default: 120 seconds; QueueOwnershipChecks: 240 seconds)')
    parser.add_argument('--require-full-coverage', action='store_true', help='Fail if an enrolled check skips a required contract; per-contract reports are always saved as <check>.coverage.json (currently CleanUIFoodAgeChecks; other checks are not enrolled)')
    parser.add_argument('--measure', action='store_true', help='Opt into timing banks in selected checks; requires shared exclusive resource admission')
    parser.add_argument('--resource-wait', type=resource_wait, default=300, metavar='SECONDS', help='Maximum timing admission wait; excluded from each regression timeout')
    args = parser.parse_args(argv)
    if args.test:
        selected = [TEST_NAMES[name] for name in args.test]
    else:
        selected = [name for name in CHECKS if name not in EXPLICIT_ONLY_CHECKS
                    and (args.check_video if name.endswith('.VideoChecks') else args.check)]
    if args.measure and not set(selected) & TIMING_CHECKS:
        parser.error('--measure requires a selected timing check: ' + ', '.join(sorted(name.rsplit('.', 1)[-1] for name in TIMING_CHECKS)))
    if args.require_full_coverage and not set(selected) & COVERAGE_CONTRACTS.keys():
        parser.error('--require-full-coverage requires an enrolled check: CleanUIFoodAgeChecks')
    if args.game is None:
        parser.error('Pass --game with the folder containing projectzomboid.jar and ZombieBuddy.jar')
    args.game = args.game.resolve()
    if not (args.game / 'projectzomboid.jar').is_file():
        parser.error(f'projectzomboid.jar not found in "{args.game}". Pass --game with the actual game Java folder.')
    if not (args.game / 'ZombieBuddy.jar').is_file():
        parser.error(f'ZombieBuddy.jar not found in "{args.game}". Install the ZombieBuddy loader and copy its JAR to this folder.')
    if args.jdk is None:
        if 'JAVA_HOME' in os.environ: args.jdk = Path(os.environ['JAVA_HOME'])
        elif Path('/usr/libexec/java_home').exists(): args.jdk = Path(subprocess.check_output(['/usr/libexec/java_home'], text=True).strip())
        elif shutil.which('javac'): args.jdk = Path(shutil.which('javac')).resolve().parents[1]
        else: parser.error('JDK 25 or newer is required; pass --jdk or set JAVA_HOME')
    args.jdk = args.jdk.resolve()
    javac = str(args.jdk / 'bin/javac')
    try:
        compiler = subprocess.run([javac, '-version'], check=True, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    except (OSError, subprocess.CalledProcessError) as error:
        parser.error(f'Cannot run javac at "{javac}": {error}. Select JDK 25 or newer with --jdk or JAVA_HOME.')
    version = re.search(r'^javac (\d+)', compiler.stdout, re.MULTILINE)
    if version is None or int(version.group(1)) < 25:
        parser.error(f'The supported Build 42 game requires JDK 25 or newer to read its classes. Found "{compiler.stdout.strip()}" at "{javac}". Select JDK 25+ with --jdk or JAVA_HOME.')
    classpath = os.pathsep.join(str(args.game / name) for name in ['projectzomboid.jar', 'ZombieBuddy.jar'])
    build = (args.output if args.output is not None else ROOT / 'build').absolute()
    destination = build / 'PZToolkitJavaPatches'
    for directory in (build, destination):
        if directory.is_symlink() or (directory.exists() and not directory.is_dir()):
            parser.error(f'Build output must be a regular directory: {directory}')
    for directory in build.parents:
        if (directory.exists() or directory.is_symlink()) and not directory.is_dir():
            parser.error(f'Build output parent must be a regular directory: {directory}')
    # Resolve safe parent aliases, but never hide a forbidden leaf symlink.
    # Regression JVMs run with cwd=game, so output paths must already be absolute.
    build = build.resolve()
    destination = build / 'PZToolkitJavaPatches'

    def log_path(name, trace):
        return build / (name.rsplit('.', 1)[-1] + ('-trace' if trace else '') + '.log')

    for name in selected:
        for trace in ([False, True] if name.endswith('VehicleTraceChecks') else [False]):
            log = log_path(name, trace)
            if log.is_symlink() or (log.exists() and not log.is_file()):
                parser.error(f'Check log must be a regular file: {log}')
            if name in COVERAGE_CONTRACTS:
                coverage_log = log.with_suffix('.coverage.json')
                if coverage_log.is_symlink() or coverage_log.exists() and not coverage_log.is_file():
                    parser.error(f'Coverage evidence must be a regular file: {coverage_log}')
            if args.measure and name in TIMING_CHECKS:
                timing_log = log.with_suffix('.timing.json')
                if timing_log.is_symlink() or timing_log.exists() and not timing_log.is_file():
                    parser.error(f'Timing evidence must be a regular file: {timing_log}')
    test_sources = check_sources(selected) if selected else []
    kotlin_tests = [source for source in test_sources if source.suffix == '.kt']
    kotlin_sources = sorted((ROOT / 'src').rglob('*.kt'))
    java_sources = sorted((ROOT / 'src').rglob('*.java'))
    kotlin_home = kotlin_toolchain(args.kotlin_home, parser) if kotlin_sources or kotlin_tests else None
    protected = [ROOT / name for name in ('src', 'tests', 'tools', 'resources')]
    protected += [args.game, args.jdk]
    if kotlin_home is not None:
        protected.append(kotlin_home)
    for directory in map(Path.resolve, protected):
        if build.is_relative_to(directory) or directory.is_relative_to(destination):
            parser.error(f'Build output overlaps input directory: {directory}')
    if ROOT.resolve().is_relative_to(destination):
        parser.error(f'Build destination contains source directory: {ROOT.resolve()}')
    fingerprints = source_fingerprints(ROOT)
    build.mkdir(parents=True, exist_ok=True)
    temporary = Path(tempfile.mkdtemp(prefix='.build-', dir=build))
    previous = temporary / 'previous'
    promoted = False
    try:
        classes = temporary / 'classes'
        classes.mkdir()
        compilepath = classpath
        if kotlin_home is not None:
            stdlib = kotlin_home / 'lib/kotlin-stdlib.jar'
            compile_kotlin(args.jdk, kotlin_home, os.pathsep.join([str(stdlib), classpath]),
                           classes, [*kotlin_sources, *java_sources])
            compilepath = os.pathsep.join([str(classes), str(stdlib), classpath])
        # Match the supported game's Java 25 runtime for both Kotlin and Java output.
        subprocess.run([javac, '--release', JVM_TARGET, '-cp', compilepath, '-d', str(classes), *map(str, java_sources)], check=True)
        for resource in sorted((ROOT / POSE_RESOURCES).glob('*.dpr.gz')):
            target = classes / resource.relative_to(ROOT / 'resources')
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(resource, target)
        if source_fingerprints(ROOT) != fingerprints:
            raise ValueError('Runtime sources or build tools changed during compilation; rebuild the candidate.')
        write_source_manifest(ROOT, classes, fingerprints)
        test_api = temporary / 'test-api'
        if kotlin_tests:
            # Kotlin tests see original module metadata and internals before runtime relocation.
            shutil.copytree(classes, test_api)
        mod = temporary / 'PZToolkitJavaPatches'
        jar = mod / '42/media/java/PZToolkitJavaPatches.jar'
        jar.parent.mkdir(parents=True, exist_ok=True)
        (mod/'common').mkdir(exist_ok=True)
        fontjar = mod / '42/media/bootstrap/PZToolkitFonts.jar'
        fontjar.parent.mkdir(parents=True, exist_ok=True)
        manifest = temporary / 'FONT-MANIFEST.MF'
        manifest.write_text('Manifest-Version: 1.0\nZB-Preload: true\n\n')
        # Stable ZIP dates preserve approval hashes when the compiled contents do not change.
        jar_date = '--date=2000-01-01T00:00:00Z'
        runtime_entries = []
        if kotlin_home is not None:
            stage_kotlin_runtime(kotlin_home, classes)
            # PZ itself ships Kotlin 1.4.10. Relocate our stdlib and its references instead of
            # relying on system-classpath ordering or replacing the game's runtime.
            build_tools = temporary / 'build-tools'
            build_tools.mkdir()
            relocator = build_kotlin_relocator(args.jdk, kotlin_home, build_tools)
            subprocess.run([*relocator, str(classes)], check=True)
            runtime_entries = ['-C', str(classes), KOTLIN_RUNTIME_PACKAGE]
        subprocess.run([str(args.jdk/'bin/jar'), '--create', jar_date, '--file', str(jar), '-C', str(classes), 'net/alexredby/pztoolkitjavapatches', *runtime_entries, '-C', str(classes), 'META-INF'], check=True)
        subprocess.run([str(args.jdk/'bin/jar'), '--create', jar_date, '--file', str(fontjar), '--manifest', str(manifest), '-C', str(classes), 'net/alexredby/pztoolkitbootstrap'], check=True)
        (mod/'42/mod.info').write_text(''.join(f'{key}={value}\n' for key, value in MOD_INFO.items()))
        for base in [mod/'common/media', mod/'42/media']:
            for name in ['AnimSets', 'actiongroups']: (base/name).mkdir(parents=True, exist_ok=True)

        if selected:
            testclasses = temporary / 'test-classes'
            testclasses.mkdir(exist_ok=True)
            checks = {name: CHECKS[name] for name in selected}
            if kotlin_tests:
                compile_kotlin(args.jdk, kotlin_home, os.pathsep.join([str(stdlib), str(test_api), classpath]),
                               testclasses, kotlin_tests, module_name=KOTLIN_MODULE + '_tests',
                               options=['-Xfriend-paths=' + str(test_api),
                                        '-Xjava-source-roots=' + str(ROOT / 'tests')])
                # Only Kotlin-produced test classes exist yet. Keep cold Java fixtures' literal
                # runtime probes and initial classpaths untouched when javac compiles them next.
                subprocess.run([*relocator, str(testclasses), '--tests'], check=True)
            java_tests = [source for source in test_sources if source.suffix == '.java']
            if java_tests:
                subprocess.run([javac, '--release', JVM_TARGET, '-cp', os.pathsep.join([str(testclasses), classpath, str(jar), str(fontjar)]), '-sourcepath', str(ROOT / 'tests'), '-d', str(testclasses), *map(str, java_tests)], check=True)
            for name, marker in checks.items():
                for trace in ([False, True] if name.endswith("VehicleTraceChecks") else [False]):
                    with tempfile.TemporaryDirectory(prefix='pz-java-native-') as cache:
                        runtime_classes = testclasses
                        if name == 'net.alexredby.javapatchfixture.CartBootstrapCheck':
                            runtime_classes = Path(cache) / 'classes'
                            relative = Path(name.replace('.', '/') + '.class')
                            (runtime_classes / relative).parent.mkdir(parents=True)
                            shutil.copy2(testclasses / relative, runtime_classes / relative)
                        cold_fonts = name == 'net.alexredby.pztoolkitjavapatches.FontColdChecks'
                        cold_kotlin = name == 'net.alexredby.javapatchfixture.KotlinRuntimeChecks'
                        testpath = [str(testclasses), classpath] if cold_fonts or cold_kotlin else [str(runtime_classes), str(jar), str(fontjar), classpath]
                        log = log_path(name, trace)
                        timeout = args.test_timeout if args.test_timeout is not None else CHECK_TIMEOUTS.get(name, 120)
                        if name in COVERAGE_CONTRACTS:
                            # A launch failure must not retain an earlier successful report.
                            write_check_coverage(name, log, '', completed=False)
                        try:
                            result = run_check([str(args.jdk/'bin/java'), '-javaagent:' + str(args.game/'ZombieBuddy.jar') + '=config_dir=' + cache + ',policy=deny-new,verbosity=1' + (',patches_jar=' + str(fontjar) + ':net.alexredby.pztoolkitbootstrap' if cold_fonts else ''), '-Dpz.vehicle.trace=' + str(trace).lower(), '-Djava.awt.headless=true', '-Dpz.test.cache=' + cache, '-Dpz.test.project=' + str(ROOT.parent), '-Dpz.test.patch.jar=' + str(jar), '-Dzomboid.steam=0', '-Djava.library.path=.', '-cp', os.pathsep.join(testpath), name], args.game, log, timeout,
                                               bank=name if args.measure and name in TIMING_CHECKS else None, wait=args.resource_wait)
                        except subprocess.TimeoutExpired as error:
                            print(log.read_text(errors='replace'))
                            if name in COVERAGE_CONTRACTS:
                                write_check_coverage(name, log, log.read_text(errors='replace'), completed=False)
                            raise RuntimeError(f'{name} timed out after {timeout} seconds; output saved to {log}') from error
                    output = log.read_text(errors='replace')
                    print(output)
                    if name in COVERAGE_CONTRACTS:
                        report = write_check_coverage(name, log, output, completed=result.returncode == 0
                                                      and marker in output and 'ERROR transforming' not in output)
                        evidence = log.with_suffix('.coverage.json')
                        print(f'{name.rsplit(".", 1)[-1]} coverage: {report["status"]}; {evidence}')
                    result.check_returncode()
                    if 'ERROR transforming' in output: raise RuntimeError(name + ' bytecode transformation failed')
                    if marker not in output: raise RuntimeError(name + ' regression did not complete')
                    if name in COVERAGE_CONTRACTS:
                        if report['errors']:
                            raise RuntimeError(name + ' invalid coverage: ' + '; '.join(report['errors']))
                        for contract in report['checks']:
                            if contract['outcome'] != 'passed':
                                print(f'  {contract["id"]}: {contract["reason"]}')
                        if args.require_full_coverage and report['status'] != 'passed':
                            raise RuntimeError(name + ' incomplete required coverage; see ' + str(evidence))
                    if name == 'net.alexredby.javapatchfixture.CartBootstrapCheck' and '[ZB] Transformed: zombie.core.skinnedmodel.ModelManager (retransformed)' not in output:
                        raise RuntimeError('cold bootstrap did not apply the model recovery patch')
        if destination.exists():
            destination.rename(previous)
        try:
            mod.rename(destination)
        except OSError:
            if previous.exists():
                try:
                    previous.rename(destination)
                except OSError as error:
                    raise OSError(f'Previous Java mod is preserved at {previous}; restore failed') from error
            raise
        promoted = True
    finally:
        if promoted or not previous.exists():
            shutil.rmtree(temporary)
    print(destination / '42/media/java/PZToolkitJavaPatches.jar')


if __name__ == '__main__':
    main()
