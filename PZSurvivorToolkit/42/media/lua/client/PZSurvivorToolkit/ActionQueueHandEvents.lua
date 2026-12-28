-- Read-only hand-event inputs. Registry observations describe current callbacks
-- only: no closure effects, queued dispatch, execution freshness or edit rights.
local Proof=require 'PZSurvivorToolkit/SourceProof'
local Toolkit=PZSurvivorToolkit
local Events={}
Toolkit.ActionQueueHandEvents=Events
local kind,equal,call=type,rawequal,pcall
local meta=toolkitLuaMetatableMatches
local snapshotNative=toolkitEquipEventCallbacks
local matchNative=toolkitEquipEventCallbacksMatch
local registryAPI=toolkitEquipEventRegistryApiMatches
local own,capture,closure=Proof.own,Proof.captureBindings,Proof.closure
local archeryCallbacks,registered,revalidate
local function plain(value)return kind(value)=='table'and kind(meta)=='function'and meta(value,nil)end
local function captureArcheryCallbacks()
    if not plain(_G)or not plain(Toolkit)or not plain(Events)or not plain(Proof)
        or not equal(PZSurvivorToolkit,Toolkit)or not equal(Toolkit.ActionQueueHandEvents,Events)
        or not equal(Events.archeryCallbacks,archeryCallbacks)
        or not equal(toolkitLuaMetatableMatches,meta)
        or Proof.own~=own or Proof.captureBindings~=capture or Proof.closure~=closure then return end
    local owner=WPANC
    if not plain(owner)then return end
    local state=own(owner,'BowState')
    if not plain(state)then return end
    local handlers=own(state,'EventHandlers')
    if not plain(handlers)then return end
    local primary,secondary,updated=own(state,'onEquipPrimary'),own(state,'onEquipSecondary'),own(state,'markUpdated')
    if own(handlers,'onEquipPrimary')~=primary or own(handlers,'onEquipSecondary')~=secondary then return end
    local watch=capture({{owner=_G,keys={'PZSurvivorToolkit','WPANC','toolkitLuaMetatableMatches','getFilenameOfClosure'}},
        {owner=Toolkit,keys={'ActionQueueHandEvents'}},{owner=Events,keys={'archeryCallbacks'}},
        {owner=Proof,keys={'own','captureBindings','closure'}},
        {owner=owner,keys={'BowState'}},{owner=state,keys={'onEquipPrimary','onEquipSecondary','markUpdated','EventHandlers'}},
        {owner=handlers,keys={'onEquipPrimary','onEquipSecondary'}}})
    if kind(watch)=='function'and watch()
        and closure(primary,'R5_AimState.lua')and closure(secondary,'R5_AimState.lua')
        and closure(updated,'R5_AimState.lua')and watch()then return {primary,secondary,updated},watch end
end
archeryCallbacks=function(...)
    if select('#',...)~=0 then return end
    local ok,callbacks,watch=call(captureArcheryCallbacks)
    if ok then return callbacks,watch end
end
Events.archeryCallbacks=archeryCallbacks

local function registryBindings()
    if not plain(Toolkit)or not plain(Events)or not plain(Proof)
        or not equal(PZSurvivorToolkit,Toolkit)or not equal(Toolkit.ActionQueueHandEvents,Events)
        or Events.registeredCallbacks~=registered or Events.registeredCallbacksMatch~=revalidate
        or not equal(toolkitLuaMetatableMatches,meta)
        or not equal(toolkitEquipEventCallbacks,snapshotNative)or not equal(toolkitEquipEventCallbacksMatch,matchNative)
        or not equal(toolkitEquipEventRegistryApiMatches,registryAPI)
        or kind(snapshotNative)~='function'or kind(matchNative)~='function'or kind(registryAPI)~='function'
        or not registryAPI(snapshotNative)or not registryAPI(matchNative)
        or Proof.captureBindings~=capture then return end
    return capture({{owner=_G,keys={'toolkitLuaMetatableMatches','toolkitEquipEventCallbacks',
            'toolkitEquipEventCallbacksMatch','toolkitEquipEventRegistryApiMatches'}},
        {owner=Toolkit,keys={'ActionQueueHandEvents'}},
        {owner=Events,keys={'registeredCallbacks','registeredCallbacksMatch'}},
        {owner=Proof,keys={'captureBindings'}}})
end
local function list(value)
    if not plain(value)then return false end
    local count,maximum=0,0
    for key,callback in pairs(value)do
        if kind(key)~='number'or key%1~=0 or key<1 or kind(callback)~='function'then return false end
        count=count+1;if key>maximum then maximum=key end
    end
    return count==maximum
end
local function snapshotShape(value)
    if not plain(value)or not list(value.primary)or not list(value.secondary)then return false end
    for key in pairs(value)do if key~='primary'and key~='secondary'then return false end end
    return true
end
local function currentSnapshot()
    local watch=registryBindings()
    if kind(watch)~='function'or not watch()then return end
    local value=snapshotNative()
    if snapshotShape(value)and watch()and matchNative(value.primary,value.secondary)==true and watch()then return value end
end
registered=function(...)
    if select('#',...)~=0 then return end
    local ok,value=call(currentSnapshot)
    if ok then return value end
end
local function sameSnapshot(value)
    if not snapshotShape(value)then return end
    local watch=registryBindings()
    -- Native matching is read-only and cannot reenter Lua. Retain the caller's
    -- exact array contents across the metadata/API guards as well.
    local input=capture({{owner=value,exact=true},{owner=value.primary,exact=true},{owner=value.secondary,exact=true}})
    if kind(watch)~='function'or kind(input)~='function'or not watch()or not input()then return end
    local matched=matchNative(value.primary,value.secondary)
    if kind(matched)=='boolean'and watch()and input()then return matched end
end
revalidate=function(...)
    if select('#',...)~=1 then return end
    local ok,value=call(sameSnapshot,...)
    if ok then return value end
end
Events.registeredCallbacks,Events.registeredCallbacksMatch=registered,revalidate
return Events
