#!/usr/bin/env python3
"""Compare exact-source native Kahlua cache reachability after a long route.

This diagnostic reports settled JVM heap and deep cache-reachable bytes,
separately from thread allocation. It does not measure gameplay latency or
compute heap dominators. Only private copied inputs and outputs are modified.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run(command, cwd, log):
    result = subprocess.run(list(map(str, command)), cwd=cwd, text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=240)
    log.write_text(result.stdout)
    if result.returncode:
        raise RuntimeError(f'Command failed ({result.returncode}); see {log}')
    return result.stdout


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for key in ('game', 'jdk', 'stock', 'candidate', 'output'):
        parser.add_argument('--' + key, type=Path, required=True)
    parser.add_argument('--steps', type=int, default=2000)
    parser.add_argument('--resource-wait', type=int, default=300)
    args = parser.parse_args()
    if not 1 <= args.steps <= 4000 or not 0 <= args.resource_wait <= 900:
        parser.error('out-of-range bounded workload')
    game, jdk, stock, candidate, out = (getattr(args, key).resolve()
                                      for key in ('game', 'jdk', 'stock', 'candidate', 'output'))
    if out.exists() or any(out == source or source in out.parents for source in (game, stock, candidate)):
        parser.error('output must be a new directory outside inputs')
    out.mkdir(parents=True)
    for name in ('work', 'classes', 'client1', 'home'):
        (out / name).mkdir()
    sources = ('TOF_Core.lua', 'TOF_Light.lua', 'TOF_Client.lua')
    for mode, source in (('stock', stock), ('candidate', candidate)):
        (out / mode).mkdir()
        for name in sources:
            shutil.copyfile(source / name, out / mode / name)
        shutil.copyfile(HERE / 'fixture.lua', out / mode / 'fixture.lua')
    for name in ('TOF_Core.lua', 'TOF_Client.lua'):
        if sha(out / 'stock' / name) != sha(out / 'candidate' / name):
            parser.error('control inputs differ: ' + name)
    shutil.copyfile(game / 'stdlib.lua', out / 'work' / 'stdlib.lua')
    for name in ('FridgeCacheCheck.java', 'fixture.lua', 'retained.py'):
        shutil.copyfile(HERE / name, out / name)
    native = game / 'projectzomboid.jar'
    receipt = {'research_only': True, 'steps_per_phase': args.steps,
               'phases': ['outbound', 'return', 'previously_unloaded_now_available', 'return_available'],
               'game_jar_sha256': sha(native), 'stdlib_sha256': sha(game / 'stdlib.lua'),
               'inputs': {mode: {name: sha(out / mode / name) for name in (*sources, 'fixture.lua')}
                          for mode in ('stock', 'candidate')},
               'harness': {name: sha(HERE / name) for name in ('FridgeCacheCheck.java', 'fixture.lua', 'retained.py')},
               'limitations': ['Native Kahlua with explicit world doubles, not gameplay.',
                               'Cache-reachable size is not exclusive retained size from heap dominators.',
                               'Immutable numeric/boolean leaves may have other owners; structural bytes exclude them.',
                               'Settled whole-heap deltas include VM/fixture effects and GC granularity.',
                               'Allocated bytes are cumulative thread allocation, not surviving bytes.']}
    (out / 'receipt.json').write_text(json.dumps(receipt, indent=2) + '\n')
    sys.path.insert(0, str(ROOT / 'tools'))
    from queue_checks import admission
    selection = {'kind': 'sp', 'clients': 1, 'suite': 'fridge-cache-retained',
                 'resources': {'heap_mib': 256, 'native_mib': 256, 'cpu_per_instance': 1.0, 'exclusive': True}}
    runtime = {'roles': {'client1': {'cache': str(out / 'client1')}}}
    with admission.acquire(out, selection, runtime, args.resource_wait) as resources:
        (out / 'admission.json').write_text(json.dumps(resources, indent=2) + '\n')
        run([jdk / 'bin/javac', '--release', '25', '-cp', native, '-d', out / 'classes',
             out / 'FridgeCacheCheck.java'], out / 'work', out / 'compile.log')
        (out / 'agent.mf').write_text('Premain-Class: FridgeCacheCheck\n\n')
        run([jdk / 'bin/jar', '--create', '--file', out / 'agent.jar', '--manifest', out / 'agent.mf',
             '-C', out / 'classes', '.'], out / 'work', out / 'agent-build.log')
        base = [jdk / 'bin/java', '-Xms256m', '-Xmx256m', '-XX:+UseSerialGC',
                '-Djava.awt.headless=true', '-Duser.home=' + str(out / 'home'),
                '--add-opens=java.base/java.util=ALL-UNNAMED',
                '--add-opens=java.base/java.lang=ALL-UNNAMED',
                '-javaagent:' + str(out / 'agent.jar'),
                '-cp', os.pathsep.join(map(str, (out / 'classes', native))), 'FridgeCacheCheck']
        checks, rows = {}, {}
        for mode in ('stock', 'candidate'):
            checked = run([*base, out / mode], out / 'work', out / (mode + '-check.log'))
            checks[mode] = [line for line in checked.splitlines() if line.startswith('VECTOR ')]
            log = run([*base, out / mode, '--retained', args.steps], out / 'work', out / (mode + '.log'))
            rows[mode] = [json.loads(line.removeprefix('RETAINED ')) for line in log.splitlines()
                          if line.startswith('RETAINED ')]
            if len(rows[mode]) != 4:
                raise RuntimeError('missing retained checkpoints: ' + mode)
            print('PASS ' + mode, flush=True)
        if not checks['stock'] or checks['stock'] != checks['candidate']:
            raise RuntimeError('semantic check mismatch')
        for before, after in zip(rows['stock'], rows['candidate']):
            if any(before[key] != after[key] for key in ('phase', 'steps', 'vector', 'negative_cells')):
                raise RuntimeError('route/revisit lookup parity mismatch')
        result = {'receipt': receipt, 'checks': checks, 'rows': rows,
                  'cache_reachable_delta_bytes': [b['cache']['reachable_bytes'] - a['cache']['reachable_bytes']
                                                  for a, b in zip(rows['stock'], rows['candidate'])]}
        (out / 'result.json').write_text(json.dumps(result, indent=2) + '\n')
    print('FRIDGE_CACHE_RETAINED_PASS ' + str(out / 'result.json'))


if __name__ == '__main__':
    main()
