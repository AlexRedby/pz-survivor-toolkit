"""Opt-in, observation-only medical packet fixture beside the locked modpack."""
import os
from pathlib import Path
import shutil
import zipfile

from . import preparation_process

MOD = 'SyncVisualsTraceFixture'
SOURCE = 'tests/native_queue/contributions/visual-sync/src/net/alexredby/visualtrace/Main.java'


def enabled(selection):
    value = selection.get('options', {}).get('health_visual_trace', False)
    outfit = selection.get('options', {}).get('health_visual_outfit', False)
    if type(value) is not bool:
        raise ValueError('health_visual_trace must be a boolean')
    if type(outfit) is not bool or outfit and not value:
        raise ValueError('health_visual_outfit must be a boolean and requires health_visual_trace')
    if value and (selection.get('suite') != 'health' or selection.get('kind') != 'mp'
                  or selection.get('clients') != 2 or 'ZombieBuddy' not in selection.get('mods', [])
                  or MOD in selection.get('mods', [])):
        raise ValueError('health_visual_trace requires two-client MP health with ZombieBuddy and no selected trace fixture')
    return value


def sources(project, selection):
    return [Path(project) / SOURCE] if enabled(selection) else []


def stage(project, output, game, jdk, selection, runtime):
    if not enabled(selection):
        return
    build = Path(output) / 'health-visual-trace-build'
    classes = build / 'classes'
    classes.mkdir(parents=True)
    classpath = os.pathsep.join(str(Path(game) / jar) for jar in ('projectzomboid.jar', 'ZombieBuddy.jar'))
    compiler = Path(jdk) / 'bin' / ('javac.exe' if os.name == 'nt' else 'javac')
    preparation_process.run([str(compiler), '--release', '25', '-cp', classpath,
                             '-d', str(classes), str(Path(project) / SOURCE)],
                            check=True, capture_output=True, text=True, timeout=60)
    jar = build / (MOD + '.jar')
    with zipfile.ZipFile(jar, 'x') as archive:
        for path in sorted(classes.rglob('*.class')):
            archive.writestr(zipfile.ZipInfo(path.relative_to(classes).as_posix()), path.read_bytes(),
                             compress_type=zipfile.ZIP_DEFLATED)
    for role in runtime['roles'].values():
        root = Path(role['cache']) / 'mods' / MOD
        layer = root / '42'
        (root / 'common').mkdir(parents=True)
        (layer / 'media/java').mkdir(parents=True)
        (layer / 'mod.info').write_text(
            'name=Disposable medical visual packet observer\nid=' + MOD + '\nversion=0.0.1\n'
            'versionMin=42.22\nversionMax=42.22\nrequire=\\ZombieBuddy\n'
            'javaPkgName=net.alexredby.visualtrace\njavaJarFile=media/java/' + jar.name + '\n'
            'ZBVersionMin=2.3.4\n')
        shutil.copy2(jar, layer / 'media/java' / jar.name)
    runtime['fixture']['mods'].append(MOD)
