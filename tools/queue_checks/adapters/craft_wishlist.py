"""Run the preserved crafting/wishlist stages without replacing their assertions."""
import json
from pathlib import Path
import re
import shutil


COUNTS = {"crafting-plans": {"crafting": 20, "ui": 28, "alternatives": 23},
          "shared-wishlist": {"full": 33, "standalone": 26, "visual": 11, "reload": 5}}
HELPERS = {"crafting-plans": "CraftPlanTest", "shared-wishlist": "WishlistTest"}
PROJECT = Path(__file__).resolve().parents[3]
FULL_MODS = ["NeatUI_Framework", "CleanUI", "PZSurvivorToolkit", "EURY_CONTAINERS", "Neat_Crafting", "Project_Cook", "Neat_Building_UIOnly"]
NATIVE_STARTUP_MODS = ["ZombieBuddy", "PZToolkitJavaPatches", "PZSurvivorToolkit"]


def definitions():
    result = {}
    for suite, counts in COUNTS.items():
        cases = [{"id": case, "producer": "preserved-" + suite, "capability": case,
                  "kinds": ["mp"], "modes": ["toolkit"] if suite == "crafting-plans" else ["toolkit", "native"],
                  "preserved_stages": count} for case, count in counts.items()]
        if suite == "shared-wishlist":
            for case in cases:
                case["default_mods"] = FULL_MODS if case["id"] == "full" else ["PZSurvivorToolkit"]
        defaults = ["PZSurvivorToolkit"]
        if suite == "crafting-plans":
            defaults = ["NeatUI_Framework", "PZSurvivorToolkit", "Neat_Crafting"]
        result[suite] = {"status": "ready", "native_validation": "not-run", "adapter": "craft_wishlist", "clients": 2,
                         "default_mods": defaults, "cases": cases,
                         "limits": ["MP callback-driven assertions; physical input and visual screenshot review remain separate."]}
    return result


def validate_selection(selection):
    suite = selection["suite"]
    if selection["kind"] != "mp":
        raise ValueError("Preserved crafting/wishlist fixtures require two-client MP")
    if selection.get("clients", 2) != 2:
        raise ValueError("Preserved crafting/wishlist fixtures require exactly two clients")
    cases = selection["cases"]
    if not cases or len(cases) != len(set(cases)) or any(case not in COUNTS[suite] for case in cases):
        raise ValueError("Choose a unique nonempty preserved scenario subset")
    integrated_session = suite == "shared-wishlist" and set(cases) == {"visual", "full"}
    if suite == "shared-wishlist" and len(cases) > 1 and set(cases) not in ({"visual", "standalone"}, {"visual", "full"}):
        raise ValueError("Wishlist grouped cases require visual with standalone or full; reload requires a separate isolated lifecycle")
    if suite == "shared-wishlist" and selection.get("options", {}).get("mp_host"):
        if "reload" in cases:
            raise ValueError("Wishlist reload requires the separate-server seed lifecycle; menu Host is unsupported")
        if selection.get("languages") != ["EN", "RU"]:
            raise ValueError("Wishlist menu Host requires client1 EN and client2 RU")
    if selection["ports"][1] != selection["ports"][0] + 1:
        raise ValueError("Preserved fixtures require an adjacent UDP port")
    case = selection["cases"][0]
    mods = selection["mods"]
    options = selection.get("options", {})
    startup_fixes = options.get("native_startup_fixes", False)
    if type(startup_fixes) is not bool:
        raise ValueError("native_startup_fixes must be boolean")
    if startup_fixes and (suite != "shared-wishlist" or not set(cases) <= {"visual", "standalone"}):
        raise ValueError("Native startup qualification supports only Wishlist visual/standalone")
    if "PZSurvivorToolkit" not in mods:
        raise ValueError("Preserved fixtures require PZSurvivorToolkit")
    if suite == "crafting-plans":
        if selection["mode"] != "toolkit":
            raise ValueError("Craft plan operations require the toolkit queue API")
        for required in ("PZSurvivorToolkit", "NeatUI_Framework", "Neat_Crafting"):
            if required not in mods:
                raise ValueError("Craft plan dependency missing: " + required)
    elif not integrated_session and case in ("standalone", "visual", "reload"):
        if startup_fixes:
            if mods != NATIVE_STARTUP_MODS or options.get("preload_toolkit_fonts") is not True:
                raise ValueError("Native startup qualification requires exact native-fix mods and explicit early fonts")
        elif mods != ["PZSurvivorToolkit"]:
            raise ValueError("Wishlist standalone/visual/reload requires only PZSurvivorToolkit")
        if case == "reload":
            _seed_path(selection)
    else:
        for required in FULL_MODS:
            if required not in mods:
                raise ValueError("Wishlist full integration missing: " + required)


def validate(selection):
    validate_selection(selection)
    if selection['suite'] == 'shared-wishlist' and selection['cases'] == ['reload']:
        _seed(selection)


def sources(project, selection):
    source = Path(project) / "tests/native_queue/contributions" / selection["suite"]
    paths = sorted(path for path in source.rglob("*") if path.is_file() and path.suffix in (".py", ".lua", ".json"))
    paths.append(Path(project) / "tests/native_queue/support/QueueFixtureWorldCleanup.lua")
    if selection["suite"] == "shared-wishlist" and selection.get("options", {}).get("mp_host"):
        paths.append(Path(project) / "tests/native_queue/startup/client/ZZStartup.lua")
    if selection["suite"] == "shared-wishlist" and selection["cases"] == ["reload"]:
        seed, state = _seed(selection)
        paths.append(Path(project) / "tests/native_queue/support/QueueWishlistRestore.lua")
        paths += [seed / name for name in ("selection.json", "runtime.json", "execution.json", "report.json", "source-manifest.json", "snapshot-hashes.json")]
        paths += [seed / (role + "-launch.log") for role in ("server", "client1", "client2")]
        paths += [path for path in state if path.is_file()]
    if len(selection["cases"]) > 1:
        paths += [Path(project) / "tests/native_queue/support" / name
                  for name in ("QueueFixtureSession.lua", "QueueCraftSession.lua")]
    return paths


def ordered_cases(selection):
    order = ("ui", "crafting", "alternatives") if selection["suite"] == "crafting-plans" else ("visual", "standalone", "full", "reload")
    return [case for case in order if case in selection["cases"]]


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    if set(runtime["roles"]) != {"server", "client1", "client2"}:
        raise ValueError("Preserved fixtures require server/client1/client2 caches")
    source = Path(project) / "tests/native_queue/contributions" / selection["suite"] / "prepare.py"
    namespace = {"__file__": str(source), "__name__": "preserved_" + selection["suite"]}
    exec(compile(source.read_text(), str(source), "exec"), namespace)
    if selection["suite"] == "shared-wishlist" and "full" in selection["cases"]:
        if not any(list(Path(source).rglob("BetterContainers/Proximity.lua")) for source in locations.values()):
            raise ValueError("Wishlist full requires the selected BetterContainers/Proximity implementation")
    for role in runtime["roles"]:
        cache = Path(output) / role
        cases = ordered_cases(selection)
        chosen = cases if len(cases) > 1 else cases[0]
        args = [cache, role, chosen, "127.0.0.1", selection["ports"][0], "smoke-local-only"]
        if selection["suite"] == "shared-wishlist":
            args.append(selection["mods"])
        if selection["suite"] == "shared-wishlist":
            namespace["prepare"](*args, native_startup_fixes=selection.get("options", {}).get("native_startup_fixes", False))
        else:
            namespace["prepare"](*args)
        if selection["suite"] == "shared-wishlist" and selection.get("options", {}).get("mp_host"):
            # The native runner already stages shared selection and role-local smoke-user.
            client = cache / "mods/ActionQueueTest/42/media/lua/client"
            shutil.copy2(Path(project) / "tests/native_queue/startup/client/ZZStartup.lua", client / "ZZStartup.lua")
    if selection["suite"] == "shared-wishlist" and selection["cases"] == ["reload"]:
        seed, state = _seed(selection)
        name = json.loads((seed / "runtime.json").read_text())["server_name"]
        if runtime["server_name"] != name:
            raise ValueError("Wishlist reload must preserve the seed server name")
        stores = (seed / "server/Lua", seed / "server/mod_storage")
        slots = {}
        for source in state:
            if source.is_file():
                if any(source.is_relative_to(directory) for directory in stores):
                    text = source.read_text(encoding="utf-8")
                    if any(ord(char) < 32 and char not in "\t\r\n" for char in text):
                        raise ValueError("Invalid control character in wishlist seed store")
                    slots[source.stem] = text
                    continue
                target = Path(output) / source.relative_to(seed)
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(source, target)
        from ..native import _lua
        config = {"world": str(Path(output) / "server/Saves/Multiplayer" / name),
                  "sourceWorld": str(seed / "server/Saves/Multiplayer" / name), "slots": slots}
        # Kahlua truncates raw non-ASCII literals before decoding their saved bytes as UTF-8.
        input_lua = "".join(char if ord(char) < 128 else "".join(f"\\{byte:03d}" for byte in char.encode("utf-8"))
                            for char in _lua(config))
        for role in runtime["roles"]:
            helper = Path(output) / role / "mods/WishlistTest/42/media/lua/server"
            shutil.copy2(Path(project) / "tests/native_queue/support/QueueWishlistRestore.lua", helper)
            (helper / "WishlistSeedRestore.lua").write_text(
                "local Restore=require 'QueueWishlistRestore'\nlocal input=" + input_lua +
                "\nWishlistSeedRestore=function() Restore(input.world,input.slots,input.sourceWorld) end\n", encoding="utf-8")
    runtime["fixture"] = {"mods": [HELPERS[selection["suite"]]], "server_ready": server_ready(selection),
                          "sandbox": server_settings(selection), "client_launch_stagger_seconds": 8,
                          "session_cases": ordered_cases(selection),
                          "queue_control": "intrinsic toolkit operation API" if selection["suite"] == "crafting-plans" else "Toolkit queue toggle; Wishlist is included"}


def server_settings(selection):
    return {"MinutesPerPage": 0.02 if selection["suite"] == "crafting-plans" else 2.0}


def server_ready(selection):
    return "[QUEUE_TEST] SERVER_READY" if selection["suite"] == "crafting-plans" else "[WISHLIST_TEST] SERVER_READY"


def marker(selection):
    return "CRAFT_TEST" if selection["suite"] == "crafting-plans" else "WISHLIST_TEST"


def complete(selection, role, text):
    if len(selection["cases"]) > 1:
        return bool(re.search(r"\[QUEUE_SESSION\] (?:COMPLETE|QUARANTINE) [^\n]*actor=" + role + r"(?:\s|$)", text))
    # Completion ends the lifecycle; the verifier separately rejects partial/failed stages.
    return bool(re.search(r"\[" + marker(selection) + r"\] COMPLETE checks=\d+ failures=\d+(?:\s|$)", text))


def _client_issues(text, selection, role, case):
    prefix = r"\[" + marker(selection) + r"\] "
    expected = COUNTS[selection["suite"]][case]
    issues = []
    completed = re.findall(prefix + r"COMPLETE checks=(\d+) failures=(\d+)(?:\s|$)", text)
    passes = re.findall(prefix + r"PASS (.+?) nil(?:\r?$)", text, re.M)
    if completed != [(str(expected), "0")]:
        issues.append(role + ": expected exactly one successful " + case + " completion")
    names = json.loads((PROJECT / "tests/native_queue/contributions" / selection["suite"] / "stage-names.json").read_text())[case]
    if passes != names:
        issues.append(role + ": missing, duplicate, reordered or unknown preserved " + case + " stage assertions")
    if re.search(prefix + r"FAIL(?:\s|$)", text) or "[QUEUE_TEST] FAIL " in text:
        issues.append(role + ": fixture failure")
    if completed and passes:
        last_pass = list(re.finditer(prefix + r"PASS ", text))[-1].start()
        if last_pass > text.find("[" + marker(selection) + "] COMPLETE"):
            issues.append(role + ": completion precedes preserved stages")
    language = "EN" if role == "client1" else "RU"
    if not re.search(prefix + r"CONNECTED " + role + " language=" + language + r"(?:\s|$)", text):
        issues.append(role + ": missing connected actor/language marker")
    if selection["suite"] == "crafting-plans":
        # Native MP reloads Lua before entering the world, repeating this bootstrap banner.
        if set(re.findall(prefix + r"EXPECTED checks=(\d+) scenario=(\w+)", text)) != {(str(expected), case)}:
            issues.append(role + ": expected scenario/count differs")
        if case == "ui":
            required = ["PREVIEW_RENDERED", "FALLBACK_RENDERED", "WINDOW_GUARDS", "START_CALLBACK"]
            for name in required:
                if not re.search(prefix + name + " " + role + r"(?:\s|$)", text):
                    issues.append(role + ": missing UI evidence " + name)
            for label in ("constrained", "scrolled", "short", "wide"):
                if not re.search(prefix + "SCROLLBAR_BOUNDS " + role + " label=" + label + r"(?:\s|$)", text):
                    issues.append(role + ": missing native scrollbar evidence " + label)
    return issues


def _server_issues(text, selection, case, session=False):
    issues = []
    if not session and len(re.findall(re.escape(server_ready(selection)) + r"(?:\s|$)", text)) != 1:
        issues.append("server: expected exactly one native readiness marker")
    required = []
    if selection["suite"] == "crafting-plans":
        if case == "crafting":
            required = ["SERVER_" + phase + "_VERIFY " + role + " ok=true error=nil" for phase in ("CANCEL", "CHAIN") for role in ("client1", "client2")]
            required.append("SERVER_RACE_VERIFY ok=true completed=1 error=nil")
        elif case == "alternatives":
            required = ["SERVER_ALTERNATIVES_VERIFY " + role + " phase=" + phase + " ok=true error=nil" for role in ("client1", "client2") for phase in ("chain", "repeat", "logs")]
    for receipt in required:
        if len(re.findall(r"\[CRAFT_TEST\] " + re.escape(receipt) + r"(?:\s|$)", text)) != 1:
            issues.append("server: missing, duplicate or failed authority receipt " + receipt)
    if selection["suite"] == "shared-wishlist" and case in ("full", "standalone"):
        for role in ("client1", "client2"):
            if len(re.findall(r"\[WISHLIST_TEST\] SERVER_VERIFY " + role + r" ok=true(?:\s|$)", text)) != 1:
                issues.append("server: missing, duplicate or failed wishlist authority receipt " + role)
    if session:
        observed = re.findall(r"\[(?:CRAFT_TEST|WISHLIST_TEST)\] (SERVER_[A-Z_]*VERIFY [^\r\n]*)", text)
        expected = list(required)
        if selection["suite"] == "shared-wishlist" and case in ("full", "standalone"):
            expected += ["SERVER_VERIFY " + role + " ok=true" for role in ("client1", "client2")]
        if sorted(observed) != sorted(expected):
            issues.append("server: unknown, stale, duplicate or failed " + case + " authority receipt")
    if selection["suite"] == "shared-wishlist" and case == "reload":
        slots = re.findall(r"\[WISHLIST_TEST\] RESTORE slot=([ab]) chars=([1-9][0-9]*)(?:\s|$)", text)
        completed = re.findall(r"\[WISHLIST_TEST\] RESTORE_COMPLETE slots=([12])(?:\s|$)", text)
        if not slots or len({slot for slot, _ in slots}) != len(slots) or completed != [str(len(slots))]:
            issues.append("server: missing, duplicate or inconsistent wishlist restore receipts")
        elif text.index("[WISHLIST_TEST] RESTORE_COMPLETE") > text.index(server_ready(selection)):
            issues.append("server: wishlist restore completed after readiness")
    if re.search(r"\[(?:CRAFT_TEST|WISHLIST_TEST|QUEUE_TEST)\] FAIL(?:\s|$)", text):
        issues.append("server: fixture failure")
    if re.search(r"\[(?:CRAFT_TEST|WISHLIST_TEST)\] SERVER_[A-Z_]*VERIFY [^\n]*ok=false(?:\s|$)", text):
        issues.append("server: failed authority receipt")
    return issues


def verify(root, selection, catalog):
    root = Path(root)
    if len(selection["cases"]) > 1:
        return _verify_session(root, selection, catalog)
    case = selection["cases"][0]
    coverage = []
    specs = {row["id"]: row for row in catalog["suites"][selection["suite"]]["cases"]}
    server = root / "server-launch.log"
    issues = _server_issues(server.read_text(errors="replace") if server.is_file() else "", selection, case)
    for role in ("client1", "client2"):
        path = root / (role + "-launch.log")
        text = path.read_text(errors="replace") if path.is_file() else ""
        issues.extend(_client_issues(text, selection, role, case))
    for role in ("client1", "client2"):
        failed = any(issue.startswith(role + ":") or issue.startswith("server:") for issue in issues)
        spec = specs[case]
        coverage.append({"suite": selection["suite"], "case": case, "producer": spec["producer"], "capability": spec["capability"],
                         "kind": selection["kind"], "mode": selection["mode"], "actor": role, "status": "failed" if failed else "passed",
                         "outcome": {"preserved_stages": COUNTS[selection["suite"]][case]}})
    evidence = {"preserved_stages_per_client": COUNTS[selection["suite"]][case],
                "native_startup_fixes": selection.get("options", {}).get("native_startup_fixes", False),
                "source": "tests/native_queue/contributions/" + selection["suite"],
                "visual_review": "Screenshots must be inspected separately; callback success does not certify pixels."}
    if selection["suite"] == "shared-wishlist" and case == "reload":
        seed, _ = _seed(selection)
        initial = json.loads((seed / "report.json").read_text())
        pending = initial["status"] == "needs-review"
        evidence["seed_native_audit"] = {"run": str(seed), "status": initial["status"],
                                         "runtime_status": initial["runtime"]["status"], "pending": pending}
        evidence["requires_review"] = pending
    return {"issues": issues, "outcomes": coverage, "evidence": evidence}


def _session_case(text, case, epoch, role):
    begin = r"\[QUEUE_SESSION\] BEGIN case=" + case + " epoch=" + str(epoch) + " actor=" + role + r"(?:\s|$)"
    found = list(re.finditer(begin, text))
    if len(found) != 1:
        return "", [role + ": missing or duplicate session begin " + case]
    tail = text[found[0].start():]
    next_case = re.search(r"\[QUEUE_SESSION\] BEGIN ", tail[len(found[0].group()):])
    if next_case:
        tail = tail[:len(found[0].group()) + next_case.start()]
    joint = re.search(r"\[QUEUE_SESSION\] JOINT_CLEAN case=" + case + " epoch=" + str(epoch) + " actor=" + role + r" ok=true(?:\s|$)", tail)
    if joint:
        tail = tail[:joint.end()]
    return tail, []


def _verify_session(root, selection, catalog):
    cases = ordered_cases(selection)
    logs = {role: (root / (role + "-launch.log")).read_text(errors="replace")
            if (root / (role + "-launch.log")).is_file() else "" for role in ("server", "client1", "client2")}
    issues, coverage = [], []
    if len(re.findall(re.escape(server_ready(selection)) + r"(?:\s|$)", logs["server"])) != 1:
        issues.append("server: expected exactly one native readiness marker")
    global_issues = list(issues)
    specs = {row["id"]: row for row in catalog["suites"][selection["suite"]]["cases"]}
    for epoch, case in enumerate(cases, 1):
        local_issues = []
        for role in ("server", "client1", "client2"):
            text, missing = _session_case(logs[role], case, epoch, role)
            local_issues.extend(missing)
            if missing:
                continue
            if role == "server":
                local_issues.extend(_server_issues(text, selection, case, session=True))
            else:
                local_issues.extend(_client_issues(text, selection, role, case))
            receipt = "case=" + case + " epoch=" + str(epoch) + " actor="
            events = [("START", role), ("CLEANUP", role), ("JOINT_CLEAN", role)] if role == "server" else [
                (event, role) for event in ("PREPARE", "START", "FINISH", "LOCAL_CLEAN", "CLEANUP", "JOINT_CLEAN")]
            if role == "server":
                events = [("PREPARE", actor) for actor in ("client1", "client2")] + events[:1] + [
                    ("FINISH", actor) for actor in ("client1", "client2")] + events[1:2] + [
                    ("CLEANUP", actor) for actor in ("client1", "client2")] + events[2:]
            positions = {}
            for event, actor in events:
                suffix = " ok=true" if event in ("FINISH", "LOCAL_CLEAN", "CLEANUP", "JOINT_CLEAN") else ""
                pattern = re.escape("[QUEUE_SESSION] " + event + " " + receipt + actor + suffix) + r"(?:\s|$)"
                found = list(re.finditer(pattern, logs[role]))
                local = list(re.finditer(pattern, text))
                if len(found) != 1 or len(local) != 1:
                    local_issues.append(role + ": missing, duplicate or failed " + case + " session " + event + " " + actor)
                else:
                    positions[(event, actor)] = local[0].start()
            if len(positions) == len(events):
                groups = [[positions[("START", role)]], [positions[("CLEANUP", role)]], [positions[("JOINT_CLEAN", role)]]]
                if role == "server":
                    groups = [[positions[("PREPARE", actor)] for actor in ("client1", "client2")], groups[0],
                              [positions[("FINISH", actor)] for actor in ("client1", "client2")], groups[1],
                              [positions[("CLEANUP", actor)] for actor in ("client1", "client2")], groups[2]]
                else:
                    groups = [[positions[event]] for event in events]
                if any(max(before) >= min(after) for before, after in zip(groups, groups[1:])):
                    local_issues.append(role + ": reordered " + case + " session lifecycle")
            if "[QUEUE_SESSION] QUARANTINE " in text:
                local_issues.append(role + ": quarantined " + case + " session")
        for role in ("client1", "client2"):
            failed = any(issue.startswith((role + ":", "server:")) for issue in [*global_issues, *local_issues])
            spec = specs[case]
            coverage.append({"suite": selection["suite"], "case": case, "producer": spec["producer"], "capability": spec["capability"],
                             "kind": selection["kind"], "mode": selection["mode"], "actor": role, "status": "failed" if failed else "passed",
                             "outcome": {"preserved_stages": COUNTS[selection["suite"]][case]}})
        issues.extend(local_issues)
    for role, text in logs.items():
        if len(re.findall(r"\[QUEUE_SESSION\] COMPLETE case=" + cases[-1] + " epoch=" + str(len(cases)) +
                          " actor=" + role + " cases=" + str(len(cases)) + r"(?:\s|$)", text)) != 1:
            issues.append(role + ": session did not complete all selected cases")
    coverage.sort(key=lambda row: (row["actor"], selection["cases"].index(row["case"])))
    return {"issues": issues, "outcomes": coverage,
            "evidence": {"preserved_stages_per_client": sum(COUNTS[selection["suite"]][case] for case in cases),
                         "native_startup_fixes": selection.get("options", {}).get("native_startup_fixes", False),
                         "session_cases": cases, "source": "tests/native_queue/contributions/" + selection["suite"],
                         "visual_review": "Screenshots must be inspected separately; callback success does not certify pixels."}}


def _world_units(cache, name, *, sandbox=False):
    if not isinstance(name, str) or not re.fullmatch(r"[A-Za-z0-9_.-]+", name) or name in (".", ".."):
        raise ValueError("Invalid wishlist seed server name")
    raw = str(cache / "Saves" / ("Sandbox" if sandbox else "Multiplayer") / name).encode("utf-16-be")
    units = [int.from_bytes(raw[i:i + 2], "big") for i in range(0, len(raw), 2)]
    if not 0 < len(units) <= 512:
        raise ValueError("Wishlist save identity exceeds supported length")
    return units


def _store_prefix(cache, name, *, sandbox=False):
    # Match StorageIdentity on Java UTF-16 units, not Python code points or UTF-8 bytes.
    units, first, second = _world_units(cache, name, sandbox=sandbox), 0, 1
    for unit in units:
        first = (first * 33 + unit) % 2147483647
        second = (second * 65599 + unit) % 2147483629
    return cache / "Lua/PZSurvivorWishlist/v3" / f"{len(units)}-{first}-{second}"


def _legacy_store_prefix(cache, name, *, sandbox=False):
    encoded = "".join(f"{unit:04x}" for unit in _world_units(cache, name, sandbox=sandbox))
    return cache / "Lua/PZSurvivorWishlist" / Path(*[encoded[i:i + 80] for i in range(0, len(encoded), 80)])


def _seed_slots(cache, name):
    def files(prefix):
        # B42.23 resolves each slot independently. Even an empty per-mod file
        # shadows its namesake in Lua/, without hiding the other slot.
        scoped = cache / "mod_storage/pzsurvivortoolkit" / prefix.relative_to(cache / "Lua")
        for directory in (scoped, prefix):
            for parent in (directory, *directory.parents):
                if not parent.is_relative_to(cache):
                    break
                if parent.is_symlink() or parent.exists() and not parent.is_dir():
                    raise ValueError("Wishlist seed store requires real directories without symlinks")
        for slot in ("a.txt", "b.txt"):
            for path in (scoped / slot, prefix / slot):
                if path.is_symlink() or path.exists() and not path.is_file():
                    raise ValueError("Wishlist seed store must contain regular slot files")
                if path.is_file():
                    yield path
                    break

    modern = list(files(_store_prefix(cache, name)))
    # An interrupted v3 journal still takes precedence over pre-v3 data.
    if any(path.stat().st_size for path in modern):
        return modern
    return list(files(_legacy_store_prefix(cache, name)))


def _seed_path(selection):
    value = selection.get("options", {}).get("seed_run")
    if not isinstance(value, (str, Path)) or not value:
        raise ValueError("Wishlist reload requires options.seed_run from a completed full/standalone run")
    return Path(value)


def _seed(selection):
    root = _seed_path(selection).resolve()
    try:
        initial, runtime, execution, report = [json.loads((root / name).read_text()) for name in ("selection.json", "runtime.json", "execution.json", "report.json")]
    except (OSError, ValueError) as error:
        raise ValueError("Cannot read wishlist persistence seed evidence") from error
    if not all(isinstance(value, dict) for value in (initial, runtime, execution, report)):
        raise ValueError("Wishlist seed evidence must contain JSON objects")
    audit = report.get("runtime", {})
    if not isinstance(audit, dict) or not isinstance(audit.get("roles"), dict):
        raise ValueError("Wishlist seed must have verified successful runtime evidence")
    audit_roles = audit.get("roles", {})
    pending = report.get("status") == "needs-review" and audit.get("status") == "unclassified-errors"
    accepted = report.get("status") == "passed" and audit.get("status") in ("clean", "background-only")
    grouped = initial.get("cases") in (["visual", "standalone"], ["standalone", "visual"])
    if (initial.get("suite") != "shared-wishlist" or (initial.get("cases") not in (["full"], ["standalone"]) and not grouped)
            or execution.get("status") != "completed" or not (accepted or pending)
            or audit.get("microphone") is not False or set(audit_roles) != {"server", "client1", "client2"}
            or any(not isinstance(row, dict) or row.get("available") is not True for row in audit_roles.values())
            or not report.get("provenance", {}).get("verified") or report.get("functional", {}).get("status") != "passed"):
        raise ValueError("Wishlist reload seed must have verified successful full/standalone native evidence")
    if initial.get("ports") != selection["ports"]:
        raise ValueError("Wishlist reload must preserve the seed endpoint for native client save identities")
    from ..report import verify_manifest, audit_logs, verified_game_sha256
    if verify_manifest(root, "source-manifest.json", True) or verify_manifest(root, "snapshot-hashes.json"):
        raise ValueError("Wishlist seed source/snapshot evidence has changed")
    if grouped:
        issues = _verify_session(root, initial, {"suites": definitions()})["issues"]
        if issues:
            raise ValueError("Wishlist seed native assertions are incomplete: " + "; ".join(issues))
    # Runtime logs remain writable after report.json; a stale green report is not a safe seed.
    fresh = audit_logs(root, ("server", "client1", "client2"),
                       native_game_sha256=verified_game_sha256(root, True))
    if any(not row["available"] or row["microphone"] or row["fatal_count"] or
           (row["unclassified_count"] and not pending) for row in fresh.values()):
        raise ValueError("Wishlist seed runtime audit is unsafe or stale")
    initial_case = initial["cases"][0]
    for role in ("server", "client1", "client2"):
        if execution.get("processes", {}).get(role, {}).get("exit_code") is None:
            raise ValueError("Wishlist persistence seed processes were not stopped")
        log = root / (role + "-launch.log")
        if not log.is_file():
            raise ValueError("Wishlist seed native logs are missing")
        text = log.read_text(errors="replace")
        issues = [] if grouped else (_server_issues(text, initial, initial_case) if role == "server" else _client_issues(text, initial, role, initial_case))
        if issues:
            raise ValueError("Wishlist seed native assertions are incomplete: " + "; ".join(issues))
    state = []
    for role in ("server", "client1", "client2"):
        cache = root / role
        if Path(runtime["roles"][role]["cache"]).resolve() != cache:
            raise ValueError("Wishlist seed caches must belong to the supplied run")
        for directory in (cache / "Saves", cache / "db"):
            if directory.is_symlink():
                raise ValueError("Wishlist seed state cannot contain symlinks")
            if directory.exists():
                for path in directory.rglob("*"):
                    if path.is_symlink():
                        raise ValueError("Wishlist seed state cannot contain symlinks")
                    if path.is_file():
                        state.append(path)
    if not any(path.is_relative_to(root / "server/Saves") for path in state):
        raise ValueError("Wishlist seed has no persisted server world")
    cache = root / "server"
    slots = _seed_slots(cache, runtime.get("server_name"))
    if not slots:
        raise ValueError("Wishlist seed has no persisted product store for its owned world")
    state += slots
    return root, state
