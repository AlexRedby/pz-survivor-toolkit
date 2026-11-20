-- Placement is earned by the exact native transaction, never an inventory
-- difference. Capturing a source does not authorize moving a similarly typed item.
local Toolkit=PZSurvivorToolkit
local Receipts=require 'PZSurvivorToolkit/RecipeOutputReceipts'
local Can=require 'PZSurvivorToolkit/CanOpeningOutputs'
local Proof=require 'PZSurvivorToolkit/SourceProof'
local Floor=require 'PZSurvivorToolkit/RecipeFloorAuthority'
local FloorPlacement=require 'PZSurvivorToolkit/RecipeOutputFloorPlacement'
local Outputs={}
Toolkit.ActionQueueRecipeOutputs=Outputs
local receiptMethodMatches=Receipts.matchesMethod
function Outputs.matchesMethod(action,name,expected)
    return type(receiptMethodMatches)=='function' and receiptMethodMatches(action,name,expected)==true
end
local records,count,pending={},0,{}
local observerInstalled,watchSerial=nil,0
local MAX_RECORDS=64
local capturedKey,diagnosticKey={},{}
local textureKey={}
local floorPickupKey,floorScope={},nil
local observeLifecycle
local function status(action,stage,reason)
    action[diagnosticKey]={stage=stage,reason=reason or false}
end
local function empty(value)
    for _ in pairs(value) do return false end
    return true
end

local function enabled(kind,actor)
    local settings=Toolkit.Settings
    local option=settings and (kind=='opening' and settings.restoreOpeningOutputs or settings.restoreDismantleOutputs)
    local state=actor:getModData().P4TidyUpMeister
    return type(option)=='function' and option()==true and not (state and state.doNotReequip==true)
        and P4TidyUpMeister==nil and getActivatedMods():contains('P4TidyUpMeister')==false
end
local function retire(action,reason)
    local record=records[action] or action[capturedKey]
    action[capturedKey]=nil
    status(action,'retired',reason)
    if record then
        if records[action] then records[action]=nil;count=count-1 end
        if record.watchID and isClient() and type(sendClientCommand)=='function' then
            pcall(sendClientCommand,record.actor,'PZSurvivorToolkitRecipes','Cancel',{watchID=record.watchID})
        end
        local bucket=pending[record.actor]
        if bucket then bucket[action]=nil;if empty(bucket) then pending[record.actor]=nil end end
    end
end
local function valid(record)
    local actor,queue=record.actor,record.queue
    if not Receipts.supported() then return false,'receipt-provider' end
    if actor:getInventory()~=record.root or actor:isDead() or actor:isAsleep()
        or getSpecificPlayer(actor:getPlayerNum())~=actor then return false,'actor-identity' end
    if ISTimedActionQueue.queues[actor]~=queue or (queue.toolkitOperationGeneration or 0)~=record.generation then
        return false,'queue-generation'
    end
    if not enabled(record.kind,actor) then return false,'setting-disabled' end
    if record.action.toolkitQueueOperation and record.action.toolkitQueueOperation.toolkitCancelled then return false,'operation-cancelled' end
    if not Toolkit.ActionQueueCraft.supportsRecipeOutputPlacement(record.action) then return false,'craft-contract' end
    return true
end

local function restoreTexture(texture,item,id,fullType)
    if Can and type(Can.restoreTexture)=='function' then pcall(Can.restoreTexture,texture,item,id,fullType) end
end
local function textureBegin(action,phase)
    local binding=action[textureKey]
    if not binding or phase~='perform' then return false end
    binding.paid=nil
    if action.character~=binding.actor or action.srcContainer~=binding.root or action.destContainer~=binding.destination
        or action.Type~='ISInventoryTransferAction' or not action.item or action.item:getID()~=binding.id
        or action.item:getFullType()~=binding.fullType or not isClient()
        or type(action.transactionId)~='number' or action.transactionId==0
        or not isItemTransactionDone(action.transactionId) or isItemTransactionRejected(action.transactionId) then return false end
    binding.paid=true
    return true
end
local function textureFinish(action,phase,succeeded,settled)
    local binding=action[textureKey]
    if not binding then return end
    if phase~='perform' then
        if phase=='stop' or succeeded==false then action[textureKey]=nil end
        return
    end
    if succeeded~=true or not binding.paid or action.character~=binding.actor
        or action.srcContainer~=binding.root or action.destContainer~=binding.destination then action[textureKey]=nil;return end
    binding.finished=true
    local item=binding.destination:getItemWithID(binding.id)
    if item and item:getContainer()==binding.destination and item:getFullType()==binding.fullType then
        action[textureKey]=nil
        restoreTexture(binding.texture,item,binding.id,binding.fullType)
    elseif item or settled then action[textureKey]=nil end
end
local function bindTextureReturn(action,record,item)
    if not record.texture then return end
    action[textureKey]={actor=record.actor,root=record.root,destination=record.source,
        texture=record.texture,id=item:getID(),fullType=item:getFullType()}
end
local function wake(record)
    local bucket=pending[record.actor]
    if not bucket then bucket={};pending[record.actor]=bucket end
    bucket[record.action]=record
end
observeLifecycle=function()
    if observerInstalled then return true end
    local lifecycle=Toolkit.ActionQueueLifecycle
    if not lifecycle or not Proof.closure(lifecycle.registerObserver,'ActionQueueLifecycle.lua') then return false end
    observerInstalled=lifecycle.registerObserver('toolkit.recipe-outputs',{
        settled=function(action)
            local binding=action[textureKey]
            if binding and binding.finished then textureFinish(action,'perform',true,true) end
        end,
        begin=function(action,phase)
            if textureBegin(action,phase) then return true end
            local floor=action[floorPickupKey]
            if floor and phase=='perform' then
                local pickup,world,pose=floor.pickup,floor.world,floor.pose
                local groups=pickup.queueList
                local native=Toolkit.ActionQueuePolicy.matchesCleanupPickupBinding
                if floor.paid or not groups or #groups~=1 or #groups[1].items~=1
                    or groups[1].items[1]:getID()~=floor.id or not native(pickup)
                    or world:getSquare() and world:getSquare()~=pose.square
                    or world:getOffX()~=pose.offX or world:getOffY()~=pose.offY or world:getOffZ()~=pose.offZ
                    or floor.item:getWorldXRotation()~=pose.rx or floor.item:getWorldYRotation()~=pose.ry
                    or floor.item:getWorldZRotation()~=pose.rz or not Floor.reachable(floor.actor,pose.square)
                    or isClient() and (type(pickup.transactionId)~='number' or pickup.transactionId==0
                        or not isItemTransactionDone(pickup.transactionId) or isItemTransactionRejected(pickup.transactionId)) then
                    floor.invalid=true;return false
                end
                floor.effect=Toolkit.ActionQueueSettlement.captureEffect(pickup)
                return floor.effect~=nil
            end
            return records[action]~=nil or action[capturedKey]~=nil
        end,
        finish=function(action,phase,succeeded)
            textureFinish(action,phase,succeeded)
            local floor=action[floorPickupKey]
            if floor then
                if phase=='stop' or succeeded==false then floor.invalid=true end
                if phase=='perform' and floor.effect then
                    local held=floor.actor:getInventory():getItemWithID(floor.id)
                    floor.paid=succeeded==true and held and held:getContainer()==floor.actor:getInventory()
                        and held:getFullType()==floor.fullType and (held==floor.item or isClient())
                        and not floor.pose.square:getWorldObjects():contains(floor.world)
                        and Toolkit.ActionQueueSettlement.confirmEffect(floor.effect,true)==true
                    floor.effect=nil
                end
                return
            end
            local record=records[action] or action[capturedKey]
            if not record then return end
            if phase=='stop' or succeeded==false then retire(action)
            elseif phase=='complete' or phase=='perform' and isClient() then
                record.completed=true
                if not record.receipt then record.receiptDeadline=getTimestampMs()+30000 end
                wake(record)
            end
        end,
    })==true
    return observerInstalled
end
-- The native context menu is the only arming point: ordinary and book
-- pickups never allocate authority watches or acquire a recipe-floor binding.
function Outputs.floorRecipeEntry(item,recipe,playerNum,all,eatPercentage)
    local actor=getSpecificPlayer(playerNum)
    if all or not actor or not item or (eatPercentage or 0)>0 or not recipe
        or recipe:isCanBeDoneFromFloor() then return end
    local kind=Receipts.kind(recipe)
    if not kind or not enabled(kind,actor) or not Receipts.supported() or not observeLifecycle() then return end
    local source,world=item:getContainer(),item:getWorldItem()
    if not source or source:getType()~='floor'
        or source~=ISInventoryPage.GetFloorContainer(playerNum) then return end
    local pose=Floor.pose(actor,item,world)
    if not pose then return end
    return {actor=actor,item=item,id=item:getID(),fullType=item:getFullType(),recipe=recipe,
        source=source,world=world,pose=pose}
end
function Outputs.runFloorRecipe(entry,callback,...)
    local watched,ticket=pcall(Floor.watch,entry.actor,entry.item,entry.world)
    if not watched or isClient() and not ticket then return callback(...) end
    entry.floorWatch=ticket
    local previous=floorScope
    floorScope=entry
    local function pack(...) return {n=select('#',...),...} end
    local result=pack(pcall(Toolkit.ActionQueueOperations.run,function(...)
        local queue=ISTimedActionQueue.getTimedActionQueue(entry.actor)
        local owner=Toolkit.ActionQueue
        if owner and owner.updateOperationState then owner.updateOperationState(queue) end
        return callback(...)
    end,...))
    floorScope=previous
    if not result[1] then error(result[2],0) end
    return unpack(result,2,result.n)
end
function Outputs.observeFloorPickup(action)
    local entry=floorScope
    if not entry or entry.invalid or action.Type~='ISInventoryTransferAction' then return end
    if action.character~=entry.actor or action.item~=entry.item or action.srcContainer~=entry.source
        or action.destContainer~=entry.actor:getInventory() then return end
    if entry.pickup then entry.invalid=true;return end
    local policy=Toolkit.ActionQueuePolicy
    local matcher=policy and policy.matchesCleanupPickupBinding
    if type(matcher)~='function' then entry.invalid=true;return end
    local ok, matched=pcall(matcher,action)
    if not ok or not matched then entry.invalid=true;return end
    entry.pickup=action
    action[floorPickupKey]=entry
end

local function selectedInputs(action)
    local recipe,all,selected=action.craftRecipe,action.items,{}
    local inputs=recipe:getInputs()
    if inputs:size()==0 or inputs:size()>64 then return end
    for i=0,inputs:size()-1 do
        local input=inputs:get(i)
        if input:getResourceType()~=ResourceType.Item or input:isVariableAmount() or input:isApplyOnTick()
            or input:hasConsumeFromItem() or input:hasCreateToItem() or input:isReplace() then return end
        if not input:isKeep() and not input:isTool() then
            local items={}
            if action.manualInputs then
                local list=action.manualInputs[recipe:getIndexForIO(input)]
                if not list or not instanceof(list,'List') then return end
                for n=0,list:size()-1 do items[#items+1]=list:get(n) end
            else
                if not all or not instanceof(all,'List') then return end
                for n=0,all:size()-1 do
                    local item=all:get(n)
                    if input:containsItem(item:getScriptItem()) then items[#items+1]=item end
                end
            end
            if #items~=input:getIntAmount() or input:getAmount()~=#items then return end
            for _,item in ipairs(items) do
                -- ItemCount consumes a physical item: native processing passes
                -- all its current uses to ItemUser.UseItem. Other multi-use
                -- donors can participate again with the same ID and stay closed.
                local script,uses=item:getScriptItem(),item:getCurrentUses()
                local wholeItem=type(uses)=='number' and uses>0 and uses%1==0
                    and (uses==1 or input:isItemCount()==true)
                if not script or not wholeItem or input:getRelativeScale(item:getFullType())~=1
                    or script:isItemType(ItemType.DRAINABLE) or script:isItemType(ItemType.CONTAINER)
                    or script:getReplaceOnUse() or script:getReplaceOnDeplete() or script:getOnBreak()
                    or script:isItemType(ItemType.FOOD) and not Receipts.supportsFoodSource(recipe) and recipe:getName()~='OpenJarOfFood' then return end
                selected[#selected+1]=item
            end
        end
    end
    return #selected>0 and selected or nil
end
-- The loot window checks canReachTo and safehouse permission in addition
-- to adjacency. A floor projection or a bag inside a crate is not a fixed source.
local function fixedSource(source, actor)
    local adapters = Toolkit.ActionQueueItemEditAdapters
    if not adapters or not Proof.closure(adapters.worldContainer, 'ActionQueueItemEditAdapters.lua') then return end
    local chain = adapters.worldContainer(source, actor)
    if not chain or #chain ~= 1 or chain[1] ~= source then return end
    local square = source:getSourceGrid()
    local here = actor:getCurrentSquare()
    if getCell():getGridSquare(square:getX(), square:getY(), square:getZ()) ~= square
        or not here or here ~= square and not here:canReachTo(square)
        or not actor:canAccessContainer(source)
        or isClient() and not SafeHouse.isSafehouseAllowLoot(square, actor) then return end
    return source:getParent(), square
end

local function capture(action)
    local actor=action.character
    if not actor or not (enabled('opening',actor) or enabled('dismantle',actor)) then return end
    for prior,record in pairs(records) do
        if record.actor==actor and (record.queue~=ISTimedActionQueue.queues[actor]
            or record.generation~=(record.queue.toolkitOperationGeneration or 0)
            or prior.toolkitQueueOperation and prior.toolkitQueueOperation.toolkitCancelled) then retire(prior) end
    end
    status(action,'capture','entered')
    if count>=MAX_RECORDS then status(action,'capture-rejected','active-limit');return end
    if not Receipts.supported() then status(action,'capture-rejected','receipt-provider');return end
    if not observeLifecycle() then status(action,'capture-rejected','lifecycle-observer');return end
    if getmetatable(action)~=ISHandcraftAction or (action.eatPercentage or 0)>0 or action.craftRecipe:isCanBeDoneFromFloor() then
        status(action,'capture-rejected','unsupported-action');return
    end
    local kind=Receipts.kind(action.craftRecipe)
    if not kind or not actor or not enabled(kind,actor) then status(action,'capture-rejected','recipe-kind-or-option');return end
    local selected=selectedInputs(action)
    if not selected then status(action,'capture-rejected','selected-input-contract');return end
    local root,source,ids=actor:getInventory(),nil,{}
    local floor=floorScope
    if floor and floor.actor==actor and floor.recipe==action.craftRecipe then
        if floor.invalid or floor.craft or not floor.pickup or #selected~=1 or selected[1]:getID()~=floor.id
            or selected[1]:getFullType()~=floor.fullType or isClient() and not floor.floorWatch then
            status(action,'capture-rejected','floor-pickup-binding');return
        end
        floor.craft=action
        local queue=ISTimedActionQueue.getTimedActionQueue(actor)
        action[capturedKey]={action=action,actor=actor,queue=queue,generation=queue.toolkitOperationGeneration or 0,
            root=root,source=floor.source,floor=floor,floorPose=floor.pose,floorWatch=floor.floorWatch,
            kind=kind,ids={[floor.id]=floor.fullType},recipe=action.craftRecipe:getScriptObjectFullType()}
        status(action,'captured','floor-source');return
    end
    local policy=Toolkit.ActionQueuePolicy
    if not policy or not Proof.closure(policy.isCarriedContainer,'ActionQueuePolicy.lua') then status(action,'capture-rejected','carried-source-provider');return end
    for _,item in ipairs(selected) do
        local location,id=item:getContainer(),item:getID()
        if type(id)~='number' or id%1~=0 or ids[id] or not location or location==root
            or source and source~=location or location:getItemWithID(id)~=item then status(action,'capture-rejected','source-identity-or-mixed');return end
        source=location;ids[id]=item:getFullType()
    end
    local parent, square
    if not policy.isCarriedContainer(source, actor) then
        parent, square = fixedSource(source, actor)
        if not parent then status(action, 'capture-rejected', 'source-unavailable'); return end
    end
    local queue=ISTimedActionQueue.getTimedActionQueue(actor)
    action[capturedKey]={action=action,actor=actor,queue=queue,generation=queue.toolkitOperationGeneration or 0,
        root=root,source=source,worldParent=parent,worldSquare=square,kind=kind,ids=ids,recipe=action.craftRecipe:getScriptObjectFullType()}
    status(action,'captured')
end
-- Unstarted captures live only on their own action; a removed pending row can
-- be collected without a stop callback and does not consume the active quota.
-- The constructor hook calls this before native transfers have changed the
-- original item location. A completed earlier pickup is conservatively omitted.
function Outputs.capture(action)
    local ok,reason=pcall(capture,action)
    if not ok then status(action,'capture-error',tostring(reason)) end
end
local function matches(record,args)
    if record.watchID and args.watchID~=record.watchID then return false end
    if args.recipe~=record.recipe or type(args.consumed)~='table' or #args.consumed==0 or #args.consumed>64
        or type(args.outputs)~='table' or #args.outputs==0 or #args.outputs>256 then return false end
    local seen,n={},0
    for _,entry in ipairs(args.consumed) do
        if type(entry)~='table' or record.ids[entry.id]~=entry.fullType or seen[entry.id] then return false end
        seen[entry.id]=true;n=n+1
    end
    local expected=0;for _ in pairs(record.ids) do expected=expected+1 end
    if expected~=n then return false end
    for _,entry in ipairs(args.outputs) do
        if type(entry)~='table' or type(entry.id)~='number' or entry.id%1~=0 or seen[entry.id]
            or type(entry.fullType)~='string' or not entry.fullType:match('^[%w_]+%.[%w_]+$') then return false end
        seen[entry.id]=true
    end
    return true
end
local function accept(action,args,actor)
    local found
    if action then
        local record=records[action]
        if record and valid(record) and matches(record,args) then found=record
        else status(action,'receipt-rejected',not record and 'no-active-record' or 'identity-or-provider') end
    else
        for _,record in pairs(records) do
            if record.actor==actor and valid(record) and matches(record,args) then
                if found then return end -- Even an exact repeated selection is ambiguous.
                found=record
            end
        end
    end
    if found and found.prepared and not found.receipt then
        if found.floor and isClient() and args.floorWatch~=found.floorWatch then
            retire(found.action,'floor-authority-unavailable');return
        end
        found.texture=Can and type(Can.texture)=='function' and Can.texture(found.action.craftRecipe) or nil
        local copy={}
        for _,entry in ipairs(args.outputs) do
            copy[#copy+1]={id=entry.id,fullType=entry.fullType}
            if found.texture then
                local item=found.root:getItemWithID(entry.id)
                if item and item:getContainer()==found.root then restoreTexture(found.texture,item,entry.id,entry.fullType) end
            end
        end
        found.receipt=copy;found.replicaDeadline=getTimestampMs()+30000;wake(found);status(found.action,'receipt-accepted')
    end
end
Receipts.hasCapture=function(action) return action[capturedKey]~=nil end
Receipts.shouldObserve=function(action)
    local record=records[action]
    return record~=nil and record.prepared==true and enabled(record.kind,record.actor)
end
Receipts.onStarted=function(action)
    local record=action[capturedKey]
    action[capturedKey]=nil
    if not record then return end
    if record.action~=action or count>=MAX_RECORDS or action.craftStarted~=true then
        status(action,'start-rejected','native-start-state');return
    end
    if action.pjckAllowFrozenCooking==true or type(action.name)=='string' and action.name:sub(1,21)=='__PJCK_ALLOW_FROZEN__' then
        status(action,'start-rejected','marked-frozen-cooking');return
    end
    local supported,reason=valid(record)
    if not supported then status(action,'start-rejected',reason);return end
    records[action]=record;count=count+1
    for id,fullType in pairs(record.ids) do
        local item=record.root:getItemWithID(id)
        if not item or item:getContainer()~=record.root or item:getFullType()~=fullType then retire(action,'unpaid-input');return end
    end
    -- Native perform may start its successor before the pickup observer closes.
    -- Its exact paid effect must still settle before any output can be placed.
    if record.floor and (not record.floor.paid and not record.floor.effect or record.floor.invalid
        or not Floor.reachable(record.actor,record.floorPose.square)) then retire(action,'unpaid-floor-pickup');return end
    record.prepared=true;status(action,'prepared')
    if isClient() and type(sendClientCommand)=='function' then
        watchSerial=watchSerial+1
        if watchSerial>2147483647 then retire(action);return end
        local consumed={}
        record.watchID=watchSerial
        for id,fullType in pairs(record.ids) do consumed[#consumed+1]={id=id,fullType=fullType} end
        sendClientCommand(record.actor,'PZSurvivorToolkitRecipes','Watch',
            {watchID=record.watchID,recipe=record.recipe,consumed=consumed,floorWatch=record.floorWatch})
    end
end
Receipts.onCreated=function(action,args) accept(action,args) end
Events.OnServerCommand.Add(function(module,command,args)
    if module~='PZSurvivorToolkitRecipes' or command~='Created' or type(args)~='table' then return end
    local actor=getPlayerByOnlineID(args.onlineID)
    if actor and getSpecificPlayer(actor:getPlayerNum())==actor then pcall(accept,nil,args,actor) end
end)
local function sourceAvailable(record)
    if record.floor then return record.floor.paid and not record.floor.invalid and Floor.reachable(record.actor,record.floorPose.square) end
    if not record.worldParent then
        return Toolkit.ActionQueuePolicy.isCarriedContainer(record.source, record.actor)
    end
    local parent, square = fixedSource(record.source, record.actor)
    return parent == record.worldParent and square == record.worldSquare
end

-- Keep every native transfer visible in the same cancellable group. Validate
-- at the MP transaction boundary and again at the local SP inventory write.
local waitingKey, waitingChallenge, waitingProof = {}, {}, {}
local waitingClass, waitingBase = ISInventoryTransferAction, ISBaseTimedAction
local waitingForceCancel = waitingBase and waitingBase.forceCancel
local waitingFilename, waitingLine, waitingMeta = getFilenameOfClosure, getFirstLineOfClosure, toolkitLuaMetatableMatches
local waitingDefinitions, waitingNativeSource, waitingSnapshot, floorSnapshot
local waitingMethods = {"new", "isValid", "isValidStart", "waitToStart", "start", "update", "stop", "perform", "complete",
    "getDuration", "serverStart", "serverStop", "animEvent", "forceStop", "forceCancel", "transferItem"}
local function waitingReceipt(action, binding)
    return function(challenge)
        if challenge == waitingChallenge then return waitingProof, action, binding end
    end
end
local waitingSample = waitingReceipt()
local function waitingBinding(action)
    if type(action) ~= 'table' then return end
    local receipt = Proof.own(action, waitingKey)
    if type(receipt) ~= 'function' then return end
    if ISBaseTimedAction ~= waitingBase or type(waitingMeta) ~= 'function' or toolkitLuaMetatableMatches ~= waitingMeta
        or action.action ~= nil or action.started or action._isAddingActions or action.retriggerLastAction
        or action.onStartFunc or action.onCancelFunc or action.onFailFunc or action.additionalTest
        or waitingBase.forceCancel ~= waitingForceCancel or action.forceCancel ~= waitingForceCancel
        or getFilenameOfClosure ~= waitingFilename or getFirstLineOfClosure ~= waitingLine then return end
    if not Proof.closure(waitingSample, 'ActionQueueRecipeOutputs.lua')
        or waitingFilename(receipt) ~= waitingFilename(waitingSample)
        or waitingLine(receipt) ~= waitingLine(waitingSample) then return end
    local proof, owner, binding = receipt(waitingChallenge)
    if proof ~= waitingProof or owner ~= action or type(binding) ~= 'table'
        or action.character ~= binding.actor or action.item ~= binding.item
        or binding.item:getID() ~= binding.id or binding.item:getFullType() ~= binding.fullType
        or action.onCompleteFunc ~= binding.complete or action.toolkitQueueSafeOnComplete ~= binding.complete then return end
    if binding.floorClass then
        local class = binding.floorClass
        if class ~= PZSurvivorToolkitReturnRecipeOutput or not waitingMeta(action, class)
            or action.Type ~= 'PZSurvivorToolkitReturnRecipeOutput' or action.sq ~= binding.destination
            or action.floorWatch ~= binding.ticket then return end
        for _, name in ipairs(waitingMethods) do
            if action[name] ~= floorSnapshot[name] or class[name] ~= floorSnapshot[name] then return end
        end
        return binding
    end
    if ISInventoryTransferAction ~= waitingClass or not waitingMeta(action, waitingClass)
        or action.Type ~= 'ISInventoryTransferAction' or action.srcContainer ~= binding.root
        or action.destContainer ~= binding.destination or Toolkit.BulkActions ~= binding.bulk or binding.bulk.transferBinding ~= binding.factory then return end
    for _, name in ipairs(waitingMethods) do
        if not waitingSnapshot or waitingClass[name] ~= waitingSnapshot[name] then return end
        local expected = name == 'start' and binding.start or name == 'transferItem' and binding.commit
            or name == 'stop' and binding.stop or waitingSnapshot[name]
        if action[name] ~= expected then return end
    end
    -- Bulk's source lease is deliberately one-use: acquire it in this query,
    -- after all action/owner reads, instead of retaining a spent lease.
    local lease, description = binding.factory(action, binding.originalStop)
    if type(lease) ~= 'function' or type(description) ~= 'table'
        or description.onComplete ~= binding.complete or not lease() then return end
    return binding
end
local function registerWaitingReturns()
    local definitions = Toolkit.ActionQueueDefinitions
    if waitingDefinitions == definitions and definitions then return true end
    if type(definitions) ~= 'table' or type(definitions.registerBehavior) ~= 'function'
        or type(Proof.own) ~= 'function' or type(waitingFilename) ~= 'function' or type(waitingLine) ~= 'function'
        or type(waitingMeta) ~= 'function' or not waitingBase
        or not Proof.closure(waitingForceCancel, 'ISBaseTimedAction.lua') then return false end
    if waitingNativeSource == nil then
        waitingNativeSource = Proof.matches('media/lua/shared/TimedActions/ISBaseTimedAction.lua', 3104185167, nil, true)
    end
    if not waitingNativeSource then return false end
    definitions.registerBehavior('toolkit.recipe-output-return', {
        types = {'ISInventoryTransferAction', 'PZSurvivorToolkitReturnRecipeOutput'},
        -- Kahlua rawget can see an inherited marker. It only filters candidates;
        -- inspect still proves an own receipt and rejects inherited/copied slots.
        matches = function(action) return type(action) == 'table' and rawget(action, waitingKey) ~= nil end,
        inspect = function(action)
            local binding = waitingBinding(action)
            if not binding then return end
            -- Empty native forceCancel can discard this optional, unstarted
            -- output return. No edit projection, native transfer credit or stop
            -- privilege follows from the private wrapper/receipt association.
            return {items = {[binding.id] = true}, itemTypes = {[binding.fullType] = true},
                targets = {[binding.destination] = true}, knownInputs = false, unknownOutputs = true,
                cancelWaiting = true, cancelWaitingRow = true, callbacksSafe = true, interrupt = 'finish-step',
                optionalReturnID = binding.id, optionalReturnRoot = binding.root, optionalReturnDestination = binding.destination}
        end,
    })
    waitingDefinitions = definitions
    return true
end
local function bindWaitingReturn(transfer, record, item, wrappers)
    if not wrappers or not registerWaitingReturns() or getmetatable(transfer) ~= waitingClass
        or transfer.forceCancel ~= waitingForceCancel or transfer.onStartFunc or transfer.onCancelFunc
        or transfer.onFailFunc or transfer.additionalTest or transfer.retriggerLastAction then return end
    local bulk = Toolkit.BulkActions
    if not bulk or not Proof.closure(bulk.transferBinding, 'BulkActions.lua') then return end
    local lease, description = bulk.transferBinding(transfer, waitingClass.stop)
    if type(lease) ~= 'function' or type(description) ~= 'table' or not description.onComplete
        or description.onComplete ~= transfer.onCompleteFunc or not lease() then return end
    local binding = {actor = record.actor, item = item, root = record.root, destination = record.source,
        id = item:getID(), fullType = item:getFullType(), start = wrappers.start, commit = wrappers.commit,
        stop = transfer.stop, complete = description.onComplete, bulk = bulk, factory = bulk.transferBinding,
        originalStop = waitingClass.stop}
    if not waitingSnapshot then
        waitingSnapshot = {}
        for _, name in ipairs(waitingMethods) do waitingSnapshot[name] = waitingClass[name] end
    else
        for _, name in ipairs(waitingMethods) do if waitingClass[name] ~= waitingSnapshot[name] then return end end
    end
    transfer[waitingKey] = waitingReceipt(transfer, binding)
end

local function bindWaitingFloor(action, record, item)
    local class = PZSurvivorToolkitReturnRecipeOutput
    if not class or not registerWaitingReturns() or not waitingMeta(action, class)
        or action.character ~= record.actor or action.item ~= item or action.forceCancel ~= waitingForceCancel
        or action.onCompleteFunc or action.onCancelFunc or action.onStartFunc or action.onFailFunc then return end
    if not floorSnapshot then
        floorSnapshot = {}
        for _, name in ipairs(waitingMethods) do floorSnapshot[name] = class[name] end
    end
    action[waitingKey] = waitingReceipt(action, {actor=record.actor, item=item, root=record.root,
        destination=action.sq, floorClass=class, ticket=action.floorWatch, id=item:getID(), fullType=item:getFullType()})
end

local function guardFixedTransfer(transfer, record, item)
    local start, commit = transfer.start, transfer.transferItem
    local declined = false
    local function allowed(self)
        return self == transfer and self.character == record.actor and self.item == item
            and self.srcContainer == record.root and self.destContainer == record.source
            and item:getContainer() == record.root and record.root:getItemWithID(item:getID()) == item
            and not item:isFavorite() and not record.actor:isEquipped(item) and sourceAvailable(record)
            and record.source:hasRoomFor(record.actor, item) and record.source:isItemAllowed(item)
            and record.root:isRemoveItemAllowed(item)
    end
    transfer.start = function(self, ...)
        local ok, admitted = pcall(allowed, self)
        if not ok or not admitted then
            declined = true
            self.dontAdd = true -- native start finishes without creating a transaction
        end
        return start(self, ...)
    end
    transfer.transferItem = function(self, candidate, ...)
        if declined or candidate ~= item then return end
        local ok, admitted = pcall(allowed, self)
        if ok and admitted then return commit(self, candidate, ...) end
    end
    return {start = transfer.start, commit = transfer.transferItem}
end

local function place(record)
    local actor,root,queue=record.actor,record.root,record.queue
    if not record.receipt then
        if record.completed and getTimestampMs()>=record.receiptDeadline then retire(record.action) end
        return
    end
    local supported,reason=valid(record)
    if not supported then retire(record.action,reason);return end
    local bulk=Toolkit.BulkFood
    -- Toolkit's open-then-eat command holds the result for the explicit meal.
    if bulk and bulk.isOpening(record.action) then retire(record.action,'explicit-meal');return end
    local actions,operations=Toolkit.BulkActions,Toolkit.ActionQueueOperations
    if not sourceAvailable(record) then retire(record.action,'source-unavailable');return end
    for id in pairs(record.ids) do if root:getItemById(id) then retire(record.action,'input-not-consumed');return end end
    local pending,missing={},false
    for _,entry in ipairs(record.receipt) do
        local item=root:getItemWithID(entry.id)
        if record.texture and item and item:getContainer()==root then restoreTexture(record.texture,item,entry.id,entry.fullType) end
        if item and item:getContainer()==root and item:getFullType()==entry.fullType
            and not actor:isEquipped(item) and (record.floor or record.source:hasRoomFor(actor,item)) then pending[#pending+1]=item
        elseif not item then missing=true end
    end
    if missing and getTimestampMs()<record.replicaDeadline then return end
    -- Retire before constructors can reenter. A missing result belongs to its
    -- current owner; a late duplicate receipt cannot recreate this plan.
    retire(record.action,#pending==0 and 'no-owned-output-or-capacity' or 'native-transfers')
    if #pending==0 then return end
    operations.run(function()
        for _,item in ipairs(pending) do
            if item:getContainer()==root and root:getItemWithID(item:getID())==item
                and sourceAvailable(record) and (record.floor or record.source:hasRoomFor(actor,item)) then
                if record.floor then
                    local pose=record.floorPose
                    local placement=FloorPlacement:new(actor,item,pose.square,pose.offX,pose.offY,pose.offZ,
                        pose.rz,pose.rx,pose.ry,record.floorWatch)
                    if placement:isValid() then
                        bindWaitingFloor(placement,record,item)
                        ISTimedActionQueue.add(placement)
                    end
                else
                local transfer=ISInventoryTransferAction:new(actor,item,root,record.source)
                local wrappers
                if record.worldParent then wrappers = guardFixedTransfer(transfer, record, item) end
                actions.guardTransfer(transfer)
                bindTextureReturn(transfer,record,item)
                if wrappers then bindWaitingReturn(transfer, record, item, wrappers) end
                ISTimedActionQueue.add(transfer)
                end
            end
        end
    end)
end
Events.OnPlayerUpdate.Add(function(actor)
    local bucket=pending[actor]
    if not bucket then return end
    -- No source/provider/recipe inspection while a recipe is merely queued or
    -- while native successors (including explicit meals) still own the queue.
    local queue=ISTimedActionQueue.queues[actor]
    if queue and (queue.current or #queue.queue>0) or actor:hasTimedActions()
        or actor:isPlayerMoving() or actor:pressedMovement(false) then return end
    for _,record in pairs(bucket) do
        local ok=pcall(place,record)
        if not ok then retire(record.action) end
    end
end)
function Outputs.diagnostics(action)
    if type(action)~='table' then return {stage='unavailable'} end
    local state=action[diagnosticKey]
    local record=records[action] or action[capturedKey]
    local supported,reason
    if record then supported,reason=valid(record) end
    return {stage=state and state.stage or 'untracked',reason=state and state.reason or false,
        captured=action[capturedKey]~=nil,active=records[action]~=nil,prepared=record and record.prepared==true or false,
        receipt=record and record.receipt~=nil or false,pending=pending[action.character] and pending[action.character][action]~=nil or false,
        currentValid=supported or false,invalidReason=reason or false,
        native=type(Receipts.diagnostics)=='function' and Receipts.diagnostics(action) or false}
end
return Outputs
