-- Load the installed Equip and pickup classes. Simulate only the actor,
-- factory identity and authority mode. No world conversion or pickup runs here.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Generator Equip requires native sources.') end
    return
end
NativeKahluaTableLookup=true
local setup=assert(loadfile(ProjectRoot..'/tests/support/queue_equip.lua'))()

local function check(server,changed)
    local s=setup(changed)
    s.mode(false,server)
    s.f.native('shared/TimedActions/ISTakeGenerator.lua')
    local drop=s.f.project('ActionQueueGeneratorDrop')
    local previous=require
    require=function(name)
        if name=='PZSurvivorToolkit/ActionQueueGeneratorDrop' then return drop end
        return previous(name)
    end
    local classify=getClassSimpleName
    local factory=instanceItem
    getClassSimpleName=function(value)
        if value==factory then return 'LuaJavaInvoker' end
        return classify(value)
    end
    getTimestampMs=function() return 1000 end
    getOnlinePlayers=function() return {contains=function(_,actor) return actor==s.actor end} end
    local recovery=s.f.project('ActionQueueGeneratorRecovery')
    local source,tool=s.item(nil,true),s.item()
    source.heavy=true
    source.getFullType=function() return 'Base.Generator' end
    tool.getFullType=function() return 'Base.Razor' end
    local square={}
    s.actor.getCurrentSquare=function() return square end
    s.actor.primary,s.actor.secondary=source,source
    local equip,take=ISEquipWeaponAction.complete,ISTakeGenerator.complete
    local ok,reason=recovery.arm(s.actor,{sourceID=source:getID(),toolID=tool:getID(),episode=1})
    if changed then
        assert(not ok and reason=='native-source','unexpected source admitted: '..changed)
    else
        assert(ok,reason)
        recovery.cancel(s.actor,1)
    end
    if server and ok then
        assert(recovery.authorizes(ISEquipWeaponAction,'complete',ISEquipWeaponAction.complete))
        assert(recovery.authorizes(ISTakeGenerator,'complete',ISTakeGenerator.complete))
    else
        assert(ISEquipWeaponAction.complete==equip and ISTakeGenerator.complete==take)
    end
    assert(s.actor.primary==source and s.actor.secondary==source and s.effects()==0)
end

check(false)
check(true)
check(true,'ISEquipWeaponAction.lua')
check(true,'ISTakeGenerator.lua')
if TestCoverage then TestCoverage('source-contract','passed','Generator recovery admission and authority callbacks against installed Equip and pickup sources.') end
