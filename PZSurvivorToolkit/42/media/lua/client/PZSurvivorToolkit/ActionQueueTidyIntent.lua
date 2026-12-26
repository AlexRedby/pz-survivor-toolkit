require "Hotbar/ISHotbar"
require "PZSurvivorToolkit/ActionQueueAcknowledgements"
local Settlement = require "PZSurvivorToolkit/ActionQueueSettlement"
local Intent = {}
PZSurvivorToolkit.ActionQueueTidyIntent = Intent
local watching=setmetatable({}, {__mode='k'})
local scope, guard, wrappedUI, installed
local serial=0
local handRequests={}
-- The native queue object survives cancelQueue. Keep unfinished requests and
-- the smaller set awaiting receipts under the same queue and generation.
local ownPending={}
local function current(player,bucket)
    local queue=ISTimedActionQueue.queues[player]
    return bucket and queue and bucket.queue==queue and queue.character==player
        and bucket.generation==(queue.toolkitOperationGeneration or 0)
end
local function clear(player)
    local bucket=ownPending[player]
    if not bucket then return end
    for action,record in pairs(bucket.records)do
        if watching[action]==record then watching[action]=nil end
    end
    ownPending[player]=nil
end
local function forgetOwn(record)
    local player,action=record.player,record.action
    if watching[action]==record then watching[action]=nil end
    local bucket=ownPending[player]
    if not bucket or bucket.records[action]~=record then return end
    bucket.records[action],bucket.waiting[action]=nil,nil
    bucket.count=bucket.count-1
    if bucket.count==0 then ownPending[player]=nil end
end
local function rememberOwn(record)
    local player,action=record.player,record.action
    if watching[action]~=record then return end
    local bucket=ownPending[player]
    if not current(player,bucket)then
        clear(player)
        local queue=ISTimedActionQueue.getTimedActionQueue(player)
        bucket={queue=queue,generation=queue.toolkitOperationGeneration or 0,records={},waiting={},count=0}
        ownPending[player]=bucket
    end
    if not bucket.records[action]then bucket.records[action]=record;bucket.count=bucket.count+1 end
end
local function pack(...) return {n=select('#',...),...} end
local function identity(item) return item and {id=item:getID(),kind=item:getFullType()} or false end
local function same(item, ref) return item and ref and item:getID()==ref.id and item:getFullType()==ref.kind or not item and not ref end
-- Native isValid can refresh the item replica, never the chosen hands.
local function unchanged(record)
    local action=record.action
    return getmetatable(action)==ISEquipWeaponAction and action.character==record.player
        and action.primary==record.primary and action.twoHands==record.twoHands
        and instanceof(action.item,'InventoryItem') and same(action.item,record.item)
end
local function resolve(player, ref)
    if not ref then return false end
    local item=player:getInventory():getItemById(ref.id)
    if same(item,ref) and item:getContainer()==player:getInventory() then return item end
end
-- A committed return waiver is deliberate inventory intent. Its publication
-- comes from Settlement's private earned-loan proof, never from a copied flag.
function Intent.canKeepReturn(action)
    if not guard then return true end
    local player=action and action.character
    local queue=player and ISTimedActionQueue.queues[player]
    return player and not player:isDead() and getSpecificPlayer(player:getPlayerNum())==player
        and queue and queue.character==player and getmetatable(action)==ISInventoryTransferAction
        and action.srcContainer==player:getInventory() and action.destContainer~=action.srcContainer
        and guard() and guard(action) or false
end
function Intent.keepReturn(action,handle)
    if not guard then return true end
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
    -- The committed waiver is final; there is no external restore batch to filter.
    return true
end
-- Only the live private observer can publish a confirmed explicit equipment
-- intent. This DTO describes identity; Settlement independently proves pickup.
function Intent.confirmedEquipmentIntent(action,receipt)
    local record=watching[action]
    if not record or not guard or not guard(action) then return end
    if watching[action]~=record or not current(record.player,ownPending[record.player])
        or record.action~=action or not unchanged(record)
        or not record.accepted or not record.finished or not record.effect
        or not record.nativeConfirmed or record.confirmedProof~=receipt or record.proof~=receipt then return end
    return {id=record.item.id,fullType=record.item.kind}
end
local function confirm(record)
    local player,action=record.player,record.action
    local bucket=ownPending[player]
    if not record.accepted or not record.finished then return end
    if not current(player,bucket) or bucket.records[action]~=record or not unchanged(record) or not record.proof then
        forgetOwn(record)
        return
    end
    bucket.waiting[action]=record
    if not record.effect or not guard(action) or not resolve(player,record.item) then return end
    if not record.nativeConfirmed then
        if not Settlement.confirmEffect(record.proof,true) then return end
        record.nativeConfirmed,record.confirmedProof=true,record.proof
    elseif record.confirmedProof~=record.proof then return end
    if type(Settlement.retainExplicitEquipment)=='function' then
        local ok,retained=pcall(Settlement.retainExplicitEquipment,record.action,record.proof)
        -- Native equipment may be visible before its pickup receipt. Keep the
        -- original private observation; never consume its effect proof twice.
        if ok and retained==nil then return false end
    end
    forgetOwn(record)
    return true
end
-- Read-only integration status for diagnostics; this grants no queue rights.
function Intent.status(action)
    if not guard then return false,'not_installed' end
    return guard(action)
end
local function groupItems(action)
    local group=action.queueList and action.queueList[1]
    local refs={}
    for _,item in ipairs(group and group.items or {action.item}) do refs[#refs+1]=identity(item) end
    return refs
end
function Intent.begin(action,phase)
    local record=watching[action]
    local bucket=ownPending[action.character]
    if bucket and phase=='perform'and getmetatable(action)==ISInventoryTransferAction and guard(action)
        and action.srcContainer==action.character:getInventory()and action.destContainer~=action.srcContainer then
        -- A newer exact outbound request conservatively retires old finished
        -- equipment observations. No transfer effect or return waiver is inferred.
        for _,ref in ipairs(groupItems(action))do
            for _,previous in pairs(bucket.waiting)do
                if previous.item.id==ref.id and previous.item.kind==ref.kind then
                    forgetOwn(previous)
                end
            end
        end
    end
    if not record then return false end
    if not guard(action)or not unchanged(record)then forgetOwn(record);return false end
    if phase=='perform' and not record.proof then record.proof=Settlement.captureEffect(action) end
    return true
end
local function observeEffect(record)
    local player=record.player
    if not resolve(player,record.item)then return end
    -- Replication may deliver the two hands separately. An empty primary
    -- must not fall through to a matching item in the secondary slot.
    local primary=same(player:getPrimaryHandItem(),record.item)
    local secondary=same(player:getSecondaryHandItem(),record.item)
    if record.twoHands then record.effect=primary and secondary
    elseif record.primary then record.effect=primary and not secondary
    else record.effect=secondary and not primary end
end
local function pollFinished(record)
    if guard(record.action) and unchanged(record)
        and (not record.effect or resolve(record.player,record.item)) then
        local status=Settlement.effectState(record.proof,record.effect==true)
        if status=='waiting'and not record.effect then
            observeEffect(record);status=Settlement.effectState(record.proof,record.effect==true)
        end
        if status=='completed'then return confirm(record)end
        if status=='waiting'then return end
    end
    forgetOwn(record)
end

-- Poll only finished requests. Prune cancelled, unfinished work on idle
-- without walking the native queue or discarding a late Host receipt.
function Intent.pollOwn(player)
    local bucket=ownPending[player]
    if not bucket then return false end
    if not current(player,bucket) or player:isDead() or not guard()then clear(player);return false end
    for action,record in pairs(bucket.waiting)do
        if watching[action]==record then pollFinished(record)else forgetOwn(record)end
    end
    if #bucket.queue.queue==0 then
        for _,record in pairs(bucket.records)do
            if not record.finished then forgetOwn(record)end
        end
    end
    return true
end
function Intent.finish(action,phase,succeeded)
    local record=watching[action]
    if not record or phase~='complete' and not (isClient() and phase=='perform') then return end
    if not succeeded or not unchanged(record)then forgetOwn(record);return end
    record.finished=true
    record.proof=record.proof or Settlement.captureEffect(action)
    observeEffect(record)
    confirm(record)
end
local function capture(action)
    if not scope or action.character~=scope.player or not guard(action) or watching[action]
        or action.onStartFunc or action.onCompleteFunc or action.onCancelFunc then return end
    if getmetatable(action)~=ISEquipWeaponAction or not instanceof(action.item,'InventoryItem')then return end
    serial=serial+1
    local record={action=action,player=action.character,item=identity(action.item),serial=serial,
        primary=action.primary,twoHands=action.twoHands}
    watching[action]=record;scope.records[#scope.records+1]=record
end
local function accept(record)
    record.accepted=true
    rememberOwn(record)
    local slot=record.player:getPlayerNum()
    local request=handRequests[slot]
    if not request or request.actor~=record.player then
        request={actor=record.player,primary=0,secondary=0}
        handRequests[slot]=request
    end
    request.any=record.serial
    if record.primary or record.twoHands then request.primary=record.serial end
    if not record.primary or record.twoHands then request.secondary=record.serial end
    local generator=PZSurvivorToolkit.ActionQueueGeneratorReturn
    if generator then generator.handRequested(record.player)end
    -- Instant actions may finish synchronously inside the menu callback.
    if record.finished then confirm(record)end
end
local function wrap(owner,name,deferEquip)
    local callback=owner and owner[name]
    if type(callback)~='function' then return end
    local replacement
    replacement=function(...)
        local args=pack(...)
        if not guard() or owner[name]~=replacement and not (wrappedUI and wrappedUI(owner,name)) then return callback(...) end
        local player=getSpecificPlayer(args[2])
        if deferEquip and deferEquip(player,args[1],function(gun)
            if guard() and owner[name]==replacement then replacement({gun},player:getPlayerNum()) end
        end)then return end
        local previous,records=scope,{}
        scope={player=player,records=records}
        local result=pack(pcall(callback,...))
        scope=previous
        for i,record in ipairs(records)do
            if result[1] and record.enqueued and i==#records then accept(record)
            else forgetOwn(record)end
        end
        if not result[1] then error(result[2],0) end
        return unpack(result,2,result.n)
    end
    owner[name]=replacement
end
function Intent.install(valid,approvedWrapper,deferEquip)
    if installed then return end
    if type(valid)~='function'or valid()~=true then return false end
    installed=true
    wrappedUI=approvedWrapper
    local helpers={}
    for _,entry in ipairs({{ISInventoryPaneContextMenu,'equipWeapon'},{ISInventoryPaneContextMenu,'transferIfNeeded'},{ISInventoryPaneContextMenu,'unequipItem'},
        {ISInventoryPane,'getActualItems'},{ISInventoryTransferUtil,'newInventoryTransferAction'}}) do
        if entry[1] then helpers[#helpers+1]={owner=entry[1],name=entry[2],callback=entry[1][entry[2]]} end
    end
    guard=function(action)
        -- Own helper owners may be inherited UI classes. Refuse changed lookup
        -- ancestry before any ordinary helper field access can invoke a getter.
        if valid(action)~=true then return false,'own_source_changed'end
        for _,entry in ipairs(helpers) do if entry.owner[entry.name]~=entry.callback then return false,'helper_changed',entry.name end end
        return true
    end
    for _,name in ipairs({'OnPrimaryWeapon','OnSecondWeapon','OnTwoHandsEquip'}) do wrap(ISInventoryPaneContextMenu,name,deferEquip) end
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
        watching=setmetatable({}, {__mode='k'})
        ownPending,handRequests={},{}
    end) end
    return true
end
-- An accepted menu equip can reach its hand before a queued job starts.
-- This is only a reason to check again at the job's turn, never evidence
-- that the requested item is already held or that an equip succeeded.
-- A bag pickup needs the item in inventory regardless of the requested hand.
function Intent.pendingGrip(player,item,primary,bothHands)
    local pending=ownPending[player]
    if not current(player,pending)then return false end
    for action,record in pairs(pending.records)do
        -- OnTwoHandsEquip and world menus pass opposite primary flags for
        -- the same two-handed request. Native Equip checks both slots.
        local grip=primary==nil and bothHands==nil
            or (record.twoHands==true)==bothHands and (bothHands or record.primary==primary)
        if watching[action]==record and not record.effect and grip and same(item,record.item)
            and (action.item==item or isClient()) and guard(action) and unchanged(record)
            and (pending.waiting[action]==record or pending.queue:indexOf(action)>0)then return true end
    end
    return false
end

-- A newer accepted primary-hand menu request supersedes an older automatic
-- restore even if the physical hand has not changed yet on Host.
function Intent.handRequestRevision(player, bothHands)
    if not guard or not guard() then return end
    local request=handRequests[player:getPlayerNum()]
    if not request or request.actor~=player then return 0 end
    return bothHands and request.any or request.primary
end
function Intent.primaryRequestRevision(player)
    return Intent.handRequestRevision(player,false)
end
function Intent.secondaryRequestRevision(player)
    if not guard or not guard() then return end
    local request=handRequests[player:getPlayerNum()]
    return request and request.actor==player and request.secondary or 0
end
return Intent
