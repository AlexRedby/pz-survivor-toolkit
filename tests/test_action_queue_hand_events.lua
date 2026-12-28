-- Lua public bindings only. The JVM check exercises shared cells and the
-- native matcher with real selected closures.
local root=ProjectRoot..'/PZSurvivorToolkit/42/media/lua/'
local function setup()
    local origins={}
    local env={PZSurvivorToolkit={}}
    for key,value in pairs(_G)do if key~='PZSurvivorToolkit'then env[key]=value end end
    env._G=env
    env.toolkitLuaMetatableMatches=function(value,expected)
        return type(value)=='table'and getmetatable(value)==expected
    end
    local sourceHook
    env.getFilenameOfClosure=function(callback)
        if sourceHook then sourceHook()end
        return origins[callback]
    end
    env.getModFileReader=function()error('callback binding opened a file')end
    local proof=assert(setfenv(assert(loadfile(root..'shared/PZSurvivorToolkit/SourceProof.lua')),env))()
    local function forbidden()error('callback binding invoked an event handler')end
    local primary,secondary,updated=function()forbidden()end,function()forbidden()end,function()forbidden()end
    origins[primary],origins[secondary],origins[updated]='R5_AimState.lua','R5_AimState.lua','R5_AimState.lua'
    local state={onEquipPrimary=primary,onEquipSecondary=secondary,markUpdated=updated,
        EventHandlers={onEquipPrimary=primary,onEquipSecondary=secondary}}
    env.WPANC={BowState=state}
    env.require=function(path)assert(path=='PZSurvivorToolkit/SourceProof');return proof end
    local api=assert(setfenv(assert(loadfile(root..'client/PZSurvivorToolkit/ActionQueueHandEvents.lua')),env))()
    return {env=env,proof=proof,state=state,api=api,sourceHook=function(value)sourceHook=value end}
end
local f=setup()
local callbacks,watch=f.api.archeryCallbacks()
assert(callbacks[1]==f.state.onEquipPrimary and callbacks[2]==f.state.onEquipSecondary
    and callbacks[3]==f.state.markUpdated and watch())
assert(f.api.archeryCallbacks(false)==nil)
for key in pairs(f.api)do
    assert(key=='archeryCallbacks'or key=='registeredCallbacks'or key=='registeredCallbacksMatch')
end
local function rejected(mutate)
    local case=setup();local _,current=case.api.archeryCallbacks()
    mutate(case)
    assert(not current()and case.api.archeryCallbacks()==nil,'changed hand-event binding survived')
end
rejected(function(case)case.env.WPANC=nil end)
rejected(function(case)case.state.EventHandlers.onEquipPrimary=function()end end)
rejected(function(case)case.state.markUpdated=function()end end)
rejected(function(case)case.env.toolkitLuaMetatableMatches=function()return true end end)
rejected(function(case)case.proof.captureBindings=function()return function()return true end end end)
rejected(function(case)setmetatable(case.state,{__index=function()error('inherited callback executed')end})end)
rejected(function(case)case.env.PZSurvivorToolkit.ActionQueueHandEvents={}end)
do
    local case=setup()
    case.sourceHook(function()case.env.WPANC={BowState=case.state}end)
    assert(case.api.archeryCallbacks()==nil,'closure metadata reentry hid a changed owner')
end
print('Archery callback bindings: exact exports, current ownership, unsupported inputs and reentry passed.')
