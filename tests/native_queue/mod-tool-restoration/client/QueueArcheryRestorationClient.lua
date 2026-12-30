local Fixture = require 'QueueArcheryRestoration'
local Proof = require 'PZSurvivorToolkit/SourceProof'
local T = PZSurvivorToolkit
local C = {}
local bodyType='WPANC_NockArrowAction'

local function tracking(s, checkChoice)
    local Events = require 'PZSurvivorToolkit/ActionQueueHandEvents'
    local Facts = require 'PZSurvivorToolkit/ActionQueueHandEffectFacts'
    local Recipes = require 'PZSurvivorToolkit/ActionQueueHandEventRecipes'
    local Effects = require 'PZSurvivorToolkit/ActionQueueHandEffects'
    local callbacks, watch = Events.archeryCallbacks()
    assert(callbacks and not rawequal(callbacks[1],callbacks[2])
        and not rawequal(callbacks[1],callbacks[3]) and not rawequal(callbacks[2],callbacks[3]),
        'expected distinct archery closure roots')
    s.archeryCallbacks=s.archeryCallbacks or callbacks
    for index, callback in ipairs(callbacks) do
        assert(rawequal(callback,s.archeryCallbacks[index]),'archery closure roots changed during the case')
    end
    local snapshot=assert(Events.registeredCallbacks())
    local report=assert(Facts.observe(s.player,snapshot))
    assert(toolkitLuaCaptureFactsApiMatches(toolkitLuaCaptureFactsMatch),'native capture API unavailable')
    -- Both equip callbacks and markUpdated are supplied as separate roots. A
    -- Boolean result requires one shared UpValue, even if its actor entry exists.
    local absent=toolkitLuaCaptureFactsMatch(callbacks,Recipes.archeryTracking(s.player))
    assert(type(absent)=='boolean','archery shared tracking cell unavailable')
    local observed={}
    for _,row in ipairs(report.callbacks) do
        if row.profile=='archery' then
            local slot=row.phase=='primary' and 1 or 2
            assert(not observed[row.phase] and rawequal(row.callback,callbacks[slot])
                and row.status=='observed' and row.facts and row.facts.trackingAbsent==absent,
                'archery phase did not report the shared tracking observation')
            observed[row.phase]=true
        end
    end
    local root=s.player:getInventory()
    local bow=assert(root:getItemById(s.ids.bowId))
    local result={sharedTrackingAbsent=absent,primaryObserved=observed.primary,secondaryObserved=observed.secondary,
        status=report.status,scope=report.scope,effectComplete=report.effectComplete,
        bowCertified=Effects.certify(s.player,{bow})~=nil}
    if checkChoice then
        local choice=assert(root:getItemWithID(s.ids.choiceId))
        result.choiceCertified=Effects.certify(s.player,{choice})~=nil
    end
    assert(watch() and Events.registeredCallbacksMatch(snapshot),'archery registrations changed during observation')
    return result
end

local function startedReceipt(s, e, q, action)
    local acknowledgements=T.ActionQueueAcknowledgements
    s.receipt=s.receipt or acknowledgements.capture(action)
    local state=acknowledgements.state(action,s.receipt)
    if state~='started' then return end
    e.nockReceipt={state=state,kind=s.receipt.kind,generation=s.receipt.generation,
        queueGeneration=q.toolkitOperationGeneration or 0,
        current=q.current==action and q.queue[1]==action,queueMatches=s.receipt.queue==q,
        nativeMatches=s.receipt.native==action.action}
    return true
end

function C.produce(s,e)
    local player, ids=s.player,s.ids
    local bow=assert(player:getInventory():getItemById(ids.bowId))
    e.tracking={before=tracking(s)}
    local menu=ISContextMenu.get(player:getPlayerNum(),50,50)
    ISInventoryPaneContextMenu.doReloadMenuForWeapon(player,bow,menu)
    local option
    for _,row in ipairs(menu.options) do
        if Proof.closure(row.onSelect,'WPANC_BowReloadUI.lua') and row.target==player
            and row.param1==bow and row.param2==ids.material and not row.notAvailable then
            assert(not option,'duplicate WPANC material option')
            option=row
        end
    end
    assert(option,'WPANC material option missing')
    menu:hideAndChildren()
    option.onSelect(option.target,option.param1,option.param2)
    return {producer='WPANC.BowReloadUI/nock',bodyType=bodyType,
        expectedBodyItemId=ids.bowId,tailQueued=true,material=ids.material}
end

local function drink(s)
    local player=s.player
    player:getStats():set(CharacterStat.THIRST,.8)
    player:getMoodles():Update()
    if isClient() then syncPlayerStats(player,SyncPlayerStatsPacket.getBitMaskForStat(CharacterStat.THIRST)) end
    ISInventoryPaneContextMenu.onDrinkFluid(assert(player:getInventory():getItemWithID(s.ids.tailId)),1,player)
end

function C.tick(s,e,q)
    local action=q.current
    if action and action.Type==bodyType and action.action and action:isStarted() then
        assert(action.requestedMaterial==s.ids.material,'material differs on started WPANC action')
        if not e.tracking.active then e.tracking.active=tracking(s,true) end
        e.armed=true
        local fresh=not isClient() or e.nockReceipt or startedReceipt(s,e,q,action)
        if s.ids.case=='archery-nock-stop' and not e.interrupted then
            if not fresh then return end
            e.atStop=assert(Fixture.snapshot(s))
            s.stopQueue,s.stoppedAction=q,action
            e.reset={beforeGeneration=q.toolkitOperationGeneration or 0}
            e.interrupted=true
            action:forceStop()
        end
        return
    end
    if s.fresh or #q.queue>0 or s.player:hasTimedActions() or not e.armed then return end
    if s.ids.case=='archery-nock-stop' then
        if not e.interrupted then return end
        e.reset.afterGeneration=q.toolkitOperationGeneration or 0
        e.reset.sameQueue=rawequal(q,s.stopQueue)
        e.reset.cleared=q.current==nil
        if isClient() then
            e.reset.receiptRevoked=T.ActionQueueAcknowledgements.observe(s.stoppedAction,s.receipt)==nil
        end
    elseif not s.choiceQueued then
        local row=Fixture.snapshot(s)
        if not row or row.ammo~=1 or row.originalPresent or row.loadedMaterial~=s.ids.material then return end
        e.nocked=row
        e.tracking.nocked=tracking(s,true)
        local item=assert(s.player:getInventory():getItemWithID(s.ids.choiceId))
        ISInventoryPaneContextMenu.equipWeapon(item,false,false,s.player:getPlayerNum())
        s.choiceQueued=true
        return
    else
        local row=Fixture.snapshot(s)
        if not row or row.hands.secondary~=s.ids.choiceId or row.ammo~=0 or #row.arrows~=1 then return end
        e.choice=row
    end
    e.tracking.settled=tracking(s)
    s.fresh=true
    drink(s)
end

return C
