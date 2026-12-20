require "Hotbar/ISHotbar"
require "PZSurvivorToolkit/ActionQueueAcknowledgements"
local Settlement = require "PZSurvivorToolkit/ActionQueueSettlement"
local Intent = {}
PZSurvivorToolkit.ActionQueueTidyIntent = Intent
local states, watching = setmetatable({}, {__mode='k'}), setmetatable({}, {__mode='k'})
local scope, guard, wrappedUI, installed
local serial=0
local handRequests={}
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
    if not ownPending[record.player]then states[record.player]=nil end
end
local function rememberOwn(record)
    if record.kind~='equip'then return end
    local bucket=ownPending[record.player]
    if not bucket then
        local queue=ISTimedActionQueue.queues[record.player]
        bucket={records={},count=0,queue=queue,generation=queue and(queue.toolkitOperationGeneration or 0)}
        ownPending[record.player]=bucket
    end
    if not bucket.records[record.action]then bucket.records[record.action]=record;bucket.count=bucket.count+1 end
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
    states[player]=nil
    ownWaiting[player]=nil
    ownPending[player]=nil
end
local function state(player,record)
    local queue=ISTimedActionQueue.getTimedActionQueue(player)
    local value=states[player]
    if not value or value.queue~=queue then clear(player);value={queue=queue,pending={},hands={},activation={},versions={}};states[player]=value end
    if record then rememberOwn(record)end
    return value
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
    if not record or not guard or not guard(record.executor or action) then return end
    if watching[action]~=record or record.action~=action or record.kind~='equip'
        or not record.accepted or not record.finished or not record.effect
        or not record.nativeConfirmed or record.confirmedProof~=receipt or record.proof~=receipt then return end
    return {id=record.item.id,fullType=record.item.kind}
end
local function confirm(record)
    awaitOwn(record)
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
    if record.kind=='equip' then
        if action.twoHands then
            hand('primary',record.item);hand('secondary',record.item)
        else
            local slot=action.primary and 'primary' or 'secondary'
            hand(slot,record.item)
            if record.clearedOpposite then hand(action.primary and 'secondary' or 'primary',false) end
        end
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
function Intent.begin(action,phase)
    local record=watching[action]
    local waiting=ownWaiting[action.character]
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
    if record and not guard(action)then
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
        if record.kind=='equip' then
            record.effect=action.twoHands and same(player:getPrimaryHandItem(),record.item) and same(player:getSecondaryHandItem(),record.item)
                or not action.twoHands and same(action.primary and player:getPrimaryHandItem() or player:getSecondaryHandItem(),record.item)
        end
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
    if record.kind~='equip'or watching[record.action]~=record
        or not record.accepted or not record.finished or record.failed or not record.proof then return end
    local bucket=ownWaiting[record.player]
    if not bucket then bucket={records={},count=0};ownWaiting[record.player]=bucket end
    if not bucket.records[record.action]then bucket.records[record.action]=record;bucket.count=bucket.count+1 end
end
-- Retry only finished, accepted native
-- equipment receipts; queued rows and the rest of the queue are never scanned.
function Intent.pollOwn(player)
    local bucket=ownWaiting[player]
    local pending=ownPending[player]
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
    local record=watching[action]
    if not record then return end
    record.finished=true
    record.proof=record.proof or Settlement.captureEffect(action)
    if succeeded then observeEffect(record) else record.failed=true end
    confirm(record)
    if record.failed then
        local value=states[player]
        if value then value.pending[action]=nil end
        watching[action]=nil;forgetOwn(record)
    end
end
local function capture(action)
    if not scope or action.character~=scope.player or not guard(action) or watching[action]
        or action.onStartFunc or action.onCompleteFunc or action.onCancelFunc then return end
    local class=getmetatable(action)
    if scope.kind~='equip'or class~=ISEquipWeaponAction then return end
    if not instanceof(action.item,'InventoryItem') then return end
    serial=serial+1
    local record={action=action,player=action.character,item=identity(action.item),kind=scope.kind,serial=serial}
    watching[action]=record;scope.records[#scope.records+1]=record
end
local function wrap(owner,name,kind,hotbar,deferEquip)
    local callback=owner and owner[name]
    if type(callback)~='function' then return end
    local replacement
    replacement=function(...)
        local args=pack(...)
        if not guard() or owner[name]~=replacement and not (wrappedUI and wrappedUI(owner,name)) or hotbar and not args[6] then return callback(...) end
        local player=hotbar and args[1].chr or getSpecificPlayer(args[2])
        if deferEquip and deferEquip(player,args[1],function(gun)
            if guard() and owner[name]==replacement then replacement({gun},player:getPlayerNum()) end
        end)then return end
        local previous=scope
        scope={kind=kind,player=player,records={}}
        local current=scope
        local result=pack(pcall(callback,...));scope=previous
        for i,record in ipairs(current.records) do
            if result[1] and record.enqueued and (kind~='equip' or i==#current.records) then
                local action=record.action;record.accepted=true
                state(record.player,record).pending[action]=record
                if kind=='equip' then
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
    for _,name in ipairs({'OnPrimaryWeapon','OnSecondWeapon','OnTwoHandsEquip'}) do wrap(ISInventoryPaneContextMenu,name,'equip',false,deferEquip) end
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
        states=setmetatable({}, {__mode='k'});watching=setmetatable({}, {__mode='k'})
        ownWaiting,ownPending={},{}
    end) end
    return true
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
