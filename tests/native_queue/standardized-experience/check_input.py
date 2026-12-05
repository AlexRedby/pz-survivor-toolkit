"""Compile and execute installed-target weaving checks without starting the game."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile
import zipfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--game', type=Path, required=True)
    parser.add_argument('--jdk', type=Path, required=True)
    parser.add_argument('--jar', type=Path, help='write the exact checked input class bytes for native staging')
    args = parser.parse_args()
    here = Path(__file__).resolve().parent
    jars = [args.game.resolve() / name for name in ('projectzomboid.jar', 'ZombieBuddy.jar')]
    with tempfile.TemporaryDirectory(prefix='stexperience-input-check-') as temporary:
        root = Path(temporary)
        classes = root / 'classes'
        classes.mkdir()
        classpath = os.pathsep.join(map(str, jars))
        subprocess.run([str(args.jdk / 'bin/javac'), '--release', '25', '-cp', classpath,
            '-d', str(classes), str(here / 'java/Main.java'), str(here / 'java/WovenInputChecks.java')], check=True)
        agent = root / 'InputChecksAgent.jar'
        with zipfile.ZipFile(agent, 'x', zipfile.ZIP_DEFLATED) as archive:
            archive.writestr('META-INF/MANIFEST.MF', 'Manifest-Version: 1.0\nPremain-Class: net.alexredby.stexperienceinput.WovenInputChecks\nCan-Redefine-Classes: true\nCan-Retransform-Classes: true\n\n')
            for path in sorted(classes.rglob('WovenInputChecks*.class')):
                archive.write(path, path.relative_to(classes).as_posix())
        environment = {key: value for key, value in os.environ.items()
                       if key not in ('JAVA_TOOL_OPTIONS', 'JDK_JAVA_OPTIONS', '_JAVA_OPTIONS', 'CLASSPATH')}
        subprocess.run([str(args.jdk / 'bin/java'), '-Xverify:all', '-Xmx256m', '-Djava.awt.headless=true',
            '-Duser.home=' + str(root / 'home'), '-javaagent:' + str(agent), '-cp',
            os.pathsep.join([str(classes), classpath]), 'net.alexredby.stexperienceinput.WovenInputChecks'],
            check=True, env=environment, cwd=root)
        if args.jar:
            args.jar.parent.mkdir(parents=True, exist_ok=True)
            with zipfile.ZipFile(args.jar, 'x', zipfile.ZIP_DEFLATED) as archive:
                for path in sorted(classes.rglob('Main*.class')):
                    archive.write(path, path.relative_to(classes).as_posix())


if __name__ == '__main__':
    main()
