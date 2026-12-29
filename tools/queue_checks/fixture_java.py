"""Compile a single disposable Java observer into each isolated game profile."""
import os
from pathlib import Path
import shutil
import zipfile

from . import preparation_process


def stage(source, output, game, jdk, runtime, *, name, package, title, version='42.23'):
    classes = Path(output) / 'classes'
    classes.mkdir(parents=True)
    classpath = os.pathsep.join(str(Path(game) / jar) for jar in ('projectzomboid.jar', 'ZombieBuddy.jar'))
    preparation_process.run([str(Path(jdk) / 'bin/javac'), '--release', '25', '-cp', classpath,
                             '-d', str(classes), str(source)], check=True, capture_output=True, text=True, timeout=60)
    compiled = sorted(classes.rglob('*.class'))
    if not compiled:
        raise ValueError(f'{name} compilation produced no classes')
    jar = classes.parent / (name + '.jar')
    with zipfile.ZipFile(jar, 'x') as archive:
        for path in compiled:
            entry = zipfile.ZipInfo(path.relative_to(classes).as_posix())
            archive.writestr(entry, path.read_bytes(), compress_type=zipfile.ZIP_DEFLATED)
    runtime.setdefault('fixture', {}).setdefault('mods', []).append(name)
    for role in runtime['roles'].values():
        layer = Path(role['cache']) / 'mods' / name / '42'
        (layer / 'media/java').mkdir(parents=True)
        (layer / 'mod.info').write_text(f'name={title}\nid={name}\nversionMin={version}\n'
                                       f'require=\\ZombieBuddy\njavaPkgName={package}\n'
                                       f'javaJarFile=media/java/{jar.name}\n')
        shutil.copy2(jar, layer / 'media/java' / jar.name)
