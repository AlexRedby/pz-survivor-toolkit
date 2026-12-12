"""Stage a checked TOF experiment in a new private native-test pack."""
import argparse
import copy
import hashlib
import json
from pathlib import Path
import shutil
import sys

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'tools'))
from queue_checks import mod_inputs, pack

MOD = 'NicksTurnOffFridges'
LUA = 'common/media/lua/'
LIGHT = LUA + 'client/TurnOffFridges/TOF_Light.lua'
SOURCES = (LIGHT, LUA + 'client/TurnOffFridges/TOF_Client.lua',
           LUA + 'shared/TurnOffFridges/TOF_Core.lua')
STOCK_SHA = '25c9d181b0fa17196aba08bd34c7bcd424630adaa60029d910359e636900cc21'
SKIP_SHA = '53b7080fc172be37a6320d588c21a6561d453613a30224e31bc01f7f223809c7'


def checked_bytes(check, lock, files):
    result = json.loads((check / 'result.json').read_text())
    receipt = result['receipt']
    if (not result['vectors'] or result['relevant_compilation_in_measurement']
            or receipt['parameters']['candidate'] != 'skip-empty'
            or receipt['game_jar_sha256'] != lock['game_sha256']
            or any(receipt['upstream'][Path(k).name] != files[k] for k in SOURCES)):
        raise ValueError('Native check does not match the selected pack')
    data = (check / 'candidate/TOF_Light.lua').read_bytes()
    if (files[LIGHT] != STOCK_SHA or receipt['candidate_sha256'] != SKIP_SHA
            or hashlib.sha256(data).hexdigest() != SKIP_SHA):
        raise ValueError('Unsupported upstream or candidate source')
    return data


def stage(game, lock, check, output):
    original = pack.read(lock)
    roots = pack.validate(lock, ROOT, game, [m['id'] for m in original['mods']])
    if output.exists() or any(output.is_relative_to(Path(p).resolve())
                              for p in (game, check, *roots.values())):
        raise ValueError('Provide a fresh output directory outside all sources')
    expected = copy.deepcopy(original)
    target = next((m for m in expected['mods'] if m['id'] == MOD), None)
    if not target:
        raise ValueError('Missing ' + MOD)
    data = checked_bytes(check, original, target['files'])
    output.mkdir(parents=True)
    source, dest = Path(roots[MOD]), output / MOD
    for path in mod_inputs.files(source):
        relative = path.relative_to(source)
        item = dest / relative
        item.parent.mkdir(parents=True, exist_ok=True)
        if relative.as_posix() == LIGHT:
            item.write_bytes(data)
        else:
            shutil.copyfile(path, item)
    roots[MOD] = target['source'] = str(dest)
    target['files'][LIGHT] = SKIP_SHA
    pending = output / 'pending.json'
    if pack.create(ROOT, pending, game, overrides=roots) != expected:
        raise ValueError('Unexpected pack delta outside the verified sweep replacement')
    pending.rename(output / 'locked.json')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for key in ('game', 'lock', 'check', 'output'):
        parser.add_argument('--' + key, type=lambda s: Path(s).resolve(), required=True)
    args = parser.parse_args()
    stage(**vars(args))
    print(args.output / 'locked.json')
