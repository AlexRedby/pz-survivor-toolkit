-- World actions borrow equipment through native menu callbacks. The game owns
-- materials, fuel, repair rolls and changes to the world object.
local Toolkit = PZSurvivorToolkit
local Proof = require 'PZSurvivorToolkit/SourceProof'
local GroundSacks = require 'PZSurvivorToolkit/GroundSackResults'
local Scrap = {}
Toolkit.ActionQueueWorldScrap = Scrap
local active, installed, qualified
local cutBindings={}
local vroSource='ActionQueueVRORepair.lua'
local inventoryRepairSource='ActionQueueInventoryRepair.lua'
local clientTools={
    musicDisassembly={body='NMDisassembleDeviceAction', equip=true},
    engineRebuild={body='ISRebuildEngine', vehicle=true},
    heaterRepair={paid=true,equip=true},
    vehicleSalvage={paid=true,equip=true},
    vroRepair={paid=true,equip=true,checkStorageRoom=true,keepItemFrom=vroSource},
    inventoryRepair={paid=true,nativeOutcome=true,checkStorageRoom=true,keepItemFrom=inventoryRepairSource},
    farming={paid=true,nativeOutcome=true},
    animal={paid=true,nativeOutcome=true,workTool=true},
    animalCare={paid=true,nativeOutcome=true,workTool=true},
    groundAction={paid=true,nativeOutcome=true,workTool=true},
    construction={paid=true,nativeOutcome=true,workTool=true},
    tire={paid=true,nativeOutcome=true},
    petrol={paid=true,nativeOutcome=true,completionWitness=true},
    extinguisher={paid=true,nativeOutcome=true,completionWitness=true,workTool=true},
    lamp={paid=true,nativeOutcome=true,completionWitness=true,workTool=true},
    corpseBurn={paid=true,nativeOutcome=true,completionWitness=true,workTool=true},
    grooming={paid=true,nativeOutcome=true,completionWitness=true,wornRemoval=true},
    wreck={paid=true,nativeOutcome=true,completionWitness=true,workTool=true},
    deviceFuel={paid=true,nativeOutcome=true,workTool=true},
    vehiclePart={paid=true,nativeOutcome=true},
    weaponUpgrade={paid=true,nativeOutcome=true},
    firearm={paid=true,nativeOutcome=true},
    lightbarRepair={body='ELRRepairLightbar', vehicle=true, equip=true},
}
local scytheBinding
local fuelSourcesVerified={}
local bindFuelContinuation
local plantOperation, cleaningOperation = {}, {}
local cleaningBindings = {}
local ashesBinding
local ashesOperation = {}
local groundBinding
local groundOperation = {}
local groundBags={dirt='Base.Dirtbag',sand='Base.Sandbag',gravel='Base.Gravelbag'}
local memberMarker, bodyMarker, childMarker = {}, {}, {}
local commandMarker,wearValidationMarker = {},{}
local firearmCleanup = {}
local wearScope,wearCallback,wearWrapper,wearOwner,wearClean,wearWatch
local firstLine=getFirstLineOfClosure
local function pack(...) return {n=select('#',...),...} end
local function enabled(actor)
    local settings = Toolkit.Settings
    return settings and type(settings.automaticRestoration)=='function' and settings.automaticRestoration(actor)==true
end
local function cleaning(episode)
    return episode.mode=='cleanBlood' or episode.mode=='cleanGraffiti'
end
local function usableAshTool(item)
    return item and not item:isBroken() and item:hasTag(ItemTag.CLEAR_ASHES)
end
local function selectedAshes(target)
    local square=target.square
    return target.object:getSquare()==square and target.object:getObjectIndex()>=0
        and getCell():getGridSquare(square:getX(),square:getY(),square:getZ())==square
end
local function usableGroundTool(item)
    return item and not item:isBroken() and item:hasTag(ItemTag.TAKE_DIRT)
end
local function selectedGround(target)
    local square=target.square
    if target.object:getSquare()~=square or target.object:getObjectIndex()<0
        or getWorld():getCell():getGridSquare(square:getX(),square:getY(),square:getZ())~=square then return false end
    local kind,object=groundBinding.cursor.GetDirtGravelSand(square)
    return kind==target.groundType and object==target.object
end
local function groundBagReady(item,fullType)
    if not item then return false end
    if item:hasTag(ItemTag.HOLD_DIRT) then
        return instanceof(item,'InventoryContainer') and item:getInventory():isEmpty()
    end
    return item:getFullType()==fullType and item:getCurrentUsesFloat()+item:getUseDelta()<=1
end
local function cleanerReady(mode,item)
    local fluid=item and item:getFluidContainer()
    if not fluid then return false end
    if mode=='cleanBlood' then
        return fluid:getAmount()>=ZomboidGlobals.CleanBloodBleachAmount
            and (fluid:contains(Fluid.Bleach) or fluid:contains(Fluid.CleaningLiquid))
    end
    return fluid:getAmount()>=ZomboidGlobals.CleanGraffitiPetrolAmount and fluid:contains(Fluid.Petrol)
end
local Preparation = require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local ref, same, inRoot = Preparation.optionalReference, Preparation.sameSelection, Preparation.inRoot
local function rootItem(episode, saved)
    return inRoot(episode.root, saved)
end
local hand, revision = Preparation.hand, Preparation.handRevision
local function worn(actor)
    local result,list={},actor:getWornItems()
    for index=0,list:size()-1 do
        local entry=list:get(index)
        result[entry:getLocation()]=ref(entry:getItem())
    end
    return result
end
local function sameWorn(actor,snapshot)
    local current=worn(actor)
    for slot,saved in pairs(snapshot) do if not same(current[slot] and current[slot].item,saved) then return false end end
    for slot in pairs(current) do if not snapshot[slot] then return false end end
    return true
end
local function owned(episode)
    local actor=episode.actor
    return episode.source() and getSpecificPlayer(actor:getPlayerNum())==actor
        and not actor:isDead() and not actor:isAsleep() and actor:getInventory()==episode.root
        and ISTimedActionQueue.queues[actor]==episode.queue
end
local function live(episode)
    return enabled(episode.actor) and owned(episode)
end
local function completedChild(episode)
    local action=episode.nativeChild
    if not action then return true end
    if not episode.childCompleted or not episode.target.binding.acceptsChild(episode.target,action) then return false end
    if not isClient() then return true end
    local receipt=episode.childReceipt
    return receipt and Toolkit.ActionQueueAcknowledgements.observe(action,receipt)=='completed'
end
local function command(episode,callback)
    local function ready()
        if episode.clientTool and episode.clientTool.paid then
            if episode.stopped or episode.invalid or not live(episode) or not episode.completed then return true end
            if episode.paid then return true end
            local outcome
            if episode.clientTool.nativeOutcome and isClient() and episode.receipt then
                outcome=Toolkit.ActionQueueAcknowledgements.observe(episode.body,episode.receipt)
                if outcome=='canceled' or outcome=='rejected' then return true end
            end
            if (not episode.clientTool.nativeOutcome or not isClient() or outcome=='completed') and completedChild(episode) and episode.paidSnapshot then
                local paid,terminal=episode.target.binding.paid(episode.body,episode.target,episode.paidSnapshot,outcome,episode.receipt)
                if paid then episode.paid=true;return true end
                if terminal then return true end
            end
            episode.deadline=episode.deadline or getTimestampMs()+30000
            return getTimestampMs()>=episode.deadline
        end
        if not isClient() or episode.stopped or not episode.receipt then return true end
        local ack=Toolkit.ActionQueueAcknowledgements
        local state=episode.receipt and ack.observe(episode.body,episode.receipt)
        if state and state~='started' then
            return state~='completed' or episode.mode~='ground' or not episode.groundTicket
                or not GroundSacks.pending(episode.groundTicket)
        end
        episode.deadline=episode.deadline or getTimestampMs()+30000
        return getTimestampMs()>=episode.deadline
    end
    local action=Toolkit.ActionQueueOperations.command(episode.actor,callback,{}, {ready=ready})
    action[commandMarker]=function(candidate) return candidate==action and action.addActionsFunction==callback end
    return action
end
local function qualifyWear(action)
    if action.Type~='ISWearClothing' or not wearScope or not wearClean or not wearWatch or not wearWatch()
        or wearOwner.wearItem~=wearWrapper or action.character~=wearScope.actor or action.item~=wearScope.item
        or not Proof.closure(action.isValid,'ISInventoryPaneContextMenu.lua') or firstLine(action.isValid)~=3338
        or not Toolkit.ActionQueueClothing.matchesWearBinding(action,action.isValid) or not wearWatch() then return end
    -- The exact selected wearItem synchronously read the verified native
    -- constructor's prototype validator, then created this sole delegate.
    -- This receipt grants only observation, never generic Wear editing.
    action[wearValidationMarker]={action=action,actor=action.character,validator=action.isValid,
        itemId=action.item:getID(),fullType=action.item:getFullType()}
end
local function wearValidation(action)
    local receipt=action[wearValidationMarker]
    local item=action.item
    if type(receipt)~='table' or receipt.action~=action or receipt.actor~=action.character or receipt.validator~=action.isValid
        or not instanceof(item,'InventoryItem') or item:getID()~=receipt.itemId or item:getFullType()~=receipt.fullType then return end
    return receipt.validator
end
local function matchesWorldMenu()
    return Proof.matches('media/lua/client/ISUI/ISWorldObjectContextMenu.lua',249023046,nil,true)
end
local inventoryMenuChecksums={vanilla=2508918337,cleanUI=3617806727}
local function matchesInventoryMenu(checksum)
    return Proof.matches('media/lua/client/ISUI/ISInventoryPaneContextMenu.lua',checksum)
end
local function installWear()
    local menu=ISInventoryPaneContextMenu
    local callback=menu and menu.wearItem
    if not Proof.closure(callback,'ISInventoryPaneContextMenu.lua') or type(firstLine)~='function' then return false end
    local line=firstLine(callback)
    local clean=line==3316 and matchesInventoryMenu(inventoryMenuChecksums.cleanUI)
    local vanilla=line==2882 and matchesInventoryMenu(inventoryMenuChecksums.vanilla)
    if not clean and not vanilla then return false end
    wearOwner,wearCallback,wearClean=menu,callback,clean
    wearWrapper=function(item,player,...)
        local previous=wearScope
        wearScope={actor=getSpecificPlayer(player),item=item}
        local results=pack(pcall(callback,item,player,...))
        wearScope=previous
        if not results[1] then error(results[2],0) end
        return unpack(results,2,results.n)
    end
    menu.wearItem=wearWrapper
    wearWatch=Proof.captureBindings({{owner=menu,keys={'wearItem'}},{owner=Toolkit,keys={'ActionQueueClothing'}},
        {owner=Toolkit.ActionQueueClothing,keys={'matchesWearBinding'}},
        {owner=_G,keys={'ISInventoryPaneContextMenu','getFirstLineOfClosure'}}})
    return wearWatch~=nil and wearWatch()
end
local function usedSelectedAxe(episode,body)
    return episode.axe and body.tree==episode.target.object and same(body.axe,episode.axe)
end
local inspectCare, pendingInput
local function install()
    if installed then return wearWatch~=nil and wearWatch() and wearOwner.wearItem==wearWrapper end
    local definitions, lifecycle=Toolkit.ActionQueueDefinitions,Toolkit.ActionQueueLifecycle
    local restoration=Toolkit.ActionQueueRestoration
    if not definitions or not lifecycle or not restoration or not restoration.prepareOwnHandIntent()
        or not Toolkit.ActionQueueTidyIntent.secondaryRequestRevision then return false end
    local clothing=Toolkit.ActionQueueClothing
    if not clothing or not Proof.closure(clothing.matchesWearBinding,'ActionQueueClothing.lua') or not installWear() then return false end
    definitions.registerBehavior('toolkit.animal-care',{
        types={'ISFeedAnimalFromHand','ISShearAnimal'},
        matches=function(action)
            local use=rawget(action,bodyMarker)
            return use and use.body==action and use.mode=='animalCare'
                and (use.careWalk~=nil or use.target.carrier~=nil)
        end,
        inspect=inspectCare,
    })
    definitions.registerBehavior('toolkit.world-scrap-wear',{
        types={'ISWearClothing'},
        matches=function(action)
            local episode=action[memberMarker]
            return episode~=nil and action.character==episode.actor and live(episode) and clothing.matchesWearBinding(action,wearValidation(action))
        end,
        inspect=function(action)
            return {knownInputs=false,items={[action.item:getID()]=true},targets={[action.character]=true},
                hands=action.character,equipment=action.character,preparation=true,preparationFinish=true,
                cancelWaiting=false,cancelOperation=false,unknownOutputs=true}
        end,
    })
    definitions.registerBehavior('toolkit.world-scrap-restoration',{
        types={'ISQueueActionsAction'},
        matches=function(action)
            local seal=rawget(action,commandMarker)
            return type(seal)=='function' and seal(action) and Toolkit.ActionQueueOperations.isCommand(action)
        end,
        inspect=function(action)
            return {knownInputs=false,items={},targets={[action.character]=true},hands=action.character,
                equipment=action.character,deferred=true,cancelWaiting=true}
        end,
    })
    local function observeCleaner(action)
        local episode=action[bodyMarker]
        if episode and cleaning(episode) then
            -- Native isValid accepts any full bottle. Only the selected paid
            -- bottle and exact selected tool can earn these cleanup effects.
            local tool=episode.cleanTool and rootItem(episode,episode.cleanTool)
            episode.cleanerFunded=episode.source() and tool~=nil
                and same(action.cleaner,episode.cleaner) and cleanerReady(episode.mode,action.cleaner)
                and action.cleaner:getContainer()==episode.root
                and episode.actor:getPrimaryHandItem()==tool
                and (not episode.cleanTwo or episode.actor:getSecondaryHandItem()==tool)
            if episode.cleanerFunded then
                episode.cleanerAmount=action.cleaner:getFluidContainer():getAmount()
                episode.cleanTargetPresent=episode.mode=='cleanBlood' and action.square:haveStains()
                    or episode.mode=='cleanGraffiti' and action.square:haveGraffiti()
                        and action.square:getGraffitiObject()==episode.target.object
            end
        end
    end
    local function observeGround(action)
        local episode=action[bodyMarker]
        if not episode or episode.mode~='ground' then return end
        local tool,bag=rootItem(episode,episode.groundTool),rootItem(episode,episode.groundBag)
        episode.groundFunded=episode.source() and action==episode.body
            and same(action.emptyBag,episode.groundBag) and bag~=nil
            and groundBagReady(bag,action.newBag) and selectedGround(episode.target)
            and usableGroundTool(tool) and episode.actor:getPrimaryHandItem()==tool
            and (not episode.groundTwo or episode.actor:getSecondaryHandItem()==tool)
        if episode.groundFunded then
            episode.groundEmpty=bag:hasTag(ItemTag.HOLD_DIRT)
            if not episode.groundEmpty then episode.groundAmount=bag:getCurrentUsesFloat();episode.groundDose=bag:getUseDelta() end
        end
    end
    local function observePaid(action,starting)
        local episode=action[bodyMarker]
        -- A shared dose must start from the preceding paid balance. A late
        -- Host perform can already see the second result.
        if episode and episode.clientTool and episode.clientTool.paid and not episode.paidSnapshot
            and (starting or not episode.target.previousPayment)
            and action==episode.body and live(episode) then
            episode.paidSnapshot=episode.target.binding.observeStarted(action,episode.target)
        end
    end
    lifecycle.registerObserver('world-scrap-restoration',{
        started=function(action) observeCleaner(action);observeGround(action);observePaid(action,true) end,
        begin=function(action,phase)
            if phase=='perform' then
                local episode=action[bodyMarker]
                if episode and episode.clientTool then episode.performEntered=true end
                observePaid(action)
            end
            -- Host replication may already contain the paid amount by client
            -- perform. Its start snapshot plus authenticated terminal owns the
            -- result; SP also checks the dose immediately before native payment.
            if not isClient() and phase=='complete' then
                observeCleaner(action);observeGround(action)
                local episode=action[bodyMarker]
                if episode and episode.clientTool and episode.clientTool.completionWitness
                    and episode.paidSnapshot and not episode.stopped then
                    episode.target.binding.observeCompleting(action,episode.target,episode.paidSnapshot)
                end
            end
            return action[bodyMarker]~=nil or action[childMarker]~=nil
        end,
        finish=function(action,phase,succeeded)
            local parent=action[childMarker]
            if parent and (isClient() and phase=='perform' or not isClient() and phase=='complete') then
                parent.childCompleted=succeeded==true
            end
            local episode=action[bodyMarker]
            if episode and episode.clientTool then
                local witness=episode.clientTool.completionWitness
                if phase=='complete' and (episode.mode=='vehiclePart' or witness) and episode.paidSnapshot
                    and (succeeded==true or witness) then
                    episode.target.binding.observeCompleted(action,episode.target,episode.paidSnapshot,succeeded)
                end
                if phase=='perform' and action==episode.body and succeeded==true then
                    episode.completed=(not episode.clientTool.paid or episode.paidSnapshot~=nil) and (not episode.clientTool.vehicle or (action.part==episode.target.object
                        and action.vehicle==action.part:getVehicle() and same(action.item,episode.loans[1].item)))
                end
            elseif episode and phase=='complete' and succeeded==true and not isClient() then
                -- SP complete() returns true even for a standing tree. Record
                -- the native result now, before the next queued cut can start.
                episode.completed=episode.mode~='tree' or (usedSelectedAxe(episode,action) and action.tree:getObjectIndex()==-1)
                if episode.mode=='ashes' then
                    episode.completed=action==episode.body and action.ashes==episode.target.object
                        and not episode.target.square:getObjects():contains(episode.target.object)
                end
            end
        end,
    })
    -- Acknowledgements receives first. Capture the authenticated Started
    -- receipt while the exact row is still current; observe remains valid after
    -- native Done advances the queue and the terminal packet follows it.
    Events.OnServerCommand.Add(function(module,name,args)
        if module~='PZSurvivorToolkitActions' or name~='State' or not isClient() or type(args)~='table' then return end
        for actor,queue in pairs(ISTimedActionQueue.queues) do
            local action=queue.current
            local episode=action and action[bodyMarker]
            if episode and (not episode.clientTool or episode.clientTool.nativeOutcome) and episode.actor==actor and actor:getOnlineID()==args.player and not episode.receipt then
                local receipt=Toolkit.ActionQueueAcknowledgements.capture(action)
                if receipt then
                    episode.receipt=receipt
                    -- Host may publish the picked-up replica or grip after the
                    -- local allocation boundary. Recheck on native admission.
                    if episode.mode=='deviceFuel' or episode.mode=='extinguisher' then pcall(observePaid,action) end
                end
            end
            local parent=action and action[childMarker]
            if parent and parent.actor==actor and actor:getOnlineID()==args.player and not parent.childReceipt then
                parent.childReceipt=Toolkit.ActionQueueAcknowledgements.capture(action)
            end
        end
    end)
    installed=true
    return true
end
local function prepare(actor,target,callback,mode)
    local tool=clientTools[mode]
    if not actor or not enabled(actor) or not instanceof(actor,'IsoPlayer') or not actor:isLocalPlayer()
        or actor:isDead() or actor:isAsleep() or getSpecificPlayer(actor:getPlayerNum())~=actor
        or not target or not target.object or (not target.square and not tool) or ((mode=='scrap' or mode=='repair') and not target.moveProps) then return end
    local settings,policy,settlement=Toolkit.Settings,Toolkit.ActionQueuePolicy,Toolkit.ActionQueueSettlement
    local props,world,menu,util=ISMoveableSpriteProps,ISWorldObjectContextMenu,ISInventoryPaneContextMenu,ISInventoryTransferUtil
    if not policy or not settlement or not props or not world or not menu or not util then return end
    local moveableSources=mode=='scrap' or mode=='repair'
    local binding=not moveableSources and target.binding
    if not moveableSources then
        if not binding or not binding.current() or binding.callback~=callback then return end
    elseif not (Proof.closure(callback,'ISDisassembleMenu.lua') or Proof.closure(callback,'ISMoveableCursor.lua')
        or Proof.closure(callback,'ActionQueueWorld.lua')) then return end
    if moveableSources and (not Proof.closure(props.walkToAndEquip,'ISMoveableSpriteProps.lua')
        or not Proof.closure(world.equip,'ISWorldObjectContextMenu.lua')) then return end
    if mode=='repair' then
        local selected=target.moveProps
        local walk=selected.walkToAndEquip
        if not Proof.closure(callback,'ISMoveableCursor.lua') or selected.object~=target.object
            or not Proof.closure(walk,'ISMoveableSpriteProps.lua')
            or (walk~=props.walkToAndEquip and (not ISThumpableSpriteProps or walk~=ISThumpableSpriteProps.walkToAndEquip)) then return end
    end
    if moveableSources and not qualified then
        for _,entry in ipairs({
            {'media/lua/shared/Moveables/ISMoveableSpriteProps.lua',2021436551},
            {'media/lua/client/ISUI/ISDisassembleMenu.lua',919274412},
            {'media/lua/server/BuildingObjects/ISMoveableCursor.lua',2552706421},
        }) do if not Proof.matches(entry[1],entry[2],nil,true) then return end end
        if not matchesWorldMenu() then return end
        qualified=true
    end
    -- Only a reviewed producer can withhold an input for a later action.
    -- Use the same checked function when planning and executing the return.
    local keepItem
    if tool and tool.keepItemFrom then
        keepItem=binding.keepItem
        if not Proof.closure(keepItem,tool.keepItemFrom) then return end
    end
    if not install() then return end
    local watch=Proof.captureBindings({
        {owner=_G,keys={'PZSurvivorToolkit','getActivatedMods','getSpecificPlayer','ISMoveableSpriteProps',
            'ISWorldObjectContextMenu','ISInventoryPaneContextMenu','ISInventoryTransferUtil','ISTimedActionQueue','getClassSimpleName','ItemTag'}},
        {owner=Toolkit,keys={'Settings','ActionQueueWorldScrap','ActionQueueWorld','ActionQueuePolicy','ActionQueueSettlement',
            'ActionQueueOperations','ActionQueueRestoration','ActionQueueTidyIntent','ActionQueueClothing','ActionQueueLifecycle','ActionQueueAcknowledgements'}},
        {owner=Toolkit.ActionQueueClothing,keys=mode=='grooming'
            and {'matchesWearBinding','ordinaryClothing','clothingWornState'} or {'matchesWearBinding'}},
        {owner=Toolkit.ActionQueueLifecycle,keys={'prepareStop'}},
        {owner=Toolkit.ActionQueueAcknowledgements,keys={'capture','state','observe'}},
        {owner=Scrap,keys={'dispatch','cursor','observeNative','ownsPreparation','stopped'}},
        {owner=settings,keys={'automaticRestoration'}},
        {owner=props,keys={'walkToAndEquip','hasScrapTool','scrapObjectViaCursor','hasRepairTool','repairObjectViaCursor'}},
        {owner=world,keys={'equip','transferIfNeeded'}},{owner=menu,keys={'wearItem','transferIfNeeded'}},
        {owner=util,keys={'newInventoryTransferAction'}},
        {owner=policy,keys={'matchesNative','isOrdinaryTransfer','isCarriedContainer'}},
        {owner=settlement,keys={'observePreparation','observePickup','rememberPreparation','beginIndependentRestoration','earned',
            'cleanupAfter','inheritCleanup','observeCleanupEffect','enqueueBorrowedReturn','enqueueEarnedBorrowedReturns'}},
    })
    if not watch then return end
    local episode={actor=actor,root=actor:getInventory(),queue=ISTimedActionQueue.getTimedActionQueue(actor),
        target=target,mode=mode,clientTool=tool,keepItem=keepItem,loans={},equipment={},handles={},seen={}}
    if binding then episode.source=function() return binding.current() and watch() end
    else episode.source=watch end
    if live(episode) then return episode end
end
-- Settlement accepts this identity only during the actual owned synchronous
-- enqueue. Neither copied public fields nor a queue scan can mint a loan.
function Scrap.ownsPreparation(episode,action)
    return active==episode and episode.current==action and episode.actor==action.character and live(episode)
end
local function native(action,episode,continuingFuel,replacement)
    local tool=episode.clientTool
    local bodyType=tool and (tool.body or episode.target.binding.body)
    if tool and action.Type==bodyType then
        local binding=episode.target.binding
        if tool.paid then
            if not binding.current() or not binding.matchesBody(action,episode.target,replacement)
                or action.character~=episode.actor or getmetatable(action)~=binding.class
                or action.onStartFunc or action.onCompleteFunc or action.onCancelFunc then return false end
            for _,key in ipairs(binding.methods) do if action[key]~=binding.class[key] then return false end end
            return true
        end
        if binding~=tool.binding then return false end
        if tool.vehicle then
            local loan=episode.loans[1]
            if not loan or #episode.loans~=1 or action.item~=loan.item.item or action.part~=episode.target.object
                or action.vehicle~=action.part:getVehicle() then return false end
        elseif action.player~=episode.actor or action.item~=episode.target.object then return false end
        if not binding.current() or action.character~=episode.actor
            or getmetatable(action)~=binding.class or action.onStartFunc or action.onCompleteFunc or action.onCancelFunc then return false end
        for _,key in ipairs(binding.methods) do if action[key]~=binding.class[key] then return false end end
        return true
    end
    if action.Type=='ISShovelGround' then
        local target,binding=episode.target,episode.target.binding
        if episode.mode~='ground' or binding~=groundBinding or not binding.current()
            or action.character~=episode.actor or action.sandTile~=target.object
            or action.newBag~=groundBags[target.groundType] or action.newSprite~='blends_natural_01_64'
            or not same(action.emptyBag,episode.groundBag) or getmetatable(action)~=binding.class
            or action.onStartFunc or action.onCompleteFunc or action.onCancelFunc then return false end
        for _,key in ipairs(binding.methods) do if action[key]~=binding.class[key] then return false end end
        return true
    end
    if action.Type=='ISClearAshes' then
        local binding=episode.target.binding
        if episode.mode~='ashes' or binding~=ashesBinding or not binding.current()
            or action.character~=episode.actor or action.ashes~=episode.target.object or action.weapon~=nil
            or getmetatable(action)~=binding.class
            or action.onStartFunc or action.onCompleteFunc or action.onCancelFunc then return false end
        for _,key in ipairs(binding.methods) do if action[key]~=binding.class[key] then return false end end
        return true
    end
    if action.Type=='ISCleanBlood' or action.Type=='ISCleanGraffiti' then
        local target,binding=episode.target,episode.target.binding
        if not cleaning(episode) or not binding or cleaningBindings[action.Type]~=binding
            or action.character~=episode.actor or action.square~=target.square
            or getmetatable(action)~=binding.class or not binding.current()
            or not episode.cleaner or not same(action.cleaner,episode.cleaner)
            or not isClient() and action.cleaner~=episode.cleaner.item
            or action.Type=='ISCleanGraffiti' and action.object~=target.object
            or action.onStartFunc or action.onCompleteFunc or action.onCancelFunc then return false end
        for _,key in ipairs(binding.methods) do if action[key]~=binding.class[key] then return false end end
        return true
    end
    if action.Type=='ISAddGasolineToVehicle' or action.Type=='ISTakeGasolineFromVehicle' then
        local target=episode.target
        if episode.mode~='refuel' or action.character~=episode.actor or action.vehicle~=target.object
            or action.part~=target.part or action.item~=episode.can or not action.item then return false end
        local fluid=action.item:getFluidContainer()
        -- Host can replace the paid InventoryItem in queued Lua values, leaving
        -- the native constructor's FluidContainer on the completed action.
        local rebound=continuingFuel and isClient() and episode.body==action and fluid
            and same(action.item,episode.admittedCan) and action.fluidCont==episode.admittedFluid
        if not fluid or (action.fluidCont~=fluid and not rebound)
            or (episode.batch and action.otherItems~=episode.batch.list)
            or (not episode.batch and action.otherItems and #action.otherItems>0)
            or getmetatable(action)~=target.binding.class or action.Type~=target.binding.class.Type
            or (target.binding.take and not episode.hose) or not target.binding.current()
            or action.onStartFunc or action.onCompleteFunc or action.onCancelFunc then return false end
        for _,key in ipairs(target.binding.methods) do
            local expected=key=='runAgain' and episode.body==action and episode.continuation or target.binding.class[key]
            if action[key]~=expected then return false end
        end
        return true
    end
    if action.Type=='ISScything' then
        local target=episode.target
        if episode.mode~='scythe' or action.character~=episode.actor or action.sq~=target.square
            or action.radius~=target.radius or not same(action.item,target.tool)
            or not isClient() and action.item~=target.tool.item or getmetatable(action)~=ISScything
            or action.onStartFunc or action.onCompleteFunc or action.onCancelFunc then return false end
        for _,key in ipairs(target.binding.methods) do
            if action[key]~=ISScything[key] then return false end
        end
        return target.binding.current()
    end
    if action.Type=='ISRemoveBush' or action.Type=='ISChopTreeAction' then
        local target,binding=episode.target,episode.target.binding
        if not binding or cutBindings[action.Type]~=binding or action.character~=episode.actor
            or getmetatable(action)~=binding.class or not binding.current()
            or action.onStartFunc or action.onCompleteFunc or action.onCancelFunc then return false end
        if action.Type=='ISChopTreeAction' then
            if action.tree~=target.object then return false end
        elseif action.square~=target.square or action.wallVine~=target.wallVine then return false end
        for _,key in ipairs(binding.methods) do
            if action[key]~=binding.class[key] then return false end
        end
        return true
    end
    if episode.mode=='inventoryRepair' and episode.target.binding.floorTarget(action) then
        return action.character==episode.actor and Toolkit.ActionQueuePolicy.matchesCleanupPickupBinding(action)
    end
    local binding=action.Type=='ISWearClothing' and Toolkit.ActionQueueClothing.matchesWearBinding or Toolkit.ActionQueuePolicy.matchesNative
    return action.character==episode.actor and binding(action,action.Type=='ISWearClothing' and wearValidation(action) or nil)
        and not action.onStartFunc and not action.onCompleteFunc and not action.onCancelFunc
end
-- The generic pending-equip projection intentionally excludes drainables.
-- The exact stock scrap torch has no activation, clothing, attachment or heavy
-- hand effects; only its native body owns fuel use. Read previous ordinary
-- grips through the existing helper without widening generic edit permission.
local function ordinaryTorch(episode,item)
    return item:getFullType()=='Base.BlowTorch' and getClassSimpleName(item)=='DrainableComboItem'
        and item:getContainer()==episode.root and item:getAttachedSlot()==-1
        and item:isRequiresEquippedBothHands()==false and item:isForceDropHeavyItem()==false
        and item:canBeActivated()==false and item:getWorldItem()==nil and item:getIsCraftingConsumed()==false
        and item:hasTag(ItemTag.REPLACE_PRIMARY)==false and item:hasTag(ItemTag.WEARABLE)==false
        and episode.actor:isEquippedClothing(item)==false
end
-- The second menu callback also requests a pickup and grip. Check those
-- native requests at their real queue positions, after the first has paid.
local function sharedPreparation(episode, action)
    local prior=episode.predecessor
    if not prior or not native(action,episode) or not same(action.item,episode.target.weapon) then return end
    local actor,root=episode.actor,episode.root
    local transfer=action.Type=='ISInventoryTransferAction'
    if transfer then
        local loan=prior.firearmLoan
        if not loan or action.srcContainer~=loan.source or action.destContainer~=root then return end
    elseif action.Type~='ISEquipWeaponAction' then return end
    local gate=Toolkit.ActionQueueOperations.command(actor,function()
        local gun=rootItem(episode,episode.target.weapon)
        if live(episode) and native(action,episode) and gun
            and (transfer or actor:getPrimaryHandItem()==gun and actor:getSecondaryHandItem()~=gun) then return end
        action.ignoreAction=false
        ISTimedActionQueue.add(action)
    end,{})
    episode.seen[gate]=true
    Toolkit.ActionQueueOperations.adopt(gate,action.toolkitQueueOperation)
    ISTimedActionQueue.add(gate)
    action.ignoreAction=true
    return true
end
-- Each selected slot has its own native action and (on Host) terminal receipt.
-- Its gear is owned by the batch and settles only after every slot is resolved.
local function addAttachmentSlot(owner,action)
    local ops=Toolkit.ActionQueueOperations
    local actor,token=owner.actor,action.toolkitQueueOperation
    local leg={actor=actor,root=owner.root,mode=owner.mode,clientTool=owner.clientTool,target=owner.target,
        source=owner.source,queue=owner.queue,body=action,token=token,attachmentOwner=owner}
    local gate
    gate=ops.command(actor,function()
        if owner.queue.current~=gate or owner.queue.queue[1]~=gate or action.action or leg.submitted
            or gate.toolkitQueueOperation~=token or action.toolkitQueueOperation~=token
            or not owned(owner) or not native(action,leg) then return end
        if not owner.target.binding.admit(action,owner.target) then leg.skipped=true;return end
        leg.submitted=true
        action.ignoreAction=false
        ISTimedActionQueue.add(action)
    end,{}, {fields={toolkitWorldOperation='removeWeaponUpgrade',weapon=action.weapon,partType=action.partType}})
    local settled=command(leg,function()
        if not leg.settled and (leg.skipped or leg.paid) then
            leg.settled=true
            owner.attachmentRemaining=owner.attachmentRemaining-1
        end
    end)
    owner.attachmentRemaining=owner.attachmentRemaining+1
    owner.body,owner.bodyGate=action,settled
    action[bodyMarker]=leg
    ops.adopt(gate,token)
    ops.adopt(settled,token)
    ISTimedActionQueue.add(gate)
    ISTimedActionQueue.add(settled)
    action.ignoreAction=true
end
local function observeWornRemoval(episode, action)
    local settlement, clothing = Toolkit.ActionQueueSettlement, Toolkit.ActionQueueClothing
    local actor, saved = episode.actor, ref(action.item)
    local slot = episode.target.binding.removalSlot(action, episode.target)
    if not slot or not saved then return end
    episode.current = action
    if not Toolkit.Settings.actionQueue() and not settlement.beginIndependentRestoration(episode, action) then return end
    local function guard(value)
        return value == action and not value.fromHotbar and live(episode) and native(value, episode) and same(value.item, saved)
    end
    local handle = settlement.observePreparation(action, {
        guard = guard,
        capture = function()
            local at, item = clothing.ordinaryClothing(action, true)
            if at ~= slot or actor:getPrimaryHandItem() == item or actor:getSecondaryHandItem() == item then return end
            local safe, wornItem = clothing.clothingWornState(action, slot)
            if safe and wornItem == item and item == rootItem(episode, saved) then return {} end
        end,
        observed = function()
            local item = rootItem(episode, saved)
            return item ~= nil and not actor:getWornItems():contains(item) and actor:getWornItem(slot) == nil
        end,
    })
    if handle then
        episode.equipment[#episode.equipment+1] = {action=action, item=saved, kind=action.Type, wornSlot=slot, handle=handle}
        episode.handles[#episode.handles+1] = handle
    end
end

local function observe(action)
    local episode=active
    if not episode or episode.finalizing or episode.invalid or episode.seen[action] then return end
    episode.seen[action]=true
    if not live(episode) or action.character~=episode.actor then episode.invalid=true;return end
    local actor,settlement,policy=episode.actor,Toolkit.ActionQueueSettlement,Toolkit.ActionQueuePolicy
    local kind=action.Type
    local fuelBody=kind=='ISAddGasolineToVehicle' or kind=='ISTakeGasolineFromVehicle'
    local cleanBody=kind=='ISCleanBlood' or kind=='ISCleanGraffiti'
    local groundBody=kind=='ISShovelGround'
    local tool=episode.clientTool
    local toolBody=tool and kind==(tool.body or episode.target.binding.body)
    if tool and tool.paid and not toolBody then
        local disposition=episode.target.binding.preparation(action,episode.target)
        if disposition=='native-return' and (episode.mode=='petrol' or episode.mode=='deviceFuel') and episode.body
            and not episode.trailingReturn and action.toolkitQueueOperation==episode.body.toolkitQueueOperation then
            local loan=episode.loans[1]
            if episode.deviceFuelBatch and loan and same(action.item,loan.item) and action.destContainer==loan.source then
                -- A full can can outgrow its original bag. The earned loan uses
                -- Settlement's capacity-checked return so a refusal keeps the tail.
                action.ignoreAction=true
            else episode.trailingReturn=action end
            return
        end
        if disposition=='ignore' then
            if episode.reuses and (kind=='ISWalkToTimedAction' or kind=='ISPathFindAction' or kind=='ISQueueActionsAction') then
                episode.target.path=action
            end
            if episode.mode=='animalCare' and kind=='ISWalkToTimedActionF'
                and (episode.target.effect=='feed' or episode.target.effect=='shear') then
                episode.careWalk,episode.careToken=action,action.toolkitQueueOperation
            end
            if episode.mode=='vehiclePart' and kind=='ISCloseVehicleDoor' and episode.body then episode.trailingClose=action end
            return
        end
        if disposition=='worn-removal' and tool.wornRemoval and native(action,episode) then
            observeWornRemoval(episode,action)
            return
        end
        if disposition~='gear' then episode.invalid=true;return end
        if episode.predecessor and sharedPreparation(episode,action) then return end
        -- Heater requests wear twice before either request has executed. Keep
        -- the original exact native preparation once rather than clearing its
        -- repair behind an already-satisfied second wear.
        if kind=='ISInventoryTransferAction' then
            for _,loan in ipairs(episode.loans) do
                if same(action.item,loan.item) and action.srcContainer==loan.source
                    and action.destContainer==episode.root and policy.isOrdinaryTransfer(action) then
                    action.ignoreAction=true;return
                end
            end
        elseif kind=='ISWearClothing' then
            for _,member in ipairs(episode.equipment) do
                if member.kind==kind and same(action.item,member.item) then action.ignoreAction=true;return end
            end
        end
    end
    -- The VRO producer may enqueue its hood close immediately after the body.
    if episode.mode=='engineRebuild' and episode.body and kind=='ISCloseVehicleDoor'
        and action.vehicle==episode.body.vehicle then episode.trailingClose=action;return end
    local worldBody=toolBody or groundBody or kind=='ISClearAshes' or cleanBody or fuelBody or kind=='ISMoveablesAction' or kind=='ISRemoveBush' or kind=='ISChopTreeAction' or kind=='ISScything'
    if not worldBody and kind~='ISInventoryTransferAction' and kind~='ISEquipWeaponAction' and kind~='ISWearClothing' then return end
    if episode.mode=='engineRebuild' and not toolBody then
        local item=action.item
        if kind~='ISInventoryTransferAction' or #episode.loans~=0 or episode.body or not item
            or (item:getFullType()~='Base.Wrench' and item:getFullType()~='Base.Ratchet') then episode.invalid=true;return end
    end
    if tool and tool.equip and not tool.paid then
        if toolBody then
            -- A pocket or nearby-world selection has no carried-bag debt.
            if #episode.loans~=1 or #episode.equipment~=1 then episode.invalid=true;return end
        elseif kind=='ISEquipWeaponAction' then
            local loan=episode.loans[1]
            if not loan or not same(action.item,loan.item) or not action.primary or action.twoHands
                or action.fromHotbar or action.alwaysTurnOn then episode.invalid=true;return end
        elseif kind~='ISInventoryTransferAction' or #episode.loans~=0 or not action.item
            or not action.item:hasTag(ItemTag.SCREWDRIVER)
            or episode.mode=='musicDisassembly' and action.item:isBroken() then episode.invalid=true;return end
    end
    if cleanBody and cleaning(episode) and not episode.cleaner and cleanerReady(episode.mode,action.cleaner) then
        episode.cleaner=ref(action.cleaner)
    end
    if not native(action,episode) then episode.invalid=true;return end
    if tool and tool.paid and not Toolkit.Settings.actionQueue() then
        local parent, token = episode.queue.current, action.toolkitQueueOperation
        local continuation = Toolkit.ActionQueueNativeContinuation
        if parent and episode.queue.queue[1] == parent and parent._isAddingActions
            and type(token) == 'table' and token.toolkitCancelled and parent.toolkitQueueOperation == token
            and continuation and continuation.matches(parent) then
            -- Native get-up keeps its editor-era token for child ordering.
            -- An independently owned restoration can begin after editor retirement.
            episode.restorationToken = episode.restorationToken or {}
            action.toolkitQueueOperation = episode.restorationToken
        end
    end
    if cleaning(episode) and not worldBody then
        local item=action.item
        if not item or kind=='ISWearClothing' then episode.invalid=true;return end
        local tool=item:hasTag(ItemTag.CLEAN_STAINS) and not item:isBroken()
        if tool then
            if episode.cleanTool and not same(item,episode.cleanTool) then episode.invalid=true;return end
            episode.cleanTool=ref(item)
            if kind=='ISEquipWeaponAction' then episode.cleanTwo=action.twoHands==true end
        elseif cleanerReady(episode.mode,item) then
            if episode.cleaner and not same(item,episode.cleaner) then episode.invalid=true;return end
            episode.cleaner=ref(item)
        else episode.invalid=true;return end
        if kind=='ISEquipWeaponAction' and ((action.primary==true)~=tool or action.fromHotbar or action.alwaysTurnOn
            or action.twoHands==true and (not tool or not instanceof(item,'HandWeapon') or not item:isTwoHandWeapon())) then
            episode.invalid=true;return
        end
        -- equipWeapon repeats transferIfNeeded before the first queued pickup
        -- has run. Keep the original native transfer once per selected item.
        if kind=='ISInventoryTransferAction' then
            for _,loan in ipairs(episode.loans) do
                if same(item,loan.item) and loan.source==action.srcContainer and action.destContainer==episode.root
                    and loan.action.toolkitQueueOperation==action.toolkitQueueOperation
                    and episode.queue:indexOf(loan.action)>0 and policy.isOrdinaryTransfer(action) then
                    action.ignoreAction=true;return
                end
            end
        end
    end
    if episode.mode=='ground' and not worldBody then
        local item=action.item
        local tool=usableGroundTool(item)
        if not item or kind=='ISWearClothing' or not tool and not same(item,episode.groundBag)
            or tool and episode.groundTool and not same(item,episode.groundTool)
            or kind=='ISEquipWeaponAction' and (not tool or not action.primary or not action.twoHands
                or action.fromHotbar or action.alwaysTurnOn) then episode.invalid=true;return end
        if tool then episode.groundTool=ref(item) end
    end
    if episode.mode=='ashes' and not worldBody then
        local item=action.item
        if not item or not item:hasTag(ItemTag.CLEAR_ASHES) or item:isBroken() or kind=='ISWearClothing'
            or episode.ashTool and not same(item,episode.ashTool)
            or kind=='ISEquipWeaponAction' and (not action.primary or action.twoHands or action.fromHotbar or action.alwaysTurnOn) then
            episode.invalid=true;return
        end
        episode.ashTool=ref(item)
    end
    if episode.mode=='tree' and not worldBody then
        local item=action.item
        if not item or not item:hasTag(ItemTag.CHOP_TREE) or (episode.axe and episode.axe.item~=item)
            or kind=='ISWearClothing' or kind=='ISEquipWeaponAction' and (not action.primary or action.fromHotbar or action.alwaysTurnOn) then
            episode.invalid=true;return
        end
        episode.axe=ref(item)
    end
    if episode.mode=='scythe' and kind~='ISScything' and (action.item~=episode.target.tool.item
        or (kind~='ISInventoryTransferAction' and kind~='ISEquipWeaponAction')
        or kind=='ISEquipWeaponAction' and (not action.primary or action.fromHotbar or action.alwaysTurnOn)) then
        episode.invalid=true;return
    end
    if episode.mode=='refuel' and kind=='ISWearClothing' then episode.invalid=true;return end
    if episode.mode=='refuel' and (kind=='ISInventoryTransferAction' or kind=='ISEquipWeaponAction') then
        local item=action.item
        local fullType=item and item:getFullType()
        local binding=episode.target.binding
        local hose=binding.take and fullType=='Base.RubberHose' and item:hasTag(ItemTag.SIPHON_GAS)
        local primary=not binding.take or hose==true
        if hose then
            if not episode.can or (episode.hose and episode.hose~=item) then episode.invalid=true;return end
            episode.hose=item
        else
            if (fullType~='Base.PetrolCan' and fullType~='Base.JerryCan') or not item:getFluidContainer()
                or (episode.can and episode.can~=item) or (episode.target.item and episode.target.item~=item) then
                episode.invalid=true;return
            end
            episode.can=item
        end
        if kind=='ISEquipWeaponAction' and (action.primary~=primary or action.twoHands or action.fromHotbar or action.alwaysTurnOn) then
            episode.invalid=true;return
        end
        -- Both stock fuel menus request a pickup, then equipWeapon requests the
        -- same pickup again. Keep the first native action in its original place.
        local first=episode.loans[1]
        if kind=='ISInventoryTransferAction' and first and first.action~=action
            and first.action.item==item and first.source==action.srcContainer and action.destContainer==episode.root
            and first.action.toolkitQueueOperation==action.toolkitQueueOperation
            and episode.queue:indexOf(first.action)>0 and policy.isOrdinaryTransfer(action) then
            action.ignoreAction=true
            return
        end
    end
    if worldBody then
        if episode.attachmentRemaining then
            if not Toolkit.Settings.actionQueue() then
                episode.current=action
                if not settlement.beginIndependentRestoration(episode,action) then episode.invalid=true;return end
            end
            settlement.rememberPreparation(action,Toolkit.ActionQueueDefinitions.inspect)
            addAttachmentSlot(episode,action)
            return
        end
        if episode.body or (kind=='ISMoveablesAction' and (action.mode~=episode.mode or action.object~=episode.target.object
            or action.square~=episode.target.square)) then episode.invalid=true;return end
        if kind=='ISChopTreeAction' and not episode.axe then episode.axe=ref(actor:getPrimaryHandItem()) end
        episode.body=action;episode.bodyProps=action.moveProps;action[bodyMarker]=episode
        if episode.reuses then episode.token=action.toolkitQueueOperation end
        if episode.mode=='animalCare' and episode.target.carrier and not episode.careWalk then
            episode.careToken=action.toolkitQueueOperation
        end
        if episode.mode=='ground' then
            if not episode.groundTool then
                local tool=actor:getPrimaryHandItem()
                if usableGroundTool(tool) then episode.groundTool=ref(tool) end
            end
            -- Stock validity checks the sack but not the selected terrain or
            -- shovel. Admit the unchanged body only at its actual queue slot.
            local gate
            gate=Toolkit.ActionQueueOperations.command(actor,function()
                if episode.queue.current~=gate or episode.queue.queue[1]~=gate or action.action
                    or action.toolkitQueueOperation~=gate.toolkitQueueOperation then return end
                if not owned(episode) or not native(action,episode) then return end
                local tool,bag=rootItem(episode,episode.groundTool),rootItem(episode,episode.groundBag)
                if not selectedGround(episode.target) or not usableGroundTool(tool)
                    or actor:getPrimaryHandItem()~=tool or not groundBagReady(bag,action.newBag)
                    or episode.groundTwo and actor:getSecondaryHandItem()~=tool then
                    episode.skipped=true;return
                end
                episode.groundTicket=GroundSacks.watch(action)
                action.ignoreAction=false
                ISTimedActionQueue.add(action)
            end,{}, {fields={toolkitWorldOperation='shovelGround'}})
            episode.bodyGate=gate
            Toolkit.ActionQueueOperations.adopt(gate,action.toolkitQueueOperation)
            ISTimedActionQueue.add(gate)
            if action.toolkitQueueOperation then action.toolkitQueueOperation[groundOperation]=true end
            action.ignoreAction=true
        end
        if episode.mode=='ashes' then
            if not episode.ashTool then
                local item=actor:getPrimaryHandItem()
                if usableAshTool(item) then episode.ashTool=ref(item) end
            end
            -- Native validity never checks the ashes. Keep its body untouched
            -- and decide exact target identity after its native walk/preparation.
            local gate
            gate=Toolkit.ActionQueueOperations.command(actor,function()
                if episode.queue.current~=gate or episode.queue.queue[1]~=gate or action.action
                    or action.toolkitQueueOperation~=gate.toolkitQueueOperation then return end
                if not owned(episode) or not native(action,episode) then return end
                local tool=rootItem(episode,episode.ashTool)
                if not selectedAshes(episode.target) or not tool or actor:getPrimaryHandItem()~=tool
                    or not usableAshTool(tool) then
                    episode.skipped=true;return
                end
                action.ignoreAction=false
                ISTimedActionQueue.add(action)
            end,{}, {fields={toolkitWorldOperation='clearAshes'}})
            episode.bodyGate=gate
            Toolkit.ActionQueueOperations.adopt(gate,action.toolkitQueueOperation)
            ISTimedActionQueue.add(gate)
            if action.toolkitQueueOperation then action.toolkitQueueOperation[ashesOperation]=true end
            action.ignoreAction=true
        end
        if cleaning(episode) and action.toolkitQueueOperation then action.toolkitQueueOperation[cleaningOperation]=true end
        if episode.batch and #episode.batch.list>0 then
            episode.admittedCan,episode.admittedFluid=ref(action.item),action.fluidCont
            bindFuelContinuation(episode,action)
        end
        if not Toolkit.Settings.actionQueue() then
            episode.current=action
            if not settlement.beginIndependentRestoration(episode,action) then episode.invalid=true;return end
        end
        settlement.rememberPreparation(action,Toolkit.ActionQueueDefinitions.inspect)
        return
    end
    episode.current=action
    if not Toolkit.Settings.actionQueue() and not settlement.beginIndependentRestoration(episode,action) then episode.invalid=true;return end
    if kind=='ISInventoryTransferAction' then
        local item,source=action.item,action.srcContainer
        if action.destContainer~=episode.root or source==episode.root or not item or item:getContainer()~=source
            or actor:isEquipped(item) then return end
        local binding=episode.target.binding
        if episode.mode=='inventoryRepair' and binding.floorTarget(action) then
            if episode.floorLoan then episode.invalid=true;return end
            local handle=settlement.track(action,'prepare')
            local ticket=handle and binding.floorPickup(action,handle)
            if ticket then
                episode.floorLoan={item=ref(item),action=action,handle=handle,ticket=ticket}
                episode.handles[#episode.handles+1]=handle
            end
            return
        end
        if not policy.isOrdinaryTransfer(action) then return end
        local worldParent,worldSquare
        if not policy.isCarriedContainer(source,actor) then
            if not binding or not binding.worldSource then return end
            worldParent=binding.worldSource(source,actor)
            if not worldParent then return end
            worldSquare=worldParent:getSquare()
        end
        local function sameSource()
            if worldParent then return worldParent:getSquare()==worldSquare and episode.target.binding.worldSource(source,actor)==worldParent end
            return policy.isCarriedContainer(source,actor)
        end
        local saved=ref(item)
        local canReturn
        if episode.mode=='engineRebuild' or episode.clientTool and episode.clientTool.paid then
            canReturn=function() return not pendingInput(episode,saved,worldParent) end
        end
        local handle=settlement.observePickup(action,source,episode.root,function(value)
            return live(episode) and native(value,episode) and sameSource()
        end,canReturn)
        if handle then
            if episode.mode=='weaponUpgrade' or episode.clientTool and episode.clientTool.workTool then action[memberMarker]=episode end
            episode.loans[#episode.loans+1]={handle=handle,item=saved,source=source,action=action,worldParent=worldParent,worldSquare=worldSquare}
            episode.handles[#episode.handles+1]=handle
        end
        return
    end
    local saved=ref(action.item)
    local workTool=episode.clientTool and episode.clientTool.workTool
    local member={action=action,item=saved,primary=action.primary==true,kind=kind,
        twoHands=(cleaning(episode) or episode.mode=='scythe' or episode.mode=='tree' or episode.mode=='ground' or episode.mode=='farming' or episode.mode=='vehiclePart' or workTool==true) and action.twoHands==true}
    if episode.mode=='ground' and kind=='ISEquipWeaponAction' then episode.groundTwo=member.twoHands end
    action[memberMarker]=episode
    local function guard(value)
        return value==action and live(episode) and native(value,episode) and same(value.item,saved)
            and (kind~='ISEquipWeaponAction' or value.primary==member.primary and (value.twoHands==true)==member.twoHands and not value.fromHotbar)
    end
    settlement.rememberPreparation(action,Toolkit.ActionQueueDefinitions.inspect)
    member.handle=settlement.observePreparation(action,{
        guard=guard,
        capture=function()
            local item=rootItem(episode,saved)
            if not item then return end
            if kind=='ISWearClothing' then
                if item:getFullType()~='Base.WeldingMask' and not (episode.clientTool and episode.clientTool.paid and item:IsClothing())
                    or actor:isEquipped(item) then return end
                member.before=worn(actor);return {worn=member.before}
            end
            if episode.clientTool and episode.clientTool.equip then
                -- These menus put away their borrowed tool without restoring a displaced grip.
                if actor:isEquipped(item) then return end
                member.revision=revision(actor,member.primary,false)
                if member.revision~=nil then return {item=saved} end
                return
            end
            local before
            if workTool or episode.mode=='farming' or episode.mode=='weaponUpgrade' or episode.mode=='firearm' or episode.mode=='tire' or episode.mode=='vehiclePart' then
                before=Toolkit.ActionQueueEquip.restorationHands(actor)
                    or Toolkit.ActionQueueRestoration.passiveHands(actor,episode.root)
            elseif ordinaryTorch(episode,item) then before=Toolkit.ActionQueueEquip.restorationHands(actor)
            elseif cleaning(episode) then before=Toolkit.ActionQueueEquip.restorationHands(actor,item,member.twoHands,nil,nil,rootItem(episode,episode.cleanTool))
            elseif episode.mode=='ground' then before=Toolkit.ActionQueueEquip.restorationHands(actor,item,member.twoHands,nil,nil,nil,episode.groundBag.item)
            elseif episode.mode=='scythe' then before=Toolkit.ActionQueueEquip.restorationHands(actor,item,member.twoHands,nil,true)
            else before=Toolkit.ActionQueueEquip.restorationHands(actor,item,false) end
            if not before then return end
            local previous,opposite=before.secondary,before.primary
            if member.primary then previous,opposite=before.primary,before.secondary end
            if (cleaning(episode) or episode.mode=='refuel') and previous and previous.item==item
                and (not member.twoHands or opposite and opposite.item==item) then return end
            if member.twoHands or (cleaning(episode) or episode.mode=='refuel' or episode.mode=='scythe' or episode.mode=='tree' or episode.mode=='ashes' or episode.mode=='ground' or episode.mode=='farming') and opposite and opposite.item==item
                or (workTool or episode.mode=='weaponUpgrade' or episode.mode=='firearm' or episode.mode=='tire' or episode.mode=='vehiclePart') and member.primary then
                member.beforeOther=ref(opposite and opposite.item)
                member.otherRevision=revision(actor,not member.primary,false)
            end
            local binding=episode.target.binding
            if binding and binding.captureWorn and actor:isEquippedClothing(item) then
                member.wornSlot=binding.captureWorn(action,episode.target,item)
                if not member.wornSlot then return end
            end
            member.before=ref(previous and previous.item)
            member.shared=before.primary and before.secondary and before.primary.item==before.secondary.item or false
            member.revision=revision(actor,member.primary,member.shared)
            if member.revision==nil then return end
            return {hands=before}
        end,
        observed=function()
            local item=rootItem(episode,saved)
            if not item or not live(episode) then return false end
            if kind=='ISWearClothing' then
                if not actor:getWornItems():contains(item) then return false end
                member.after=worn(actor);return true
            end
            if hand(actor,member.primary)~=item or member.twoHands and hand(actor,not member.primary)~=item
                or member.wornSlot and actor:getWornItem(member.wornSlot)~=nil then return false end
            member.afterOther=ref(hand(actor,not member.primary));member.prepared=true;return true
        end,
    })
    if member.handle then episode.equipment[#episode.equipment+1]=member;episode.handles[#episode.handles+1]=member.handle end
    if episode.clientTool and episode.clientTool.paid and kind=='ISWearClothing'
        and actor:getWornItems():contains(action.item) and action.item:getContainer()==episode.root then
        -- EHR's final unconditional wear also runs for an already-worn mask.
        -- Native complete() rejects that no-op. Decide at the actual slot so
        -- earlier queued clothing intent still gets its ordinary preparation.
        local check=Toolkit.ActionQueueOperations.command(actor,function()
            action.ignoreAction=false
            local canonical=rootItem(episode,saved)
            if not canonical or not actor:getWornItems():contains(canonical)
                or not native(action,episode) then ISTimedActionQueue.add(action) end
        end,{})
        Toolkit.ActionQueueOperations.adopt(check,action.toolkitQueueOperation)
        episode.seen[check]=true
        ISTimedActionQueue.add(check)
        action.ignoreAction=true
    end
    local function alreadyEquipped(item)
        return hand(actor,member.primary)==item and (hand(actor,not member.primary)==item)==member.twoHands
    end
    if (workTool or cleaning(episode) or episode.mode=='refuel' or episode.mode=='scythe' or episode.mode=='weaponUpgrade' or episode.mode=='vehiclePart') and kind=='ISEquipWeaponAction'
        and alreadyEquipped(action.item) and action.item:getContainer()==episode.root then
        -- Stock complete returns false for an already-satisfied equip. Check at
        -- the actual queue position: another action may change hands en route.
        local check=Toolkit.ActionQueueOperations.command(actor,function()
            action.ignoreAction=false
            local canonical=rootItem(episode,saved)
            if not canonical or not alreadyEquipped(canonical)
                or not native(action,episode) then ISTimedActionQueue.add(action) end
        end,{})
        Toolkit.ActionQueueOperations.adopt(check,action.toolkitQueueOperation)
        ISTimedActionQueue.add(check)
        action.ignoreAction=true
    end
end
-- B42.23 appends native releases after our cleanup. A second release can
-- clear a can we just restored to its original hand. Only absorb the exact
-- release of a grip already covered by a live, queued restoration.
local function redundantFuelRelease(action)
    local body=Toolkit.ActionQueueLifecycle.current(action.character)
    local episode=body and body[bodyMarker]
    if not episode or episode.body~=body or episode.invalid or episode.stopped
        or action.reason or action.maxTimeInit~=50 then return false end
    local primary=false
    if episode.mode=='refuel' and episode.target.binding.take then
        primary=action.item==episode.hose
        if primary then
            if not body.unequipPrimary then return false end
        elseif not body.unequipSecondary or action.item~=body.item then return false end
    elseif episode.mode=='deviceFuel' and body.Type=='ISTakeFuel' then
        if not body.unequip or action.item~=body.petrolCan or not episode.paidSnapshot then return false end
    else return false end
    if not live(episode) or not native(body,episode,true) or not native(action,episode) then return false end
    local owner=primary and episode.restorationOwner or episode
    if not owner.cleanup or owner.queue:indexOf(owner.cleanup)<2 or owner.invalid or owner.stopped
        or hand(owner.actor,primary)~=action.item then return false end
    for _,member in ipairs(owner.equipment) do
        if member.prepared and member.primary==primary and rootItem(owner,member.item)==action.item
            and Toolkit.ActionQueueSettlement.earned(member.handle) then return true end
    end
    return false
end
function Scrap.observeNative(action)
    if not active and action.Type=='ISUnequipAction' then
        local ok,redundant=pcall(redundantFuelRelease,action)
        if ok and redundant then action.ignoreAction=true;return end
    end
    if wearScope then pcall(qualifyWear,action) end
    if not active then return end
    local ok=pcall(observe,action)
    if not ok and active then active.invalid=true end
end
local function laterChoice(episode,member,skip)
    local found,release=false,nil
    for _,action in ipairs(episode.queue.queue) do
        if action~=skip and action~=member.action and action.toolkitQueueOperation~=episode.token and native(action,episode) then
            if member.kind=='ISEquipWeaponAction' and action.Type=='ISEquipWeaponAction' then
                -- An explicit grip still needs the borrowed tool at root even
                -- if a second pending selection will replace it afterwards.
                if same(action.item,member.item) then return action.item,not found and action or release end
                if action.twoHands or (action.primary==true)==member.primary or member.shared then found=action.item end
            end
            if member.kind=='ISEquipWeaponAction' and action.Type=='ISUnequipAction'
                and same(action.item,member.item) then
                found,release=true,release or action
            end
            if member.kind=='ISWearClothing' and (action.Type=='ISWearClothing' or action.Type=='ISUnequipAction') then
                local item=action.item
                if item and (same(item,member.item) or item:IsClothing()
                    and (member.before[item:getBodyLocation()] or member.after[item:getBodyLocation()])) then found=true end
            end
        end
    end
    return found,release
end
-- A two-hand equip may displace two unrelated items. A single-hand equip
-- can also move its incoming item from the other hand. Restore that grip only
-- after the first cleanup has actually freed it.
local function previousOtherHand(episode,member)
    if not member.beforeOther or member.shared or member.otherRevision==nil then return end
    local primary=not member.primary
    local choice={kind='ISEquipWeaponAction',primary=primary,item=member.item,action=member.action}
    if hand(episode.actor,primary) or revision(episode.actor,primary,false)~=member.otherRevision
        or laterChoice(episode,choice) then return end
    return rootItem(episode,member.beforeOther)
end
local function successful(episode)
    if episode.stopped or episode.invalid or cleaning(episode) and episode.cleanerFunded~=true
        or episode.mode=='ground' and episode.groundFunded~=true then return false end
    if episode.clientTool and episode.clientTool.paid then return episode.completed==true and episode.paid==true end
    if not isClient() or episode.clientTool then return episode.completed==true end
    if episode.mode=='tree' and not usedSelectedAxe(episode,episode.body) then return false end
    local ack=Toolkit.ActionQueueAcknowledgements
    return ack~=nil and episode.receipt~=nil and ack.observe(episode.body,episode.receipt)=='completed'
end
local function cleanupAllowed(episode)
    return successful(episode) or (episode.mode=='ashes' or episode.mode=='ground') and episode.skipped==true
        and not episode.stopped and not episode.invalid
end
local function ownedChild(episode,parent,action,guard,capture,observed,delay)
    local settlement,ops=Toolkit.ActionQueueSettlement,Toolkit.ActionQueueOperations
    if action.Type=='ISWearClothing' then action[memberMarker]=episode end
    ops.adopt(action,parent.toolkitQueueOperation)
    if not settlement.inheritCleanup(action,parent) then return end
    local saved=ref(action.item)
    local primary,twoHands,fromHotbar=action.primary,action.twoHands,action.fromHotbar
    local function bound(value)
        return value==action and live(episode) and native(value,episode) and same(value.item,saved)
            and value.primary==primary and value.twoHands==twoHands and value.fromHotbar==fromHotbar
    end
    local effect=settlement.observeCleanupEffect(action,{guard=bound,sourceGuard=bound,admit=guard,capture=capture,observed=observed})
    if effect and not delay then ISTimedActionQueue.add(action) end
    return effect
end
local function equipmentReturn(episode,member,parent,action,guard,capture,observed)
    local settlement,ops=Toolkit.ActionQueueSettlement,Toolkit.ActionQueueOperations
    local effect=ownedChild(episode,parent,action,guard,capture,observed,true)
    if not effect then return end
    local loan
    for _,candidate in ipairs(episode.loans) do
        if candidate.item.id==member.item.id and not candidate.returnPlanned then loan=candidate;break end
    end
    if not loan then ISTimedActionQueue.add(action);return effect end
    local continuation
    continuation=command(episode,function()
        if live(episode) and cleanupAllowed(episode) and settlement.earned(effect) then loan.returnReady=true end
    end)
    ops.adopt(continuation,parent.toolkitQueueOperation)
    if not settlement.inheritCleanup(continuation,parent)
        or not settlement.requireBorrowedReturnSuccess(loan.handle,{effect},continuation) then return end
    loan.returnPlanned=true
    ISTimedActionQueue.add(action)
    ISTimedActionQueue.add(continuation)
    return effect
end
-- A tool borrowed into both hands can be selected explicitly for just one.
-- Free the temporary grip before that native equip and restore only the slot
-- left available by the player's new choice.
local function keepWorkTool(episode,member,parent,requested,item)
    local actor=episode.actor
    local function pending()
        local _,nextEquip=laterChoice(episode,member)
        return nextEquip==requested and rootItem(episode,member.item)==item
    end
    local function borrowedGrip()
        return pending() and same(hand(actor,true),member.item) and same(hand(actor,false),member.item)
    end
    if not borrowedGrip() then return end
    local release=ISUnequipAction:new(actor,item,50)
    local effect=ownedChild(episode,parent,release,borrowedGrip,function() return {item=item} end,
        function() return not same(hand(actor,true),member.item) and not same(hand(actor,false),member.item) end)
    if not effect then return end
    for _,loan in ipairs(episode.loans) do if same(item,loan.item) then loan.keepFor=member;break end end
    if requested.twoHands or member.shared then return end
    local primary=not requested.primary
    local saved,stamp=member.beforeOther,member.otherRevision
    if primary==member.primary then saved,stamp=member.before,member.revision end
    if stamp==nil or not saved or same(item,saved) then return end
    local other={kind=member.kind,primary=primary,item=saved,action=member.action}
    local function available()
        return pending() and Toolkit.ActionQueueSettlement.earned(effect) and not hand(actor,primary)
            and revision(actor,primary,false)==stamp and not laterChoice(episode,other,requested)
            and rootItem(episode,saved)
    end
    local resume
    resume=command(episode,function()
        local prior=available()
        if not prior then return end
        local equip=ISEquipWeaponAction:new(actor,prior,50,primary,false)
        ownedChild(episode,resume,equip,function() return available()==prior end,function() return {item=prior} end,
            function() return same(hand(actor,primary),saved) end)
    end)
    Toolkit.ActionQueueOperations.adopt(resume,parent.toolkitQueueOperation)
    if Toolkit.ActionQueueSettlement.inheritCleanup(resume,parent) then ISTimedActionQueue.add(resume) end
end
local wornItemChoices={ISEquipWeaponAction=true,ISUnequipAction=true,ISWearClothing=true,
    ISInventoryTransferAction=true,ISDropWorldItemAction=true,ISAttachItemHotbar=true}

local function wornReturnConflict(episode,member)
    local slot=member.wornSlot
    local group=episode.actor:getBodyLocationGroup()
    for _,pending in ipairs(episode.queue.queue) do
        if pending.toolkitQueueOperation~=episode.token then
            local item=pending.item
            if item and instanceof(item,'InventoryItem') then
                if wornItemChoices[pending.Type] and same(item,member.item) then return true end
                if pending.Type=='ISWearClothing' then
                    local location=item:canBeEquipped()
                    if (not location or location=='') and item:IsClothing() then location=item:getBodyLocation() end
                    if not location or location=='' or location==slot or not group:getLocation(location)
                        or group:isExclusive(slot,location)~=false then return true end
                end
            end
        end
    end
    return false
end

local function restoreWorn(episode,member,parent,prerequisite)
    local settlement,ops=Toolkit.ActionQueueSettlement,Toolkit.ActionQueueOperations
    local actor,slot=episode.actor,member.wornSlot
    local item=rootItem(episode,member.item)
    if not item then return end
    local returnSlot
    returnSlot=command(episode,function()
        local wear=ISWearClothing:new(actor,item)
        local function available()
            if not live(episode) or not settlement.earned(prerequisite) or rootItem(episode,member.item)~=item
                or wornReturnConflict(episode,member) then return false end
            if episode.clientTool and episode.clientTool.wornRemoval then
                local clothing=Toolkit.ActionQueueClothing
                local safe=clothing.ordinaryClothing(wear,true)==slot and clothing.clothingWornState(wear,slot)
                return safe and actor:getWornItem(slot)==nil
            end
            return episode.target.binding.mayRestoreWorn(wear,episode.target,item,slot)
        end
        if available() then
            ownedChild(episode,returnSlot,wear,available,function() return {} end,
                function() return actor:getWornItem(slot)==item end)
        end
    end)
    ops.adopt(returnSlot,parent.toolkitQueueOperation)
    if settlement.inheritCleanup(returnSlot,parent) then ISTimedActionQueue.add(returnSlot) end
end

local function restoreMember(episode,member,parent)
    local actor,settlement=episode.actor,Toolkit.ActionQueueSettlement
    if not live(episode) or not settlement.earned(member.handle) then return end
    local item=rootItem(episode,member.item)
    if not item then
        -- A consumed input can clear a temporary grip. Require the proven
        -- equip and the exact paid native outcome before occupying that slot.
        if not episode.paid or not member.prepared
            or member.shared or member.twoHands or not member.before
            or actor:getInventory():getItemWithIDRecursiv(member.item.id) then return end
        local spent=episode.paidSnapshot.spent
        -- Native inventory replacement can rewrite the Lua item references
        -- inside queued actions, including their restoration metadata.
        if episode.mode~='farming' and (not spent or member.item.id~=spent.id or member.item.kind~=spent.kind
            or not isClient() and not same(member.item.item,spent)) then return end
        local current=hand(actor,member.primary)
        local replacement=episode.paidSnapshot.replacement
        if current and (current~=replacement or current:getContainer()~=episode.root
            or episode.root:getItemById(current:getID())~=current) then return end
        local previous=rootItem(episode,member.before)
        if not previous then return end
        local equip=ISEquipWeaponAction:new(actor,previous,50,member.primary,false)
        local function guard()
            return live(episode) and episode.paid and hand(actor,member.primary)==current
                and (not current or current:getContainer()==episode.root and episode.root:getItemById(current:getID())==current)
                and rootItem(episode,member.before)==previous and not laterChoice(episode,member)
                and revision(actor,member.primary,false)==member.revision
        end
        if guard() then
            ownedChild(episode,parent,equip,guard,function() return {} end,
                function() return hand(actor,member.primary)==previous end)
        end
        return
    end
    if member.kind=='ISUnequipAction' and episode.clientTool and episode.clientTool.wornRemoval then
        restoreWorn(episode,member,parent,member.handle)
        return
    end
    if member.kind=='ISWearClothing' then
        if not member.after or laterChoice(episode,member) or not sameWorn(actor,member.after) then return end
        local action=ISUnequipAction:new(actor,item,50)
        local function guard(value) return value==action and live(episode) and native(value,episode)
            and value.item==rootItem(episode,member.item) and sameWorn(actor,member.after) and not laterChoice(episode,member) end
        local effect=equipmentReturn(episode,member,parent,action,guard,function() return worn(actor) end,
            function() return not actor:getWornItems():contains(item) end)
        if not effect then return end
        local continuation
        continuation=command(episode,function()
            if not live(episode) or not settlement.earned(effect) or laterChoice(episode,member) then return end
            for slot,saved in pairs(member.before) do
                if not same(member.after[slot] and member.after[slot].item,saved) then
                    local previous=rootItem(episode,saved)
                    if previous and not actor:getWornItem(slot) then
                        local wear=ISWearClothing:new(actor,previous,50)
                        local function canWear(value) return value==wear and live(episode) and native(value,episode)
                            and value.item==rootItem(episode,saved) and not actor:getWornItem(slot) and not laterChoice(episode,member) end
                        ownedChild(episode,continuation,wear,canWear,function() return worn(actor) end,
                            function() return same(actor:getWornItem(slot),saved) end)
                    end
                end
            end
        end)
        Toolkit.ActionQueueOperations.adopt(continuation,parent.toolkitQueueOperation)
        if settlement.inheritCleanup(continuation,parent) then ISTimedActionQueue.add(continuation) end
        return
    end
    local workTool=episode.clientTool and episode.clientTool.workTool
    local paidHostGrip=isClient() and (workTool or episode.mode=='firearm' or episode.mode=='tire' or episode.mode=='vehiclePart') and episode.paid
    local current=hand(actor,member.primary)
    -- Native magazine and chamber packets can replace the equipped proxy or
    -- clear the temporary grip. Only an earned equip and a paid rack allow an
    -- empty slot to re-enter restoration; explicit later choices still win.
    local cleared=paidHostGrip and current==nil and episode.nativeChild~=nil and not member.shared
    local function gripMatches(canonical)
        local held=hand(actor,member.primary)
        return canonical and (held==canonical or paidHostGrip and same(held,member.item) or cleared and not held)
    end
    if not member.prepared or not gripMatches(item) then return end
    local releaseOnly=episode.clientTool and episode.clientTool.equip
    if releaseOnly and episode.clientTool.paid then
        local borrowed=false
        for _,loan in ipairs(episode.loans) do if same(item,loan.item) then borrowed=true;break end end
        if not borrowed then return end
    end
    local choice,requested=laterChoice(episode,member)
    -- Move To queues its own native unequip while the tool is held. An
    -- earlier automatic release would make that row invalid in SP.
    if requested and requested.Type=='ISUnequipAction' then return end
    if same(choice,member.item) then
        if workTool and member.twoHands and requested then
            keepWorkTool(episode,member,parent,requested,item)
            return
        end
        -- Keep the item in pockets for the player's next equip. When its
        -- requested grip is already exactly satisfied, B42 complete returns
        -- false and the queue drops its tail. Release only our temporary grip
        -- so that exact pending native equip can complete normally.
        if (workTool or releaseOnly or episode.mode=='firearm' or episode.mode=='tire' or episode.mode=='vehiclePart') and requested and (requested.primary==true)==member.primary and not requested.twoHands
            and not same(hand(actor,not member.primary),member.item) then
            local function requestedGrip()
                local _,pending=laterChoice(episode,member)
                return pending==requested and (requested.primary==true)==member.primary and not requested.twoHands
                    and hand(actor,member.primary)==rootItem(episode,member.item) and not same(hand(actor,not member.primary),member.item)
            end
            local release=ISUnequipAction:new(actor,item,50)
            if ownedChild(episode,parent,release,requestedGrip,function() return {item=item} end,
                function() return not actor:isEquipped(item) end) then
                for _,loan in ipairs(episode.loans) do if same(item,loan.item) then loan.keepFor=member;break end end
            end
        end
        return
    end
    if releaseOnly and not choice and revision(actor,member.primary,false)~=member.revision then return end
    local restorePrevious=not releaseOnly and not choice and revision(actor,member.primary,member.shared)==member.revision
    local previous=restorePrevious and rootItem(episode,member.before)
    if member.before and restorePrevious and not previous or cleared and not previous then return end
    local other=hand(actor,not member.primary)
    if member.shared and (not restorePrevious or not same(other,member.afterOther)) then return end
    local action=previous and ISEquipWeaponAction:new(actor,previous,50,member.primary,member.shared)
        or ISUnequipAction:new(actor,item,50)
    local function guard(value)
        if value~=action or not live(episode) or not native(value,episode) or not gripMatches(rootItem(episode,member.item)) then return false end
        if previous then return rootItem(episode,member.before)==previous and value.item==previous
            and revision(actor,member.primary,member.shared)==member.revision and not laterChoice(episode,member)
            and (not member.shared or same(hand(actor,not member.primary),member.afterOther)) end
        if value.item~=rootItem(episode,member.item) or actor:getWornItems():contains(value.item)
            or not member.twoHands and same(hand(actor,not member.primary),member.item) then return false end
        local pending,request=laterChoice(episode,member)
        return not (request and request.Type=='ISUnequipAction')
            and not same(pending,member.item) and (not releaseOnly or pending~=false
            or revision(actor,member.primary,false)==member.revision)
    end
    local function captureGrip()
        local before=ref(hand(actor,member.primary))
        if paidHostGrip then return {previous=before} end
        return before
    end
    local effect=equipmentReturn(episode,member,parent,action,guard,captureGrip,
        function() return same(hand(actor,member.primary),previous and member.before or false)
            and (not member.shared or same(hand(actor,not member.primary),member.before)) end)
    if member.beforeOther and not member.shared and effect and (member.twoHands or restorePrevious) then
        local otherPrimary=not member.primary
        local nextGrip
        nextGrip=command(episode,function()
            local previousOther=previousOtherHand(episode,member)
            if not previousOther then return end
            local function stillAvailable()
                local canonical=rootItem(episode,member.item)
                return live(episode) and settlement.earned(effect) and (canonical==item or paidHostGrip and canonical)
                    and previousOtherHand(episode,member)==previousOther
                    and (member.twoHands or same(hand(actor,member.primary),member.before))
            end
            if not stillAvailable() then return end
            local equip=ISEquipWeaponAction:new(actor,previousOther,50,otherPrimary,false)
            ownedChild(episode,nextGrip,equip,stillAvailable,function() return {previous=ref(hand(actor,otherPrimary))} end,
                function() return hand(actor,otherPrimary)==previousOther end)
        end)
        Toolkit.ActionQueueOperations.adopt(nextGrip,parent.toolkitQueueOperation)
        if settlement.inheritCleanup(nextGrip,parent) then ISTimedActionQueue.add(nextGrip) end
    end
    if effect and member.wornSlot then restoreWorn(episode,member,parent,effect) end
    return effect
end
-- A menu can reuse an already held input without another pickup or equip.
-- Only the original observed body can name an input outside the usual item
-- field. This dependency can withhold a return, never authorize an edit.
local function selectedInput(use,pending,loan)
    local binding,selected=use.target.binding,use.target.input
    if not binding or not binding.inputField or pending.Type~=binding.body or not selected
        or loan and (selected.id~=loan.id or selected.kind~=loan.kind) then return end
    local item=rawget(pending,binding.inputField)
    if item and (item==selected.item or isClient()) and instanceof(item,'InventoryItem') and same(item,selected) then
        return selected
    end
end
local function worldInput(episode,pending,saved,worldParent)
    if Preparation.referencesItem(pending.item,saved) then return true end
    local use=type(pending)=='table' and rawget(pending,bodyMarker)
    if use and use.body==pending and use.queue==episode.queue and use.actor==episode.actor
        and pending.character==episode.actor and not use.invalid and not use.stopped and selectedInput(use,pending,saved) then return true end
    return episode.keepItem and episode.keepItem(pending,episode.target,saved,worldParent)
end

pendingInput=function(episode,saved,worldParent)
    return Preparation.pendingInput(episode,worldInput,saved,worldParent)
end

-- The stock world menus block animal movement before queuing the approach.
-- Empty native forceCancel cannot release that effect. Neither the approach
-- nor the body proves exclusive ownership of the animal's movement flag.
inspectCare=function(action)
    local use=rawget(action,bodyMarker)
    local walk,token=use.careWalk,use.careToken
    if not token or token.toolkitCancelled or use.invalid or use.stopped
        or action.toolkitQueueOperation~=token
        or action.character~=use.actor or action.animal~=use.target.object
        or action.onFailFunc or action.additionalTest or action.retriggerLastAction then return end
    local input=selectedInput(use,action)
    if not input or not live(use) or not native(action,use) then return end
    local facts={knownInputs=false,unknownOutputs=true,cancelWaiting=false,cancelOperation=false,
        items={[input.id]=true},itemTypes={[input.kind]=true},targets={[action.animal]=true},
        positions={[use.actor]=true},hands=use.actor,equipment=use.actor}
    local carrier=use.target.carrier
    if carrier then
        if walk or action.food~=input.item or not use.target.binding.carriedCurrent(use.target) then return end
        facts.items[carrier.id],facts.itemTypes[carrier.kind]=true,true
        facts.carriedFeed=true
    else
        if not walk or walk.toolkitQueueOperation~=token or walk.character~=use.actor
            or walk.Type~='ISWalkToTimedActionF' then return end
        facts.animalMovement=true
    end
    return facts
end

local function canReturnLoan(episode,loan)
    -- The stock petrol producer already owns the starter's return.
    if episode.mode=='petrol' and loan.item.id~=episode.target.can.id then return false end
    -- The pump's recorded stock row returns the can as soon as the grip is free.
    if episode.mode=='deviceFuel' and episode.trailingReturn then return false end
    if loan.worldParent and (loan.worldParent:getSquare()~=loan.worldSquare
        or episode.target.binding.worldSource(loan.source,episode.actor)~=loan.worldParent) then return false end
    if (episode.mode=='engineRebuild' or episode.clientTool and episode.clientTool.paid)
        and pendingInput(episode,loan.item,loan.worldParent) then return false end
    if loan.keepFor and same(laterChoice(episode,loan.keepFor),loan.item) then return false end
    local item=rootItem(episode,loan.item)
    -- A same-ID Host hand proxy still owns the item even if isEquipped
    -- compared against the canonical root member cannot see that grip.
    if (episode.clientTool and episode.clientTool.workTool or episode.mode=='firearm' or episode.mode=='vehiclePart') and isClient()
        and (same(hand(episode.actor,true),loan.item) or same(hand(episode.actor,false),loan.item)) then return false end
    local checkRoom=episode.deviceFuelBatch or loan.worldParent and episode.clientTool and episode.clientTool.checkStorageRoom
    if item and checkRoom and not loan.source:hasRoomFor(episode.actor,item) then return false end
    return item==nil or not episode.actor:isEquipped(item)
end
local function groundOutputGrips(episode)
    if episode.mode~='ground' or not episode.groundTicket then return end
    local output=GroundSacks.output(episode.groundTicket)
    if not output then return end
    local original=episode.groundBag
    for _,member in ipairs(episode.equipment) do
        if member.before and same(member.before.item,original) then member.before=ref(output) end
        if member.beforeOther and same(member.beforeOther.item,original) then member.beforeOther=ref(output) end
    end
end
-- The first paid operation still owns the return. A subsequent body with
-- no pickup or equip can delay it, never earn it. The producer must prove
-- the specific input and approach again when the queue advances.
local sharedReturn={}
local function holdTool(episode,parent,resume,previous)
    local queue=episode.queue
    local path,body=queue.queue[2],queue.queue[3]
    if not path or not parent._isAddingActions or parent._numAddedActions~=0
        or #episode.equipment~=1 or #episode.loans~=1 then return end
    if rawget(path,bodyMarker) then body,path=path,nil end
    local use=body and rawget(body,bodyMarker)
    if not use or use==previous or use.reuses~=episode.reuses or use.mode~=episode.mode
        or use.body~=body or use.queue~=queue or use.actor~=episode.actor or use.target.path~=path
        or #use.handles~=0 or use.trailingClose then return end
    -- A second dose has its own debit and Host receipt. If the waiting
    -- use disappeared before it ran, the original loan is still due.
    local payment=episode
    if use.target.binding.consumable then
        local prior=previous and successful(previous) and previous or episode
        use.target.previousPayment=prior.paidSnapshot
        payment=use
    end
    local cleanup
    cleanup=command(payment,function()
        -- A stalled allocated row can advance without entering perform.
        if payment==use and (use.body.action or use.paidSnapshot or use.receipt or use.performEntered)
            and not successful(use) then return end
        resume(episode,cleanup,use)
    end)
    Toolkit.ActionQueueOperations.adopt(cleanup,parent.toolkitQueueOperation)
    if not Toolkit.ActionQueueSettlement.inheritCleanup(cleanup,parent) then return end
    cleanup[sharedReturn]={parent=parent,cleanup=cleanup,episode=episode,use=use,generation=queue.toolkitOperationGeneration}
    ISTimedActionQueue.add(cleanup)
    return queue.queue[2]==cleanup
end

function Scrap.reusesTool(queue,parent,cleanup,first,second)
    local link=rawget(cleanup,sharedReturn)
    if not link or link.parent~=parent or link.cleanup~=cleanup then return end
    local episode,use=link.episode,link.use
    local path,body=use.target.path,use.body
    if path and (path~=first or body~=second) or not path and body~=first then return end
    local owner,token=episode.token,use.token
    if not owner or not token or token==owner or queue~=episode.queue
        or use.invalid or use.stopped or not successful(episode) or not live(episode) or not live(use) then return end
    local grip,loan=episode.equipment[1],episode.loans[1]
    local settlement=Toolkit.ActionQueueSettlement
    if grip.kind~='ISEquipWeaponAction' or grip.twoHands or not settlement.earned(grip.handle)
        or not settlement.earned(loan.handle) or body.Type~=use.target.binding.body or not native(body,use) then return end
    -- A manual choice queued after this use still runs in its original
    -- place. Let restoreMember honor it when the tool is finally released.
    local stamp=revision(episode.actor,grip.primary,grip.shared)
    if stamp==nil or stamp~=grip.revision and not laterChoice(episode,grip) then return end
    local item=rootItem(episode,grip.item)
    return item and Preparation.matches(item,loan.item) and use.reuses(body,use.target,path,item,grip.primary)
        and hand(episode.actor,grip.primary)==item and item:getContainer()==episode.root
        and ISTimedActionQueue.queues[episode.actor]==queue and episode.actor:getInventory()==episode.root
        and queue.toolkitOperationGeneration==link.generation and not token.toolkitCancelled and not owner.toolkitCancelled
        and parent.toolkitQueueOperation==owner and cleanup.toolkitQueueOperation==owner
        and (not path or path.toolkitQueueOperation==token and not path.action and not path.started)
        and body.toolkitQueueOperation==token and not body.action and not body.started
        and not cleanup.action and not cleanup.started and Toolkit.ActionQueueOperations.isCommand(cleanup)
        and body
end
local function restore(episode,parent,previous)
    if not live(episode) or not cleanupAllowed(episode) then return end
    if episode.reuses and holdTool(episode,parent,restore,previous) then return end
    groundOutputGrips(episode)
    local settlement,ops=Toolkit.ActionQueueSettlement,Toolkit.ActionQueueOperations
    -- Reverse only equipment effects which were actually observed and earned.
    -- Each expansion runs after the previous native cleanup finished.
    local cursor=#episode.equipment
    local function step(owner)
        if cursor<1 then
            if live(episode) then
                local floorLoan=episode.floorLoan
                if floorLoan and settlement.earned(floorLoan.handle) and canReturnLoan(episode,floorLoan) then
                    local placement=episode.target.binding.floorReturn(episode.actor,floorLoan.ticket,floorLoan.action)
                    if placement then
                        ops.adopt(placement,owner.toolkitQueueOperation)
                        ISTimedActionQueue.add(placement)
                    end
                end
                local ready={}
                for _,loan in ipairs(episode.loans) do
                    if loan.returnReady and canReturnLoan(episode,loan) then ready[#ready+1]=loan.handle end
                end
                if #ready>1 then settlement.enqueueEarnedBorrowedReturns(ready)
                elseif #ready==1 then settlement.enqueueBorrowedReturn(ready[1]) end
                for _,loan in ipairs(episode.loans) do
                    if episode.mode=='ground' and episode.groundTicket and same(loan.item.item,episode.groundBag)
                        and GroundSacks.output(episode.groundTicket) then
                        settlement.enqueueGroundSackReturn(loan.handle,episode.groundTicket)
                    elseif not loan.returnPlanned and canReturnLoan(episode,loan) then settlement.enqueueBorrowedReturn(loan.handle) end
                end
            end
            return
        end
        local member=episode.equipment[cursor];cursor=cursor-1
        restoreMember(episode,member,owner)
        local nextAction
        nextAction=command(episode,function() step(nextAction) end)
        ops.adopt(nextAction,owner.toolkitQueueOperation)
        if settlement.inheritCleanup(nextAction,owner) then ISTimedActionQueue.add(nextAction) end
    end
    step(parent)
end
-- Keep the old cleanup until its actual expansion. A removed successor or
-- an unrelated row between the bodies leaves the original return in place.
local function handOff(episode,parent)
    local use=episode.successor
    if not use or not successful(episode) or not live(use) or use.invalid or use.stopped
        or not use.cleanup or use.body.toolkitQueueOperation~=episode.token
        or not native(use.body,use) then return false end
    local grip,loan=episode.firearmGrip,episode.firearmLoan
    local settlement=Toolkit.ActionQueueSettlement
    if not grip or episode.equipment[1]~=grip or not settlement.earned(grip.handle)
        or loan and not settlement.earned(loan.handle) then return false end
    local list=episode.queue.queue
    if list[1]~=parent or episode.queue.current~=parent then return false end
    for index=2,#list do
        local row=list[index]
        if row.toolkitQueueOperation~=episode.token or not use.seen[row] then return false end
        if row==use.body then
            if list[index+1]~=use.cleanup then return false end
            -- Pass the actual gun and grip. Extra inputs still settle at
            -- the operation that took them, with the native amounts left.
            table.insert(use.equipment,1,grip)
            if loan then table.insert(use.loans,1,loan) end
            for _,input in ipairs(episode.loans) do
                if input~=loan and canReturnLoan(episode,input) then settlement.enqueueBorrowedReturn(input.handle) end
            end
            return true
        end
    end
    return false
end
local function finish(episode)
    local prior=episode.predecessor
    if episode.invalid or not episode.body or (#episode.handles==0 and not prior and not episode.deviceFuelBatch)
        or not live(episode) then return end
    local queue,body=episode.queue,episode.body
    episode.token=body.toolkitQueueOperation
    local last = #queue.queue
    local head = queue.queue[1]
    if head and head._isAddingActions and type(head._numAddedActions)=="number" then last = 1 + head._numAddedActions end
    if episode.previous then
        if queue.current~=episode.previous or queue.queue[1]~=episode.previous or queue:indexOf(body)<2 then return end
    elseif queue.queue[last]~=(episode.trailingClose or episode.trailingReturn or episode.bodyGate or body) then return end
    local parent
    parent=command(episode,function()
        if episode.attachmentRemaining then
            if episode.attachmentRemaining~=0 then return end
            episode.paid,episode.completed=true,true
        end
        if not (episode.successor and handOff(episode,parent)) then restore(episode,parent) end
    end)
    local ops,settlement=Toolkit.ActionQueueOperations,Toolkit.ActionQueueSettlement
    ops.adopt(parent,episode.token)
    if prior then
        episode.firearmGrip,episode.firearmLoan=prior.firearmGrip,prior.firearmLoan
        episode.handles[#episode.handles+1]=prior.firearmGrip.handle
        if prior.firearmLoan then episode.handles[#episode.handles+1]=prior.firearmLoan.handle end
    elseif episode.mode=='firearm' and #episode.equipment==1 then
        local grip=episode.equipment[1]
        if grip.primary and not grip.twoHands and same(grip.item.item,episode.target.weapon) then
            episode.firearmGrip=grip
            for _,loan in ipairs(episode.loans) do
                if same(loan.item.item,episode.target.weapon) then episode.firearmLoan=loan;break end
            end
        end
    end
    if settlement.cleanupAfter(parent,episode.handles) then
        if episode.previous then ISTimedActionQueue.addAfter(body,parent)
        elseif episode.mode=='deviceFuel' and episode.trailingReturn then
            local _,added=ISTimedActionQueue.addAfter(body,parent)
            if added and head and head._isAddingActions then head._numAddedActions=head._numAddedActions+1 end
        else ops.runWith(episode.token,ISTimedActionQueue.add,parent) end
        if (episode.mode=='deviceFuel' or episode.mode=='refuel') and queue:indexOf(parent)>0 then episode.cleanup=parent end
        if episode.mode=='firearm' and queue:indexOf(parent)>0 then
            episode.cleanup=parent
            if episode.firearmGrip then parent[firearmCleanup]=episode end
            if prior then prior.successor=episode end
        end
        if (episode.mode=='tree' or episode.mode=='bush') and episode.token then episode.token[plantOperation]=true end
        if cleaning(episode) and episode.token then episode.token[cleaningOperation]=true end
        if episode.mode=='ground' and episode.token then episode.token[groundOperation]=true end
    end
end
local function runEpisode(episode,callback,...)
    -- The first queue-off dispatch retires old editor tokens. Do this before a
    -- native approach joins the queue with the new preparation's shared token.
    if not Toolkit.Settings.actionQueue() then Toolkit.ActionQueue.updateOperationState(episode.queue) end
    active=episode
    local results=pack(pcall(callback,...))
    if results[1] then episode.finalizing=true;pcall(finish,episode) end
    active=nil
    if not results[1] then error(results[2],0) end
    return unpack(results,2,results.n)
end
-- A reviewed integration owns its producer binding and exact paid-result
-- predicate. This only borrows preparation already queued by that producer;
-- it grants no generic editing or cancellation rights to the custom body.
function Scrap.vroRepair(callback,actor,target,binding,...)
    if active or not binding or binding.callback~=callback then return callback(...) end
    local source=Proof.closure(binding.matchesBody,vroSource) and vroSource
        or Proof.closure(binding.matchesBody,'ActionQueuePaidVehicleTools.lua') and 'ActionQueuePaidVehicleTools.lua'
    if not source then return callback(...) end
    for _,key in ipairs({'current','preparation','observeStarted','paid'}) do
        if not Proof.closure(binding[key],source) then return callback(...) end
    end
    if binding.worldSource and not Proof.closure(binding.worldSource,source) then return callback(...) end
    local nativeFile=binding.mode=='heaterRepair' and 'EHR_ISVehicleMechanics_AddContextMenu.lua'
        or binding.mode=='vehicleSalvage' and 'VRO Vehicle Salvage.lua' or 'zzz_VRO_Fixing.lua'
    if not Proof.closure(callback,nativeFile) or not binding.current() then return callback(...) end
    target.binding=binding
    local mode=binding.mode or 'vroRepair'
    if not clientTools[mode] or not clientTools[mode].paid then return callback(...) end
    local ok,episode=pcall(prepare,actor,target,callback,mode)
    if not ok or not episode then return callback(...) end
    return Toolkit.ActionQueueOperations.run(runEpisode,episode,callback,...)
end
-- Reviewed native producers share the same equipment/loan pipeline while
-- retaining their own selected-input and paid-result source proofs.
local function boundToolEpisode(mode, source, callback, actor, target, binding)
    if active or binding.callback~=callback or not binding.current() then return end
    for _,key in ipairs({'current','matchesBody','preparation','observeStarted','paid'}) do
        if not Proof.closure(binding[key],source) then return end
    end
    if binding.normalStop and not Proof.closure(binding.normalStop,source) then return end
    if binding.reuses and not Proof.closure(binding.reuses,source) then return end
    target.binding=binding
    local ok,episode=pcall(prepare,actor,target,callback,mode)
    if ok and episode then episode.reuses=binding.reuses;return episode end
end

local function runBoundTool(mode, source, callback, actor, target, binding, ...)
    local episode=boundToolEpisode(mode,source,callback,actor,target,binding)
    if not episode then return callback(...) end
    return Toolkit.ActionQueueOperations.run(runEpisode,episode,callback,...)
end

function Scrap.animal(callback, actor, target, binding, ...)
    return runBoundTool('animal','ActionQueueAnimalRestoration.lua',callback,actor,target,binding,...)
end

function Scrap.animalCare(callback, actor, target, binding, ...)
    local source='ActionQueueAnimalCareRestoration.lua'
    if binding.body=='ISAddFluidFromItemAction' and binding.effect=='trough' then source='ActionQueueTroughRestoration.lua'
    elseif binding.body=='ISLureAnimal' and binding.effect=='lure' then source='ActionQueueLureRestoration.lua'
    elseif binding.body=='ISKillAnimal' and binding.effect=='kill' then source='ActionQueueKillRestoration.lua'
    elseif binding.body=='ISHutchCleanFloor' and binding.effect=='hutch' then source='ActionQueueHutchRestoration.lua' end
    return runBoundTool('animalCare',source,callback,actor,target,binding,...)
end

function Scrap.groundAction(callback, actor, target, binding, ...)
    return runBoundTool('groundAction','ActionQueueGroundActions.lua',callback,actor,target,binding,...)
end

function Scrap.construction(callback, actor, target, binding, ...)
    return runBoundTool('construction','ActionQueueConstruction.lua',callback,actor,target,binding,...)
end

function Scrap.inventoryRepair(callback,actor,target,binding,...)
    local source=inventoryRepairSource
    for _, key in ipairs({'worldSource','floorTarget','floorPickup','floorReturn'}) do
        if not Proof.closure(binding[key],source) then return callback(...) end
    end
    return runBoundTool('inventoryRepair',source,callback,actor,target,binding,...)
end

function Scrap.farming(callback, actor, target, binding, ...)
    return runBoundTool('farming','ActionQueueFarmingRestoration.lua',callback,actor,target,binding,...)
end

-- Tire pressure remains owned by the stock body; only its observed native
-- result releases the shared equipment/borrowed-item restoration.
function Scrap.tire(callback, actor, target, binding, ...)
    return runBoundTool('tire','ActionQueueTireRestoration.lua',callback,actor,target,binding,...)
end

-- The menu selects the first matching item even when native equip emits
-- no row. Only the synchronous, source-checked vehicle callback can see it.
function Scrap.observeVehicleItems(items,player)
    local episode=active
    if not episode or episode.mode~='vehiclePart' or episode.invalid or episode.finalizing
        or episode.actor:getPlayerNum()~=player then return end
    local target=episode.target
    if target.path and not episode.body then target.binding.selection(target,items) end
end
function Scrap.vehiclePart(callback,actor,target,binding,...)
    if not Proof.closure(binding.selection,'ActionQueueVehicleParts.lua')
        or not Proof.closure(binding.observeCompleted,'ActionQueueVehicleParts.lua')
        or not Proof.closure(binding.worldSource,'ActionQueueVehicleParts.lua') then return callback(...) end
    return runBoundTool('vehiclePart','ActionQueueVehicleParts.lua',callback,actor,target,binding,...)
end

function Scrap.petrol(callback,actor,target,binding,...)
    local source='ActionQueueFire.lua'
    for _,key in ipairs({'observeCompleting','observeCompleted','worldSource','resultVisible'}) do
        if not Proof.closure(binding[key],source) then return callback(...) end
    end
    return runBoundTool('petrol',source,callback,actor,target,binding,...)
end

function Scrap.lamp(callback,actor,target,binding,...)
    local source='ActionQueueLampRestoration.lua'
    for _,key in ipairs({'observeCompleting','observeCompleted'}) do
        if not Proof.closure(binding[key],source) then return callback(...) end
    end
    return runBoundTool('lamp',source,callback,actor,target,binding,...)
end

function Scrap.corpseBurn(callback,actor,target,binding,...)
    local source='ActionQueueCorpseRestoration.lua'
    for _,key in ipairs({'observeCompleting','observeCompleted'}) do
        if not Proof.closure(binding[key],source) then return callback(...) end
    end
    return runBoundTool('corpseBurn',source,callback,actor,target,binding,...)
end

function Scrap.wreck(callback,actor,target,binding,...)
    local source='ActionQueueWreckRestoration.lua'
    for _,key in ipairs({'observeCompleting','observeCompleted','resultVisible'}) do
        if not Proof.closure(binding[key],source) then return callback(...) end
    end
    return runBoundTool('wreck',source,callback,actor,target,binding,...)
end

function Scrap.grooming(callback,actor,target,binding,...)
    local source='ActionQueueGroomingRestoration.lua'
    for _,key in ipairs({'observeCompleting','observeCompleted','removalSlot'}) do
        if not Proof.closure(binding[key],source) then return callback(...) end
    end
    return runBoundTool('grooming',source,callback,actor,target,binding,...)
end

function Scrap.extinguisher(callback,actor,target,binding,...)
    local source='ActionQueueExtinguisherRestoration.lua'
    for _,key in ipairs({'observeCompleting','observeCompleted','resultVisible','captureWorn','mayRestoreWorn'}) do
        if not Proof.closure(binding[key],source) then return callback(...) end
    end
    return runBoundTool('extinguisher',source,callback,actor,target,binding,...)
end

local function deviceFuelSource(binding)
    local source=binding.body=='ISTakeFuel' and 'ActionQueuePumpRestoration.lua'
        or binding.body=='ISAddFuel' and 'ActionQueueGenerators.lua'
    if not source or binding.worldSource and not Proof.closure(binding.worldSource,source)
        or binding.resultVisible and not Proof.closure(binding.resultVisible,source) then return end
    return source
end

function Scrap.deviceFuel(callback,actor,target,binding,...)
    local source=deviceFuelSource(binding)
    if not source then return callback(...) end
    return runBoundTool('deviceFuel',source,callback,actor,target,binding,...)
end

-- Keep the menu's exact selection. The stock singleton creates each body
-- after the preceding can's native payment and borrowed equipment have settled.
function Scrap.deviceFuelBatch(callback,actor,object,binding,worldobjects,items,item,player)
    local source=deviceFuelSource(binding)
    local eligible=binding.batchEligible
    local ops,policy=Toolkit.ActionQueueOperations,Toolkit.ActionQueuePolicy
    if not source or not Proof.closure(eligible,source) or not binding.current()
        or not ops.commandConstructionTrusted() then return callback(worldobjects,object,items,item,player) end
    local selected,ids={},{}
    local root,square=actor:getInventory(),object:getSquare()
    for _,can in ipairs(items) do
        local container=can:getContainer()
        local saved=ref(can)
        if not container or not policy.isCarriedContainer(container,actor) or ids[saved.id] then
            return callback(worldobjects,object,items,item,player)
        end
        ids[saved.id]=true
        selected[#selected+1]={can=saved,source=container}
    end
    local queue=ISTimedActionQueue.getTimedActionQueue(actor)
    if not Toolkit.Settings.actionQueue() then Toolkit.ActionQueue.updateOperationState(queue) end
    local batch,index,previous={},0,nil
    local advance
    local function stage()
        local action
        action=ops.command(actor,function()
            if queue.current~=action or queue.queue[1]~=action or not ops.isCommand(action)
                or action.toolkitQueueOperation.toolkitCancelled or actor:isDead() or actor:isAsleep()
                or getSpecificPlayer(player)~=actor or actor:getInventory()~=root or not enabled(actor)
                or not binding.current() or object:getObjectIndex()<0 or object:getSquare()~=square
                or previous and (not live(previous) or not successful(previous)) then return end
            advance()
        end,{}, {fields={toolkitWorldTarget=object,toolkitWorldOperation='device',
            toolkitActionLabel=getText(binding.body=='ISTakeFuel' and 'ContextMenu_FillAll' or 'ContextMenu_AddAll')}})
        ISTimedActionQueue.add(action)
    end
    advance=function()
        while index<#selected do
            index=index+1
            local saved=selected[index]
            local can=saved.source:getItemById(saved.can.id)
            if same(can,saved.can) and (isClient() or can==saved.can.item) and can:getContainer()==saved.source
                and policy.isCarriedContainer(saved.source,actor) and eligible(actor,object,can) then
                local target={actor=actor,object=object,square=square,root=root,can=can,id=saved.can.id,
                    kind=saved.can.kind,source=saved.source,fluid=can:getFluidContainer()}
                local episode=boundToolEpisode('deviceFuel',source,callback,actor,target,binding)
                if not episode then return end
                episode.deviceFuelBatch,episode.restorationOwner=true,batch
                runEpisode(episode,callback,worldobjects,object,nil,can,player)
                if episode.cleanup and index<#selected then
                    previous=episode
                    stage()
                end
                return
            end
        end
    end
    return ops.run(stage)
end

function Scrap.weaponUpgrade(callback, actor, target, binding, ...)
    return runBoundTool('weaponUpgrade','ActionQueueWeaponUpgrades.lua',callback,actor,target,binding,...)
end

function Scrap.weaponUpgradeBatch(callback,actor,target,binding,producer)
    if active or binding.callback~=callback or not binding.current()
        or not Proof.closure(producer,'ActionQueueWeaponUpgrades.lua') then return false end
    for _,key in ipairs({'current','matchesBody','preparation','observeStarted','paid','admit'}) do
        if not Proof.closure(binding[key],'ActionQueueWeaponUpgrades.lua') then return false end
    end
    target.binding=binding
    local ok,episode=pcall(prepare,actor,target,callback,'weaponUpgrade')
    if not ok or not episode then return false end
    episode.attachmentRemaining=0
    return true,Toolkit.ActionQueueOperations.run(runEpisode,episode,producer)
end

-- Only a menu selection looks for a live owner. Stop sharing at an independent
-- row and let the next producer plan its own native pickup after that row.
local function pendingFirearm(actor,target)
    local queue=ISTimedActionQueue.queues[actor]
    local list=queue and queue.queue
    if not list or not queue.current or queue.current._isAddingActions then return end
    for index=#list,1,-1 do
        local cleanup=list[index]
        local prior=cleanup[firearmCleanup]
        if prior and prior.cleanup==cleanup and prior.actor==actor and prior.queue==queue
            and (not cleanup.action or queue.current==cleanup) and not prior.stopped and not prior.invalid and not prior.successor
            and prior.token and not prior.token.toolkitCancelled and cleanup.toolkitQueueOperation==prior.token
            and same(target.object,prior.target.weapon) and (isClient() or target.object==prior.target.object)
            and live(prior) and native(prior.body,prior) then
            local preceding=list[index-1]
            local attached=preceding==prior.body or (preceding and preceding==prior.nativeChild
                and prior.target.binding.acceptsChild(prior.target,preceding))
                or index==1 and queue.current==cleanup and prior.completed
            local source=target.object:getContainer()
            return prior,index==#list and attached and (source==prior.root or prior.firearmLoan and source==prior.firearmLoan.source)
        end
    end
end
function Scrap.firearm(callback, actor, target, binding, ...)
    if active or binding.callback~=callback or not binding.current() then return callback(...) end
    for _,key in ipairs({'current','matchesBody','preparation','observeStarted','paid','acceptsChild','resume'}) do
        if not Proof.closure(binding[key],'ActionQueueFirearmRestoration.lua') then return callback(...) end
    end
    target.binding=binding
    local prior,adjacent=pendingFirearm(actor,target)
    if prior and not adjacent then
        local ops=Toolkit.ActionQueueOperations
        local fields={toolkitWorldOperation='firearm',toolkitFirearmBody=target.body,gun=target.object,
            magazine=target.magazine and target.magazine.item}
        ISTimedActionQueue.add(ops.command(actor,function()
            if getSpecificPlayer(actor:getPlayerNum())==actor and actor:getInventory()==target.inventory then
                binding.resume(target)
            end
        end,{}, {fields=fields}))
        return
    end
    if target.object==actor:getPrimaryHandItem() and not prior then return callback(...) end
    local ok,episode=pcall(prepare,actor,target,callback,'firearm')
    if not ok or not episode then return callback(...) end
    if prior then
        episode.predecessor=prior
        episode.restorationOwner=prior.restorationOwner or prior
        return Toolkit.ActionQueueOperations.runWith(prior.token,runEpisode,episode,callback,...)
    end
    return Toolkit.ActionQueueOperations.run(runEpisode,episode,callback,...)
end

-- addAfter supplies the exact parent only after native insertion succeeds.
-- The rack already precedes cleanup by stock queue order.
function Scrap.observeNativeChild(previous, action, queue)
    local episode=previous[bodyMarker]
    if not episode or episode.mode~='firearm' or not previous.action
        or queue~=episode.queue or queue.current~=previous or queue.queue[1]~=previous
        or queue.queue[2]~=action or previous.toolkitQueueOperation~=episode.token
        or action.toolkitQueueOperation~=episode.token or action.character~=episode.actor or not live(episode) then return end
    if episode.nativeChild or not episode.target.binding.acceptsChild(episode.target,action) then
        episode.invalid=true
        return
    end
    episode.nativeChild=action
    action[childMarker]=episode
end

function Scrap.installVROHeaterRepair()
    return require('PZSurvivorToolkit/ActionQueuePaidVehicleTools').installHeater()
end
function Scrap.installVROVehicleSalvage()
    return require('PZSurvivorToolkit/ActionQueuePaidVehicleTools').installSalvage()
end
local function installClientToolMenu(owner, key, mode, binding, current)
    local callback=binding.callback
    local function selectTool(actor,target,...)
        if active or not binding.current() then return callback(actor,target,...) end
        local ok,episode=pcall(prepare,actor,{object=target,binding=binding},callback,mode)
        if not ok or not episode then return callback(actor,target,...) end
        return Toolkit.ActionQueueOperations.run(runEpisode,episode,callback,actor,target,...)
    end
    binding.current=function() return owner[key]==selectTool and current() end
    owner[key]=selectTool
    return binding
end
-- Both VRO menus pass the selected tool to the native transfer and the body.
-- Their server handlers debit separate parts, so cleanup can follow perform.
local function installVehicleTool(mode,method,file,line,menuHash,actionHash,serverFile,serverHash)
    local spec=clientTools[mode]
    local menu,class,parts=ISVehicleMechanics,_G[spec.body],ISVehiclePartMenu
    if spec.binding or not menu or not class or not parts then return end
    local mods=getActivatedMods()
    if not mods or not mods:contains('VehicleRepairOverhaul') then return end
    local callback=Proof.own(menu,method)
    local bodyFile=spec.body..'.lua'
    if not Proof.closure(callback,file) or type(firstLine)~='function' or firstLine(callback)~=line
        or not Proof.closure(parts.toPlayerInventory,'ISVehiclePartMenu.lua') or firstLine(parts.toPlayerInventory)~=106
        or not Proof.matches('media/lua/client/Vehicles/ISUI/'..file,menuHash,'VehicleRepairOverhaul',true)
        or not Proof.matches('media/lua/shared/TimedActions/'..bodyFile,actionHash,'VehicleRepairOverhaul',true)
        or not Proof.matches('media/lua/server/'..serverFile,serverHash,'VehicleRepairOverhaul',true)
        or not Proof.matches('media/lua/client/Vehicles/ISUI/ISVehiclePartMenu.lua',2036010437,nil,true) then return end
    local methods={'new','isValid','waitToStart','start','update','stop','perform'}
    for _,key in ipairs(methods) do if not Proof.closure(class[key],bodyFile) then return end end
    local watch=Proof.captureBindings({{owner=_G,keys={'ISVehicleMechanics',spec.body,'ISVehiclePartMenu'}},
        {owner=class,keys=methods},{owner=parts,keys={'toPlayerInventory'}}})
    if watch then spec.binding=installClientToolMenu(menu,method,mode,{callback=callback,class=class,methods=methods},watch) end
end
function Scrap.installVROEngineRebuild()
    installVehicleTool('engineRebuild','EER_onRebuildEngine','EER_ISVehicleMechanics_AddContextMenu.lua',150,
        2292290525,631547034,'EER_VehicleCommands.lua',485784527)
end
function Scrap.installVROLightbarRepair()
    installVehicleTool('lightbarRepair','ELR_onRepairLightbar','ELR_ISVehicleMechanics_AddContextMenu.lua',233,
        77207576,1377435348,'ELR_VehicleCommands.lua',45601078)
end
-- Both the inventory and world device menus call this shared producer.
function Scrap.installMusicDisassembly()
    local env,class,selector=NMContextMenusEnv,NMDisassembleDeviceAction,NMDeviceDisassembly
    if clientTools.musicDisassembly.binding or not env or not class or not selector then return end
    local mods=getActivatedMods()
    if not mods or not mods:contains('NewMusic') then return end
    local callback=Proof.own(env,'queueDeviceDisassembleAction')
    local methods={'new','isValid','start','update','stop','perform'}
    if not Proof.closure(callback,'NMContextMenusHelpers.lua') or firstLine(callback)~=279
        or not Proof.closure(selector.resolveScrewdriver,'NMDeviceDisassembly.lua')
        or not Proof.matches('media/lua/client/ui/shared/NMContextMenusHelpers.lua',881722739,'NewMusic',true)
        or not Proof.matches('media/lua/shared/slot/NMDeviceDisassembly.lua',2866481540,'NewMusic',true)
        or not Proof.matches('media/lua/client/timedactions/NMDisassembleDeviceAction.lua',2029698374,'NewMusic',true) then return end
    for _,key in ipairs(methods) do if not Proof.closure(class[key],'NMDisassembleDeviceAction.lua') then return end end
    local watch=Proof.captureBindings({{owner=_G,keys={'NMContextMenusEnv','NMDisassembleDeviceAction','NMDeviceDisassembly'}},
        {owner=class,keys=methods},{owner=selector,keys={'resolveScrewdriver','findScrewdriverInInventory','findNearbyWorldScrewdriver'}}})
    if not watch then return end
    clientTools.musicDisassembly.binding=installClientToolMenu(env,'queueDeviceDisassembleAction','musicDisassembly',
        {callback=callback,class=class,methods=methods},function()
            return watch() and env.NMDisassembleDeviceAction==class and env.NMDeviceDisassembly==selector
                and env.ISInventoryPaneContextMenu==ISInventoryPaneContextMenu and env.ISTimedActionQueue==ISTimedActionQueue
        end)
end
-- Stock perform selects the next usable can and inserts its children after the
-- current body. Observe only that synchronous producer. Its new cleanup sits
-- after the new body and before the previous cleanup, so grips unwind in order.
bindFuelContinuation=function(episode,body)
    local original=episode.target.binding.class.runAgain
    local function continueFuel(self,item)
        local batch,queue=episode.batch,episode.queue
        local saved=item and batch.remaining[item:getID()]
        if self~=body or active or not saved or not same(item,saved) or (not isClient() and item~=saved.item)
            or episode.invalid or episode.stopped or not live(episode)
            or queue.current~=body or queue.queue[1]~=body or not native(body,episode,true) then
            return original(self,item)
        end
        batch.remaining[saved.id]=nil
        local target={object=body.vehicle,part=body.part,square=episode.target.square,item=item,binding=episode.target.binding}
        local child={actor=episode.actor,root=episode.root,queue=queue,target=target,source=episode.source,
            mode='refuel',batch=batch,restorationOwner=episode.restorationOwner or episode,
            previous=body,can=item,hose=episode.hose,loans={},equipment={},handles={},seen={[body]=true}}
        return runEpisode(child,original,self,item)
    end
    episode.continuation=continueFuel
    body.runAgain=continueFuel
end
-- The approach dispatcher needs only the wrapper's identity. Even if the
-- equip binding changes, the wrapper still delegates to this native create.
function Scrap.nativeScytheCreate(callback)
    if scytheBinding and callback==scytheBinding.wrapper and ISScytheGrassCursor==scytheBinding.cursor
        and ISScytheGrassCursor.create==callback then
        return scytheBinding.callback
    end
end
local function installScythe()
    local cursor,body=ISScytheGrassCursor,ISScything
    if scytheBinding or not cursor or not body then return end
    local callback=cursor.create
    if not Proof.closure(callback,'ISScytheGrassCursor.lua')
        or not Proof.matches('media/lua/server/Animal/ISScytheGrassCursor.lua',317150730,nil,true)
        or not Proof.matches('media/lua/shared/TimedActions/ISScything.lua',3610638422,nil,true) then return end
    local methods={'new','isValid','update','start','stop','stopSound','perform','complete','getDuration','getGrass'}
    for _,key in ipairs(methods) do
        if not Proof.closure(body[key],'ISScything.lua') then return end
    end
    local function create(self,x,y,z,...)
        local actor,item=self.character,self.scythe
        if active or getmetatable(self)~=cursor or not actor or not enabled(actor) or not item
            or not item:hasTag(ItemTag.SCYTHE) or not scytheBinding.current()
            or type(self.radius)~='number' or self.radius%1~=0 or self.radius<1 or self.radius>3 then
            return callback(self,x,y,z,...)
        end
        local square=getSquare(x,y,z)
        local target={object=square,square=square,radius=self.radius,tool=ref(item),binding=scytheBinding}
        local ok,episode=pcall(prepare,actor,target,callback,'scythe')
        if not ok or not episode then return callback(self,x,y,z,...) end
        return Toolkit.ActionQueueOperations.run(runEpisode,episode,callback,self,x,y,z,...)
    end
    cursor.create=create
    local current=Proof.captureBindings({{owner=_G,keys={'ISScytheGrassCursor','ISScything','getSquare'}},
        {owner=cursor,keys={'create'}},{owner=body,keys=methods},
        {owner=ISInventoryPaneContextMenu,keys={'equipWeapon','transferIfNeeded'}}})
    if not current then cursor.create=callback;return end
    scytheBinding={cursor=cursor,wrapper=create,callback=callback,current=current,methods=methods}
end
-- Take inventory and target decisions at the queued position when a preceding
-- operation in this family may still change them.
local function deferSelection(episode,marker,operation,makeCheck,callback,object,variant)
    local actor=episode.actor
    for _,action in ipairs(episode.queue.queue) do
        local token=action.toolkitQueueOperation
        if token and token[marker] then
            local ready=makeCheck(episode.target)
            local deferred=Toolkit.ActionQueueOperations.command(actor,function()
                if not ready(actor) then return end
                if live(episode) then runEpisode(episode,callback,actor,object,variant)
                else callback(actor,object,variant) end
            end,{}, {fields={toolkitWorldOperation=operation}})
            ISTimedActionQueue.add(deferred)
            if deferred.toolkitQueueOperation then deferred.toolkitQueueOperation[marker]=true end
            return true
        end
    end
end
-- Bushes and trees choose an axe from the live inventory. Schedule that
-- selection after a preceding cut's tool return and retain the clicked target.
local function installCut(mode,operation,menuKey,className,checksum,methods,targetFor,deferredSelection)
    local menu,class=ISWorldObjectContextMenu,_G[className]
    if cutBindings[className] or not menu or not class then return end
    local callback,file=menu[menuKey],className..'.lua'
    if not Proof.closure(callback,'ISWorldObjectContextMenu.lua')
        or not matchesWorldMenu()
        or not Proof.matches('media/lua/shared/TimedActions/'..file,checksum,nil,true)
        or not Proof.closure(menu.equip,'ISWorldObjectContextMenu.lua') then return end
    for _,key in ipairs(methods) do if not Proof.closure(class[key],file) then return end end
    local binding={callback=callback,class=class,methods=methods}
    local function selectCut(actor,object,variant,...)
        if active or not actor or not object or not enabled(actor) or not binding.current() then
            return callback(actor,object,variant,...)
        end
        local target=targetFor(object,variant)
        if not target then return callback(actor,object,variant,...) end
        target.binding=binding
        local ok,episode=pcall(prepare,actor,target,callback,mode)
        if not ok or not episode then return callback(actor,object,variant,...) end
        if deferSelection(episode,plantOperation,operation,deferredSelection,callback,object,variant) then return end
        return Toolkit.ActionQueueOperations.run(runEpisode,episode,callback,actor,object,variant)
    end
    menu[menuKey]=selectCut
    binding.current=Proof.captureBindings({{owner=_G,keys={className,'ISWorldObjectContextMenu'}},
        {owner=menu,keys={menuKey,'equip','transferIfNeeded'}},{owner=class,keys=methods}})
    if not binding.current then menu[menuKey]=callback;return end
    cutBindings[className]=binding
end
local function installBush()
    if not ISRemoveBush or cutBindings.ISRemoveBush then return end
    -- Stock removes one attachment here and one directly above. A wall stays
    -- in place after cutting, and the engine can reuse the sprite instance.
    local class=ISRemoveBush
    local getVine,getBush=class.getWallVineObject,class.getBushObject
    local function vineAt(square)
        local wall,index=getVine(class,square)
        if wall then
            local sprite=wall:getAttachedAnimSprite():get(index)
            return wall,sprite,sprite:getParentSprite()
        end
    end
    local function sameVine(square,wall,sprite,parent)
        local current,attachment,graphic=vineAt(square)
        return current==wall and attachment==sprite and graphic==parent
    end
    local function deferredSelection(target)
        local square=target.square
        if not target.wallVine then return function() return getBush(class,square)==target.object end end
        local function above() return getCell():getGridSquare(square:getX(),square:getY(),square:getZ()+1) end
        local wall,sprite,parent=vineAt(square)
        local upper,upperSprite,upperParent=vineAt(above())
        return function()
            return sameVine(square,wall,sprite,parent) and sameVine(above(),upper,upperSprite,upperParent)
        end
    end
    local function targetFor(square,vine)
        if vine~=nil and type(vine)~='boolean' then return end
        local selector=vine and getVine or getBush
        return {object=selector(class,square),square=square,wallVine=vine}
    end
    installCut('bush','cutBush','doRemovePlant','ISRemoveBush',1290504849,
        {'new','isValid','waitToStart','update','start','stop','serverStart','animEvent','getBushObject',
            'getWallVineObject','perform','complete','useEndurance','getDuration'},targetFor,deferredSelection)
end
local function treeTarget(tree)
    return {object=tree,square=tree:getSquare()}
end
local function selectedTree(target)
    return function()
        return target.object:getObjectIndex()>=0 and target.object:getSquare()==target.square
            and target.square:getTree()==target.object
    end
end
function Scrap.installPlants()
    installScythe()
    installBush()
    installCut('tree','chopTree','doChopTree','ISChopTreeAction',861735673,
        {'new','isValid','waitToStart','update','start','stop','serverStart','animEvent','perform',
            'complete','useEndurance','getDuration'},treeTarget,selectedTree)
end
-- The native Java context menu binds onClearAshes. This scope exposes only
-- its selected physical object to the common native walk dispatcher.
function Scrap.selectedApproachObject(actor,square)
    local episode=active
    if episode and episode.mode=='ashes' and episode.actor==actor and episode.target.square==square
        and episode.target.binding==ashesBinding and live(episode) then return episode.target.object end
end
function Scrap.installAshes()
    local menu,class=ISWorldObjectContextMenu,ISClearAshes
    if ashesBinding or not menu or not class then return end
    local callback=menu.onClearAshes
    if not Proof.closure(callback,'ISWorldObjectContextMenu.lua')
        or not Proof.closure(menu.equip,'ISWorldObjectContextMenu.lua')
        or not matchesWorldMenu()
        or not Proof.matches('media/lua/shared/TimedActions/ISClearAshes.lua',2904558265,nil,true) then return end
    local methods={'new','isValid','waitToStart','update','start','stop','perform','complete','getDuration'}
    for _,name in ipairs(methods) do if not Proof.closure(class[name],'ISClearAshes.lua') then return end end
    local binding={callback=callback,class=class,methods=methods}
    local function selectAshes(worldobjects,player,ashes,...)
        local actor=getSpecificPlayer(player)
        if active or not actor or not ashes or not enabled(actor) or not binding.current() then
            return callback(worldobjects,player,ashes,...)
        end
        local target={object=ashes,square=ashes:getSquare(),binding=binding}
        if not target.square or not selectedAshes(target) then return end
        local ok,episode=pcall(prepare,actor,target,callback,'ashes')
        if not ok or not episode then return callback(worldobjects,player,ashes,...) end
        local function nativeSelection() return callback(worldobjects,player,ashes) end
        local function selected()
            return function()
                if not owned(episode) or not selectedAshes(target) then return false end
                -- Opt-out retains the accepted click's stock producer, without
                -- optional returns. Its UI tool check must still hold now.
                return enabled(actor) or usableAshTool(actor:getPrimaryHandItem())
                    or actor:getInventory():getFirstEvalRecurse(usableAshTool)~=nil
            end
        end
        if deferSelection(episode,ashesOperation,'clearAshes',selected,nativeSelection) then return end
        return Toolkit.ActionQueueOperations.run(runEpisode,episode,callback,worldobjects,player,ashes,...)
    end
    menu.onClearAshes=selectAshes
    binding.current=Proof.captureBindings({{owner=_G,keys={'ISClearAshes','ISWorldObjectContextMenu','ItemTag','getCell'}},
        {owner=menu,keys={'onClearAshes','equip','transferIfNeeded'}},{owner=class,keys=methods}})
    if not binding.current then menu.onClearAshes=callback;return end
    ashesBinding=binding
end
-- Observe only the stock selected cleaning producer. Deferred clicks retain
-- the target, then let native selection run after the preceding loan unwinds.
local function installClean(mode,key,className,checksum,sources)
    local menu,class=ISWorldObjectContextMenu,_G[className]
    if cleaningBindings[className] or not menu or not class then return end
    local callback,file=menu[key],className..'.lua'
    local canKey=mode=='cleanBlood' and 'canCleanBlood' or 'canCleanGraffiti'
    local canClean=menu[canKey]
    if not Proof.closure(callback,'ISWorldObjectContextMenu.lua') or not Proof.closure(canClean,'ISWorldObjectContextMenu.lua')
        or not sources.world
        or not Proof.matches('media/lua/shared/TimedActions/'..file,checksum,nil,true) then return end
    local methods={'new','isValid','waitToStart','update','start','stop','perform','complete','getDuration'}
    for _,name in ipairs(methods) do if not Proof.closure(class[name],file) then return end end
    local inventory=ISInventoryPaneContextMenu
    if not inventory or not Proof.closure(inventory.equipWeapon,'ISInventoryPaneContextMenu.lua')
        or not Proof.closure(inventory.transferIfNeeded,'ISInventoryPaneContextMenu.lua')
        or not sources.inventory then return end
    local fluids,globals=Fluid,ZomboidGlobals
    if not fluids or not globals then return end
    local bleach,liquid,petrol=fluids.Bleach,fluids.CleaningLiquid,fluids.Petrol
    local bloodDose,graffitiDose=globals.CleanBloodBleachAmount,globals.CleanGraffitiPetrolAmount
    if not bleach or not liquid or not petrol or type(bloodDose)~='number' or type(graffitiDose)~='number' then return end
    local binding={callback=callback,class=class,methods=methods}
    -- Match native selection order before authoring a deferred producer.
    -- In particular graffiti canClean accepts a short petrol can.
    local function selected(item)
        if mode=='cleanBlood' then
            return item and item:hasComponent(ComponentType.FluidContainer) and cleanerReady(mode,item)
        end
        local fluid=item and item:getFluidContainer()
        return fluid and fluid:contains(petrol)
    end
    local function selectedCleanerReady(actor)
        local item=actor:getSecondaryHandItem()
        if not selected(item) then item=actor:getInventory():getFirstEvalRecurse(selected) end
        return item~=nil and cleanerReady(mode,item)
    end
    local function deferredSelection(target)
        return function(actor)
            local square=target.square
            if mode=='cleanGraffiti' and square:getGraffitiObject()~=target.object then return false end
            return binding.current() and canClean(actor,square) and selectedCleanerReady(actor)
        end
    end
    local function selectClean(actor,square,...)
        if active or not actor or not square or not enabled(actor) or not binding.current() then
            return callback(actor,square,...)
        end
        local object=mode=='cleanGraffiti' and square:getGraffitiObject() or square
        local target={object=object,square=square,binding=binding}
        local ok,episode=pcall(prepare,actor,target,callback,mode)
        if not ok or not episode then return callback(actor,square,...) end
        if deferSelection(episode,cleaningOperation,mode,deferredSelection,callback,square) then return end
        return Toolkit.ActionQueueOperations.run(runEpisode,episode,callback,actor,square,...)
    end
    menu[key]=selectClean
    local watch=Proof.captureBindings({{owner=_G,keys={className,'ISWorldObjectContextMenu','ISInventoryPaneContextMenu',
            'Fluid','ZomboidGlobals','ComponentType'}},
        {owner=menu,keys={key,canKey,'transferIfNeeded'}},{owner=class,keys=methods},
        {owner=ISInventoryPaneContextMenu,keys={'equipWeapon','transferIfNeeded'}}})
    if not watch then menu[key]=callback;return end
    binding.current=function()
        return watch() and Fluid==fluids and ZomboidGlobals==globals and Fluid.Bleach==bleach
            and Fluid.CleaningLiquid==liquid and Fluid.Petrol==petrol
            and ZomboidGlobals.CleanBloodBleachAmount==bloodDose and ZomboidGlobals.CleanGraffitiPetrolAmount==graffitiDose
    end
    cleaningBindings[className]=binding
end
function Scrap.installCleaning()
    if cleaningBindings.ISCleanBlood and cleaningBindings.ISCleanGraffiti then return end
    -- Qualify the shared producers once per installation attempt, outside UI
    -- redraws and native action execution.
    local sources={world=matchesWorldMenu(),
        inventory=matchesInventoryMenu(inventoryMenuChecksums.cleanUI)
            or matchesInventoryMenu(inventoryMenuChecksums.vanilla)}
    installClean('cleanBlood','doCleanBlood','ISCleanBlood',3583094537,sources)
    installClean('cleanGraffiti','doCleanGraffiti','ISCleanGraffiti',200950493,sources)
end
-- Keep the selected physical terrain across queued clicks. Native selection
-- chooses the most-filled compatible sack only after earlier loans unwind.
function Scrap.nativeGroundCreate(callback)
    if groundBinding and callback==groundBinding.wrapper and ISShovelGroundCursor==groundBinding.cursor
        and ISShovelGroundCursor.create==callback then return groundBinding.callback end
end
function Scrap.installGround()
    local cursor,class=ISShovelGroundCursor,ISShovelGround
    if groundBinding or not cursor or not class then return end
    local callback=cursor.create
    if not Proof.matches('media/lua/server/BuildingObjects/ISShovelGroundCursor.lua',3688313730,nil,true)
        or not Proof.matches('media/lua/shared/BuildingObjects/TimedActions/ISShovelGround.lua',3322193552,nil,true)
        or not matchesWorldMenu()
        or not Proof.closure(ISWorldObjectContextMenu.equip,'ISWorldObjectContextMenu.lua') then return end
    local methods={'new','isValid','waitToStart','update','start','stop','perform','complete','getDuration','shovelGround'}
    local cursorMethods={'create','getDirtGravelSand','getEmptyItem','GetDirtGravelSand','GetEmptyItem','GetEmptyItemCounts'}
    for _,name in ipairs(methods) do if not Proof.closure(class[name],'ISShovelGround.lua') then return end end
    for _,name in ipairs(cursorMethods) do if not Proof.closure(cursor[name],'ISShovelGroundCursor.lua') then return end end
    local binding={callback=callback,class=class,cursor=cursor,methods=methods}
    local function selectGround(self,x,y,z,north,sprite)
        local actor=self.character
        if active or getmetatable(self)~=cursor or not actor or not enabled(actor) or not binding.current()
            or not groundBags[self.groundType] then return callback(self,x,y,z,north,sprite) end
        local square=getWorld():getCell():getGridSquare(x,y,z)
        if not square then return end
        local kind,object=cursor.GetDirtGravelSand(square)
        if kind~=self.groundType or not object then return end
        local target={object=object,square=square,groundType=kind,binding=binding}
        local ok,episode=pcall(prepare,actor,target,callback,'ground')
        if not ok or not episode then return callback(self,x,y,z,north,sprite) end
        local function ready()
            return function()
                return owned(episode) and binding.current() and selectedGround(target)
                    and (usableGroundTool(actor:getPrimaryHandItem())
                        or actor:getInventory():getFirstEvalRecurse(usableGroundTool)~=nil)
            end
        end
        local function produce()
            if not ready()() then return end
            local fullType,item=cursor.GetEmptyItem(actor,kind)
            if fullType~=groundBags[kind] or not groundBagReady(item,fullType) then return end
            episode.groundBag=ref(item)
            -- Use an owned snapshot so later cursor movement cannot redirect
            -- native material or sack selection to another terrain family.
            local saved={character=actor,groundType=kind,player=actor:getPlayerNum()}
            setmetatable(saved,cursor)
            return callback(saved,x,y,z,north,sprite)
        end
        if deferSelection(episode,groundOperation,'shovelGround',ready,produce) then return end
        return Toolkit.ActionQueueOperations.run(runEpisode,episode,produce)
    end
    cursor.create=selectGround
    binding.wrapper=selectGround
    binding.current=Proof.captureBindings({{owner=_G,keys={'ISShovelGroundCursor','ISShovelGround','ISWorldObjectContextMenu',
            'ItemTag','getWorld'}},{owner=cursor,keys=cursorMethods},{owner=class,keys=methods},
        {owner=Toolkit,keys={'GroundSackResults','ActionQueueSettlement'}},
        {owner=GroundSacks,keys={'watch','output','pending','inputMatches','claim'}},
        {owner=Toolkit.ActionQueueSettlement,keys={'enqueueGroundSackReturn'}},
        {owner=ISWorldObjectContextMenu,keys={'equip','transferIfNeeded'}}})
    if not binding.current then cursor.create=callback;return end
    groundBinding=binding
end
-- Called once for each original menu entry before World installs its queue
-- adapter. The stock list and its native continuation own the fuel sequence.
function Scrap.bindRefuel(callback,context,take)
    local className=take and 'ISTakeGasolineFromVehicle' or 'ISAddGasolineToVehicle'
    local classFile=className..'.lua'
    local menu,class=ISVehiclePartMenu,_G[className]
    local method=context and 'onAddFuelNew' or 'onAddGasoline'
    if take then method=context and 'onTakeFuelNew' or 'onTakeGasoline' end
    if not menu or not class or not Proof.closure(callback,'ISVehiclePartMenu.lua')
        or callback~=menu[method]
        or not Proof.closure(menu.toPlayerInventory,'ISVehiclePartMenu.lua') then return callback end
    local methods={'new','isValid','waitToStart','update','animEvent','serverStart','start','stop','perform',
        'runAgain','nextItem','complete','serverStop','getDuration'}
    for _,name in ipairs(methods) do
        if not Proof.closure(class[name],classFile) then return callback end
    end
    local menuKeys={'toPlayerInventory',take and 'getGasCanNotFull' or 'getGasCanNotEmpty'}
    -- The B42.23 context menu delegates to the already installed radial entry.
    if take and context then menuKeys[3]='onTakeGasoline' end
    local current=Proof.captureBindings({{owner=_G,keys={'ISVehiclePartMenu',className,'ISInventoryPaneContextMenu'}},
        {owner=menu,keys=menuKeys},{owner=class,keys=methods},
        {owner=ISInventoryPaneContextMenu,keys={'equipWeapon','transferIfNeeded'}}})
    if not current then return callback end
    local binding={class=class,methods=methods,callback=callback,current=current,take=take}
    return function(first,part,list,item,playerNum)
        local actor=context and getSpecificPlayer(playerNum) or first
        if active or not actor or not enabled(actor) or not part or actor:getVehicle()
            or context and not item and (not list or #list<2) then return callback(first,part,list,item,playerNum) end
        if fuelSourcesVerified[className]==nil then
            fuelSourcesVerified[className]=Proof.matches('media/lua/client/Vehicles/ISUI/ISVehiclePartMenu.lua',2036010437,nil,true)
                and Proof.matches('media/lua/shared/Vehicles/TimedActions/'..classFile,take and 2857617933 or 1714556416,nil,true)
        end
        if not fuelSourcesVerified[className] then return callback(first,part,list,item,playerNum) end
        local vehicle=part:getVehicle()
        local selected=item or (context and list and list[1])
        local target={object=vehicle,part=part,square=vehicle and vehicle:getSquare(),item=selected,binding=binding}
        local ok,episode=pcall(prepare,actor,target,callback,'refuel')
        if not ok or not episode then return callback(first,part,list,item,playerNum) end
        if context and list and #list>0 then
            local remaining={}
            for _,can in ipairs(list) do
                local saved=ref(can)
                if remaining[saved.id] or (saved.kind~='Base.PetrolCan' and saved.kind~='Base.JerryCan') then
                    return callback(first,part,list,item,playerNum)
                end
                remaining[saved.id]=saved
            end
            remaining[selected:getID()]=nil
            episode.batch={list=list,remaining=remaining}
        end
        -- The context menu queues its path before the pickup. Retire the old
        -- editor generation before that path acquires the new operation token.
        if not Toolkit.Settings.actionQueue() then Toolkit.ActionQueue.updateOperationState(episode.queue) end
        return Toolkit.ActionQueueOperations.run(runEpisode,episode,callback,first,part,list,item,playerNum)
    end
end
function Scrap.dispatch(callback,actor,target,...)
    if active then return callback(actor,target,...) end
    local ok,episode=pcall(prepare,actor,target,callback,'scrap')
    if not ok or not episode then return callback(actor,target,...) end
    return runEpisode(episode,callback,actor,target,...)
end
function Scrap.cursor(callback,cursor,...)
    local mode=ISMoveableCursor.mode[cursor.player]
    if active or (mode~='scrap' and mode~='repair') then return callback(cursor,...) end
    local props=cursor.currentMoveProps
    if not props or not cursor.currentSquare then return callback(cursor,...) end
    local object
    if mode=='repair' then
        -- The cursor already picked a damaged object. If native create later
        -- resolves its sprite to a neighbour, that body cannot own this loan.
        object=props.object
    else
        object=props:findOnSquare(cursor.currentSquare,props.spriteName)
    end
    if not object then return callback(cursor,...) end
    local target={moveProps=props,square=cursor.currentSquare,object=object}
    local ok,episode=pcall(prepare,cursor.character,target,callback,mode)
    if not ok or not episode then return callback(cursor,...) end
    return runEpisode(episode,callback,cursor,...)
end
-- Object replication can precede the standard Done packet. Only this exact
-- admitted native body with its already-captured Started receipt may retain its
-- queue until that terminal; missing objects alone grant no successful effect.
local function removedTarget(episode,action)
    if episode.mode=='ground' then
        if action~=episode.body or not native(action,episode) or episode.groundFunded~=true
            or selectedGround(episode.target) or action:isValid() then return false end
        local tool=rootItem(episode,episode.groundTool)
        if not usableGroundTool(tool) or episode.actor:getPrimaryHandItem()~=tool
            or episode.groundTwo and episode.actor:getSecondaryHandItem()~=tool then return false end
        local bag=rootItem(episode,episode.groundBag)
        if episode.groundEmpty then return bag==nil end
        return bag~=nil and episode.groundAmount~=nil and episode.groundDose~=nil
            and math.abs(bag:getCurrentUsesFloat()-episode.groundAmount-episode.groundDose)<0.000001
    end
    if episode.mode=='petrol' or episode.mode=='deviceFuel' or episode.mode=='extinguisher' or episode.mode=='wreck' then
        local binding=episode.target.binding
        if action~=episode.body or not episode.paidSnapshot or not binding.resultVisible then return false end
        local visible,replacement=binding.resultVisible(action,episode.target,episode.paidSnapshot)
        return visible and native(action,episode,nil,replacement)
    end
    if cleaning(episode) then
        -- A last-dose ItemStats packet can precede both the cleaned square and
        -- Done. Preserve only this started native action while its exact
        -- selected bottle reflects the native debit; terminal authority alone
        -- decides success. Other empty bottles and target changes grant none.
        if action~=episode.body or not native(action,episode) or episode.cleanerFunded~=true
            or not episode.cleanTargetPresent or not episode.cleanerAmount then return false end
        local cleaner=rootItem(episode,episode.cleaner)
        local tool=rootItem(episode,episode.cleanTool)
        if not cleaner or not tool or episode.actor:getPrimaryHandItem()~=tool
            or episode.cleanTwo and episode.actor:getSecondaryHandItem()~=tool or tool:isBroken() then return false end
        local fluid=cleaner:getFluidContainer()
        local dose=episode.mode=='cleanBlood' and ZomboidGlobals.CleanBloodBleachAmount or ZomboidGlobals.CleanGraffitiPetrolAmount
        local amount=fluid and fluid:getAmount()
        if not amount or amount>=dose or math.abs((episode.cleanerAmount-amount)-dose)>0.000001 then return false end
        if episode.mode=='cleanGraffiti' and action.square:haveGraffiti()
            and action.square:getGraffitiObject()~=episode.target.object then return false end
        -- Native validity may still be satisfied by an unrelated full bottle;
        -- that needs no protected stop and cannot authenticate this payment.
        return not action:isValid()
    end
    if episode.mode=='tree' then
        -- The last hit may also exhaust the actor or break the axe. Only the
        -- server terminal tells whether this chop completed or was cancelled.
        return action==episode.body and native(action,episode) and action.tree:getObjectIndex()==-1
            and episode.axe and same(action.axe,episode.axe)
    end
    if episode.mode=='bush' then
        if action~=episode.body or not native(action,episode)
            or (action.weapon and action.weapon:getCondition()<=0) then return false end
        if episode.target.wallVine then return not action:getWallVineObject(action.square) end
        return not action:getBushObject(action.square)
    end
    return action==episode.body and action.Type=='ISMoveablesAction' and action.mode=='scrap'
        and action.object==episode.target.object and action.square==episode.target.square
        and action.moveProps==episode.bodyProps and native(action,episode) and not action:isValidObject()
end
local function preserveRemovedTarget(episode,action,queue)
    local actor=episode.actor
    if not isClient() or not removedTarget(episode,action) or not action.action
        or action.action:getTable()~=action or actor:pressedCancelAction()
        or actor:isPlayerMoving() or actor:pressedMovement(false)
        or action.stopOnRun and (actor:isRunning() or actor:isSprinting())
        or action.stopOnAim and actor:isAiming() or queue.toolkitGroupCancel or queue.toolkitResume then return false end
    local ack,lifecycle=Toolkit.ActionQueueAcknowledgements,Toolkit.ActionQueueLifecycle
    local receipt=episode.receipt
    if not receipt or ack.capture(action)~=receipt then return false end
    local state=ack.state(action,receipt)
    if state~='started' and state~='completed' then return false end
    if episode.removalWait then
        return queue.toolkitCancel==action and queue.toolkitOutcomeWait==episode.removalWait
            and queue.toolkitStopIntent==episode.removalIntent and episode.removalWait.acknowledgement==receipt
    end
    if queue.toolkitCancel or queue.toolkitStopIntent or queue.toolkitOutcomeWait
        or not Proof.closure(lifecycle.prepareStop,'ActionQueueLifecycle.lua') then return false end
    -- Called inside the existing native Base.stop bridge. This does not request
    -- another stop, perform the body, or grant generic cancellation/edit rights.
    if not lifecycle.prepareStop(queue,action,'scrap-target-completion','action') then return false end
    episode.removalWait,episode.removalIntent=queue.toolkitOutcomeWait,queue.toolkitStopIntent
    local waiting=episode.removalWait~=nil and episode.removalWait.acknowledgement==receipt
    if waiting and (episode.mode=='petrol' or episode.mode=='deviceFuel' or episode.mode=='extinguisher' or episode.mode=='wreck') then
        -- A replicated result can invalidate the client action before Done.
        -- The correlated completion and the provider still have to prove payment.
        episode.completed=true
    end
    return waiting
end
function Scrap.stopped(action,queue)
    local episode=action[bodyMarker] or action[memberMarker] or action[childMarker]
    if not episode or not queue or queue.current~=action or queue.queue[1]~=action or not owned(episode) then return end
    -- The server may have removed the target before Done reaches this client.
    -- The admitted body's receipt still protects later actions after opt-out.
    if preserveRemovedTarget(episode,action,queue) then return end
    -- Stock SP can stop after the final dose or cleaning stroke. Only the
    -- binding that observed the paid endpoint may keep the rest of the queue.
    local reason=episode.mode=='animalCare' and episode.target.effect=='water' and 'animal-watering-finished'
        or episode.mode=='animalCare' and episode.target.effect=='hutch' and 'hutch-cleaning-finished'
        or episode.mode=='animalCare' and episode.target.effect=='lure' and 'animal-lure-finished'
        or episode.mode=='animal' and episode.target.effect=='gather' and 'animal-gather-finished'
    -- At zero blood or dirt Java can deliver stop again on the same invalid
    -- body before removal. Preserve only the already admitted stop intent.
    if episode.nativeStopIntent and queue.toolkitStopIntent==episode.nativeStopIntent
        and queue.toolkitCancel==action and action==episode.body and episode.paid and episode.completed
        and not queue.toolkitGroupCancel and not queue.toolkitResume then return end
    if reason and episode.body==action and not episode.stopped
        and not queue.toolkitCancel and not queue.toolkitGroupCancel and not queue.toolkitResume
        and not queue.toolkitStopIntent and not queue.toolkitOutcomeWait and live(episode) then
        local binding=episode.target.binding
        if binding.normalStop and binding.normalStop(action,episode.target,episode.paidSnapshot,queue)
            and Toolkit.ActionQueueLifecycle.prepareStop(queue,action,reason,'action') then
            episode.paid,episode.completed=true,true
            if reason~='animal-watering-finished' then episode.nativeStopIntent=queue.toolkitStopIntent end
            return
        end
    end
    episode.stopped=true
end
return Scrap
