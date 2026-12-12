"""Opt-in client compiler experiment. Both native roles must keep the original file."""
from pathlib import Path
import hashlib

HASHES = {
    'Control': '25c9d181b0fa17196aba08bd34c7bcd424630adaa60029d910359e636900cc21',
    'Optimized': '53b7080fc172be37a6320d588c21a6561d453613a30224e31bc01f7f223809c7',
}
TARGET = 'mods/NicksTurnOffFridges/common/media/lua/client/TurnOffFridges/TOF_Light.lua'
MARKER = '[FridgeTrial] '


def environment(selection, role):
    opts = selection.get('options', {})
    if 'fridge_trial' not in opts:
        return {}
    arm = opts['fridge_trial']
    if (arm not in ('Optimized', 'Control')
            or not {'NicksTurnOffFridges', 'PZToolkitJavaPatches', 'ZombieBuddy'} <= set(selection['mods'])):
        raise ValueError('fridge_trial needs a supported arm, the selected fridge mod and Java patches')
    return {'PZ_DRIVE_FRIDGE_ARM': arm} if role == 'client1' else {}


def verify(root, selection, client, server):
    arm = environment(selection, 'client1').get('PZ_DRIVE_FRIDGE_ARM')
    if MARKER in server:
        raise ValueError('Unexpected server fridge experiment')
    rows = [line.partition(MARKER)[2].strip() for line in client.splitlines() if MARKER in line]
    if not arm:
        if rows:
            raise ValueError('Unrequested fridge experiment')
        return None
    expected = f'verified arm={arm} sha256={HASHES[arm]}'
    if (not rows or any(row != expected for row in rows) or client.count('[TurnOffFridges/Light] loaded') != len(rows)
            or '[TurnOffFridges/Light] sweep failed' in client):
        raise ValueError('Missing or inconsistent client fridge compiler evidence')
    for role in ('client1', 'server'):
        path = Path(root) / role / TARGET
        if path.is_symlink() or hashlib.sha256(path.read_bytes()).hexdigest() != HASHES['Control']:
            raise ValueError('Changed native fridge source on ' + role)
    return dict(arm=arm, source_sha256=HASHES['Control'], compiler_sha256=HASHES[arm], loads=len(rows))
