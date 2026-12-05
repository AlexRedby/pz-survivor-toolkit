local selection=require('QueueTestSelection')
if selection.kind~='mp' then return end
local checked=false
Events.OnMainMenuEnter.Add(function()
    if checked or isClient()then return end
    local reader=assert(getFileReader('smoke-user.txt',false))
    local role=reader:readLine();reader:close()
    if role~='client1' then return end
    checked=true
    local ok,problem=pcall(function()
        local expected=require('STExperienceDefaults')
        local function verify(settings)
            for key,value in pairs(expected) do
                assert(settings:getSandboxOptions():getOptionByName('STEXPERIENCE_B42.'..key):getValue()==value,
                    'Host menu setting differs '..key)
            end
        end
        local settings=ServerSettings.new('queue-smoke')
        assert(settings:loadFiles(),'Host settings failed to load')
        verify(settings)
        local screen=assert(MainScreen.instance.serverSettingsScreen)
        local panel=assert(screen.pageEdit)
        screen:aboutToShow()
        panel.settings=settings
        panel:aboutToShow()
        panel:setVisible(true)
        panel:settingsFromUI()
        verify(settings)
        assert(settings:saveFiles(),'Host settings failed to save')
        panel:setVisible(false)
        local reopened=ServerSettings.new('queue-smoke')
        assert(reopened:loadFiles(),'Host settings failed to reload')
        verify(reopened)
        screen:aboutToShow()
        panel.settings=reopened
        panel:aboutToShow()
        panel:setVisible(true)
        panel:settingsFromUI()
        verify(reopened)
        panel:setVisible(false)
        print('[STEX_TEST] HOST_SETTINGS '..require('QueueHealthEvents').encode({passed=true,
            values=expected,producer='ServerSettingsScreen.pageEdit:aboutToShow/settingsFromUI; ServerSettings.saveFiles/loadFiles'}))
    end)
    if not ok then print('[QUEUE_TEST] FAIL standardized-experience host-settings '..tostring(problem)) end
end)
