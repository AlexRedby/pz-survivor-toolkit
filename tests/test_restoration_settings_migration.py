"""P4 global settings migration using native ModOptions and copied file images.

PZ_GAME and PZ_P4_SOURCE select installed sources. All settings IO, events and UI
are doubles held in memory; these tests never open the player's settings files.
"""
import os
from pathlib import Path
import unittest

from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
CLIENT = ROOT / 'PZSurvivorToolkit/42/media/lua/client'
SHARED = ROOT / 'PZSurvivorToolkit/42/media/lua/shared'
NATIVE = Path(os.environ.get('PZ_GAME', '/nonexistent')) / 'media/lua/client/PZAPI/ModOptions.lua'
P4 = Path(os.environ.get('PZ_P4_SOURCE', '/nonexistent')) / 'media/lua/client/P4TidyUpMeister.lua'
TARGET = 'ModOptions.ini'
RECOVERY = 'PZSurvivorToolkitModOptionsRecovery.ini'
MAPPING = {
    'UseContextMenu': 'RestorationContextMenu',
    'RestoreOpeningOutputs': 'RestoreOpeningOutputs',
    'RestoreDismantleOutputs': 'RestoreDismantleOutputs', 'DebugOutput': 'RestorationDebugOutput',
}
DEFAULTS = dict(UseContextMenu=True, ForceReequip=False, RestoreOpeningOutputs=False,
                RestoreDismantleOutputs=False, DebugOutput=1)


@unittest.skipUnless(NATIVE.is_file() and P4.is_file(), 'Requires PZ_GAME and PZ_P4_SOURCE effective sources')
class RestorationSettingsMigrationTests(unittest.TestCase):
    def boot(self, files=None, *, settings=True, selected_p4=False, fire=True):
        lua = LuaRuntime(unpack_returned_tuples=True)
        sources = {
            'PZAPI/ModOptions': NATIVE,
            'PZSurvivorToolkit/ModOptionsStorage': SHARED / 'PZSurvivorToolkit/ModOptionsStorage.lua',
            'PZSurvivorToolkit/RestorationSettingsMigration': CLIENT / 'PZSurvivorToolkit/RestorationSettingsMigration.lua',
            'PZSurvivorToolkit/Settings': CLIENT / 'PZSurvivorToolkit/Settings.lua',
        }
        lua.globals().source = lambda name: sources[name].read_text()
        lua.globals().selectedP4 = selected_p4
        lua.execute(r'''
            files={}; writes={}; logs={}; failures={}
            Keyboard={KEY_F8=66}
            getText=function(key)return key end
            getPlayer=function()error('global migration must not read a player')end
            getActivatedMods=function()return{contains=function(_,id)return selectedP4 and id=='P4TidyUpMeister'end}end
            luautils={split=function(text,separator)
                local result={};for field in text:gmatch('[^'..separator..']+')do result[#result+1]=field end
                return result
            end}
            Events={OnGameBoot={callbacks={}}}
            function Events.OnGameBoot.Add(fn)table.insert(Events.OnGameBoot.callbacks,fn)end
            function Events.OnGameBoot.Remove(fn)
                for i=#Events.OnGameBoot.callbacks,1,-1 do
                    if Events.OnGameBoot.callbacks[i]==fn then table.remove(Events.OnGameBoot.callbacks,i)end
                end
            end
            function bootEvent()for _,fn in ipairs(Events.OnGameBoot.callbacks)do fn()end end
            function cacheFileExists(path)return files[path:sub(5)]~=nil end
            function getFileReader(path,create)
                if failures[path]=='read' then error('injected read failure')end
                if files[path]==nil then if not create then return nil end;files[path]='' end
                local text=files[path]:gsub('\r\n','\n'):gsub('\r','\n')
                if text~='' and text:sub(-1)~='\n' then text=text..'\n'end
                local lines={};for line in text:gmatch('(.-)\n')do lines[#lines+1]=line end
                local index=0;return{readLine=function()index=index+1;return lines[index]end,close=function()end}
            end
            function getFileWriter(path,create,append)
                writes[path]=(writes[path]or 0)+1
                if failures[path]=='open' then return nil end
                if not append then files[path]='' end
                return{write=function(_,text)
                    if failures[path]=='write' then error('injected write failure')end
                    files[path]=(files[path]or '')..text
                end,close=function()end}
            end
            function require(name)
                if package.loaded[name]then return package.loaded[name]end
                local value=assert(loadstring(source(name),'@'..name..'.lua'))()
                package.loaded[name]=value or true;return package.loaded[name]
            end
            function print(text)logs[#logs+1]=text end
            require 'PZAPI/ModOptions'
        ''')
        for path, text in (files or {}).items():
            lua.globals().files[path] = text
        if settings:
            lua.execute("require 'PZSurvivorToolkit/Settings'")
            lua.execute("PZAPI.ModOptions:create('AnotherMod'):addTextEntry('Name','Name','default')")
        if fire:
            # The native main options panel loads after boot and before gameplay.
            lua.execute('bootEvent(); PZAPI.ModOptions:load()')
        return lua

    def old_image(self, **values):
        lua = self.boot(settings=False)
        source = P4.read_text()
        # Execute the installed provider's real options declaration, not its action hooks.
        section = source[source.index('P4TidyUpMeister.options = {'):source.index('P4TidyUpMeister.optionEnabled =')]
        lua.execute('P4TidyUpMeister={};' + section)
        options = lua.eval("PZAPI.ModOptions:getOptions('P4TidyUpMeister')")
        self.assertEqual(set(options['dict'].keys()), set(DEFAULTS))
        for key, default in DEFAULTS.items():
            handle = options['dict'][key]
            self.assertEqual(handle['getValue'](handle), default)
        for key, value in values.items():
            handle = options['dict'][key]
            handle['setValue'](handle, value)
        lua.execute('PZAPI.ModOptions:save()')
        return lua.globals().files[TARGET]

    def value(self, lua, old):
        handle = lua.eval("PZAPI.ModOptions:getOptions('PZSurvivorToolkit')")['dict'][MAPPING[old]]
        return handle['getValue'](handle)

    def image(self, lua):
        return dict(lua.globals().files.items())

    def test_defaults_do_not_write_a_fresh_profile(self):
        lua = self.boot()
        for key in MAPPING:
            self.assertEqual(self.value(lua, key), DEFAULTS[key])
        self.assertEqual(dict(lua.globals().writes.items()), {})
        self.assertTrue(lua.eval('PZSurvivorToolkit.Settings.restorationContextMenu()'))
        self.assertEqual(lua.eval('PZSurvivorToolkit.Settings.restorationDebugLevel()'), 1)

    def test_source_backed_legacy_defaults_and_changed_values_are_saved_once(self):
        for values in (DEFAULTS, dict(UseContextMenu=False, ForceReequip=True,
                                     RestoreOpeningOutputs=True, RestoreDismantleOutputs=True, DebugOutput=3)):
            with self.subTest(values=values):
                old = self.old_image(**values)
                lua = self.boot({TARGET: old})
                for key in MAPPING:
                    self.assertEqual(self.value(lua, key), values[key])
                for line in old.splitlines():
                    self.assertIn(line, lua.globals().files[TARGET].splitlines())
                lua.execute('PZAPI.ModOptions:load(); bootEvent()')
                self.assertEqual(lua.globals().writes[TARGET], 1)
                restarted = self.boot(self.image(lua))
                for key in MAPPING:
                    self.assertEqual(self.value(restarted, key), values[key])
                self.assertIsNone(restarted.globals().writes[TARGET])

    def test_explicit_toolkit_false_and_default_values_win_independently(self):
        text = self.old_image(UseContextMenu=False, ForceReequip=True, RestoreOpeningOutputs=True, DebugOutput=3)
        text += ('tickbox|PZSurvivorToolkit|RestorationContextMenu|true\r\n'
                 'tickbox|PZSurvivorToolkit|ForceReequip|false\r\n'
                 'combobox|PZSurvivorToolkit|RestorationDebugOutput|1\r\n')
        lua = self.boot({TARGET: text})
        self.assertTrue(self.value(lua, 'UseContextMenu'))
        self.assertIsNone(lua.eval("PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ForceReequip')"))
        self.assertEqual(self.value(lua, 'DebugOutput'), 1)
        self.assertTrue(self.value(lua, 'RestoreOpeningOutputs'))
        self.assertFalse(self.value(lua, 'RestoreDismantleOutputs'))

    def test_last_valid_rows_match_native_reload_and_invalid_legacy_is_ignored(self):
        text = self.old_image(ForceReequip=True, DebugOutput=2)
        text += ('tickbox|P4TidyUpMeister|UseContextMenu|false\r\n'
                 'tickbox|P4TidyUpMeister|UseContextMenu|broken\r\n'
                 'combobox|P4TidyUpMeister|DebugOutput|3\r\n'
                 'combobox|P4TidyUpMeister|DebugOutput|9\r\n'
                 'tickbox|PZSurvivorToolkit|ForceReequip|true\r\n'
                 'tickbox|PZSurvivorToolkit|ForceReequip|false\r\n')
        lua = self.boot({TARGET: text})
        self.assertFalse(self.value(lua, 'UseContextMenu'))
        self.assertIsNone(lua.eval("PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ForceReequip')"))
        self.assertEqual(self.value(lua, 'DebugOutput'), 3)
        lua.execute('PZAPI.ModOptions:load()')
        self.assertIsNone(lua.eval("PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ForceReequip')"))
        self.assertEqual(self.value(lua, 'DebugOutput'), 3)

    def test_unrelated_registered_and_absent_options_survive_save_and_reload(self):
        text = self.old_image(ForceReequip=True)
        extra = ('textentry|AnotherMod|Name|Chosen\r\n'
                 'tickbox|AbsentOne|Enabled|false\r\nkeybind|AbsentTwo|Key|47\r\n'
                 'tickbox|PZSurvivorToolkit|Enabled|false\r\n')
        lua = self.boot({TARGET: text + extra})
        for line in extra.splitlines():
            self.assertIn(line, lua.globals().files[TARGET].splitlines())
        restarted = self.boot(self.image(lua))
        restarted.execute('PZAPI.ModOptions:load()')
        self.assertFalse(restarted.eval('PZSurvivorToolkit.Settings.isEnabled()'))
        self.assertEqual(restarted.eval("PZAPI.ModOptions:getOptions('AnotherMod'):getOption('Name'):getValue()"), 'Chosen')

    def test_later_toolkit_choice_and_removed_legacy_do_not_reimport(self):
        lua = self.boot({TARGET: self.old_image(ForceReequip=True, DebugOutput=3)})
        lua.execute("""
            local own=PZAPI.ModOptions:getOptions('PZSurvivorToolkit')
            own:getOption('RestorationDebugOutput'):setValue(2)
            require('PZSurvivorToolkit/ModOptionsStorage').save({
                ['combobox|PZSurvivorToolkit|RestorationDebugOutput|']='2'})
        """)
        image = self.image(lua)
        image[TARGET] = '\r\n'.join(line for line in image[TARGET].splitlines() if '|P4TidyUpMeister|' not in line) + '\r\n'
        restarted = self.boot(image)
        restarted.execute('PZAPI.ModOptions:load()')
        self.assertEqual(restarted.eval('PZSurvivorToolkit.Settings.restorationDebugLevel()'), 2)
        self.assertIsNone(restarted.globals().writes[TARGET])

    def test_selected_p4_does_not_import_or_register_competing_controls(self):
        old = self.old_image(ForceReequip=True)
        lua = self.boot({TARGET: old}, selected_p4=True)
        self.assertEqual(lua.globals().files[TARGET], old)
        self.assertEqual(dict(lua.globals().writes.items()), {})
        self.assertIsNone(lua.eval("PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ForceReequip')"))
        self.assertFalse(lua.eval('PZSurvivorToolkit.Settings.restorationContextMenu()'))
        self.assertEqual(lua.eval('PZSurvivorToolkit.Settings.restorationDebugLevel()'), 1)

    def test_io_failure_is_not_a_completed_import_and_next_boot_retries(self):
        old = self.old_image(ForceReequip=True, DebugOutput=2)
        for path, fault in ((TARGET, 'read'), (RECOVERY, 'open')):
            with self.subTest(path=path, fault=fault):
                lua = self.boot({TARGET: old}, fire=False)
                lua.globals().failures[path] = fault
                lua.execute('bootEvent()')
                self.assertEqual(lua.globals().files[TARGET], old)
                self.assertGreater(lua.eval('#logs'), 0)
                restarted = self.boot(self.image(lua))
                self.assertIsNone(restarted.eval("PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ForceReequip')"))
                self.assertEqual(self.value(restarted, 'DebugOutput'), 2)
                self.assertEqual(restarted.globals().writes[TARGET], 1)

    def test_interrupted_native_save_recovers_before_next_import_decision(self):
        old = self.old_image(UseContextMenu=False, ForceReequip=True, DebugOutput=3)
        old += 'tickbox|PZSurvivorToolkit|ForceReequip|false\r\n'
        lua = self.boot({TARGET: old}, fire=False)
        lua.globals().failures[TARGET] = 'write'
        lua.execute('bootEvent()')
        self.assertNotEqual(lua.globals().files[TARGET], old)
        self.assertIn('SEALED|', lua.globals().files[RECOVERY])
        restarted = self.boot(self.image(lua))
        self.assertFalse(self.value(restarted, 'UseContextMenu'))
        self.assertIsNone(restarted.eval("PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ForceReequip')"))
        self.assertEqual(self.value(restarted, 'DebugOutput'), 3)
        for line in old.splitlines():
            self.assertIn(line, restarted.globals().files[TARGET].splitlines())

    def load_context(self, lua):
        lua.execute(r'''
            Events.OnFillWorldObjectContextMenu={callbacks={}}
            function Events.OnFillWorldObjectContextMenu.Add(fn)
                table.insert(Events.OnFillWorldObjectContextMenu.callbacks,fn)
            end
            function fillContext(playerNum,test)
                local context={rows={}}
                function context:addOption(label,target,callback,value)
                    local row={label=label,target=target,callback=callback,value=value}
                    self.rows[#self.rows+1]=row;return row
                end
                for _,fn in ipairs(Events.OnFillWorldObjectContextMenu.callbacks)do fn(playerNum,context,{},test)end
                return context
            end
            function click(row)row.callback(row.target,row.value)end
            local function copy(value)
                if type(value)~='table'then return value end
                local result={};for key,item in pairs(value)do result[key]=copy(item)end;return result
            end
            function actor(number,data)
                return{data=data,sent=0,localPlayer=true,getPlayerNum=function()return number end,
                    getModData=function(self)return self.data end,
                    isLocalPlayer=function(self)return self.localPlayer end,
                    transmitModData=function(self)self.sent=self.sent+1;self.saved=copy(self.data)end}
            end
            players={[0]=actor(0,{other='zero',P4TidyUpMeister={doNotReequip=true,other='retained'}}),
                     [1]=actor(1,{other='one'})}
            getSpecificPlayer=function(index)return players[index]end
            tests=0;ISWorldObjectContextMenu={setTest=function()tests=tests+1;return true end}
            halos={};HaloTextHelper={addText=function(who,text)halos[#halos+1]={who=who,text=text}end}
            getItemNameFromFullType=function(kind)assert(kind=='Base.Hammer');return 'Hammer'end
            getText=function(key,value)return value and(key..'|'..tostring(value))or key end
        ''')
        lua.execute((CLIENT / 'PZSurvivorToolkit/RestorationContext.lua').read_text())

    def test_personal_preference_is_independent_of_p4_general_ownership(self):
        for selected in (False, True):
            lua = self.boot(selected_p4=selected)
            self.load_context(lua)
            lua.execute('''
                local settings=PZSurvivorToolkit.Settings
                assert(not settings.personalRestoration(players[0]) and settings.personalRestoration(players[1]))
                P4TidyUpMeister={}
                assert(not settings.automaticRestoration(players[0]) and not settings.automaticRestoration(players[1]))
                assert(not settings.personalRestoration(players[0]) and settings.personalRestoration(players[1]))
                assert(players[0].data.P4TidyUpMeister.doNotReequip and players[0].data.P4TidyUpMeister.other=='retained')
            ''')

    def test_actual_context_keeps_character_choices_independent_and_click_idempotent(self):
        lua = self.boot({TARGET: self.old_image()})
        image, writes = self.image(lua), dict(lua.globals().writes.items())
        self.load_context(lua)
        lua.execute('''
            assert(#fillContext(0,true).rows==0 and tests==1)
            enable=fillContext(0,false).rows[1];disable=fillContext(1,false).rows[1]
            assert(enable.label=='UI_PZST_EnableRestoration' and disable.label=='UI_PZST_DisableRestoration')
            click(enable);click(enable)
            assert(players[0].sent==1 and players[1].sent==0)
            assert(players[0].data.P4TidyUpMeister.doNotReequip==false)
            assert(players[1].data.P4TidyUpMeister==nil)
            click(disable);click(disable)
            assert(players[0].sent==1 and players[1].sent==1)
            assert(players[1].data.P4TidyUpMeister.doNotReequip==true)
            assert(PZSurvivorToolkit.Settings.automaticRestoration(players[0]))
            assert(not PZSurvivorToolkit.Settings.automaticRestoration(players[1]))
            assert(players[0].data.other=='zero' and players[0].data.P4TidyUpMeister.other=='retained')
            assert(players[1].data.other=='one')
            players[0]=actor(0,players[0].saved);players[1]=actor(1,players[1].saved)
            assert(fillContext(0,false).rows[1].label=='UI_PZST_DisableRestoration')
            assert(fillContext(1,false).rows[1].label=='UI_PZST_EnableRestoration')
        ''')
        self.assertEqual(self.image(lua), image)
        self.assertEqual(dict(lua.globals().writes.items()), writes)

    def test_actual_context_respects_global_switch_and_selected_or_loaded_p4(self):
        lua = self.boot()
        self.load_context(lua)
        lua.execute('''
            stale=fillContext(0,false).rows[1]
            own=PZAPI.ModOptions:getOptions('PZSurvivorToolkit')
            own:getOption('RestorationContextMenu'):setValue(false)
            assert(#fillContext(0,false).rows==0);click(stale);assert(players[0].sent==0)
            own:getOption('RestorationContextMenu'):setValue(true)
            P4TidyUpMeister={}
            assert(#fillContext(0,false).rows==0);click(stale);assert(players[0].sent==0)
            P4TidyUpMeister=nil
            stale.target=actor(0,{})
            click(stale);assert(stale.target.sent==0 and players[0].sent==0)
        ''')
        selected = self.boot({TARGET: self.old_image(UseContextMenu=True)}, selected_p4=True)
        self.load_context(selected)
        selected.execute("assert(#fillContext(0,false).rows==0 and #fillContext(1,false).rows==0)")

    def test_actual_feedback_levels_off_log_halo_and_p4_ownership(self):
        lua = self.boot()
        self.load_context(lua)
        image, writes = self.image(lua), dict(lua.globals().writes.items())
        lua.execute('''
            debug=PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('RestorationDebugOutput')
            debug:setValue(1)
            PZSurvivorToolkit.restorationFeedback(players[0],'UI_PZST_RestorationReturned','Base.Hammer')
            assert(#logs==0 and #halos==0)
            debug:setValue(2)
            PZSurvivorToolkit.restorationFeedback(players[0],'UI_PZST_RestorationReturned','Base.Hammer')
            assert(#logs==1 and #halos==0 and logs[1]:find('Base.Hammer',1,true))
            debug:setValue(3)
            PZSurvivorToolkit.restorationFeedback(players[0],'UI_PZST_RestorationReturned','Base.Hammer')
            assert(#logs==2 and #halos==1 and halos[1].who==players[0] and halos[1].text:find('Hammer',1,true))
            players[1].localPlayer=false
            PZSurvivorToolkit.restorationFeedback(players[1],'UI_PZST_RestorationReturned','Base.Hammer')
            assert(#logs==3 and #halos==1)
            P4TidyUpMeister={}
            PZSurvivorToolkit.restorationFeedback(players[0],'UI_PZST_RestorationReturned','Base.Hammer')
            assert(#logs==3 and #halos==1)
        ''')
        self.assertEqual(self.image(lua), image)
        self.assertEqual(dict(lua.globals().writes.items()), writes)


if __name__ == '__main__':
    unittest.main()
