-- Retention Grab wrappers are independent of the current owned hand-intent provider.
-- Use real native sources and Toolkit installers; no removed P4 adapter supplies proof.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Grab compatibility source checks require native Lua sources.') end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function checkOrder(latePublication)
    local retention
    local calls={grab=0,one=0,half=0}
    local f=create(false,{carried=true,beforeQueueLoad=function(e)
        for name,key in pairs({onGrabItems='grab',onGrabOneItems='one',onGrabHalfItems='half'}) do
            e.ISInventoryPaneContextMenu[name]=function(items,player)
                assert(player==0 and #items==1,'native delegate arguments changed')
                calls[key]=calls[key]+1;return key,'forwarded'
            end
        end
        if not latePublication then retention=e.require('PZSurvivorToolkit/ItemRetentionUI') end
    end})
    local e,t=f.env,f.env.PZSurvivorToolkit
    local compat=t.ActionQueueCompat
    assert(not compat.isInstalled('P4TidyUpMeister'),'removed P4 provider must not install')
    local intent=e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    local restoration=e.require('PZSurvivorToolkit/ActionQueueRestoration')
    assert(restoration.prepareOwnHandIntent() and intent.status(),
        'real owned restoration installer must authenticate hand intent without P4')
    local before={}
    for _,name in ipairs({'onGrabItems','onGrabOneItems','onGrabHalfItems'}) do
        before[name]=e.ISInventoryPaneContextMenu[name]
    end
    if latePublication then retention=e.require('PZSurvivorToolkit/ItemRetentionUI') end
    local installer,count
    count=0
    for _,callback in ipairs(f.events.OnGameStart or {}) do
        if callback==retention.install then installer,count=callback,count+1 end
    end
    assert(count==1,'owned retention late installer missing or duplicated')
    installer()
    for name,callback in pairs(before) do
        local menu=e.ISInventoryPaneContextMenu
        local wrapped=menu[name]
        assert(wrapped~=callback and retention.isContextWrapper(menu,name),'actual late wrapper missing: '..name)
        local first,second=wrapped({{items={}}},0)
        local key=name=='onGrabItems'and 'grab'or name=='onGrabOneItems'and 'one'or 'half'
        assert(first==key and second=='forwarded'and calls[key]==1,
            'late wrapper must reach native Grab delegate exactly once')
        assert(intent.status(),'retention Grab installation must preserve authenticated own hand intent')
        assert(not retention.isContextWrapper({},name),'foreign menu owner must fail closed')
        menu[name]=function(...) return wrapped(...) end
        assert(not retention.isContextWrapper(menu,name),'foreign callback replacement must fail closed')
        retention.install()
        assert(not retention.isContextWrapper(menu,name),'reinstall must not approve a replaced delegate')
        menu[name]=wrapped
        -- Retention recognition grants no hand-intent authority. A forged
        -- predicate/namespace cannot bless a changed native equipment helper.
        local native=menu.equipWeapon
        menu.equipWeapon=function(...) return native(...) end
        assert(not intent.status(),'foreign equipment helper must revoke own intent')
        local predicate=retention.isContextWrapper
        retention.isContextWrapper=function() return true end
        assert(not intent.status(),'replaced owner predicate must not grant hand intent')
        retention.isContextWrapper=predicate
        t.ItemRetention={isContextWrapper=predicate}
        assert(not intent.status(),'replaced retention namespace must not grant hand intent')
        t.ItemRetention=retention
        menu.equipWeapon=native
        assert(intent.status(),'restoring exact equipment helper must recover own intent')
        local owner=t.ActionQueueTidyIntent
        t.ActionQueueTidyIntent={status=owner.status}
        assert(not intent.status(),'replaced intent namespace must fail closed')
        t.ActionQueueTidyIntent=owner
        assert(intent.status(),'restoring exact intent owner must recover its guard')
    end
end
checkOrder(false)
checkOrder(true)
print('Owned retention Grab late wrappers and P4-free restoration guards passed with early/late owner publication.')
if TestCoverage then TestCoverage('source-contract','passed') end
