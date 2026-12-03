"""Independent healthy menu-Host bare/cart cruise comparison and authority audit."""
import argparse
import importlib.util
import json
import math
import re
from pathlib import Path

SPEC = importlib.util.spec_from_file_location('host_speed_scalar', Path(__file__).parents[1] / 'wooden_cart_motion/analyze-speed-parity.py')
SCALAR = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(SCALAR)
ROLES = ('server', 'client1', 'client2')
SCENES = ('empty-healthy', 'full-healthy')
PHASES = (('idle', 0, 1200, 0), ('acceleration', 1200, 3200, 1), ('cruise', 3200, 8200, 1), ('braking', 8200, 10200, 0))
STATS = ('fatigue', 'pain', 'panic', 'hunger', 'thirst', 'stress')
MATCH = ('walkSpeed', 'runSpeed', 'slowFactor', 'thermalMovement', 'nativeRunSpeedModifier', 'heavyLoad', 'enduranceMoodle', 'painMoodle')


def require(value, message):
    if not value:
        raise ValueError(message)


def position_ready(row, target):
    return (isinstance(row, dict) and all(SCALAR.finite(row.get(k)) for k in ('x','y','z','heading'))
            and abs(row['x']-target['x'])+abs(row['y']-target['y']) < .2 and abs(row['z']-target['z']) < .25
            and abs(math.atan2(math.sin(row['heading']+3*math.pi/4), math.cos(row['heading']+3*math.pi/4))) < .03
            and row.get('moving') is False)



def cruise_fit(samples, heading):
    """Use every native time/position sample; expose delivery noise and curvature."""
    origin = samples[0]['mono']
    times = [(row['mono']-origin)/1000 for row in samples]
    positions = [row['x']*math.cos(heading)+row['y']*math.sin(heading) for row in samples]
    mean_time = sum(times)/len(times); mean_position = sum(positions)/len(positions)
    x = [value-mean_time for value in times]; y = [value-mean_position for value in positions]
    time_variance = sum(value*value for value in x)
    require(time_variance > 0, 'Native cruise fit needs distinct clock samples')
    slope = sum(a*b for a,b in zip(x,y))/time_variance
    mean_square = time_variance/len(x)
    quadratic = [value*value-mean_square for value in x]
    projection = sum(a*b for a,b in zip(x,quadratic))/time_variance
    quadratic = [b-projection*a for a,b in zip(x,quadratic)]
    quadratic_variance = sum(value*value for value in quadratic)
    require(quadratic_variance > 0 and len(samples)>3, 'Native cruise fit needs full temporal coverage')
    curvature = sum(a*b for a,b in zip(quadratic,y))/quadratic_variance
    residuals = [b-slope*a-curvature*q for a,b,q in zip(x,y,quadratic)]
    residual_noise = math.sqrt(sum(value*value for value in residuals)/(len(samples)-3))
    curvature_noise = residual_noise/math.sqrt(quadratic_variance)
    signal = abs(curvature)/max(curvature_noise,1e-12)
    speed_change = abs(2*curvature*(times[-1]-times[0]))/max(abs(slope),.02)
    # Bartlett covariance accounts for adjacent samples sharing a delivered packet.
    scores = [a*(b-slope*a) for a,b in zip(x,y)]
    bandwidth = max(1,math.ceil(len(samples)**(1/3)))
    covariance = sum(value*value for value in scores)
    for lag in range(1,bandwidth+1):
        covariance += 2*(1-lag/(bandwidth+1))*sum(a*b for a,b in zip(scores[lag:],scores[:-lag]))
    slope_noise = math.sqrt(max(covariance,0)*len(samples)/(len(samples)-2))/time_variance
    relative_uncertainty = 3*slope_noise/max(abs(slope),.02)
    return dict(speedTilesPerSecond=slope,linearSpeedNoise=slope_noise,relativeSpeedUncertainty=relative_uncertainty,
                speedPrecisionCompatible=relative_uncertainty<=SCALAR.TOLERANCE, accelerationTilesPerSecondSquared=2*curvature,
                residualNoiseTiles=residual_noise, curvatureSignalToNoise=signal,
                relativeSpeedChange=speed_change,
                constantSpeedCompatible=speed_change<=SCALAR.TOLERANCE or signal<=3)


def parse(text, role):
    require('[QUEUE_TEST] FAIL' not in text and 'toolkitVideoStart(' not in text, role + ': failed or unexpected video capture')
    events = []
    for line in text.splitlines():
        if '[CART_MP_SPEED] ' not in line:
            continue
        row = json.loads(line.split('[CART_MP_SPEED] ', 1)[1])
        require(isinstance(row, dict) and row.get('actor') == role and row.get('version') == 1
                and type(row.get('wall')) is int and isinstance(row.get('event'), str), role + ': malformed speed provenance')
        require(row['event'] != 'ERROR', role + ': fixture error')
        events.append(row)
    ordered = [row for row in events if row['event'] != 'DIAGNOSTIC']
    require(ordered and all(b['wall'] >= a['wall'] for a, b in zip(ordered, ordered[1:])), role + ': missing/reordered speed capture')
    return events


def analyze(root, logs=None):
    root = Path(root)
    selection = json.loads((root / 'selection.json').read_text())
    options = selection.get('options', {})
    variant = options.get('cart_variant')
    require(selection.get('suite') == 'wooden_cart_multiplayer' and selection.get('cases') == ['speed-parity']
            and selection.get('kind') == 'mp' and selection.get('mode') == 'toolkit'
            and selection.get('clients', 2) == 2 and selection.get('languages') == ['EN', 'RU']
            and options.get('mp_host') is True and variant in SCALAR.TYPES
            and all(not k.startswith('cart_') or k == 'cart_variant' for k in options), 'Isolated exact healthy Host speed selection required')
    if logs is None:
        logs = {}
        for role in ROLES:
            console, launch = root / role / 'console.txt', root / (role + '-launch.log')
            path = launch if launch.is_file() else console
            logs[role] = path.read_text(errors='replace')
    events = {role: parse(logs[role], role) for role in ROLES}
    def rows(role, event, scene=None, request=None):
        return [r for r in events[role] if r['event'] == event and (scene is None or r.get('scene') == scene)
                and (request is None or r.get('request') == request)]
    def one(role, event, scene=None, request=None):
        own = rows(role, event, scene, request)
        require(len(own) == 1, role + ': unique ' + event + ' receipt required')
        return own[0]
    pad = one('server', 'PAD')
    require(pad.get('bankVersion') == 7 and pad.get('size') == 63 and pad.get('margin') == 2 and pad.get('z') == 7, 'Wrong owned speed pad')
    authority_specs = rows('server', 'SCENE')
    require(authority_specs and type(authority_specs[0].get('female')) is bool, 'Natural owner sex missing')
    female = authority_specs[0]['female']
    scenes = tuple(('female-' if female else 'male-') + suffix for suffix in SCENES)
    require(all([r.get('scene') for r in rows(role, 'SCENE')] == list(scenes) for role in ROLES), 'Healthy speed scene bank missing or reordered')
    require(one('client1', 'CONNECTED').get('female') is female, 'Natural owner sex changed after connection')
    settings_path = root / 'client1/Server/queue-smoke_SandboxVars.lua'
    settings_policy = None
    if settings_path.is_file():
        group = re.search(r'\bSaucedCarts\s*=\s*\{([^}]*)\}', settings_path.read_text(), re.S)
        value = re.search(r'\bSpeedPenaltyMultiplier\s*=\s*([0-9.]+)', group[1]) if group else None
        if value: settings_policy = float(value[1])
    native_policies = [spec.get('sandboxSpeedPenaltyMultiplier') for spec in authority_specs]
    if all(SCALAR.finite(value) for value in native_policies):
        require(len(set(native_policies)) == 1 and (settings_policy is None or settings_policy == native_policies[0]), 'SaucedCarts speed policy changed')
        speed_policy = native_policies[0]
    else:
        require(all(value is None for value in native_policies) and settings_policy is not None, 'Actual SaucedCarts speed policy unavailable')
        speed_policy = settings_policy
    policy = dict(sandboxSpeedPenaltyMultiplier=speed_policy, settingsWitness='client1/Server/queue-smoke_SandboxVars.lua' if settings_policy is not None else None,
                  nativeReceiptCaptured=all(value is not None for value in native_policies),
                  comparison='modpack-default' if speed_policy == 100 else 'configured-policy',
                  scriptModifiers={spec['scene']:spec.get('cartScriptRunSpeedModifier') for spec in authority_specs})
    owner_id = authority_specs[0].get('ownerID'); observer_id = authority_specs[0].get('observerID')
    require(type(owner_id) is int and type(observer_id) is int and owner_id >= 0 and observer_id >= 0 and owner_id != observer_id, 'Distinct native owner/observer identities missing')
    duration = one('server', 'START', scenes[0], authority_specs[0]['request']+1).get('duration')
    require(duration in (8200,10200), 'Unsupported native cruise phase bank')
    cruise_end = duration-2000
    phases = (('idle',0,1200,0),('acceleration',1200,3200,1),('cruise',3200,cruise_end,1),('braking',cruise_end,duration,0))
    failures, summaries = [], []
    role_differences = {role: [] for role in ROLES}
    role_incomparable = {role: [] for role in ROLES}
    previous_end = -1
    for scene_index, name in enumerate(scenes):
        spec = one('server', 'SCENE', name); target = one('server', 'TARGET', name)
        full = '-full-' in name
        require(spec.get('sceneIndex') == scene_index + 1 and spec.get('cartType') == SCALAR.TYPES[variant]
                and spec.get('female') is name.startswith('female-') and spec.get('full') is full
                and spec.get('ownerID') == owner_id and spec.get('observerID') == observer_id
                and type(spec.get('cartID')) is int and len(set(spec.get('clothes', []))) == 3
                and spec.get('cargoCount') == int(full) and (spec.get('cargoID', -1) >= 0 if full else spec.get('cargoID') == -1)
                and (spec.get('cargoWeight', -1) > 0 if full else spec.get('cargoWeight') == 0), 'Scene identity/outfit/cargo contract differs')
        require(SCALAR.finite(target.get('targetWeight')) and target['targetWeight'] >= 0
                and type(target.get('targetMax')) is int and target['targetMax'] > 0, 'Invalid native effective-weight target')
        base_request = spec.get('request')
        require(type(base_request) is int and base_request == scene_index * 8 + 1, 'Speed request sequence changed')
        for role in ROLES[1:]:
            local = one(role, 'SCENE', name)
            require(all(local.get(k) == spec.get(k) for k in ('cartID', 'ownerID', 'observerID', 'clothes', 'cargoID', 'cargoCount', 'cargoWeight', 'request', 'area', 'female', 'sandboxSpeedPenaltyMultiplier', 'cartScriptRunSpeedModifier')), role + ': authoritative scene identity differs')
        menus = rows('client1', 'MENU_DONE', name)
        server_menus = rows('server', 'MENU_DONE', name)
        routes = ['inventory', 'release', 'pickup', 'release', 'pickup', 'release', 'pickup', 'release']
        require([r.get('route') for r in menus] == routes and [r.get('route') for r in server_menus] == routes
                and [r.get('request') for r in menus] == list(range(base_request, base_request + 8))
                and [r.get('request') for r in server_menus] == list(range(base_request, base_request + 8)), 'Actual native menu transitions missing/duplicated')
        for row in menus + server_menus:
            require(row.get('cartID') == spec['cartID'] and row.get('ownerID') == owner_id and row.get('nativeStarted') is True
                    and row.get('nativeProgress') is True and SCALAR.finite(row.get('nativeMaxTime')) and row['nativeMaxTime'] > 0
                    and SCALAR.finite(row.get('nativeTime')) and row['nativeTime'] >= 0
                    and SCALAR.finite(row.get('nativeTerminalProgress')) and 0 <= row['nativeTerminalProgress'] <= 1
                    and row.get('nativeState') == 'completed' and isinstance(row.get('receiptToken'), str)
                    and re.fullmatch(r'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}', row['receiptToken'])
                    and type(row.get('receiptTransaction')) is int and -128 <= row['receiptTransaction'] <= 127 and row['receiptTransaction'] != 0
                    and type(row.get('receiptGeneration')) is int and row['receiptGeneration'] >= 0
                    and row.get('elapsed', -1) >= 200, 'Native menu lifecycle/duration was bypassed')
        require(all(all(a.get(key) == b.get(key) for key in ('receiptToken', 'receiptTransaction', 'receiptGeneration', 'nativeState'))
                    for a,b in zip(menus,server_menus)), 'Native menu completion receipt echo differs')
        for row in menus:
            types = row.get('actionTypes', '').split(',')
            allowed = {'ISCartEquipAction'} if row['route'] == 'inventory' else {'ISCartPickupAction', 'ToolkitWoodCartPickup', 'ISWalkToTimedActionF'} if row['route'] == 'pickup' else {'ISUnequipAction', 'ToolkitWoodCartSetdown', 'ToolkitWoodCartDrop'}
            require(types and set(types) <= allowed and not (set(types) == {'ISWalkToTimedActionF'}), 'Native speed action producer differs')
        measurements = {role: [] for role in ROLES}
        cruise_by_role = {role: [] for role in ROLES}
        for trial in range(1, 7):
            request = base_request + trial; mode = 'bare' if trial % 2 else 'cart'; gait = (trial - 1) // 2
            start = one('server', 'START', name, request); terminal = one('server', 'TRIAL_END', name, request)
            native = start.get('spec', {}); epoch = start.get('epoch')
            require(type(epoch) is int and epoch > previous_end and start['wall'] < epoch and start.get('duration') == duration
                    and start.get('trial') == trial and terminal['wall'] >= epoch + duration
                    and terminal.get('inputReleased') is True and native.get('targetWeight') == target['targetWeight']
                    and native.get('targetMax') == target['targetMax'], 'Native speed trial order/timing/weight authority differs')
            previous_end = terminal['wall']
            target_pose = spec['area']['owner']
            require(position_ready(start.get('state'), target_pose), 'Authoritative start position/heading unconfirmed')
            authority_arms = rows('server', 'ARMED', name, request)
            require(sorted(r.get('receivedActor') for r in authority_arms) == ['client1','client2'], 'Both native arming sources required')
            for actor in ('client1','client2'):
                arm = one(actor, 'ARMED', name, request)
                accepted = next(r for r in authority_arms if r['receivedActor'] == actor)
                require(position_ready(arm.get('state'), target_pose) and position_ready(accepted.get('state'), target_pose)
                        and arm.get('positionHold', -1) >= 300 and accepted.get('positionHold', -1) >= 300
                        and arm['wall'] <= accepted['wall'] <= start['wall'], actor + ': actual replicated start pose not settled')
            for role in ROLES:
                own = [r for r in rows(role, 'SAMPLE', name, request) if r.get('trial') == trial]
                require(own, role + ': missing native speed samples')
                times = [r['wall'] for r in own]
                require(times[0] <= epoch + 150 and times[-1] >= epoch + duration-150
                        and all(0 < b-a <= 250 for a,b in zip(times,times[1:])), role + ': incomplete native temporal coverage')
                for row in own:
                    require(row.get('ownerID') == owner_id and row.get('ownerUser') == 'client1' and row.get('cartID') == spec['cartID']
                            and row.get('cartType') == SCALAR.TYPES[variant] and row.get('cargoID') == spec['cargoID']
                            and row.get('cargoCount') == spec['cargoCount'] and abs(row.get('cargoWeight', -1)-spec['cargoWeight']) < .001
                            and row.get('female') is spec['female'] and row.get('wornCount') == 3 and row.get('mode') == mode
                            and row.get('gait') == gait and row.get('epoch') == epoch and row.get('elapsed') == row['wall']-epoch
                            and row.get('nativeActions') == 0 and SCALAR.finite(row.get('gameMultiplier')) and row.get('trueMultiplier') == 1 and row.get('fastForward') is False and row.get('localOwner') is (role == 'client1'), role + ': native sample identity/lifecycle changed')
                    require(all(SCALAR.finite(row.get(k)) for k in ('x', 'y', 'z', 'heading')) and abs(row['z']-7) < .25
                            and pad['minX']+2 < row['x'] < pad['minX']+61 and pad['minY']+2 < row['y'] < pad['minY']+61, role + ': nonfinite or outside-pad native sample')
                    if spec.get('cartScriptRunSpeedModifier') is not None:
                        require(SCALAR.finite(spec['cartScriptRunSpeedModifier']) and row.get('cartScriptRunSpeedModifier') == spec['cartScriptRunSpeedModifier'], role + ': actual script speed modifier differs')
                    held = spec['cartID'] if mode == 'cart' else -1
                    require(row.get('primaryID') == held and row.get('secondaryID') == held and row.get('worldCount') == int(mode == 'bare'), role + ': exact cart endpoint changed')
                    require(type(row.get('run')) is bool and type(row.get('sprint')) is bool, 'Native gait evidence missing')
                    if role == 'client2':
                        require(row.get('inventoryScope') == 'remote-hands-and-world' and 'inventoryWeight' not in row and 'ballastID' not in row, 'Observer invented remote inventory/weight authority')
                    else:
                        require(row.get('inventoryScope') == 'owner-inventory' and row.get('cartCount') == int(mode == 'cart')
                                and row.get('maxWeight') == target['targetMax'] and all(abs(row.get(k, -999)-target['targetWeight']) < .001 for k in ('inventoryWeight', 'capacityWeight'))
                                and row.get('ballastID') == (native.get('ballastID') if mode == 'bare' else -1)
                                and row.get('outfitIDs') == ','.join(sorted(map(str,spec['clothes'])))
                                and row.get('god') is False and row.get('unlimitedCarry') is False and row.get('unlimitedEndurance') is False
                                and row.get('skill') == 10 and abs(row.get('endurance', -1)-1) < 1e-6
                                and all(abs(row.get(k, -1)) < 1e-6 for k in STATS)
                                and all(abs(row.get(k, -1)) < .01 for k in ('injury', 'leftScratch', 'rightScratch', 'leftFracture', 'rightFracture')), role + ': unmatched native weight/outfit/health/stats')
                if role != 'server':
                    local_start = one(role, 'START', name, request); local_done = one(role, 'DONE', name, request)
                    require(local_start.get('epoch') == epoch and local_start['wall'] < epoch
                            and local_done.get('inputReleased') is True and local_done['wall'] >= epoch + duration, role + ': missing native start/input release')
                phase_rows = {}
                for phase, begin, end, drive in phases:
                    section = [r for r in own if r.get('phase') == phase]
                    require(section and section[0]['wall'] <= epoch+begin+150 and section[-1]['wall'] >= epoch+end-150
                            and all(begin <= r['elapsed'] < end for r in section), role + ': phase boundary coverage missing')
                    phase_rows[phase] = section
                    if role == 'client1':
                        require(all(r.get('drive') == drive and r.get('runKey') is bool(drive and gait == 1)
                                    and r.get('sprintKey') is bool(drive and gait == 2) for r in section), 'Native keyboard gait/control mismatch')
                cruise = phase_rows['cruise']
                comparison_issues = []
                if not all((r['run'], r['sprint']) == (gait == 1, gait == 2) for r in cruise):
                    comparison_issues.append('requested native gait not reached')
                    require(role != 'client1', 'client1: requested healthy native gait not reached')
                if role == 'client1':
                    require(all(r.get('motion') is (mode == 'cart') and r.get('steering') is (mode == 'cart')
                                and SCALAR.track_valid(r.get('tracks'), bare=mode == 'bare') for r in cruise), 'Bare/cart native controller or track contamination')
                    if mode == 'bare':
                        require(all(r.get('heldModels') == 'none|none' and r.get('nativeWeapon') != 'cart' for r in cruise), 'Bare native held-cart model remained')
                require(all(SCALAR.finite(r.get('mono')) for r in own) and all(0 < b['mono']-a['mono'] <= 250 for a,b in zip(own,own[1:])), role + ': nonmonotonic native clock')
                require(max(abs((b['mono']-a['mono'])-(b['wall']-a['wall'])) for a,b in zip(own,own[1:])) <= 5, role + ': wall/native clock drift')
                projected = cruise
                measurement = SCALAR.speed(projected, -3*math.pi/4)
                require(measurement['seconds'] > (cruise_end-3200)/1000-.5, 'Native cruise too short')
                if measurement['speedTilesPerSecond'] <= .02 or abs(measurement['lateralDistanceTiles']) > .08 or measurement['pathDistanceTiles']-measurement['projectedDistanceTiles'] > .1:
                    comparison_issues.append('blocked, curved, reversed or stationary cruise')
                halves = (projected[:len(projected)//2+1], projected[len(projected)//2:])
                half_speeds = [SCALAR.speed(part, -3*math.pi/4)['speedTilesPerSecond'] for part in halves]
                fit = cruise_fit(projected,-3*math.pi/4)
                if not fit['constantSpeedCompatible']:
                    comparison_issues.append('cruise curvature exceeds sample-noise estimate')

                measurement['endpointSpeedTilesPerSecond'] = measurement['speedTilesPerSecond']
                measurement['linearFit'] = fit
                if role == 'client1':
                    if abs(half_speeds[0]-half_speeds[1])/max(measurement['speedTilesPerSecond'], .02) > .03:
                        comparison_issues.append('owner cruise did not settle')
                    measurement['speedMethod'] = 'native-owner-displacement'
                else:
                    if not fit['speedPrecisionCompatible']: comparison_issues.append('network speed uncertainty exceeds parity tolerance')
                    measurement['speedTilesPerSecond'] = fit['speedTilesPerSecond']
                    measurement['speedMethod'] = 'native-network-linear-fit'
                tail = phase_rows['braking'][-5:]
                if any(r['run'] or r['sprint'] for r in tail) or math.dist((tail[0]['x'],tail[0]['y']),(tail[-1]['x'],tail[-1]['y'])) > .02:
                    comparison_issues.append('native braking did not settle')

                measurement.update(comparable=not comparison_issues, comparisonIssues=comparison_issues)
                if comparison_issues:
                    role_incomparable[role].append([name,trial,comparison_issues])
                pose_rows = [row for row in own if 'toolkitCartPose' in row]
                if role == 'server': measurement['diagnostics'] = rows(role,'DIAGNOSTIC',name,request)
                measurement['cartPoseObservation'] = dict(captured=bool(pose_rows), presentSamples=sum(bool(row['toolkitCartPose']) for row in pose_rows),
                    matchingCartSamples=sum(row.get('toolkitCartPoseCartID')==spec['cartID'] for row in pose_rows),
                    observedCartIDs=sorted(set(row.get('toolkitCartPoseCartID',-1) for row in pose_rows)),
                    firstRaw=pose_rows[0]['toolkitCartPose'] if pose_rows else None, lastRaw=pose_rows[-1]['toolkitCartPose'] if pose_rows else None)
                measurement.update(mode=mode, gait=('walk','run','sprint')[gait], trial=trial,
                    acceleration=SCALAR.speed(phase_rows['acceleration'],-3*math.pi/4),
                    braking=SCALAR.speed(phase_rows['braking'],-3*math.pi/4))
                measurements[role].append(measurement);cruise_by_role[role].append(cruise)
        pairs = []
        for role in ROLES:
            for index in range(0,6,2):
                bare, held = measurements[role][index:index+2];a,b = cruise_by_role[role][index:index+2]
                mismatches = []
                if role != 'client2':
                    for key in MATCH:
                        require(all(SCALAR.finite(r.get(key)) for r in a+b), 'Native speed scalar missing: '+key)
                        if max(abs(x[key]-y[key]) for x in a for y in b) > .002:
                            mismatches.append(key)
                ratio = held['speedTilesPerSecond']/bare['speedTilesPerSecond'] if bare['speedTilesPerSecond']>.02 else None
                comparable = bare['comparable'] and held['comparable']
                passed = ratio is not None and abs(ratio-1)<=SCALAR.TOLERANCE and not mismatches if comparable else None
                if comparable and not passed:
                    difference = [name, role, bare['gait'], 'paired cruise speed/state mismatch', ratio, mismatches]
                    role_differences[role].append(difference)
                    if role == 'client1':failures.append(difference)
                pairs.append(dict(actor=role,gait=bare['gait'],bareSpeedTilesPerSecond=bare['speedTilesPerSecond'],cartSpeedTilesPerSecond=held['speedTilesPerSecond'],cartToBareRatio=ratio,comparable=comparable,scalarDifferences=mismatches,pass_=passed))
        one('server','SCENE_CLEANUP',name)
        summaries.append(dict(scene=name,trials=measurements,pairs=pairs))
    final_request = len(SCENES)*8+1
    cleanup = one('server','CLEANUP')
    require(cleanup.get('request') == final_request and cleanup.get('floors') == 63*63 and cleanup.get('worldCount') == 0, 'Native owned floor/item cleanup missing')
    for role in ROLES:
        complete = one(role,'COMPLETE')
        require(complete.get('request') == final_request and complete.get('inputReleased') is True and complete.get('ownerID') == owner_id, role+': cleanup/input completion missing')
        if role != 'server':
            require(complete.get('floors') == 0 and complete.get('worldCount') == 0, role+': replicated owned cleanup missing')
    verdicts = {role: dict(status='failed' if role_differences[role] else 'inconclusive' if role_incomparable[role] else 'passed',
                           allPairsComparable=not role_incomparable[role], differences=role_differences[role], incomparableTrials=role_incomparable[role])
                for role in ROLES}
    owner_evaluated = any(pair['comparable'] for scene in summaries for pair in scene['pairs'] if pair['actor']=='client1')
    owner_verified = not failures and not role_incomparable['client1']
    return dict(speedParityVerified=owner_verified,ownerSpeedParityVerified=owner_verified,ownerSpeedParityEvaluated=owner_evaluated,
                comparisonComplete=not role_incomparable['client1'],decisiveActor='client1',roleVerdicts=verdicts,
                evidenceComplete=True,failures=failures,tolerance=SCALAR.TOLERANCE,
                cartVariant=variant,cruiseDurationMillis=cruise_end-3200,speedPolicy=policy,observedCharacterSex='female' if female else 'male',healthyControlsOnly=True,scenes=summaries,ownerID=owner_id,observerID=observer_id,
                geometryVerified=False,animationEquivalencePass=False,videoCaptured=False,
                scope='Fresh full-pack menu Host with the naturally created character, healthy empty/full bare/cart straight cruises at equal effective weight; native menu transitions, owner/observer/server identity, and owned cleanup. Owner native displacement decides gameplay parity; server/observer retain independent network verdicts and comparability. Acceleration/braking are reported separately; injury and visual qualification remain independent.')


def main():
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('run',type=Path);parser.add_argument('--output',type=Path,required=True)
    args=parser.parse_args();report=analyze(args.run);args.output.write_text(json.dumps(report,indent=2,allow_nan=False)+'\n')
    return 0 if report['speedParityVerified'] else 1


if __name__=='__main__':raise SystemExit(main())
