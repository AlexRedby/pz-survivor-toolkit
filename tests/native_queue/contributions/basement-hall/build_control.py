"""Derive a disposable control from a current Java Patches build."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
from zipfile import ZipFile


ROOT = Path(__file__).resolve().parents[4]
PACKAGE = 'net/alexredby/pztoolkitjavapatches'
SOURCE = f'src/{PACKAGE}/BasementHallKey.java'
CLASS = f'{PACKAGE}/BasementHallKey.class'
JAR = Path('42/media/java/PZToolkitJavaPatches.jar')
MANIFEST = 'META-INF/pztoolkit-build-inputs.json'
CONTROL = 'META-INF/pztoolkit-basement-hall-control.json'


def build(candidate, output, game, jdk):
    candidate, output = candidate.resolve(), output.resolve()
    if output.exists() or output.is_relative_to(candidate) or candidate.is_relative_to(output):
        raise ValueError('Control needs a fresh output outside the candidate mod')
    source = (ROOT / 'JavaPatches' / SOURCE).read_bytes()
    original = b'public static final boolean SUPPORTED = BasementHallKeyLogic.SUPPORTED;'
    if source.count(original) != 1:
        raise ValueError('Review the current BasementHallKey feature gate')
    # Keep a nonconstant initializer. The candidate's unchanged nested advice
    # and room-lookup classes continue to read the same field at runtime.
    control_source = source.replace(original, b'public static final boolean SUPPORTED = Boolean.FALSE.booleanValue();')
    candidate_jar = candidate / JAR
    jar_bytes = candidate_jar.read_bytes()
    with ZipFile(candidate_jar) as archive:
        names = archive.namelist()
        if CONTROL in names or len(names) != len(set(names)):
            raise ValueError('Expected an ordinary Java Patches artifact')
        manifest = json.loads(archive.read(MANIFEST))
        if manifest.get('sources', {}).get(SOURCE) != hashlib.sha256(source).hexdigest():
            raise ValueError('Candidate hall source differs from the checkout')
        archive.getinfo(CLASS)
        with tempfile.TemporaryDirectory(dir=output.parent) as temp:
            scratch = Path(temp)
            java = scratch / 'BasementHallKey.java'
            java.write_bytes(control_source)
            subprocess.run([str(jdk / 'bin/javac'), '--release', '25', '-cp',
                            os.pathsep.join(map(str, (candidate_jar, game / 'projectzomboid.jar', game / 'ZombieBuddy.jar'))),
                            '-d', str(scratch), str(java)], check=True, timeout=60)
            staged = scratch / 'control-mod'
            shutil.copytree(candidate, staged)
            replacement = (scratch / CLASS).read_bytes()
            if replacement == archive.read(CLASS):
                raise ValueError('Control did not change the split-key gate')
            manifest['sources'][SOURCE] = hashlib.sha256(control_source).hexdigest()
            receipt = {'candidate_sha256': hashlib.sha256(jar_bytes).hexdigest(),
                       'replacement_sha256': hashlib.sha256(replacement).hexdigest()}
            with ZipFile(staged / JAR, 'w') as result:
                for entry in archive.infolist():
                    payload = (replacement if entry.filename == CLASS else
                               json.dumps(manifest, sort_keys=True).encode() if entry.filename == MANIFEST else
                               archive.read(entry))
                    result.writestr(entry, payload)
                result.writestr(CONTROL, json.dumps(receipt, sort_keys=True))
            info = staged / '42/mod.info'
            lines = info.read_text().splitlines()
            lines[0] = 'name=TEST ONLY - Toolkit Java Patches with basement hall split disabled'
            info.write_text('\n'.join(lines) + '\n')
            staged.rename(output)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('candidate', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--game', type=Path, required=True)
    parser.add_argument('--jdk', type=Path, required=True)
    args = parser.parse_args()
    build(args.candidate, args.output, args.game, args.jdk)
