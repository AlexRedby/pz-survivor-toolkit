"""Disposable SP migration vector for the Quartermaster seed and reload pair."""
from pathlib import Path

from . import craft_wishlist


WORLD = 'QueueStartup'
MOD = Path('mod_storage/pzsurvivortoolkit')
PRESETS = {
    'QuartermasterPresets.txt': (
        'return {Archive={cats={literatureReadable=true},items={["Old label"]=true},'
        'gen=41,rev=7,createdBy="reader"}}\n'),
    'PZSTQuartermasterTagRules.txt': (
        'return {Archive={cats={["category:literatureReadable"]=true},items={},gen=41}}\n'),
}
# The interrupted peer must not hide the older, complete list.
OLD = {
    'a.txt': 'PZSW\t1\t7\nL\tlocal\t2\t\nE\tBase.Hammer\t3\t0\nE\tBase.Nails\t1\t1\nEND\t7\t268429812\n',
    'b.txt': 'incomplete peer\n',
}


def _paths(cache):
    legacy = craft_wishlist._legacy_store_prefix(cache, WORLD, sandbox=True)
    current = craft_wishlist._store_prefix(cache, WORLD, sandbox=True)
    scoped = cache / MOD / current.relative_to(cache / 'Lua')
    return legacy, scoped


def _identity(cache):
    return str(cache / 'Saves/Sandbox' / WORLD).encode('utf-16-be').hex()


def _checked(cache, path):
    current = cache
    for part in path.relative_to(cache).parts:
        current = current / part
        if current.is_symlink():
            raise ValueError('Legacy profile requires regular paths in the disposable cache')
    if path.exists() and not path.is_file():
        raise ValueError('Expected a regular legacy profile file')
    return path


def _write(cache, path, text):
    _checked(cache, path).parent.mkdir(parents=True, exist_ok=True)
    with path.open('xb') as stream:
        stream.write(text.encode('utf-8'))


def _seal(body, generation):
    # This fixture has an ASCII payload. The encoded world is ASCII even for non-BMP paths.
    digest = 0
    for byte in body.encode('ascii'):
        digest = (digest * 33 + byte) % 2147483647
    return body + f'END\t{generation}\t{digest}\n'


def _journal(source, destination, slot):
    # Preserve the actual seed's order and payload. Only the exact save binding
    # and its checksum may change when the runner allocates a different cache.
    path = _checked(source, _paths(source)[1] / slot)
    text = path.read_bytes().decode('ascii')
    lines = text.splitlines(keepends=True)
    generation, revision, amount = (8, 2, 3) if slot == 'a.txt' else (9, 3, 4)
    if (len(lines) != 6 or lines[0] != f'PZSW\t3\t{generation}\n'
            or lines[1] != f'I\t{_identity(source)}\n' or lines[2] != f'L\tlocal\t{revision}\t\n'
            or set(lines[3:5]) != {f'E\tBase.Hammer\t{amount}\t0\n', 'E\tBase.Nails\t1\t1\n'}
            or text != _seal(''.join(lines[:-1]), generation)):
        raise ValueError('Invalid Wishlist seed journal, world binding or checksum')
    lines[1] = f'I\t{_identity(destination)}\n'
    return _seal(''.join(lines[:-1]), generation)


def wishlist_sources(cache):
    return [_checked(cache, root / slot) for root in _paths(cache) for slot in OLD]


def stage(cache, seed=None):
    legacy, current = _paths(cache)
    if seed is None:
        for name, text in PRESETS.items():
            _write(cache, cache / 'Lua' / name, text)
    for slot, sample in OLD.items():
        text = sample if seed is None else _checked(seed, _paths(seed)[0] / slot).read_text()
        if text != sample:
            raise ValueError('Wishlist legacy file changed')
        _write(cache, legacy / slot, text)
        if seed is not None:
            _write(cache, current / slot, _journal(seed, cache, slot))


def verify(cache, text, stores, seed=None):
    legacy, current = _paths(cache)
    if text.count('[QM_PRESET] LEGACY archive=41 wishlist=3 preserved=true') != 1:
        raise ValueError('Missing or repeated legacy profile assertions')
    for name, sample in PRESETS.items():
        if _checked(cache, cache / 'Lua' / name).read_bytes() != sample.encode():
            raise ValueError('Quartermaster legacy file changed')
    for slot, sample in OLD.items():
        if _checked(cache, legacy / slot).read_bytes() != sample.encode():
            raise ValueError('Wishlist legacy file changed')
        if _checked(cache, current / slot).read_bytes() != _journal(seed or cache, cache, slot).encode():
            raise ValueError('Wishlist reload did not preserve the seed')
    if {path.parent for path in stores if path.name.startswith('PZSTQuartermasterPresets_')} != {MOD}:
        raise ValueError('Quartermaster did not save its snapshots under the Toolkit mod ID')
