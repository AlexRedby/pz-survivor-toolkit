require "Hotbar/ISHotbar"
require "PZSurvivorToolkit/ActionQueueAcknowledgements"
local Settlement = require "PZSurvivorToolkit/ActionQueueSettlement"
local Proof = require "PZSurvivorToolkit/SourceProof"
local proofClosure = Proof and Proof.closure
local Transfers = require "PZSurvivorToolkit/ActionQueueTransfers"
local Intent = {}
PZSurvivorToolkit.ActionQueueTidyIntent = Intent
local states, watching = setmetatable({}, {__mode='k'}), setmetatable({}, {__mode='k'})
local transfers=setmetatable({}, {__mode='k'})
local scope, guard, wrappedUI, installed
local serial=0
local ownProvider, handRequests=false,{}
local ownWaiting={}
local ownPending={}
local awaitOwn
local function forgetOwn(record)
    local bucket=ownWaiting[record.player]
    if bucket and bucket.records[record.action]==record then
        bucket.records[record.action]=nil;bucket.count=bucket.count-1
        if bucket.count==0 then ownWaiting[record.player]=nil end
    end
    local pending=ownPending[record.player]
    if pending and pending.records[record.action]==record then
        pending.records[record.action]=nil;pending.count=pending.count-1
        if pending.count==0 then ownPending[record.player]=nil end
    end
    if ownProvider and not ownPending[record.player]then states[record.player]=nil end
end
local function rememberOwn(record)
    if not ownProvider or record.kind~='equip'then return end
    local bucket=ownPending[record.player]
    if not bucket then
        local queue=ISTimedActionQueue.queues[record.player]
        bucket={records={},count=0,queue=queue,generation=queue and(queue.toolkitOperationGeneration or 0)}
        ownPending[record.player]=bucket
    end
    if not bucket.records[record.action]then bucket.records[record.action]=record;bucket.count=bucket.count+1 end
end
local bindingCapture=Proof and Proof.captureBindings
local bindingType,bindingMeta,bindingRaw,bindingPairs,bindingEach,bindingEqual=type,getmetatable,rawget,pairs,ipairs,rawequal
local bindingGlobals,bindingToolkit,bindingFilename=_G,PZSurvivorToolkit,getFilenameOfClosure
local bindingState,guardBinding={revision=0},nil
local transferListenerFactory
local function bindingOwn(owner,key)
    if bindingType(owner)~='table'then return nil end
    if bindingMeta(owner)==nil then local value=bindingRaw(owner,key);return value end
    local count=0
    for name,value in bindingPairs(owner)do
        count=count+1
        if count>128 then return nil end
        if bindingEqual(name,key)then return value end
    end
    return nil
end
local function pack(...) return {n=select('#',...),...} end
local function identity(item) return item and {id=item:getID(),kind=item:getFullType()} or false end
local function same(item, ref) return item and ref and item:getID()==ref.id and item:getFullType()==ref.kind or not item and not ref end
local function resolve(player, ref)
    if not ref then return false end
    local item=player:getInventory():getItemById(ref.id)
    if same(item,ref) and item:getContainer()==player:getInventory() then return item end
end
local function clear(player)
    local value=states[player]
    if value then for action in pairs(value.pending) do watching[action]=nil end end
    for action in pairs(transfers) do if action.character==player then transfers[action]=nil end end
    states[player]=nil
    ownWaiting[player]=nil
    ownPending[player]=nil
end
local function state(player,record)
    local queue=ISTimedActionQueue.getTimedActionQueue(player)
    local value=states[player]
    if not value or value.queue~=queue then clear(player);value={queue=queue,pending={},pickups={},returnIntents={},hands={},worn={},attached={},activation={},versions={},idle=0};states[player]=value end
    if record then rememberOwn(record)end
    return value
end
-- A committed return waiver is deliberate inventory intent. Its publication
-- comes from Settlement's private earned-loan proof, never from a copied flag.
function Intent.canKeepReturn(action)
    if not guard then return P4TidyUpMeister == nil end
    local player=action and action.character
    local queue=player and ISTimedActionQueue.queues[player]
    return player and not player:isDead() and getSpecificPlayer(player:getPlayerNum())==player
        and queue and queue.character==player and getmetatable(action)==ISInventoryTransferAction
        and action.srcContainer==player:getInventory() and action.destContainer~=action.srcContainer
        and guard() and guard(action) or false
end
function Intent.keepReturn(action,handle)
    if not guard then return P4TidyUpMeister == nil end
    if not Intent.canKeepReturn(action) or type(Settlement.returnRetention)~='function' then return false end
    local retained=Settlement.returnRetention(handle,action)
    local player=action.character
    local queue=ISTimedActionQueue.queues[player]
    local inventory=player:getInventory()
    local requested=retained and (retained.requestedItem or retained.item)
    if not retained or retained.character~=player or retained.queue~=queue
        or retained.generation~=(queue.toolkitOperationGeneration or 0)
        or retained.source~=inventory or retained.source~=action.srcContainer
        or retained.destination~=action.destContainer or requested~=action.item
        or not instanceof(requested,'InventoryItem') or not instanceof(retained.item,'InventoryItem')
        or (retained.item~=requested and (not isClient()
            or retained.item:getID()~=requested:getID() or retained.item:getFullType()~=requested:getFullType()))
        or retained.item:getContainer()~=inventory
        or inventory:getItemById(retained.item:getID())~=retained.item then return false end
    local owner=retained.owner
    if owner and (type(owner.id)~='number' or type(owner.fullType)~='string') then return false end
    if ownProvider then return true end -- No external provider can re-create this waived return.
    local value=state(player)
    value.returnIntents[retained.item:getID()]={item=identity(retained.item),source=inventory,destination=retained.destination,
        generation=retained.generation,owner=owner and {id=owner.id,kind=owner.fullType} or nil}
    return true
end
local function keptReturn(player,value,action)
    local retained=action.item and value.returnIntents[action.item:getID()]
    if not retained or retained.generation~=(value.queue.toolkitOperationGeneration or 0)
        or retained.source~=player:getInventory() or action.srcContainer~=retained.source
        or resolve(player,retained.item)~=action.item then return false end
    local groups=action.queueList
    if type(groups)~='table' or #groups~=1 or type(groups[1].items)~='table'
        or #groups[1].items~=1 then return false end
    local member=groups[1].items[1]
    local adapters=PZSurvivorToolkit.ActionQueueItemEditAdapters
    if member~=action.item and not (adapters and type(adapters.matchesTransferMember)=='function'
        and adapters.matchesTransferMember(action,member)) then return false end
    local destination=retained.destination
    if retained.owner then
        local holder=player:getInventory():getItemById(retained.owner.id)
        if not same(holder,retained.owner) then return false end
        if type(holder.getInventory)=='function' then destination=holder:getInventory()
        elseif type(holder.getItemContainer)=='function' then destination=holder:getItemContainer()
        else return false end
        local policy=PZSurvivorToolkit.ActionQueuePolicy
        if policy and type(policy.isCarriedContainer)=='function' then
            if not policy.isCarriedContainer(destination,player) then return false end
        elseif holder:getContainer()~=player:getInventory() then return false end
    end
    return action.destContainer==destination
end
local blockedReturnBinding
local function blockedReturnMethods()
    local checker,hint=Settlement.returnRestorationBlocked,Settlement.hasActiveBlockedReturn
    if PZSurvivorToolkit.ActionQueueSettlement~=Settlement or not Proof or Proof.closure~=proofClosure
        or type(proofClosure)~='function'or type(checker)~='function' or type(hint)~='function'
        or not proofClosure(checker,'ActionQueueSettlement.lua')or not proofClosure(hint,'ActionQueueSettlement.lua')then return end
    if not blockedReturnBinding then blockedReturnBinding={checker=checker,hint=hint}end
    if checker==blockedReturnBinding.checker and hint==blockedReturnBinding.hint then return blockedReturnBinding end
end
local function blockedReturn(action)
    local methods=blockedReturnMethods()
    if not methods then return false end
    local ok,result=pcall(methods.checker,action)
    return ok and result==true
end
local function mayHaveBlockedReturn(player)
    if not PZSurvivorToolkit.Settings.actionQueue()then return false end
    local methods=blockedReturnMethods()
    if not methods then return false end
    local ok,present=pcall(methods.hint,player)
    -- Active current-generation debt only enables read-only buffering. Every
    -- suppressed action still needs the separate exact episode proof.
    return ok and present==true
end

local function consumeKeptReturns(value,consumed)
    local count=0
    for id in pairs(consumed)do
        if value.returnIntents[id]then value.returnIntents[id]=nil;count=count+1 end
    end
    return count
end
-- Only the live private observer can publish a confirmed explicit equipment
-- intent. This DTO describes identity; Settlement independently proves pickup.
function Intent.confirmedEquipmentIntent(action,receipt)
    local record=watching[action]
    if not record or not guard or not guard(record.executor or action) then return end
    if watching[action]~=record or record.action~=action or record.kind~='equip'
        or not record.accepted or not record.finished or not record.effect
        or not record.nativeConfirmed or record.confirmedProof~=receipt or record.proof~=receipt then return end
    return {id=record.item.id,fullType=record.item.kind}
end
local function confirm(record)
    if ownProvider then awaitOwn(record)end
    local action,player=record.executor or record.action,record.player
    if not record.accepted or not record.finished or not record.effect or not guard(action) then return end
    local item=resolve(player,record.item)
    if not item then return end
    if not record.nativeConfirmed then
        if not Settlement.confirmEffect(record.proof,true) then return end
        record.nativeConfirmed,record.confirmedProof=true,record.proof
    elseif record.confirmedProof~=record.proof then return end
    local value=state(player)
    local function remember(group,slot,ref)
        local key=group..':'..tostring(slot)
        if (value.versions[key] or 0)<=record.serial then value[group][slot]=ref;value.versions[key]=record.serial end
    end
    local function hand(slot,ref) remember('hands',slot,ref) end
    if record.kind=='grab' then value.pickups[record.item.id]=record.item
    elseif record.kind=='equip' then
        if action.twoHands then
            hand('primary',record.item);hand('secondary',record.item)
        else
            local slot=action.primary and 'primary' or 'secondary'
            hand(slot,record.item)
            if record.clearedOpposite then hand(action.primary and 'secondary' or 'primary',false) end
        end
    elseif record.kind=='unequip' then
        for slot,ref in pairs(record.beforeHands) do if same(item,ref) then hand(slot,false) end end
        if record.beforeWorn then remember('worn',record.location,false) end
        value.pickups[record.item.id]=record.item
    elseif record.kind=='wear' then
        local location=item:IsClothing() and item:getBodyLocation() or item:canBeEquipped()
        remember('worn',location,record.item)
    elseif record.kind=='attach' then
        remember('attached',action.slot,record.item)
    end
    if record.kind=='equip' and item:canBeActivated() then value.activation[record.item.id]={item=record.item,activated=record.activated} end
    if record.kind=='equip' and type(Settlement.retainExplicitEquipment)=='function' then
        local ok,retained=pcall(Settlement.retainExplicitEquipment,record.action,record.proof)
        -- Native equipment may be visible before its pickup receipt. Keep the
        -- original private observation; never consume its effect proof twice.
        if ok and retained==nil then return false end
    end
    value.pending[record.action],watching[record.action]=nil,nil
    forgetOwn(record)
    return true
end
local function captureBefore(action,record)
    local primary,secondary=action.character:getPrimaryHandItem(),action.character:getSecondaryHandItem()
    record.oppositeBefore=identity(primary)
    if action.primary then record.oppositeBefore=identity(secondary) end
    if record.kind=='unequip' then
        record.beforeHands={primary=identity(primary),secondary=identity(secondary)}
        local item=action.item
        record.location=item:IsClothing() and item:getBodyLocation() or item:canBeEquipped()
        record.beforeWorn=record.location and same(action.character:getWornItem(record.location),record.item)
    end
end
-- Read-only integration status for diagnostics; this grants no queue rights.
function Intent.status(action)
    if not guard then return false,'not_installed' end
    return guard(action)
end
function Intent.start(action)
    local record=watching[action]
    if record and guard(action) then captureBefore(action,record);record.started=true end
end
local function groupItems(action)
    local group=action.queueList and action.queueList[1]
    local refs={}
    for _,item in ipairs(group and group.items or {action.item}) do refs[#refs+1]=identity(item) end
    return refs
end
local function transfer(action)
    local batch=transfers[action]
    if not batch then batch={records={}};transfers[action]=batch end
    return batch
end
-- Explicit grab candidates stay private and live only across one native merge.
local function canObserveTransfers(action)
    return guard and guard(action) or false
end
local transferCallbacks={}
function transferCallbacks.merging(action)
    if not guard or not guard(action) then return end
    local queue=ISTimedActionQueue.getTimedActionQueue(action.character)
    local candidates={}
    for _,child in ipairs(queue.queue)do
        local record=watching[child]
        if child~=action and record and record.kind=='grab' and guard(child)
            and child.srcContainer==action.srcContainer and child.destContainer==action.destContainer then
            candidates[#candidates+1]=record
        end
    end
    return candidates
end
local function transferMerged(action,candidates)
    local queue=ISTimedActionQueue.getTimedActionQueue(action.character)
    for _,record in ipairs(candidates or {})do
        if queue:indexOf(record.action)==-1 then
            for _,group in ipairs(action.queueList or {})do for _,item in ipairs(group.items)do
                if same(item,record.item)then
                    record.executor=action;record.enqueued=true
                    transfer(action).records[record.item.id]=record
                end
            end end
        end
    end
    local batch=transfers[action]
    -- Host merges AFTER consuming its group; SP refreshes the attempted members.
    if candidates and batch and batch.attempted and not isClient()then batch.attempted=groupItems(action)end
end
-- Authenticate this listener's private state and nested guard owner separately
-- from the generic dispatch registry. No private record escapes this factory.
transferListenerFactory=function(action,callback,canObserve,events,trustedFactory)
    if bindingType(action)~='table'or bindingType(trustedFactory)~='function'
        or not bindingEqual(callback,transferMerged)or not bindingEqual(canObserve,canObserveTransfers)
        or not bindingEqual(events,transferCallbacks)or not guardBinding
        or bindingType(bindingCapture)~='function'or bindingMeta(bindingGlobals)~=nil or bindingMeta(bindingToolkit)~=nil
        or bindingMeta(Intent)~=nil or bindingMeta(Proof)~=nil
        or not bindingEqual(bindingOwn(bindingGlobals,'PZSurvivorToolkit'),bindingToolkit)
        or not bindingEqual(bindingOwn(bindingGlobals,'getFilenameOfClosure'),bindingFilename)
        or not bindingEqual(bindingOwn(bindingToolkit,'ActionQueueTidyIntent'),Intent)
        or not bindingEqual(bindingOwn(Intent,'transferListenerBinding'),transferListenerFactory)
        or not bindingEqual(bindingOwn(Proof,'captureBindings'),bindingCapture)then return nil end
    local specifications={{owner=bindingGlobals,keys={'PZSurvivorToolkit','getFilenameOfClosure'}},
        {owner=bindingToolkit,keys={'ActionQueueTidyIntent'}},{owner=Intent,keys={'transferListenerBinding'}},
        {owner=Proof,keys={'captureBindings'}},{owner=bindingState,keys={'revision'}},
        {owner=transferCallbacks,exact=true},
        {owner=watching,keys={action}},{owner=transfers,keys={action}}}
    local leases,pendingFactories={},{}
    if guard then
        if not guardBinding or not bindingEqual(guard,guardBinding.guard)
            or bindingType(guardBinding.sourceFactory)~='function'then return nil end
        specifications[#specifications+1]={owner=guardBinding,exact=true}
        local helperSpecifications={}
        for _,entry in bindingEach(guardBinding.helpers)do
            if not bindingEqual(bindingOwn(entry.owner,entry.name),entry.callback)then return nil end
            local specification=helperSpecifications[entry.owner]
            if not specification then
                specification={owner=entry.owner,keys={}}
                helperSpecifications[entry.owner]=specification
                specifications[#specifications+1]=specification
            end
            specification.keys[#specification.keys+1]=entry.name
        end
        pendingFactories[#pendingFactories+1]={factory=guardBinding.sourceFactory,second=guardBinding.valid,third=guardBinding.wrapper}
    end
    local record=watching[action]
    local batch=transfers[action]
    if record then specifications[#specifications+1]={owner=record,exact=true}end
    if batch then specifications[#specifications+1]={owner=batch,keys={'records','attempted'}}end
    local actor=bindingOwn(action,'character')
    if actor~=nil then
        specifications[#specifications+1]={owner=states,keys={actor}}
        local state=states[actor]
        if state then specifications[#specifications+1]={owner=state,keys={'queue','pending','pickups','returnIntents','hands','worn','attached','activation','versions','idle'}}end
    end
    local watch=bindingCapture(specifications)
    if not watch then return nil end
    -- Freeze our own dispatch fields before any owner factory can reenter.
    for _,entry in bindingEach(pendingFactories)do
        if not trustedFactory(entry.factory)or not watch()then return nil end
        local lease=entry.factory(action,entry.second,entry.third,entry.fourth,trustedFactory)
        if bindingType(lease)~='function'then return nil end
        leases[#leases+1]=lease
    end
    if not watch()then return nil end
    return function(facts)
        if not watch()then return false end
        for _,lease in bindingEach(leases)do if not lease(facts)then return false end end
        return watch()
    end
end
Intent.transferListenerBinding=transferListenerFactory
function Intent.begin(action,phase)
    local record=watching[action]
    local waiting=ownProvider and ownWaiting[action.character]
    if waiting and phase=='perform'and getmetatable(action)==ISInventoryTransferAction and guard(action)
        and action.srcContainer==action.character:getInventory()and action.destContainer~=action.srcContainer then
        -- A newer exact outbound request conservatively retires old finished
        -- equipment observations. No transfer effect or return waiver is inferred.
        local value=states[action.character]
        for _,ref in ipairs(groupItems(action))do
            for pending,previous in pairs(waiting.records)do
                if previous.item.id==ref.id and previous.item.kind==ref.kind then
                    watching[pending]=nil;if value then value.pending[pending]=nil end
                    forgetOwn(previous)
                end
            end
        end
    end
    if not ownProvider and phase=='perform' and getmetatable(action)==ISInventoryTransferAction and guard and guard(action)
        and (record or states[action.character] or transfers[action]) then
        local batch=transfer(action)
        if record and record.kind=='grab' then batch.records[record.item.id]=record end
        batch.attempted=groupItems(action)
        for _,ref in ipairs(batch.attempted) do
            local member=batch.records[ref.id]
            if member and not member.proof then member.proof=Settlement.captureEffect(action) end
        end
        return true
    end
    if ownProvider and record and not guard(action)then
        local value=states[record.player]
        if value then value.pending[action]=nil end
        watching[action]=nil;forgetOwn(record)
        return false
    end
    if not record then return false end
    if phase=='perform' and not record.proof then record.proof=Settlement.captureEffect(action) end
    if (phase=='complete' or isClient() and phase=='perform') and not (isClient() and record.started) then
        captureBefore(action,record)
    end
    return true
end
local function observeEffect(record)
    local action,player=record.executor or record.action,record.player
    if record.kind=='equip' then
        record.clearedOpposite=record.oppositeBefore and not (action.primary and player:getSecondaryHandItem() or not action.primary and player:getPrimaryHandItem())
    end
    local item=resolve(player,record.item)
    if item then
        if record.kind=='grab' then record.effect=true
        elseif record.kind=='equip' then
            record.effect=action.twoHands and same(player:getPrimaryHandItem(),record.item) and same(player:getSecondaryHandItem(),record.item)
                or not action.twoHands and same(action.primary and player:getPrimaryHandItem() or player:getSecondaryHandItem(),record.item)
        elseif record.kind=='unequip' then
            record.effect=record.beforeHands and not same(player:getPrimaryHandItem(),record.item) and not same(player:getSecondaryHandItem(),record.item)
                and (not record.beforeWorn or not same(player:getWornItem(record.location),record.item))
        elseif record.kind=='wear' then
            local location=item:IsClothing() and item:getBodyLocation() or item:canBeEquipped()
            record.effect=same(player:getWornItem(location),record.item)
        elseif record.kind=='attach' then record.effect=same(player:getAttachedItems():getItem(action.slot),record.item) end
    end
    if record.kind=='equip' and item and item:canBeActivated() then record.activated=item:isActivated() end
end
local function pollFinished(record,value)
    local executor=record.executor or record.action
    if record.accepted and record.finished and not record.failed and guard(executor)
        and (not record.effect or resolve(record.player,record.item)) then
        local status=Settlement.effectState(record.proof,record.effect==true)
        if status=='waiting'and not record.effect then
            observeEffect(record);status=Settlement.effectState(record.proof,record.effect==true)
        end
        if status=='completed'then return confirm(record)==false
        elseif status=='waiting'then return true end
    end
    value.pending[record.action],watching[record.action]=nil,nil
    forgetOwn(record)
    return false
end
awaitOwn=function(record)
    if not ownProvider or record.kind~='equip'or watching[record.action]~=record
        or not record.accepted or not record.finished or record.failed or not record.proof then return end
    local bucket=ownWaiting[record.player]
    if not bucket then bucket={records={},count=0};ownWaiting[record.player]=bucket end
    if not bucket.records[record.action]then bucket.records[record.action]=record;bucket.count=bucket.count+1 end
end
-- Own restoration has no P4 idle driver. Retry only finished, accepted native
-- equipment receipts; queued rows and the rest of the queue are never scanned.
function Intent.pollOwn(player)
    local bucket=ownProvider and ownWaiting[player]
    local pending=ownProvider and ownPending[player]
    if not bucket and not pending then return false end
    local value=states[player]
    if not value or player:isDead()or ISTimedActionQueue.queues[player]~=value.queue
        or pending and(pending.queue~=value.queue or pending.generation~=(value.queue.toolkitOperationGeneration or 0))
        or not guard()then
        clear(player);return false
    end
    if bucket then for action,record in pairs(bucket.records)do
        if watching[action]==record then pollFinished(record,value)else forgetOwn(record)end
    end end
    -- Native/editor removals need no queue membership sweep. Once idle, prune
    -- only our accumulated unfinished observations, preserving late receipts.
    if pending and #value.queue.queue==0 then
        for action,record in pairs(pending.records)do
            if not record.finished then
                value.pending[action],watching[action]=nil,nil;forgetOwn(record)
            end
        end
    end
    if not ownPending[player]then states[player]=nil end
    return true
end
function Intent.finish(action,phase,succeeded)
    -- Inventory transfers apply their effects in perform(), including in SP.
    if phase~='complete' and not (phase=='perform' and (isClient() or getmetatable(action)==ISInventoryTransferAction)) then return end
    local player=action.character
    local batch=transfers[action]
    if phase=='perform' and batch then
        local valid=succeeded and guard(action)
        local value=states[player]
        for _,ref in ipairs(batch.attempted or {}) do
            local record=batch.records[ref.id]
            if record and record.item.kind==ref.kind then
                record.proof=record.proof or Settlement.captureEffect(action)
                record.finished=true;record.effect=valid and resolve(player,ref)~=nil
                confirm(record)
                batch.records[ref.id]=nil
                if not valid or Settlement.effectState(record.proof, record.effect)=="unavailable" then
                    watching[record.action]=nil
                    if value then value.pending[record.action]=nil end
                end
            end
            if valid and value and action.srcContainer==player:getInventory() and action.destContainer~=action.srcContainer
                and not resolve(player,ref) then
                value.pickups[ref.id]=nil
                local retained=value.returnIntents[ref.id]
                if retained and retained.item.kind==ref.kind then value.returnIntents[ref.id]=nil end
                -- An already-finished intent belongs to this borrowing episode.
                -- A late receipt cannot protect a later automatic pickup of it.
                for pending,previous in pairs(value.pending) do
                    if previous.finished and previous.item.id==ref.id and previous.item.kind==ref.kind then
                        value.pending[pending],watching[pending]=nil,nil
                    end
                end
                for _,group in ipairs({'hands','worn','attached'}) do
                    for slot,wanted in pairs(value[group]) do if wanted and wanted.id==ref.id and wanted.kind==ref.kind then value[group][slot]=nil end end
                end
            end
        end
        batch.attempted=nil
        for id,record in pairs(batch.records) do
            local queued=false
            for _,group in ipairs(action.queueList or {}) do for _,item in ipairs(group.items) do
                if same(item,record.item) then queued=true end
            end end
            if not queued then
                batch.records[id],watching[record.action]=nil,nil
                if value then value.pending[record.action]=nil end
            end
        end
        return
    end
    local record=watching[action]
    if not record then return end
    record.finished=true
    record.proof=record.proof or Settlement.captureEffect(action)
    if succeeded then observeEffect(record) else record.failed=true end
    confirm(record)
    if ownProvider and record.failed then
        local value=states[player]
        if value then value.pending[action]=nil end
        watching[action]=nil;forgetOwn(record)
    end
end
local function capture(action)
    if not scope or action.character~=scope.player or not guard(action) or watching[action]
        or action.onStartFunc or action.onCompleteFunc or action.onCancelFunc then return end
    local class=getmetatable(action)
    if scope.kind=='grab' then
        if class~=ISInventoryTransferAction or action.destContainer~=action.character:getInventory() then return end
    elseif class~=({equip=ISEquipWeaponAction,unequip=ISUnequipAction,wear=ISWearClothing,attach=ISAttachItemHotbar})[scope.kind] then return end
    if not instanceof(action.item,'InventoryItem') then return end
    serial=serial+1
    local record={action=action,player=action.character,item=identity(action.item),kind=scope.kind,serial=serial}
    watching[action]=record;scope.records[#scope.records+1]=record
end
local function wrap(owner,name,kind,hotbar)
    local callback=owner and owner[name]
    if type(callback)~='function' then return end
    local replacement
    replacement=function(...)
        local args=pack(...)
        if not guard() or owner[name]~=replacement and not (wrappedUI and wrappedUI(owner,name)) or hotbar and not args[6] then return callback(...) end
        local previous=scope
        scope={kind=kind,player=hotbar and args[1].chr or getSpecificPlayer(args[2]),records={}}
        local current=scope
        local result=pack(pcall(callback,...));scope=previous
        for i,record in ipairs(current.records) do
            if result[1] and record.enqueued and (kind~='equip' or i==#current.records) then
                local action=record.action;record.accepted=true
                state(record.player,record).pending[action]=record
                if ownProvider and kind=='equip' then
                    local slot=record.player:getPlayerNum()
                    local request=handRequests[slot]
                    if not request or request.actor~=record.player then
                        request={actor=record.player,primary=0,secondary=0}
                        handRequests[slot]=request
                    end
                    request.any=record.serial
                    if action.primary or action.twoHands then request.primary=record.serial end;if not action.primary or action.twoHands then request.secondary=record.serial end
                    local generator = PZSurvivorToolkit.ActionQueueGeneratorReturn
                    if generator then generator.handRequested(record.player) end
                end
                if record.finished then confirm(record) end
            else watching[record.action]=nil end
        end
        if not result[1] then error(result[2],0) end
        return unpack(result,2,result.n)
    end
    owner[name]=replacement
end
local function registerTransferListener()
    local sourceAdapters=bindingToolkit.ActionQueueItemEditAdapters
    if sourceAdapters and type(sourceAdapters.registerSourceFactory)=='function'then
        sourceAdapters.registerSourceFactory(Intent,'transferListenerBinding',transferListenerFactory)
    end
end
function Intent.install(valid,approvedWrapper,sourceFactory,own)
    registerTransferListener()
    if installed then return end
    if own==true and(type(valid)~='function'or valid()~=true)then return false end
    installed=true
    ownProvider=own==true
    wrappedUI=approvedWrapper
    local helpers={}
    for _,entry in ipairs({{ISInventoryPaneContextMenu,'equipWeapon'},{ISInventoryPaneContextMenu,'transferIfNeeded'},{ISInventoryPaneContextMenu,'unequipItem'},
        {ISInventoryPane,'getActualItems'},{ISInventoryTransferUtil,'newInventoryTransferAction'}}) do
        if entry[1] then helpers[#helpers+1]={owner=entry[1],name=entry[2],callback=entry[1][entry[2]]} end
    end
    guard=function(action)
        -- Own helper owners may be inherited UI classes. Refuse changed lookup
        -- ancestry before any ordinary helper field access can invoke a getter.
        if ownProvider and valid(action)~=true then return false,'own_source_changed'end
        for _,entry in ipairs(helpers) do if entry.owner[entry.name]~=entry.callback then return false,'helper_changed',entry.name end end
        return ownProvider or valid(action)
    end
    guardBinding={guard=guard,valid=valid,wrapper=approvedWrapper,helpers=helpers,sourceFactory=sourceFactory}
    bindingState.revision=bindingState.revision+1
    if not ownProvider then Transfers.observeTransfers(transferMerged,canObserveTransfers,transferCallbacks,transferListenerFactory)end
    for _,name in ipairs({'OnPrimaryWeapon','OnSecondWeapon','OnTwoHandsEquip'}) do wrap(ISInventoryPaneContextMenu,name,'equip') end
    if not ownProvider then
        for _,name in ipairs({'onGrabItems','onGrabOneItems','onGrabHalfItems'}) do wrap(ISInventoryPaneContextMenu,name,'grab') end
        wrap(ISInventoryPaneContextMenu,'onWearItems','wear')
        wrap(ISInventoryPaneContextMenu,'onUnEquip','unequip')
        wrap(ISHotbar,'attachItem','attach',true)
    end
    local function enqueue(action,callback,...)
        capture(action)
        local results=pack(callback(...))
        if results[2] and results[2]~=action then capture(results[2]) end
        for _,candidate in ipairs({action,results[2]}) do
            local record=watching[candidate]
            if record then
                local queue=ISTimedActionQueue.getTimedActionQueue(record.player)
                record.enqueued=record.enqueued or queue:indexOf(candidate)~=-1 or record.finished
            end
        end
        return unpack(results,1,results.n)
    end
    local add=ISTimedActionQueue.add
    ISTimedActionQueue.add=function(action) return enqueue(action,add,action) end
    local addAfter=ISTimedActionQueue.addAfter
    ISTimedActionQueue.addAfter=function(previous,action) return enqueue(action,addAfter,previous,action) end
    local addToQueue=ISTimedActionQueue.addToQueue
    ISTimedActionQueue.addToQueue=function(queue,action) return enqueue(action,addToQueue,queue,action) end
    if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(function()
        bindingState.revision=bindingState.revision+1
        states=setmetatable({}, {__mode='k'});watching=setmetatable({}, {__mode='k'});transfers=setmetatable({}, {__mode='k'})
        ownWaiting,ownPending={},{}
    end) end
    return true
end
function Intent.update(player,callback,...)
    local activeBlocked=mayHaveBlockedReturn(player)
    local value=states[player]
    if not value then
        if not activeBlocked then return callback(...)end
        value=state(player)
    end
    if player:isDead() or ISTimedActionQueue.queues[player]~=value.queue or not guard() then
        clear(player);return callback(...)
    end
    local waiting=false
    for action,record in pairs(value.pending) do
        local executor=record.executor or action
        if record.finished and not record.failed and guard(executor)
            and (not record.effect or resolve(player,record.item)) then
            -- Only marked network work can wait for late replication. A native
            -- no-effect callback cannot acquire intent from a later unrelated item.
            if pollFinished(record,value)then waiting=true end
        elseif record.finished or value.queue:indexOf(executor)==-1 then
            value.pending[action],watching[action]=nil,nil
        end
    end
    for action,batch in pairs(transfers) do
        if action.character==player and value.queue:indexOf(action)==-1 then transfers[action]=nil end
    end
    for id,ref in pairs(value.pickups) do if not resolve(player,ref) then value.pickups[id]=nil end end
    local keptPending=0
    for id,retained in pairs(value.returnIntents) do
        if retained.generation~=(value.queue.toolkitOperationGeneration or 0)
            or retained.source~=player:getInventory() or not resolve(player,retained.item) then value.returnIntents[id]=nil
        else keptPending=keptPending+1 end
    end
    local empty=#value.queue.queue==0 and not player:hasTimedActions()
    -- P4 may construct restoration on its first idle callback. Hold that idle
    -- boundary only; active native updates and action timers continue unchanged.
    if empty and waiting then return end
    value.idle=empty and value.idle+1 or 0
    local phase=not value.restoring and value.idle>=2
    -- A later failed loan can arrive before the previous Intent state retires.
    -- Observe its first idle callback even when explicit restoration is already
    -- complete, without applying the old hand/clothing overlays again.
    local fenceOnly=empty and (activeBlocked or keptPending>0) and not phase
    if not phase and not fenceOnly then
        local results=pack(callback(...))
        if value.restoring and value.idle>=2 and #value.queue.queue==0 then clear(player) end
        return unpack(results,1,results.n)
    end
    -- P4 constructs its whole restore batch synchronously; keep its order and native executor.
    local add,actions=ISTimedActionQueue.add,{}
    ISTimedActionQueue.add=function(action) actions[#actions+1]=action;return value.queue end
    local results=pack(pcall(callback,...));ISTimedActionQueue.add=add
    if not results[1] then error(results[2],0) end
    -- Reviewed P4 queueRestore retires its session before this synchronous
    -- batch; later OnPlayerUpdate calls only drain its restoring marker. Consume
    -- Keep after classifying a matching batch, never from an idle count, so a
    -- duplicate entry cannot escape and no-output callbacks retain the intent.
    local retainedReturns,retainedFloors,consumedKept={},{},{}
    for _,action in ipairs(actions)do
        if action.character==player and getmetatable(action)==ISInventoryTransferAction and guard(action)then
            local kept=keptReturn(player,value,action)
            if kept or activeBlocked and blockedReturn(action)then
                retainedReturns[action]=true
                if kept then consumedKept[action.item:getID()]=true end
                if type(action.destContainer.getType)=='function'and action.destContainer:getType()=='floor'then
                    retainedFloors[action.item:getID()]=action.item
                end
            end
        end
    end
    if fenceOnly then
        for _,action in ipairs(actions)do
            if not retainedReturns[action]and not (action.character==player and getmetatable(action)==P4RestoreFloorAction
                and action.item and guard(action)and retainedFloors[action.item:getID()]==action.item)then add(action)end
        end
        keptPending=keptPending-consumeKeptReturns(value,consumedKept)
        if value.restoring and value.idle>=2 and #value.queue.queue==0 and keptPending==0 then clear(player)end
        return unpack(results,2,results.n)
    end
    local primary,secondary=player:getPrimaryHandItem(),player:getSecondaryHandItem()
    local hands={primary=identity(primary),secondary=identity(secondary)}
    local override=false
    for slot,ref in pairs(value.hands) do
        if ref==false or resolve(player,ref) then override=true else value.hands={};override=false;break end
    end
    if override then
        for _,action in ipairs(actions) do
            if action.character==player and guard(action) then
                if getmetatable(action)==ISEquipWeaponAction then
                    if action.twoHands then hands.primary,hands.secondary=identity(action.item),identity(action.item)
                    else hands[action.primary and 'primary' or 'secondary']=identity(action.item) end
                elseif getmetatable(action)==ISUnequipAction then
                    for slot,ref in pairs(hands) do if same(action.item,ref) then hands[slot]=false end end
                end
            end
        end
        for slot,ref in pairs(value.hands) do hands[slot]=ref end
        for _,ref in pairs(hands) do if ref and not resolve(player,ref) then override=false;break end end
    end
    if not override then value.hands={} end
    local function keep(item)
        local ref=identity(item)
        if not ref or not resolve(player,ref) then return false end
        if same(item,value.pickups[ref.id]) then return true end
        for _,wanted in pairs(value.hands) do if same(item,wanted) then return true end end
        for _,wanted in pairs(value.worn) do if same(item,wanted) then return true end end
        for slot,wanted in pairs(value.attached) do if same(item,wanted) and same(player:getAttachedItems():getItem(slot),wanted) then return true end end
        return false
    end
    local worn={}
    for location,ref in pairs(value.worn) do if ref==false or resolve(player,ref) then worn[location]=ref end end
    local function wornLocation(item)
        if not item then return end
        if item.IsClothing and item:IsClothing() then return item:getBodyLocation() end
        return item.canBeEquipped and item:canBeEquipped()
    end
    local buffered={}
    for _,action in ipairs(actions) do
        local class=getmetatable(action)
        if action.character~=player or not guard(action) then buffered[#buffered+1]=action
        elseif retainedReturns[action] or class==P4RestoreFloorAction and action.item
            and retainedFloors[action.item:getID()]==action.item then
            -- A committed Keep or private undecided failed episode fences only
            -- this exact return and its paired floor placement; no retry is run.
        elseif override and (class==ISEquipWeaponAction or class==ISUnequipAction
            and (same(action.item,identity(primary)) or same(action.item,identity(secondary)))) then
            -- Rebuild the validated hand group with only the explicit slots overlaid.
        elseif (class==ISWearClothing or class==ISUnequipAction) and worn[wornLocation(action.item)]~=nil then
            -- Explicit clothing replaces P4's older snapshot at that location only.
        elseif (class==ISInventoryTransferAction and action.srcContainer==player:getInventory() or class==P4RestoreFloorAction) and keep(action.item) then
            -- The paired floor relocation must not survive a suppressed return.
        else buffered[#buffered+1]=action end
    end
    if override then
        for slot,ref in pairs(value.hands) do hands[slot]=ref end
        local wantedPrimary,wantedSecondary=resolve(player,hands.primary),resolve(player,hands.secondary)
        if (not hands.primary or wantedPrimary) and (not hands.secondary or wantedSecondary) then
            if wantedPrimary and wantedPrimary==wantedSecondary then
                if not same(primary,hands.primary) or not same(secondary,hands.secondary) then add(ISEquipWeaponAction:new(player,wantedPrimary,50,true,true)) end
            else
                for _,slot in ipairs({'primary','secondary'}) do
                    local actual,wanted=primary,wantedPrimary
                    if slot=='secondary' then actual,wanted=secondary,wantedSecondary end
                    if not same(actual,hands[slot]) then
                        if wanted then add(ISEquipWeaponAction:new(player,wanted,50,slot=='primary',false))
                        elseif actual then add(ISUnequipAction:new(player,actual,50)) end
                    end
                end
            end
        end
    end
    for location,ref in pairs(worn) do
        local actual=player:getWornItem(location)
        if not same(actual,ref) then
            if ref then add(ISWearClothing:new(player,resolve(player,ref),50))
            elseif actual then add(ISUnequipAction:new(player,actual,50)) end
        end
    end
    for _,entry in pairs(value.activation) do
        local item=resolve(player,entry.item)
        if override and item and (same(item,hands.primary) or same(item,hands.secondary)) and item:isActivated()~=entry.activated then
            add(P4RestoreAction:new(player,item,entry.activated))
        end
    end
    for _,action in ipairs(buffered) do
        local activation=action.item and value.activation[action.item:getID()]
        if not (override and getmetatable(action)==P4RestoreAction and guard(action)
            and (activation and same(action.item,activation.item) or not same(action.item,hands.primary) and not same(action.item,hands.secondary))) then add(action) end
    end
    consumeKeptReturns(value,consumedKept)
    value.restoring,value.idle=true,0
    return unpack(results,2,results.n)
end
registerTransferListener()
-- A newer accepted primary-hand menu request supersedes an older automatic
-- restore even if the physical hand has not changed yet on Host.
function Intent.handRequestRevision(player, bothHands)
    if not ownProvider or not guard or not guard() then return end
    local request=handRequests[player:getPlayerNum()]
    if not request or request.actor~=player then return 0 end
    return bothHands and request.any or request.primary
end
function Intent.primaryRequestRevision(player)
    return Intent.handRequestRevision(player,false)
end
function Intent.secondaryRequestRevision(player)
    if not ownProvider or not guard or not guard() then return end
    local request=handRequests[player:getPlayerNum()]
    return request and request.actor==player and request.secondary or 0
end
return Intent
