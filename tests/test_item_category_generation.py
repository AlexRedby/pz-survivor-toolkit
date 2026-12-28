import importlib.util
import json
import os
from pathlib import Path
import re
import tempfile
import unittest

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location('generate_item_categories', ROOT / 'tools/generate_item_categories.py')
generator = importlib.util.module_from_spec(spec)
spec.loader.exec_module(generator)


class CategoryDataTests(unittest.TestCase):
    def test_selected_probes_exact_key_order_comments_and_dummy_names(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            selected = root / 'selected.ini'
            selected.write_text('Mods=Toolkit;ArcheryNexus\n')
            (root / 'organizedCategories_core.lua').write_text('''
                TweakItem("Base.Thread","DisplayCategory","craftingTailoring_material")
                TweakItem("Base.","DisplayCategory","ignored")
                TweakItem("Base.Revolver_Long","DisplayCategory","weaponFirearm_P44")
                -- TweakItem("Base.Thread","DisplayCategory","comment")
            ''')
            (root / 'a.lua').write_text('''
                require("organizedCategories_core")
                TweakItem("Base.Thread","DisplayCategory","ordered_first")
                TweakItem("Base.Revolver_long","DisplayCategory","weaponFirearm_P357")
            ''')
            (root / 'z.lua').write_text('''
                if not OrganizedCategories.handsortNeedsMod("ArcheryNexus") then return end
                TweakItem("BASE.Thread","DisplayCategory","ordered_last")
                TweakItem("Base.Revolver_Long","DisplayCategory","weaponFirearm_P44")
            ''')
            (root / 'zz.lua').write_text('''
                if not OrganizedCategories.handsortNeedsMod("MissingPack") then return end
                TweakItem("Base.Thread","DisplayCategory","not_selected")
            ''')
            (root / 'probe.lua').write_text('''
                if not OrganizedCategories.handsortNeedsMod("Absent", "@Base.FletchedChickenFeather") then return end
                TweakItem("Base.Example","DisplayCategory","from_probe")
            ''')
            current, files = generator.assignments(root, selected)
            self.assertEqual(current, {"base.thread": "ordered_last", "base.revolver_long": "weaponFirearm_P357",
                                       "base.example": "from_probe"})
            self.assertNotIn("zz.lua", dict(files))
            selected.write_text('Mods=Toolkit\n')
            self.assertNotIn('base.example', generator.assignments(root, selected)[0])
            (root / 'probe.lua').write_text('''
                if OrganizedCategories.handsortNeedsMod("Other") then
                    TweakItem("Base.Unknown","DisplayCategory","conditional")
                end
            ''')
            with self.assertRaisesRegex(ValueError, "conditional assignments"):
                generator.assignments(root, selected)

    def test_guard_after_an_assignment_or_inside_a_function_is_not_a_file_filter(self):
        guard = 'if not OrganizedCategories.handsortNeedsMod("Missing") then return end\n'
        for prefix in ('TweakItem("Base.Book","DisplayCategory","key")\n', 'local function nested()\n'):
            with self.subTest(prefix=prefix), self.assertRaisesRegex(ValueError, 'guard scope'):
                generator.enabled(prefix + guard, set(), set(), Path('guard.lua'))
        self.assertFalse(generator.enabled(guard + guard, set(), set(), Path('guard.lua')))
        with self.assertRaisesRegex(ValueError, 'conditional assignments'):
            generator.enabled(guard + guard, {'missing'}, set(), Path('guard.lua'))

    @unittest.skipUnless(all(os.environ.get(k) for k in ('PZ_PACK_LOCK', 'PZ_GAME', 'OC_CLASSIFIER_SOURCE')),
                         'set PZ_PACK_LOCK, PZ_GAME and OC_CLASSIFIER_SOURCE for active script probes')
    def test_selected_probes_match_declarations_in_the_active_script_layers(self):
        providers = {}
        modules = set()
        probes = set()
        for path in Path(os.environ['OC_CLASSIFIER_SOURCE']).glob('*.lua'):
            text = generator.uncomment(path.read_text())
            guard = generator.GUARD.search(text)
            if guard and generator.PATTERN.search(text):
                probes.update(literal[1:-1] for literal in re.findall(generator.LITERAL, guard[1]))
        self.assertTrue(probes)
        roots = [('game', Path(os.environ['PZ_GAME']))]
        for mod in json.loads(Path(os.environ['PZ_PACK_LOCK']).read_bytes())['mods']:
            for layer in {'common', mod['selected_layer']} - {None}:
                roots.append((mod['id'], Path(mod['source']) / layer))
        for provider, root in roots:
            for path in (root / 'media/scripts').rglob('*.txt'):
                text = re.sub(r'/\*.*?\*/|//[^\n]*', '', path.read_text(errors='replace'), flags=re.S)
                parts = re.split(r'\bmodule\s+([^\s{]+)\s*\{', text)
                for module, body in zip(parts[1::2], parts[2::2]):
                    modules.add(module.lower())
                    for kind in re.findall(r'(?im)^\s*item\s+([^\s{]+)\s*\{', body):
                        name = module + '.' + kind
                        if '@' + name in probes:
                            providers.setdefault(name, set()).add(provider)
        self.assertFalse(modules & {name.lower() for name in probes})
        self.assertEqual(providers, {name: {owner} for name, owner in generator.ITEM_PROVIDERS.items()})

    @unittest.skipUnless(os.environ.get('OC_CLASSIFIER_SOURCE'), 'set OC_CLASSIFIER_SOURCE for upstream parity')
    def test_reviewed_source_execution_matches_owned_data(self):
        from lupa.lua51 import LuaRuntime
        source = Path(os.environ['OC_CLASSIFIER_SOURCE'])
        selected = ROOT / 'SurvivorQoL-selected.ini'
        rendered = generator.render(source, selected)
        self.assertEqual(rendered, generator.TARGET.read_text())
        modules = re.search(r'^Mods=(.*)$', selected.read_text(), re.M)[1].split(';')
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.globals().active = lua.table_from({name: True for name in modules})
        lua.globals().modList = lua.table_from(modules)
        lua.globals().items = lua.table_from({'Base.Shirt_CamoDesertROLL': True,
                                               'USMIL.Crate0': True, 'Base.FletchedChickenFeather': True})
        lua.execute('''
            actual, insertion, backing = {}, {}, {}
            TweakItemData=setmetatable({}, {__index=backing,__newindex=function(_,name,value)
                if backing[name]==nil then insertion[#insertion+1]=name end
                backing[name]=value
            end})
            local pairsLua=pairs
            pairs=function(value)
                if value~=TweakItemData then return pairsLua(value) end
                local index=0
                return function()
                    index=index+1;local key=insertion[index]
                    if key then return key,backing[key] end
                end
            end
            getActivatedMods=function() return {contains=function(_,id)return active[id]==true end,
                size=function()return #modList end,get=function(_,i)return modList[i+1] end} end
            ScriptManager={instance={
                getModule=function(_,name,fallback)
                    if name=='Base' or fallback~=false then return {name='Base'} end
                end,
                getItem=function(_,name)
                    if items[name] then return {getFullName=function()return name end} end
                end}}
            Events=setmetatable({}, {__index=function()return {Add=function()end} end})
            require=function()end
        ''')
        lua.execute((source / 'ItemTweaker_Core.lua').read_text())
        self.assertFalse(lua.eval('OrganizedCategories.handsortNeedsMod')("AbsentAddon"))
        self.assertTrue(lua.eval('OrganizedCategories.handsortNeedsMod')("@USMIL.Crate0"))
        # Run actual source declarations and mirroring, preserving native Kahlua's
        # exact-key insertion order before the precedence snapshot normalizes keys.
        core = source / 'organizedCategories_core.lua'
        for path in [core] + [path for path in sorted(source.glob('organizedCategories_*.lua')) if path != core]:
            text = path.read_text()
            if re.search(r"\bTweakItem\s*\(", text):
                lua.execute(text, name=path.name)
        lua.execute('''
            for _,name in ipairs(insertion) do
                local category=backing[name].DisplayCategory or backing[name].displaycategory
                if category then actual[name:lower()]=category end
            end
        ''')
        actual = dict(lua.globals().actual.items())
        self.assertEqual(actual, generator.assignments(source, selected)[0])
        published = generator.legacy_assignments()
        self.assertEqual(dict(lua.execute(rendered).items()),
                         {name: key for name, key in actual.items() if name not in published})
        runtime = LuaRuntime(unpack_returned_tuples=True)
        runtime.globals().package.path = str(generator.TARGET.parent.parent / '?.lua')
        data = runtime.eval('require("PZSurvivorToolkit/ItemCategoryData")')
        self.assertEqual(dict(data.items()), actual | published)
        self.assertEqual(data['base.book'], 'literatureReadable')


if __name__ == '__main__':
    unittest.main()
