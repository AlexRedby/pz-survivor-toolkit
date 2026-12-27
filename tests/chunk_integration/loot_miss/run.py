"""Check the B42.23.0 nested bin experiment in disposable JVMs. No install or timing.

Pass the game's Java directory with --game and the JDK 25 root with --jdk.
The agent is built and loaded only in temporary test processes. The test
compares RNG continuation with stock and checks individual roll decisions
against a shadow run. Real factory and event behavior need a loaded world.
"""
import argparse
import hashlib
import os
from pathlib import Path
import subprocess
import tempfile
import zipfile

# Pin the code behind the bound, lookup, removal list and RNG independent
# of native libraries and JAR packaging. The agent also checks the loaded
# ItemPickerJava bytes at its only call site.
NATIVE_CLASSES = (
    "zombie/GameTime",
    "zombie/SandboxOptions",
    "zombie/config/IntegerConfigOption",
    "zombie/config/DoubleConfigOption",
    "zombie/core/random/Rand",
    "zombie/core/random/RandAbstract",
    "zombie/core/random/RandStandard",
    "zombie/inventory/InventoryItem",
    "zombie/inventory/ItemContainer",
    "zombie/inventory/ItemPickerJava",
    "zombie/inventory/ItemPickerJava$ItemPickerItem",
    "zombie/inventory/ItemPickerJava$ItemPickerContainer",
    "zombie/inventory/types/InventoryContainer",
    "zombie/scripting/objects/Item",
    "zombie/scripting/objects/ScriptModule",
    "zombie/scripting/ScriptManager",
    "zombie/scripting/ScriptBucket",
    "zombie/scripting/ScriptBucketCollection",
)
NATIVE_SHA256 = "03eeb1c9b26f7d2e3ae2274e447d11a9846969e4bceee0eaade27345e363667e"


def check_inputs(path):
    digest = hashlib.sha256()
    with zipfile.ZipFile(path) as game:
        for name in NATIVE_CLASSES:
            digest.update(hashlib.sha256(game.read(name + ".class")).digest())
    if digest.hexdigest() != NATIVE_SHA256:
        raise ValueError("Unreviewed native inputs. Recheck the B42.23.0 loot and RNG code before updating the test.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--game", type=Path, required=True)
    parser.add_argument("--jdk", type=Path, required=True)
    args = parser.parse_args()
    game = args.game.resolve(strict=True)
    jdk = args.jdk.resolve(strict=True) / "bin"
    source = Path(__file__).resolve().parent
    libraries = [game / "projectzomboid.jar", game / "ZombieBuddy.jar"]
    if not all(name.is_file() for name in libraries):
        parser.error("Expected projectzomboid.jar and ZombieBuddy.jar")
    check_inputs(libraries[0])

    with tempfile.TemporaryDirectory(prefix="pz-miss-") as tmp:
        base = Path(tmp).resolve()
        classes, agent = base / "classes", base / "check.jar"
        classes.mkdir()

        env = os.environ.copy()
        for key in ("JAVA_TOOL_OPTIONS", "JDK_JAVA_OPTIONS", "_JAVA_OPTIONS"):
            env.pop(key, None)

        def run(*cmd):
            result = subprocess.run(cmd, cwd=base, text=True, env=env, timeout=90, stdout=subprocess.PIPE,
                                    stderr=subprocess.STDOUT, errors="replace")
            if result.returncode:
                raise RuntimeError(result.stdout[-3000:])
            return result.stdout.splitlines()

        def java(mode):
            home = base / mode
            home.mkdir()
            cp = [agent, *libraries]
            hook = [] if mode == "stock" else [f"-javaagent:{agent}={mode}"]
            return run(jdk / "java", *hook, f"-Dpz.test.jar={libraries[0]}", "-Xmx384m",
                       "-XX:ActiveProcessorCount=1", "-Djava.awt.headless=true",
                       "-Dzomboid.steam=0", f"-Djava.library.path={game}", f"-Duser.home={home}",
                       f"-Dpz.test.cache={home / 'cache'}", "-cp", os.pathsep.join(map(str, cp)),
                       "toolkit.lootmiss.BagMissCheck", mode)

        run(jdk / "javac", "-proc:none", "--release", "25", "-cp", os.pathsep.join(map(str, libraries)),
            "-d", classes, source / "BagAgent.java", source / "BagMiss.java", source / "BagMissCheck.java")
        with zipfile.ZipFile(agent, "x") as jar:
            jar.writestr("META-INF/MANIFEST.MF", "Manifest-Version: 1.0\nPremain-Class: toolkit.lootmiss.BagAgent\n\n")
            for file in sorted(classes.rglob("*.class")):
                jar.write(file, file.relative_to(classes).as_posix())
        reference = None
        coverage = None
        for mode in ("stock", "shadow", "candidate"):
            lines = java(mode)
            outcomes = [line for line in lines if line.startswith("VECTOR ")]
            visits = [line for line in lines if line.startswith(f"BAG_CHECK {mode} ")]
            branches = [line for line in lines if line.startswith("COVERAGE ")]
            if not outcomes or len(visits) != 1 or len(outcomes) != len(branches):
                raise RuntimeError(f"No complete result for {mode}")
            if reference is None:
                reference = outcomes
            elif outcomes != reference:
                raise RuntimeError(f"Native roll outcome or RNG continuation changed in {mode}")
            if mode == "shadow":
                coverage = branches
            if mode == "candidate" and coverage != branches:
                raise RuntimeError("The candidate did not exercise the same branches as the shadow")
        print("Bag miss check passed on isolated native rolls")


if __name__ == "__main__":
    main()
