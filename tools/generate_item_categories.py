#!/usr/bin/env python3
"""Generate additive B42.23 assignments without executing provider Lua or changing saved keys."""
import argparse
import ast
import hashlib
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parent.parent
LEGACY = ROOT / "PZSurvivorToolkit/42/media/lua/shared/PZSurvivorToolkit/ItemCategoryData.lua"
TARGET = LEGACY.with_name("ItemCategoryUpdates.lua")
LEGACY_SHA = "d77e31c9c80935cd19eab267ea3606a24969e1409212cbfccdefbc525f1f9a5f"
# Reviewed positive @item probes in the selected pack. No module-only probe
# matched a loaded script module. Unknown modules no longer fall back to Base.
ITEM_PROVIDERS = {"Base.Shirt_CamoDesertROLL": "SpnOpenCloth", "USMIL.Crate0": "damnlib",
                  "Base.FletchedChickenFeather": "ArcheryNexus"}
GUARD = re.compile(r'\bif\s+not\s+OrganizedCategories\.handsortNeedsMod\s*\(([^)]*)\)\s*then\s*return\s*;?\s*end\b')
LITERAL = r'''("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')'''
PATTERN = re.compile(r"TweakItem\(\s*" + LITERAL + r"\s*,\s*[\"']DisplayCategory[\"']\s*,\s*(?:" + LITERAL + r"|(\w+))\s*\)")

def uncomment(text):
    text = re.sub(r"--\[(=*)\[.*?\]\1\]", "", text, flags=re.S)
    return re.sub(r"--[^\n]*", "", text)

def legacy_assignments():
    rows = LEGACY.read_text().partition("local data = {\n")[2].partition("\n}")[0]
    if hashlib.sha256(rows.encode()).hexdigest() != LEGACY_SHA:
        raise ValueError("published category assignments changed; review saved selectors before importing")
    return dict(re.findall(r'^    \["([^"]+)"\] = "([^"]+)",$', rows, re.M))


def enabled(text, mods, items, path):
    guard = GUARD.search(text)
    if guard:
        # A guard represents the entire file only before its assignments.
        # Never flatten a conditional inside a function or discard a prologue.
        prefix = text[:guard.start()]
        if not re.fullmatch(r'(?:\s*require\s*\(\s*' + LITERAL + r'\s*\)\s*;?)*\s*', prefix):
            raise ValueError(f"unreviewed handsort guard scope in {path.name}")
        literals = re.findall(LITERAL, guard[1])
        if not literals or re.sub(r"\s+", "", re.sub(LITERAL, "x", guard[1])) != ",".join("x" for _ in literals):
            raise ValueError(f"unreviewed handsort probes in {path.name}")
        probes = [ast.literal_eval(value) for value in literals]
        if not any(probe[1:] in items if probe.startswith("@") else probe.lower() in mods for probe in probes):
            return False
        if "handsortNeedsMod" in text[guard.end():]:
            raise ValueError(f"unreviewed conditional assignments in {path.name}")
    elif "handsortNeedsMod" in text:
        raise ValueError(f"unreviewed conditional assignments in {path.name}")
    return True


def assignments(source, selected):
    mods = {name.lower() for name in re.search(r"^Mods=(.*)$", selected.read_text(), re.M)[1].split(";")}
    items = {name for name, owner in ITEM_PROVIDERS.items() if owner.lower() in mods}
    files, exact = [], {}
    core = source / "organizedCategories_core.lua"
    # Native Kahlua tables use LinkedHashMap: updates retain first insertion order.
    # OC snapshots exact-case TweakItemData keys with pairs, then lowercases them.
    for path in [core] + [p for p in sorted(source.glob("*.lua")) if p != core]:
        text = uncomment(path.read_text())
        matches = list(PATTERN.finditer(text))
        if not matches or not enabled(text, mods, items, path):
            continue
        files.append((path.name, hashlib.sha256(path.read_bytes()).hexdigest()))
        # No dummy module names, no unrelated item-name/property tweaks.
        constants = dict(re.findall(r'local\s+(\w+)\s*=\s*["\']([^"\']+)["\']', text))
        for match in matches:
            name, category, variable = match.groups()
            name = ast.literal_eval(name)
            if category is not None:
                category = ast.literal_eval(category)
            if variable:
                category = constants.get(variable)
                if category is None:
                    raise ValueError(f"unresolved category constant {variable} in {path.name}")
            if not name.endswith("."):
                exact[name] = category
        # This handsort also mirrors its exact declared types into Base when the
        # exact Base key was not already claimed (source's final bounded do block).
        if path.name == 'organizedCategories_marzGuns.lua' and 'local mirrored = {}' in text:
            mirrored = {'Base.' + name[9:]: category for name, category in exact.items()
                        if name.startswith('MarzGuns.') and 'Base.' + name[9:] not in exact}
            exact.update(mirrored)
    # Case normalization belongs to the final snapshot, not individual writes.
    # In particular Base.Revolver_long is inserted after Base.Revolver_Long and
    # wins their shared normalized slot even when the earlier exact key is updated.
    return {name.lower(): category for name, category in exact.items()}, files


def render(source, selected):
    values, files = assignments(source, selected)
    original = legacy_assignments()
    lines = ["-- Generated by tools/generate_item_categories.py from augustaugur's organizedCategories handsorts.",
             "-- Only new types in the reviewed B42.23 selection. ItemCategoryData keeps published storage keys.",
             "-- Reviewed source identities:"]
    lines += ["-- " + name + " " + digest for name, digest in files]
    lines += ["return {"]
    lines += ["    [" + json.dumps(name, ensure_ascii=False) + "] = " + json.dumps(value, ensure_ascii=False) + ","
              for name, value in sorted(values.items()) if name not in original]
    lines += ["}", ""]
    return "\n".join(lines)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True, help="reviewed OC 42/media/lua/client directory")
    parser.add_argument("--selected", type=Path, default=ROOT / "SurvivorQoL-selected.ini")
    parser.add_argument("--output", type=Path, default=TARGET)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    result = render(args.source, args.selected)
    if args.check:
        if args.output.read_text() != result:
            parser.error("classification data differs; review upstream changes before regeneration")
    else:
        args.output.write_text(result)
    print(f"{args.output.name}: {result.count('    [')} type classifications")

if __name__ == "__main__":
    main()
