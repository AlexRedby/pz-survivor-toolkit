"""Build a private, source-locked Better Containers inventory import trial."""
import argparse
import copy
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(ROOT / 'tools'))
from queue_checks import mod_inputs, pack

MOD = 'EURY_CONTAINERS'
LAYER = '42.21'
BASE = LAYER + '/media/lua/'
CONTROLS = BASE + 'client/BetterContainers/Proximity/Proximity_ISLootWindowContainerControls.lua'
POLICY = BASE + 'shared/BetterContainers/Permissions.lua'
PINS = {
    CONTROLS: 'b8d6018ee316263c1317bd895ca191ccaf4d14548dda9caaf61f23910d1ea23c',
    BASE + 'client/BetterContainers/Proximity.lua': 'cc4838096861abdf9051dbb666c5155932756c4923532554255c08389ab0074f',
    BASE + 'client/BetterContainers/_Options.lua': '6891e08e77f05f7551dd7538a39aaa65fafd42a91b1bb3fc2427e4488a904679',
    POLICY: '27def55fa7ed50eda0554f0c5d248ee37352066f663f3e1c16cfed529e97b409',
}


def candidate(stock):
    if hashlib.sha256(stock).hexdigest() != PINS[CONTROLS]:
        raise ValueError('Unreviewed inventory refresh source')
    # Proximity already imports this same table. Keep the public function
    # lookup and all permission queries live, even on ignored event phases.
    call = b'require("BetterContainers/_Options")'
    register = b'    Events.OnRefreshInventoryWindowContainers.Add('
    if stock.count(call) != 1 or stock.count(register) != 1:
        raise ValueError('Expected one options lookup and one event registration')
    return stock.replace(call, b'Options').replace(register, b'    local Options = ' + call + b'\r\n' + register)


def stage(game, jdk, lock, output):
    original = pack.read(lock)
    roots = pack.validate(lock, ROOT, game, [m['id'] for m in original['mods']])
    if output.exists() or any(output.is_relative_to(Path(p).resolve()) for p in (game, jdk, *roots.values())):
        raise ValueError('Choose a new private directory outside the sources')
    expected = copy.deepcopy(original)
    target = next((m for m in expected['mods'] if m['id'] == MOD), None)
    if (not target or target['selected_layer'] != LAYER
            or any(target['files'].get(file) != sha for file, sha in PINS.items())):
        raise ValueError('Better Containers layer or dependencies changed')
    source = Path(roots[MOD])
    data = candidate((source / CONTROLS).read_bytes())
    dest = output / MOD
    work = output / 'check'
    work.mkdir(parents=True)
    (work / 'home').mkdir()
    shutil.copyfile(game / 'stdlib.lua', work / 'stdlib.lua')
    (work / 'candidate.lua').write_bytes(data)
    subprocess.run([jdk / 'bin/javac', '--release', '25', '-cp', game / 'projectzomboid.jar',
                    '-d', work, HERE / 'ContainerPermissionsCheck.java'], cwd=work, check=True, timeout=60)
    cp = os.pathsep.join(map(str, (work, game / 'projectzomboid.jar')))
    subprocess.run([jdk / 'bin/java', '-Djava.awt.headless=true', '-Duser.home=' + str(work / 'home'),
                    '-cp', cp, 'ContainerPermissionsCheck', '--refresh', source / POLICY,
                    source / CONTROLS, work / 'candidate.lua', HERE / 'refresh.lua'],
                   cwd=work, check=True, timeout=60)
    for path in mod_inputs.files(source):
        relative = path.relative_to(source)
        item = dest / relative
        item.parent.mkdir(parents=True, exist_ok=True)
        if relative.as_posix() == CONTROLS:
            item.write_bytes(data)
        else:
            shutil.copyfile(path, item)
    roots[MOD] = target['source'] = str(dest)
    target['files'][CONTROLS] = hashlib.sha256(data).hexdigest()
    pending = output / 'pending.json'
    if pack.create(ROOT, pending, game, overrides=roots) != expected:
        raise ValueError('Unexpected pack delta outside the inventory refresh import')
    pending.rename(output / 'locked.json')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for key in ('game', 'jdk', 'lock', 'output'):
        parser.add_argument('--' + key, type=lambda s: Path(s).resolve(), required=True)
    args = parser.parse_args()
    stage(**vars(args))
    print(args.output / 'locked.json')
