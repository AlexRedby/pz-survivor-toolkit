-- Source-backed native transfer/equip/world-body composition. World routing and
-- Java delivery use the shared test boundary; this is not a live Host check.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','World scrap restoration requires --game or --native-action-root.')end
    return
end
local originalContains=string.contains
string.contains=originalContains or function(value,part)return value:find(part,1,true)~=nil end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function nativeText(path)
    if NativeReadText then return NativeReadText(path)end
    local file=assert(io.open(path));local text=file:read('*a');file:close();return text
end
local torchBlock=assert(nativeText(NativeActionRoot..'/../scripts/generated/items/drainable.txt'):match('item BlowTorch%s*(%b{})'))
local torchWeight=assert(tonumber(torchBlock:match('Weight%s*=%s*([%d%.]+)')))
local torchEmptyWeight=assert(tonumber(torchBlock:match('WeightEmpty%s*=%s*([%d%.]+)')))
local torchUseDelta=assert(tonumber(torchBlock:match('UseDelta%s*=%s*([%d%.]+)')))
assert(torchBlock:find('ItemType = base:drainable',1,true)and torchBlock:find('KeepOnDeplete = true',1,true)
    and torchBlock:find('UseWhileEquipped = false',1,true),'native BlowTorch script contract changed')
-- WorldScrap depends on the shared own-hand observer. Qualify its selected
-- pane separately so unchanged Wear closures cannot conceal a stale selector.
if CleanUIInventoryPaneSource and CleanUIInventoryContextMenuSource then
    for _,mode in ipairs({'ordinary','changed-source','changed-selector','changed-helper','changed-parent','changed-marker'})do
        local f=create(false,{carried=true,cleanUISelectorSource=CleanUIInventoryPaneSource
                ..(mode=='changed-source'and '\n-- unreviewed selector input\n'or ''),
            cleanUISelectorCompiledSource=mode~='changed-source'and CleanUIInventoryPaneCompiledSource or nil,
            cleanUIContextSource=CleanUIInventoryContextMenuSource})
        local e,t=f.env,f.env.PZSurvivorToolkit
        e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
        local restoration=e.require('PZSurvivorToolkit/ActionQueueRestoration')
        if mode=='changed-selector'then e.ISInventoryPane.getActualItems=function()error('unknown selector executed')end
        elseif mode=='changed-helper'then e.ISInventoryPaneContextMenu.cleanUIResetStaleTimedActionRetrigger=function()error('unknown helper executed')end
        elseif mode=='changed-parent'then e.ISPanel.__index=function()error('unknown pane ancestry executed')end
        elseif mode=='changed-marker'and e.CleanUI_ToolkitFoodAge then e.CleanUI_ToolkitFoodAge.enhancedSourceSha256='unknown'end
        local accepted=mode=='ordinary'or mode=='changed-marker'and not e.CleanUI_ToolkitFoodAge
        assert(restoration.prepareOwnHandIntent()==accepted,'selected own-hand observer source gate changed: '..mode)
        if accepted then
            e.ISInventoryPaneContextMenu.transferIfNeeded=function()error('late unknown helper executed')end
            assert(not t.ActionQueueTidyIntent.status(),'observer retained a replaced selected helper')
        end
    end
end
local function prep(editor,empty,client,metal,repairRoll,bush)
    local controls={enabled=true,force=false,moving=false}
    local f=create(client==true,{p4=false,carried=true,queue=editor,cleanUISelectorSource=CleanUIInventoryPaneSource,
        cleanUISelectorCompiledSource=CleanUIInventoryPaneCompiledSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,beforeQueueLoad=function(e,native,nativeFunction)
        e.triggerEvent=function()end;e.sendEquip=function()end
        e.PZSurvivorToolkit.Settings.automaticRestoration=function()return controls.enabled end
        e.PZSurvivorToolkit.Settings.forceReequip=function()return controls.force end
        nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
        nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
        if not CleanUIInventoryContextMenuSource then nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')end
        if bush then
            native('shared/TimedActions/ISRemoveBush.lua')
            native('client/TimedActions/WalkToTimedAction.lua')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.doRemovePlant = function(')
        end
        e.ISMoveableSpriteProps={}
        nativeFunction('shared/Moveables/ISMoveableSpriteProps.lua','function ISMoveableSpriteProps:walkToAndEquip(')
        nativeFunction('shared/Moveables/ISMoveableSpriteProps.lua','function ISMoveableSpriteProps:hasScrapTool(')
        if repairRoll then
            e.ISMoveableCursor={mode={[0]='repair'}}
            nativeFunction('server/BuildingObjects/ISMoveableCursor.lua','function ISMoveableCursor:create(')
            for _,name in ipairs({'hasRepairTool','repairObjectViaCursor','repairObject','repairObjectInternal','consumeRepairPart'}) do
                nativeFunction('shared/Moveables/ISMoveableSpriteProps.lua','function ISMoveableSpriteProps:'..name..'(')
            end
        end
        native('shared/Moveables/ISMoveablesAction.lua')
        e.ISDisassembleMenu={}
        nativeFunction('client/ISUI/ISDisassembleMenu.lua','function ISDisassembleMenu.disassemble(')
    end})
    local e,t,p,q=f.env,f.env.PZSurvivorToolkit,f.player,f.queue
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    local scrap=e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local primary=not empty and f.tool(991,'Base.Pen',f.inventory)or nil
    local secondary=f.tool(992,'Base.Pencil',f.inventory)
    p.primary,p.secondary=primary,secondary
    p.isEquipped=function(self,item)return item==self.primary or item==self.secondary end
    f.controls=controls;f.client=client==true
    p.isPlayerMoving=function()return controls.moving end
    p.pressedMovement=function()return controls.moving end
    p.isMovablesCheat=function()return false end
    p.hasEquippedTag=function()return false end
    e.ISMoveableCursor=e.ISMoveableCursor or {}
    e.ISMoveableCursor.clearCacheForAllPlayers=function()end
    e.ISInventoryPage.OnObjectHighlighted=function()end
    e.getCore=function()return {getBadHighlitedColor=function()return {}end}end
    f.world.setHighlightColor=function()end;f.world.setHighlighted=function()end;f.world.isFloor=function()return false end
    p.getWornItems=function()return {size=function()return 0 end,contains=function()return false end,getItem=function()end}end
    local hammer=f.tool(993,metal and 'Base.BlowTorch'or'Base.Hammer')
    local saw=metal and f.garment(994)or f.tool(994,'Base.Saw')
    local wornSlots={}
    local function clothing(item,kind)
        item.getFullType=function()return kind end
        item.getType=function()return kind:match('[^.]+$')end
        item.getBodyLocation=function()return e.ItemBodyLocation.FULL_HAT end
        item.isBroken=function()return false end
        item.getUnequipSound=function()end
        item.getClothingItem=function()return {}end
        item.getCategory=function()return 'Clothing'end
        item.IsClothing=function()return true end
        return item
    end
    if metal then
        clothing(saw,'Base.WeldingMask')
        local helmet=clothing(f.garment(997,f.inventory),'Base.Hat_CrashHelmetFULL')
        wornSlots[e.ItemBodyLocation.FULL_HAT]=helmet;f.helmet=helmet
        p.getWornItem=function(_,slot)return wornSlots[slot]end
        p.getWornItems=function()
            local entries={}
            for slot,item in pairs(wornSlots)do entries[#entries+1]={getLocation=function()return slot end,getItem=function()return item end}end
            local list=f.list(entries)
            list.contains=function(_,item)for _,worn in pairs(wornSlots)do if item==worn then return true end end return false end
            list.getItem=function(_,slot)return wornSlots[slot]end
            return list
        end
        p.setWornItem=function(_,slot,item)wornSlots[slot]=item end
        p.removeWornItem=function(_,item)for slot,worn in pairs(wornSlots)do if worn==item then wornSlots[slot]=nil end end end
        p.isEquipped=function(self,item)return item==self.primary or item==self.secondary or self:getWornItems():contains(item)end
        p.isEquippedClothing=function(self,item)return self:getWornItems():contains(item)end
        p.getHumanVisual=function()return {getHairModel=function()return 'Short'end}end
        hammer.class='DrainableComboItem';hammer.usesFloat=1
        hammer.getCategory=function()return 'Drainable'end
        hammer.getCurrentUsesFloat=function(self)return self.usesFloat end
        hammer.getCurrentUses=function(self)return math.floor(self.usesFloat/torchUseDelta+0.00001)end
        hammer.getWeight=function(self)return torchEmptyWeight+(torchWeight-torchEmptyWeight)*self.usesFloat end
        hammer.getActualWeight=hammer.getWeight;hammer.getUnequippedWeight=hammer.getWeight
        local originalTag=hammer.hasTag
        hammer.hasTag=function(self,tag)return tag==e.ItemTag.BLOW_TORCH or originalTag(self,tag)end
    end
    local props={type='Object',material='Wood',name='Table',spriteName='fixture',sprite={getName=function()return 'fixture'end}}
    props.spriteProps={has=function()return false end}
    props.object=f.world
    props.getFaceDirectionFromSpriteName=function()return 'N'end
    props.findOnSquare=function()return f.world end
    props.walkAdj=function()return true end
    props.canScrapObject=function()return {canScrap=true}end
    props.scrapObjectViaCursor=function()props.scrapped=true;if metal then hammer.usesFloat=hammer.usesFloat-torchUseDelta end end
    props.getScrapActionTime=function()return 50 end
    props.getScrapSound=function()end
    props.startScrapAction=function()return false end
    props.getScrapDef=function()return {}end
    props.getMultiTileSquares=function()return f.list({f.origin})end
    props.getSpriteGridTopLeft=function()return 0,0 end
    setmetatable(props,{__index=e.ISMoveableSpriteProps})
    e.ISMoveableSpriteProps.fromObject=function()return props end
    e.ISMoveableDefinitions={cheat=false,getInstance=function()return {getScrapDefinition=function()return {tools={metal and 'Base.BlowTorch'or'Base.Hammer'},tools2={metal and 'Base.WeldingMask'or'Base.Saw'}}end}end}
    e.IsoObjectType={wall='wall'};e.IsoFlagType={solidfloor='solidfloor'}
    f.world.getType=function()return 'table'end
    f.world.getProperties=function()return {has=function()return false end}end
    f.origin.getObjects=function()return f.list(props.removed and {}or{f.world})end
    f.inventory.getFirstTypeRecurse=function(_,kind) if kind=='Base.Hammer' or kind=='Hammer' or kind=='Base.BlowTorch' or kind=='BlowTorch'then return hammer elseif kind=='Base.Saw' or kind=='Saw' or kind=='Base.WeldingMask' or kind=='WeldingMask'then return saw end end
    f.inventory.getFirstTypeEvalRecurse=function(_,kind,predicate)local item=f.inventory:getFirstTypeRecurse(kind);if item and (not predicate or predicate(item))then return item end end
    -- These globals are locals in the native full source; the fixture extracts
    -- the unchanged native function and supplies only its lexical predicates.
    e.predicateNotBroken=function(item)return not item:isBroken()end
    e.predicateBlowTorch=function(item)return item:getType()=='BlowTorch' and item:getCurrentUses()>=1 end
    f.inventory.getFirstEvalRecurse=function(_,predicate)if predicate(hammer)then return hammer end end
    local target={object=f.world,square=f.origin,moveProps=props}
    if bush then
        scrap.installPlants()
        e.predicateCutPlant=function(item)return item==hammer and not item:isBroken()end
        e.luautils.walkAdj=function()return true end
        e.luautils.stringStarts=function(value,prefix)return value:sub(1,#prefix)==prefix end
        e.getGameSpeed=function()return 1 end
        p.getPathFindBehavior2=function()return {pathToLocation=function()end,cancel=function()end}end
        local nativeCell=e.getCell
        local tops={}
        e.getCell=function()return {getGridSquare=function(_,x,y,z)
            if z==1 then return tops[x]end
            return nativeCell():getGridSquare(x,y,z)
        end}end
        e.WeaponCategory={AXE='axe'}
        e.addSound=function()end
        e.ZombRand=function()return 0 end
        hammer.getScriptItem=function()return {containsWeaponCategory=function()return true end}end
        hammer.getCondition=function()return 10 end
        local function vineSprite()
            local parent={getName=function()return 'f_wallvines_fixture'end}
            return {parent=parent,getParentSprite=function(self)return self.parent end}
        end
        local function plot(square,vine)
            local object={getProperties=function()return {has=function()return not vine end}end}
            object.getSprite=function()return object end
            object.getSquare=function()return square end
            object.getObjectIndex=function()return 0 end
            square.plant=object
            square.attachment=vine and vineSprite()or nil
            object.getAttachedAnimSprite=function()return f.list(square.attachment and {square.attachment}or{})end
            object.RemoveAttachedAnim=function(_,index)
                assert(index==0 and square.attachment and p.primary==hammer,'vine cut executed with the wrong item')
                square.attachment=nil
            end
            object.transmitUpdatedSpriteToClients=function()end
            square.getObjects=function()return f.list({square.plant})end
            square.transmitRemoveItemFromSquare=function(_,removed)
                assert(removed==object and p.primary==hammer,'cut executed with the wrong item')
                square.plant=nil
            end
            square.removeErosionObject=function(_,kind)assert(kind=='WallVines')end
            square.AddWorldInventoryItem=function()end
            return square
        end
        f.plotPlant=plot;f.vineSprite=vineSprite
        f.plantTop=function(square)
            local top={getX=square.getX,getY=square.getY,getZ=function()return 1 end}
            tops[square:getX()]=plot(top,true)
            return top
        end
        local vine=bush=='vine'
        local first,second=plot(f.origin,vine),plot(f.adjacent,vine)
        if vine then f.vineTop=f.plantTop(first)end
        local function cut(square,wallVine)
            if wallVine==nil then wallVine=vine end
            e.ISWorldObjectContextMenu.doRemovePlant(p,square,wallVine)
        end
        cut(first)
        return f,primary,secondary,hammer,cut,first,second
    end
    if repairRoll then
        local cursor={player=0,character=p,currentSquare=f.origin,currentMoveProps=props,origMoveProps=props,
            cannotCreate=function()return false end,clearCache=function()end}
        e.showDebugInfoInChat=function()end
        e.ISMoveableSpriteProps.fromObjectForRepair=function()return props end
        e.ISMoveableDefinitions.getInstance=function()
            return {getRepairDefinition=function()return {tools={'Base.Hammer'},tools2={'Base.Saw'}}end}
        end
        props.getRepairSound=function()end
        props.getRepairActionTime=function()return 50 end
        props.getRepairDamageFactor=function()return 0.5,1 end
        props.getAdditionalObjects=function()return {}end
        props.getAllRepairParts=function()return {{itemType='Base.Plank',amount=1,required=true}}end
        props.canRepairObject=function()return {canRepair=true},50 end
        props.repairHaloNoteCheck=function(_,_,success)f.didRepair=success end
        f.parts=1
        f.inventory.getItemCountRecurse=function(_,kind)assert(kind=='Base.Plank');return f.parts end
        f.inventory.RemoveAll=function(_,kind,count)assert(kind=='Base.Plank' and count==1);f.parts=f.parts-count;return {}end
        e.ScriptManager={instance={FindItem=function()return {}end}}
        e.sendRemoveItemsFromContainer=function()end
        e.ZombRand=function(limit)assert(limit==100 and f.parts==0,'repair rolled before paying');return repairRoll end
        f.world.health=50;f.world.getMaxHealth=function()return 100 end
        f.world.setHealth=function(self,h)self.health=h end;f.world.sync=function()end
        t.ActionQueueOperations.run(scrap.cursor,e.ISMoveableCursor.create,cursor,0,0,0,false)
    else
        t.ActionQueueOperations.run(scrap.dispatch,e.ISDisassembleMenu.disassemble,p,target)
    end
    local body,cleanup
    for _,a in ipairs(q.queue)do if a.Type=='ISMoveablesAction'then body=a end end
    assert(body,'native world body missing')
    cleanup=q.queue[#q.queue]
    assert(cleanup~=body and cleanup.Type=='ISQueueActionsAction','owned world cleanup missing')
    if metal and CleanUIInventoryContextMenuSource then
        local observedWear
        for _,a in ipairs(q.queue)do if a.Type=='ISWearClothing'then observedWear=a end end
        assert(observedWear and observedWear.isValid~=e.ISWearClothing.isValid,'selected CleanUI per-instance validation was not exercised')
        local validation=observedWear.isValid
        assert(e.getFirstLineOfClosure(validation)==3338
            and e.require('PZSurvivorToolkit/SourceProof').closure(validation,'ISInventoryPaneContextMenu.lua'),
            'CleanUI Wear validator must have the reviewed source role')
        assert(t.ActionQueueDefinitions.inspect(observedWear),
            'the selected CleanUI Wear lost its existing WorldScrap preparation owner')
        assert(not t.ActionQueueClothing.matchesWearBinding(observedWear),'CleanUI receipt broadened generic Wear binding')
        local unrelated=e.ISWearClothing:new(p,saw,50);unrelated.isValid=observedWear.isValid
        assert(not t.ActionQueuePolicy.inspect(unrelated),'copied CleanUI validator gained generic queue edit permission')
        local copied=setmetatable({},getmetatable(observedWear))
        for key,value in pairs(observedWear)do copied[key]=value end
        assert(not t.ActionQueueDefinitions.inspect(copied),'copied action retained the original Wear receipt')
        -- Call the actual upstream closure: its MP guard establishes presence
        -- by ID, not canonical queued-item identity or a new edit contract.
        local item,actor,location=observedWear.item,observedWear.character,saw.container
        observedWear.item=nil;assert(validation(observedWear)==false,'missing CleanUI Wear item accepted')
        observedWear.item=item;observedWear.character=nil
        assert(validation(observedWear)==false,'missing CleanUI Wear actor accepted');observedWear.character=actor
        saw.container=f.inventory
        assert(validation(observedWear)==true,'canonical CleanUI Wear rejected')
        local broken=saw.isBroken;saw.isBroken=function()return true end
        assert(validation(observedWear)==false,'CleanUI Wear suppressed native broken-item rejection');saw.isBroken=broken
        saw.container=nil
        assert(validation(observedWear)==false,'missing root CleanUI Wear item accepted')
        local replica=clothing(f.garment(saw:getID(),f.inventory),saw:getFullType())
        assert(validation(observedWear)==(client==true),'CleanUI stale-item branch changed its native mode semantics')
        local scoped=t.ActionQueuePolicy.inspect(observedWear)
        assert(not t.ActionQueueClothing.ordinaryClothing(observedWear,true)
            and(not scoped or scoped.edit==nil and scoped.unknownOutputs==true),
            'stale mismatched garment gained clothing edit authority')
        -- Both objects can still report the root. Read its current references
        -- explicitly, even when ID, type, and body slot are indistinguishable.
        local recursive,rootItem=f.inventory.getItemById,f.inventory.getItemWithID
        local bodyGroup,visual=p.getBodyLocationGroup,p.getHumanVisual
        local slot=e.ItemBodyLocation.FULL_HAT
        local worn=wornSlots[slot];wornSlots[slot]=nil
        p.getBodyLocationGroup=function()
            return {getLocation=function(_,key)if key==slot then return {}end end,
                isMultiItem=function()return false end,isExclusive=function()return false end}
        end
        p.getHumanVisual=function()return {getHairModel=function()return {contains=function()return false end}end}end
        saw.container=f.inventory
        assert(recursive(f.inventory,saw:getID())==saw and rootItem(f.inventory,saw:getID())==saw,
            'fixture did not install the initial canonical garment')
        assert(t.ActionQueueClothing.ordinaryClothingItem(saw,p,true)==slot,'fixture garment is not an ordinary Wear target')
        assert(t.ActionQueueClothing.clothingWornState(observedWear,slot),'fixture Wear slot is not empty')
        assert(t.ActionQueueClothing.ordinaryClothingWear(observedWear)==slot,'canonical root Wear lost its effect proof')
        f.inventory.getItemById=function(self,id)if id==saw:getID()then return replica end;return recursive(self,id)end
        f.inventory.getItemWithID=f.inventory.getItemById
        assert(validation(observedWear)==true and not t.ActionQueueClothing.ordinaryClothingWear(observedWear),
            'a stale queued Wear with matching root, ID and type acquired an effect proof')
        f.inventory.getItemById=recursive
        assert(not t.ActionQueueClothing.ordinaryClothingWear(observedWear),'recursive lookup overrode the direct root identity')
        f.inventory.getItemWithID=rootItem
        assert(t.ActionQueueClothing.ordinaryClothingWear(observedWear)==slot,'live item could not regain its proof')
        p.getBodyLocationGroup,p.getHumanVisual=bodyGroup,visual
        wornSlots[slot]=worn;replica.container=nil;saw.container=location
        observedWear.item=f.garment(995,location)
        assert(not t.ActionQueueDefinitions.inspect(observedWear),'different garment retained the original Wear receipt')
        observedWear.item=item
        observedWear.isValid=function()error('unknown validator must not execute while qualifying')end
        assert(not t.ActionQueueDefinitions.inspect(observedWear)
            and not t.ActionQueuePolicy.inspect(observedWear),'unknown Wear validator retained the owned preparation')
        observedWear.isValid=validation
        assert(t.ActionQueueDefinitions.inspect(observedWear),'restored native Wear preparation was lost')
    end
    return f,primary,secondary,hammer,saw,body,cleanup,props
end
local function drive(f,untilAction,allowRefused)
    local q=f.queue
    for n=1,40 do
        local a=q.current
        if not a or a==untilAction then return end
        if a.Type=='ISInventoryTransferAction' and not a:isValid() then
            assert(allowRefused,'unexpected native transfer refusal')
            f.remove(a);q:tick()
        else
        if a.Type=='ISPathFindAction'or a.Type=='ISWalkToTimedAction'then
            a.action.setPathfinding=function()end;a.action.setAllowedWhileDraggingCorpses=function()end
        end
        f.start(a)
        if f.client and (a.Type=='ISWearClothing'or a.Type=='ISUnequipAction')then
            f.specialTransaction=(f.specialTransaction or 10)+1
            a.toolkitNativeTransaction,a.toolkitNativeKind=f.specialTransaction,a.Type
            f.acknowledge(a,'started')
        end
        if a.Type=='ISQueueActionsAction'then
            a:update()
            if a.action and a.action.forced then f.dispatch(a,'perform')end
        else
            if f.client and a.Type=='ISInventoryTransferAction'then f.deliver(a)end
            if f.client and (a.Type=='ISEquipWeaponAction'or a.Type=='ISWearClothing'or a.Type=='ISUnequipAction')then local ok=a:complete();f.acknowledge(a,ok and 'completed'or'rejected')end
            if a.Type=='ISChopTreeAction'and not f.client then
                for swing=1,3 do
                    if a.action.forced then break end
                    a:animEvent('ChopTree',nil)
                end
                assert(a.action.forced,'native chopping did not reach its terminal swing')
            end
            f.dispatch(a,'perform')
        end
        end
    end
    error('world restore did not settle')
end
-- Stock chopping pays during animation events, not complete(). Model only the
-- Java tree hit/removal; execute the installed callback and body unchanged.
local function prepChop(editor,emptySecondary,client,held)
    local controls={force=false}
    local f=create(client==true,{p4=false,carried=true,queue=editor,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,
        beforeQueueLoad=function(e,native,nativeFunction)
            e.triggerEvent=function()end;e.sendEquip=function()end
            e.PZSurvivorToolkit.Settings.forceReequip=function()return controls.force end
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.doChopTree = function(')
            if not CleanUIInventoryContextMenuSource then
                nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')
            end
            e.ISMoveableSpriteProps={}
            nativeFunction('shared/Moveables/ISMoveableSpriteProps.lua','function ISMoveableSpriteProps:walkToAndEquip(')
            nativeFunction('shared/Moveables/ISMoveableSpriteProps.lua','function ISMoveableSpriteProps:hasScrapTool(')
            native('shared/TimedActions/ISChopTreeAction.lua')
        end})
    local e,p=f.env,f.player
    f.client=client==true
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    local scrap=e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local primary=f.tool(961,'Base.Pen',f.inventory)
    local secondary=not emptySecondary and f.tool(962,'Base.Pencil',f.inventory)or nil
    local axe=f.tool(963,'Base.Axe')
    local lesser=f.tool(964,'Base.HandAxe',f.inventory)
    local broken=f.tool(965,'Base.WoodAxe',f.inventory)
    for index,item in ipairs({lesser,axe,broken})do
        item.class='HandWeapon'
        item.hasTag=function(_,tag)return tag==e.ItemTag.CHOP_TREE end
        item.getTreeDamage=function()return index end
        item.isTwoHandWeapon=function()return true end
        item.isUseEndurance=function()return false end
        item.getSwingAnim=function()return 'Swing'end
        item.getCondition=function()return 10 end
    end
    broken.isBroken=function()return true end
    if held then primary=axe;axe.container=f.inventory end
    p.primary,p.secondary=primary,secondary
    p.isEquipped=function(self,item)return item==self.primary or item==self.secondary end
    p.isEnduranceSufficientForAction=function()return true end
    p.faceThisObject=function(_,target)assert(target and target.class=='IsoTree')end
    p.getDescriptor=function()return {isCharacterProfession=function()return false end}end
    p.addCombatMuscleStrain=function(_,item,count,modifier)
        assert(item==axe and count==1 and modifier==1);f.strain=(f.strain or 0)+1
    end
    e.CharacterProfession={LUMBERJACK='LUMBERJACK'}
    e.CharacterActionAnims.Chop_tree='Chop_tree';e.Metabolics.ForestryAxe='ForestryAxe'
    -- predicateChopTree is private to the full native menu source; its extracted
    -- doChopTree body receives the same lexical predicate in this environment.
    e.predicateChopTree=function(item)return not item:isBroken()and item:hasTag(e.ItemTag.CHOP_TREE)end
    f.inventory.getAllEvalRecurse=function(_,predicate)
        local selected={}
        for _,item in ipairs({lesser,axe,broken})do if predicate(item)then selected[#selected+1]=item end end
        return f.list(selected)
    end
    e.luautils.walkAdj=function(actor,square,adjacent)
        assert(actor==p and (square==f.origin or square==f.adjacent)and adjacent==true);return true
    end
    local function newTree(square)
        local tree={class='IsoTree',index=0,hits=0,health=2}
        tree.getSquare=function()return square end
        tree.getObjectIndex=function(self)return self.index end
        tree.getHealth=function(self)return self.health end
        tree.setHealth=function(self,value)self.health=value end
        tree.WeaponHit=function(self,actor,item)
            assert(actor==p and item==axe and item.container==f.inventory and p.primary==axe
                and p.secondary==(emptySecondary and axe or secondary),'native chop hit preceded exact stock axe preparation')
            self.hits=self.hits+1;self.health=self.health-1
            if self.health==0 then self.index=-1 end
        end
        tree.WeaponHitEffects=function(self,actor,item)
            assert(actor==p and item==axe);self.effects=(self.effects or 0)+1
        end
        square.tree=tree
        square.getTree=function(self)return self.tree and self.tree.index>=0 and self.tree or nil end
        square.getObjects=function(self)return f.list(self:getTree()and {self:getTree()}or{})end
        return tree
    end
    local tree=newTree(f.origin)
    f.tree,f.controls,f.newTree=tree,controls,newTree
    scrap.installPlants()
    e.ISWorldObjectContextMenu.doChopTree(p,tree)
    local body,pickups
    pickups=0
    for _,action in ipairs(f.queue.queue)do
        if action.Type=='ISChopTreeAction'then body=action end
        if action.Type=='ISInventoryTransferAction'and action.item==axe and action.destContainer==f.inventory then pickups=pickups+1 end
    end
    assert(body and body.tree==tree and pickups==(held and 0 or 1),'chop producer changed its exact target or duplicated native axe selection/pickup')
    return f,primary,secondary,axe,body
end
for _,editor in ipairs({true,false})do
for _,emptySecondary in ipairs({false,true})do
    local f,primary,secondary,axe,body=prepChop(editor,emptySecondary)
    local book=f.book(966,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    local tail=f.queue.queue[#f.queue.queue]
    drive(f,body);f.start(body)
    assert(body:isValid()and body.maxTime==-1 and f.tree.hits==0,'native chop did not wait for its first swing')
    body:animEvent('ChopTree',nil)
    assert(f.tree.hits==1 and f.tree.index==0 and not body.action.forced
        and axe.container==f.inventory and f.player.primary==axe,'nonterminal chop swing earned premature cleanup')
    body:animEvent('ChopTree',nil)
    assert(f.tree.hits==2 and f.tree.index==-1 and body.action.forced and f.strain==2,
        'native chop terminal swing lost tree removal, muscle strain or force-completion')
    f.dispatch(body,'perform');drive(f,tail)
    assert(axe.container==f.source and f.player.primary==primary and f.player.secondary==secondary and f.queue.current==tail,
        'terminal native chopping lost the borrowed axe, exact prior grips or independent reader')
    local moves=0
    for _,effect in ipairs(f.effects)do if effect.item==axe then moves=moves+1 end end
    assert(moves==2,'native chopping replayed or omitted an owned axe transfer')
    drive(f)
    assert(f.player.readItem==book and f.player.readCount==1,'native chopping skipped or replayed its independent reader')
end
end
-- Native stop cancels the whole queue. Neither a surviving swing nor another
-- actor removing the target earns any automatic bag or grip restoration.
for _,editor in ipairs({true,false})do
for _,removedElsewhere in ipairs({false,true})do
    local f,primary,secondary,axe,body=prepChop(editor,false)
    f.controls.force=true
    drive(f,body);f.start(body);body:animEvent('ChopTree',nil)
    if removedElsewhere then f.tree.index=-1 end
    f.phase(body,'stop');f.remove(body);f.queue:tick()
    f.queue:tick()
    drive(f)
    assert(f.tree.hits==1 and not body.action.forced and axe.container==f.inventory
        and f.player.primary==axe and f.player.secondary==secondary and not f.queue.current,
        'stopped chop earned a borrowed return from an unfinished or externally removed target')
end
end

-- An early second click must resolve its exact queued tree after cleanup; a
-- replacement on that square is never a new implicit chopping request.
for _,editor in ipairs({true,false})do
for _,replace in ipairs({false,true})do
    local f,primary,secondary,axe=prepChop(editor,false)
    local second=f.newTree(f.adjacent)
    f.env.ISWorldObjectContextMenu.doChopTree(f.player,second)
    local replacement=replace and f.newTree(f.adjacent)or nil
    local book=f.book(966,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    local tail=f.queue.queue[#f.queue.queue]
    drive(f,tail)
    assert(f.tree.hits==2 and second.hits==(replace and 0 or 2)
        and (not replacement or replacement.hits==0),
        'early queued chopping lost the original tree or chopped its replacement')
    assert(axe.container==f.source and f.player.primary==primary and f.player.secondary==secondary and f.queue.current==tail,
        'early queued chopping lost the owned axe return, original grips or independent reader')
    drive(f)
    assert(f.player.readItem==book and f.player.readCount==1,'early queued chopping skipped or replayed its independent reader')
end
end
-- Client animations pay effects only. A modeled authority removes the exact
-- target, then the genuine Started/Completed consumer releases cleanup.
do
    local f,primary,secondary,axe,body=prepChop(false,false,true)
    local book=f.book(966,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    local tail=f.queue.queue[#f.queue.queue]
    drive(f,body);f.start(body)
    body.toolkitNativeTransaction,body.toolkitNativeKind=119,'ISChopTreeAction'
    f.acknowledge(body,'started')
    body:animEvent('ChopTree',nil)
    assert(f.tree.effects==1 and f.tree.hits==0 and f.tree.index==0,'client chopping paid an authoritative tree effect')
    f.tree.index=-1;f.tree.health=0
    assert(body:complete())
    f.dispatch(body,'perform')
    local cleanup=f.queue.current
    assert(cleanup and cleanup~=tail and cleanup.Type=='ISQueueActionsAction','Host chopping cleanup missing')
    assert(cleanup:waitToStart()and cleanup:waitToStart()and not cleanup.action.forced
        and axe.container==f.inventory and f.player.primary==axe,
        'Host chopping returned the axe before its exact terminal receipt')
    f.acknowledge(body,'completed');drive(f,tail)
    assert(axe.container==f.source and f.player.primary==primary and f.player.secondary==secondary and f.queue.current==tail,
        'Host chopping terminal lost its borrowed axe return, exact grips or independent reader')
    assert(tail:complete());drive(f)
    assert(f.player.readItem==book and f.player.readCount==1,'Host chopping skipped or replayed its independent reader')
end

-- Replicated removal can invalidate the body before native Done arrives. The
-- exact Started receipt preserves the independent tail for the true terminal,
-- including an axe already held before the native producer was called.
for _,editor in ipairs({true,false})do
for _,held in ipairs({false,true})do
    local f,primary,secondary,axe,body=prepChop(editor,false,true,held)
    local book=f.book(966,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    local tail=f.queue.queue[#f.queue.queue]
    drive(f,body);f.start(body)
    body.toolkitNativeTransaction,body.toolkitNativeKind=121,'ISChopTreeAction'
    f.acknowledge(body,'started');body:animEvent('ChopTree',nil)
    f.tree.index=-1;f.tree.health=0
    assert(not body:isValid(),'replicated tree removal left native chopping valid')
    f.phase(body,'stop') -- Java dispatches Stop after the native validity failure.
    assert(f.queue.current==body and f.queue.toolkitCancel==body,'native tree invalidation discarded its admitted queue')
    f.remove(body);f.queue:tick()
    assert(f.queue.current==body and axe.container==f.inventory and not f.player.readItem,
        'tree removal inferred success before the exact terminal receipt')
    f.acknowledge(body,'completed');f.queue:tick();drive(f,tail)
    assert(axe.container==(held and f.inventory or f.source)and f.player.primary==primary
        and f.player.secondary==secondary and f.queue.current==tail,
        'completed removed-tree receipt lost its axe ownership, prior grips or independent tail')
    assert(tail:complete());drive(f)
    assert(f.player.readItem==book and f.player.readCount==1,'completed removed-tree receipt skipped or replayed its reader')
end
end

-- A canceled Host receipt cannot turn another actor's tree removal into this
-- borrower's completed chop, even though the exact target is now absent.
for _,force in ipairs({false,true})do
    local f,primary,secondary,axe,body=prepChop(false,false,true)
    f.controls.force=force
    drive(f,body);f.start(body)
    body.toolkitNativeTransaction,body.toolkitNativeKind=120,'ISChopTreeAction'
    f.acknowledge(body,'started');body:animEvent('ChopTree',nil)
    f.tree.index=-1
    f.phase(body,'stop');f.remove(body);f.acknowledge(body,'canceled');f.queue:tick()
    f.queue:tick()
    drive(f)
    assert(f.tree.hits==0 and f.tree.effects==1 and axe.container==f.inventory
        and f.player.primary==axe and f.player.secondary==secondary and not f.queue.current,
        'canceled Host chopping earned a borrowed return from a foreign tree removal')
end

-- The cursor's unchanged stock producer uses inventory equipWeapon (including
-- its transferIfNeeded), rather than the world-menu equip path used by bushes.
-- Keep its real BuildingObject ancestry and execute native area completion.
local function prepScythe(editor,hand,client)
    hand=hand==true
    local controls={force=false}
    local f=create(client==true,{p4=false,carried=true,queue=editor,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,
        beforeQueueLoad=function(e,native,nativeFunction)
            e.triggerEvent=function()end;e.sendEquip=function()end
            e.PZSurvivorToolkit.Settings.forceReequip=function()return controls.force end
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.doRemovePlant = function(')
            if not CleanUIInventoryContextMenuSource then
                nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')
            end
            e.ISMoveableSpriteProps={}
            nativeFunction('shared/Moveables/ISMoveableSpriteProps.lua','function ISMoveableSpriteProps:walkToAndEquip(')
            nativeFunction('shared/Moveables/ISMoveableSpriteProps.lua','function ISMoveableSpriteProps:hasScrapTool(')
            native('shared/TimedActions/ISRemoveBush.lua')
            native('shared/TimedActions/ISScything.lua')
            native('server/BuildingObjects/ISBuildingObject.lua')
            native('server/Animal/ISScytheGrassCursor.lua')
        end})
    local e,p=f.env,f.player
    f.client=client==true;f.controls=controls
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    local scrap=e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local primary,secondary=f.tool(971,'Base.Pen',f.inventory),f.tool(972,'Base.Pencil',f.inventory)
    local cutter=f.tool(973,hand and 'Base.HandScythe'or'Base.Scythe')
    if hand then
        cutter.class='HandWeapon';cutter.getSwingAnim=function()return 'Swing'end
        cutter.getCondition=function()return 10 end
    end
    cutter.hasTag=function(_,tag)return tag==e.ItemTag.SCYTHE or hand and tag==e.ItemTag.HAND_SCYTHE end
    p.primary,p.secondary=primary,secondary
    f.expectedScytheSecondary=secondary
    p.isEquipped=function(self,item)return item==self.primary or item==self.secondary end
    p.getWornItems=function()return {size=function()return 0 end,contains=function()return false end,getItem=function()end}end
    e.Metabolics.HeavyWork='HeavyWork'
    e.ZombRand=function(low,high)assert(low==3 and high==7);return 3 end
    e.ZombRandFloat=function()return 0.5 end
    e.instanceItem=function(kind)
        assert(kind=='Base.GrassTuft');f.grassId=(f.grassId or 1100)+1
        local item=f.tool(f.grassId,kind);item.container=nil;return item
    end
    local originalList=e.ArrayList.new
    e.ArrayList.new=function()
        local list=originalList();list.add=function(_,item)list.values[#list.values+1]=item end;return list
    end
    local squares,visited={},{}
    for x=0,2 do for y=0,2 do
        local key=x..':'..y
        local square={getX=function()return x end,getY=function()return y end,getZ=function()return 0 end,grass=true}
        square.removeGrass=function(self)
            assert(p.primary==cutter and (hand and p.secondary==f.expectedScytheSecondary or not hand and p.secondary==cutter)
                and cutter.container==f.inventory,
                'native scything area effect preceded its exact stock pickup/equip')
            assert(not visited[key],'native scything repeated a square');visited[key]=true
            local result=self.grass;self.grass=false;return result
        end
        squares[key]=square
    end end
    e.getSquare=function(x,y,z)if z==0 then return squares[x..':'..y]end end
    local ripe={state='seeded',typeOfSeed='fixture',isAlive=function()return true end,canHarvest=function()return true end}
    local immature={state='seeded',typeOfSeed='fixture',isAlive=function()return true end,canHarvest=function()return false end}
    immature.destroyThis=function(self)assert(not self.destroyed);self.destroyed=true end
    e.farming_vegetableconf={props={fixture={scytheHarvest=true}}}
    e.SFarmingSystem={instance={getLuaObjectOnSquare=function(_,sq)
        if sq==squares['0:0']then return ripe elseif sq==squares['1:1']then return immature end
    end,harvest=function(_,plant,actor)assert(plant==ripe and actor==p and not plant.harvested);plant.harvested=true end}}
    e.sendAddItemsToContainer=function(inv,items)
        assert(inv==f.inventory and items:size()==3);f.grassSynced=(f.grassSynced or 0)+items:size()
    end
    local cursor=e.ISScytheGrassCursor:new(p,cutter)
    cursor.radius=hand and 1 or 2
    scrap.installPlants()
    return f,primary,secondary,cutter,cursor,squares,ripe,immature
end
for _,editor in ipairs({true,false})do
for _,hand in ipairs({false,true})do
    local f,primary,secondary,cutter,cursor,squares,ripe,immature=prepScythe(editor,hand)
    local radius=hand and 1 or 2
    cursor:create(0,0,0,false,nil)
    local body,pickups
    pickups=0
    for _,action in ipairs(f.queue.queue)do
        if action.Type=='ISScything'then body=action end
        if action.Type=='ISInventoryTransferAction'and action.item==cutter and action.destContainer==f.inventory then pickups=pickups+1 end
    end
    assert(body and body.item==cutter and body.sq==squares['0:0']and body.radius==radius and pickups==1,
        'scything changed the native selected area or duplicated its stock pickup')
    local book=f.book(990,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    local tail=f.queue.queue[#f.queue.queue]
    drive(f,body)
    assert(f.player.primary==cutter and f.player.secondary==(hand and secondary or cutter)and cutter.container==f.inventory,
        'native scything started without its exact native cutter grips')
    assert(squares['0:0'].grass and not ripe.harvested and not immature.destroyed,
        'scything preparation paid a world effect before its native body')
    drive(f,tail)
    for x=0,2 do for y=0,2 do
        assert(squares[x..':'..y].grass==(x>=radius or y>=radius),'native scything changed a square outside its selected area')
    end end
    assert(ripe.harvested and (immature.destroyed==true)==(not hand)and f.grassSynced==radius*radius*3,
        'native scything lost its grass yield, harvest or destruction outcome')
    assert(cutter.container==f.source and f.player.primary==primary and f.player.secondary==secondary,
        'scything cleanup lost the borrowed cutter or exact independent prior grips')
    local moves=0
    for _,effect in ipairs(f.effects)do if effect.item==cutter then moves=moves+1 end end
    assert(moves==2 and f.queue.current==tail,'scything replayed a transfer or discarded the independent reader')
    drive(f)
    assert(f.player.readItem==book and f.player.readCount==1,'scything skipped or replayed its independent reader')
end
end
-- A prior stock normal scythe can occupy both hands; the selected hand scythe
-- must restore that exact shared grip after returning to its carried bag.
do
    local f,_,_,cutter,cursor=prepScythe(true,true)
    local previous=f.tool(975,'Base.ScytheForged',f.inventory)
    previous.hasTag=function(_,tag)return tag==f.env.ItemTag.SCYTHE end
    f.player.primary,f.player.secondary=previous,previous
    f.expectedScytheSecondary=nil
    cursor:create(0,0,0,false,nil)
    local book=f.book(990,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    local tail=f.queue.queue[#f.queue.queue]
    drive(f,tail)
    assert(cutter.container==f.source and f.player.primary==previous and f.player.secondary==previous and f.queue.current==tail,
        'hand scything lost the borrowed cutter or exact prior shared normal-scythe grip')
    drive(f)
    assert(f.player.readItem==book and f.player.readCount==1,'shared normal-scythe restoration lost the independent reader')
end
-- A later inventory request chooses the same cutter explicitly in either hand,
-- or replaces only secondary while the completed mowing restores primary.
for _,editor in ipairs({true,false})do
for _,hand in ipairs({false,true})do
-- Stock doEquipOption omits primary for an already primary-only HandScythe.
local choices=hand and {'secondary','other-secondary'}or{'primary','secondary','other-secondary','primary-and-secondary'}
for _,choice in ipairs(choices)do
    local f,primary,_,cutter,cursor=prepScythe(editor,hand)
    cursor:create(0,0,0,false,nil)
    local body
    for _,action in ipairs(f.queue.queue)do if action.Type=='ISScything'then body=action end end
    assert(body,'later-intent scything body missing')
    drive(f,body)
    local menu=f.env.ISInventoryPaneContextMenu
    if choice=='primary'or choice=='primary-and-secondary'then menu.OnPrimaryWeapon({cutter},0)
    elseif choice=='secondary'then menu.OnSecondWeapon({cutter},0)end
    local other
    if choice=='other-secondary'or choice=='primary-and-secondary'then
        other=f.tool(974,'Base.Screwdriver',f.inventory)
        menu.OnSecondWeapon({other},0)
    end
    local book=f.book(990,f.inventory)
    menu.readItem(book,0)
    local tail=f.queue.queue[#f.queue.queue]
    drive(f,tail)
    if choice=='other-secondary'then
        assert(cutter.container==f.source and f.player.primary==primary and f.player.secondary==other,
            'scything cleanup lost its original primary or displaced the later distinct secondary')
    else
        local selected=choice=='secondary'and f.player.secondary or f.player.primary
        assert(cutter.container==f.inventory and selected==cutter,
            'scything cleanup returned or displaced a cutter explicitly retained in a later hand request')
        if other then assert(f.player.secondary==other,'retaining the cutter displaced the concurrent secondary selection')end
    end
    assert(f.queue.current==tail,'scything hand intent discarded the independent reader')
    drive(f)
    assert(f.player.readItem==book and f.player.readCount==1,'scything hand intent skipped or replayed the independent reader')
end
end
end
-- Client native Done can precede the terminal acknowledgement. The unchanged
-- body pays on the modeled authority, while cleanup waits for exact completion.
do
    local f,primary,secondary,cutter,cursor=prepScythe(false,false,true)
    cursor:create(0,0,0,false,nil)
    local body
    for _,action in ipairs(f.queue.queue)do if action.Type=='ISScything'then body=action end end
    assert(body,'Host scything body missing')
    local book=f.book(990,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    local tail=f.queue.queue[#f.queue.queue]
    drive(f,body);f.start(body)
    body.toolkitNativeTransaction,body.toolkitNativeKind=118,'ISScything'
    f.acknowledge(body,'started')
    assert(body:complete()) -- Model authoritative completion, not client Lua completion.
    f.dispatch(body,'perform')
    local cleanup=f.queue.current
    assert(cleanup and cleanup~=tail and cleanup.Type=='ISQueueActionsAction','Host scything cleanup missing')
    assert(cleanup:waitToStart() and cleanup:waitToStart(),'Host cleanup skipped its native wait gate')
    assert(not cleanup.action.forced and cutter.container==f.inventory
        and f.player.primary==cutter and f.player.secondary==cutter,
        'Host scything restored equipment before its terminal acknowledgement')
    f.acknowledge(body,'completed');drive(f,tail)
    assert(cutter.container==f.source and f.player.primary==primary and f.player.secondary==secondary and f.queue.current==tail,
        'Host scything terminal lost the earned cutter return, prior grips or independent reader')
    assert(tail:complete());drive(f)
    assert(f.player.readItem==book and f.player.readCount==1,'Host scything lost its independent reader')
end
-- Interrupted mowing earns no world effect or borrowed-item return. The
-- stopped knife or tool preparation keeps the native hand disposition.
do
    local f,primary,secondary,cutter,cursor,squares,ripe,immature=prepScythe(false)
    f.controls.force=true
    cursor:create(0,0,0,false,nil)
    local body
    for _,action in ipairs(f.queue.queue)do if action.Type=='ISScything'then body=action end end
    assert(body,'interrupted scything body missing')
    drive(f,body);f.start(body);f.phase(body,'stop');f.remove(body)
    f.queue:tick()
    drive(f)
    assert(squares['0:0'].grass and squares['1:1'].grass and not ripe.harvested and not immature.destroyed and not f.grassSynced,
        'interrupted scything paid a native world outcome')
    assert(f.player.primary==cutter and f.player.secondary==cutter and cutter.container==f.inventory,
        'interrupted scything restored old grips or returned an uncompleted borrowed cutter')
end
-- Installing the scything producer must leave a direct stock equip request an
-- intentional retained item, even with the queue editor disabled.
for _,editor in ipairs({true,false})do
    local f,_,_,cutter=prepScythe(editor)
    f.env.ISInventoryPaneContextMenu.equipWeapon(cutter,true,true,0)
    local book=f.book(990,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    local tail=f.queue.queue[#f.queue.queue]
    drive(f,tail)
    assert(cutter.container==f.inventory and f.player.primary==cutter and f.player.secondary==cutter,
        'direct manual equip inherited automatic scything restoration')
    for _,action in ipairs(f.queue.queue)do assert(action.Type~='ISScything','manual equip manufactured a scything body')end
    drive(f)
    assert(f.player.readItem==book and f.player.readCount==1,'manual equip lost its independent reader')
end

-- Click again before the first pickup and replace a queued target before
-- execution. Native removal must see the cutter and never cut a replacement.
for _,editor in ipairs({true,false}) do
    for _,replace in ipairs({true,false}) do
        local f,primary,secondary,tool,cut,first,second=prep(editor,false,false,false,nil,true)
        cut(second)
        local queued=f.queue.queue[#f.queue.queue]
        assert(queued.toolkitWorldOperation=='cutBush' and f.env.PZSurvivorToolkit.ActionQueueDefinitions.describe(queued).signature
            =='UI_PZSurvivorToolkit_queue_native_ISRemoveBush','pending cut lost its native presentation')
        local replacement
        if replace then replacement={getSprite=second.plant.getSprite};second.plant=replacement end
        drive(f)
        assert(not first.plant and second.plant==replacement,'lost cut or removed a replacement bush')
        assert(tool.container==f.source and f.player.primary==primary and f.player.secondary==secondary,
            'the early second click lost the borrowed tool or original grips')
    end
end
-- The unchanged selector and native body remove lower/upper vine sprites,
-- including early mixed clicks. Cleanup returns the actual cutter and original
-- grips before the independent reader starts, with the queue editor disabled too.
for _,editor in ipairs({true,false})do
    for _,sequence in ipairs({'vine','bush-vine','vine-bush'})do
        local startsVine=sequence~='bush-vine'
        local endsVine=sequence~='vine-bush'
        local f,primary,secondary,tool,cut,first,second=prep(editor,false,false,false,nil,startsVine and 'vine'or true)
        f.plotPlant(second,endsVine)
        cut(second,endsVine)
        local deferred=f.queue.queue[#f.queue.queue]
        assert(f.env.PZSurvivorToolkit.ActionQueueDefinitions.describe(deferred).signature
            =='UI_PZSurvivorToolkit_queue_native_ISRemoveBush','deferred mixed cut lost its native presentation')
        f.env.ISInventoryPaneContextMenu.readItem(f.book(998,f.inventory),0)
        local tail=f.queue.queue[#f.queue.queue]
        drive(f,tail)
        assert(startsVine and first.plant and not first.attachment or not startsVine and not first.plant,
            'first native plant cut did not complete')
        assert(endsVine and second.plant and not second.attachment or not endsVine and not second.plant,
            'deferred native plant cut did not complete')
        if startsVine then assert(not f.vineTop.attachment,'native vine cut lost the upper sprite')end
        assert(f.queue.current==tail and tool.container==f.source and f.player.primary==primary and f.player.secondary==secondary,
            'plant cleanup lost the borrowed cutter, original grips or independent tail')
        drive(f)
        assert(f.player.readItem,'plant cleanup discarded the independent reader')
    end
end
-- A deferred click owns the exact lower and upper attachments. Stock pools
-- sprite instances, so retaining an instance while replacing its parent sprite
-- must refuse the click just like replacing the whole attachment.
for _,editor in ipairs({true,false})do
    for _,changed in ipairs({'lower-instance','lower-parent','upper-instance','upper-parent'})do
        local f,primary,secondary,tool,cut,first,second=prep(editor,false,false,false,nil,'vine')
        local upper=f.plantTop(second)
        cut(second)
        local selected=changed:find('upper',1,true)and upper or second
        local originalWall,originalAttachment=selected.plant,selected.attachment
        local originalParent=originalAttachment:getParentSprite()
        if changed:find('parent',1,true)then selected.attachment.parent=f.vineSprite().parent
        else selected.attachment=f.vineSprite()end
        local replacement=selected.attachment
        local replacementParent=replacement:getParentSprite()
        assert(f.env.ISRemoveBush:getWallVineObject(selected)==originalWall,'replacement fixture changed the selected wall')
        assert((replacement==originalAttachment)==(changed:find('parent',1,true)~=nil) and replacementParent~=originalParent,
            'replacement fixture did not exercise the intended instance/parent identity change')
        f.env.ISInventoryPaneContextMenu.readItem(f.book(998,f.inventory),0)
        local tail=f.queue.queue[#f.queue.queue]
        drive(f,tail)
        assert(not first.attachment and second.attachment and upper.attachment and selected.plant==originalWall
            and selected.attachment==replacement and selected.attachment:getParentSprite()==replacementParent,
            'deferred vine cut removed an unselected lower/upper attachment')
        assert(f.queue.current==tail and tool.container==f.source and f.player.primary==primary and f.player.secondary==secondary,
            'refused replacement cut lost cutter restoration or the independent tail')
        drive(f)
    end
end
-- Host replication removes vine attachments while the wall and an adjacent
-- cuttable bush remain. Only the exact completed receipt earns the cutter
-- return, and native removed-target cancellation must preserve the reader.
for _,editor in ipairs({true,false})do
    local f,primary,secondary,tool,_,first=prep(editor,false,true,false,nil,'vine')
    local wall=first.plant
    local bushSquare={getX=first.getX,getY=first.getY,getZ=first.getZ}
    local bush=f.plotPlant(bushSquare,false).plant
    bush.getSquare=function()return first end
    first.getObjects=function()return f.list({wall,bush})end
    local body
    for _,action in ipairs(f.queue.queue)do if action.Type=='ISRemoveBush'then body=action end end
    assert(body and body.wallVine,'native Host vine body missing')
    f.env.ISInventoryPaneContextMenu.readItem(f.book(998,f.inventory),0)
    local tail=f.queue.queue[#f.queue.queue]
    drive(f,body);f.start(body)
    body.toolkitNativeTransaction,body.toolkitNativeKind=117,'ISRemoveBush'
    f.acknowledge(body,'started');assert(body:complete())
    assert(not first.attachment and first.plant==wall and body:getBushObject(first)==bush,
        'native vine completion removed the wall or adjacent bush')
    assert(not body:isValid(),'native removed vine remained valid')
    -- ISRemoveBush only returns false; Java then delivers stop. Unlike
    -- ISMoveablesAction:isValid(), it does not call stop from its validator.
    f.phase(body,'stop')
    assert(f.queue.current==body and f.queue.toolkitCancel==body,'replicated vine removal discarded the admitted queue')
    f.remove(body);f.queue:tick()
    assert(f.queue.current==body and tool.container==f.inventory,'vine removal manufactured a successful terminal')
    f.acknowledge(body,'completed');f.queue:tick();drive(f,tail)
    assert(f.queue.current==tail and tool.container==f.source and f.player.primary==primary and f.player.secondary==secondary,
        'Host vine completion lost cutter restoration or independent reader')
    drive(f)
end
for _,editor in ipairs({true,false})do
for _,empty in ipairs({true,false})do
    local f,primary,secondary,hammer,saw,body,cleanup,props=prep(editor,empty)
    drive(f,body)
    assert(f.player.primary==hammer and f.player.secondary==saw,'native prepared exact tools')
    f.start(body);f.dispatch(body,'perform')
    assert(props.scrapped and f.queue.current==cleanup,'native world body/cleanup order changed')
    drive(f)
    assert(f.player.primary==primary and f.player.secondary==secondary,'previous grips were not restored exactly')
    assert(hammer.container==f.source and saw.container==f.source,'exact borrowed tools did not return to origin')
end
end
-- Repair pays before rolling. Both native outcomes release the same borrowed
-- gear even though only one changes the health of the selected world object.
for _,roll in ipairs({0,99}) do
    local f,primary,secondary,hammer,saw,body=prep(true,false,false,false,roll)
    drive(f,body)
    assert(body.mode=='repair' and body.object==f.world and f.parts==1)
    assert(f.player.primary==hammer and f.player.secondary==saw)
    f.start(body);f.dispatch(body,'perform');drive(f)
    assert(f.parts==0 and f.didRepair==(roll==0) and f.world.health==(roll==0 and 100 or 50))
    assert(hammer.container==f.source and saw.container==f.source)
    assert(f.player.primary==primary and f.player.secondary==secondary)
end
-- An interruption before native completion cannot spend a repair part or heal
-- the object. No option restores prepared grips before native completion.
do
    local f,primary,secondary,hammer,saw,body=prep(false,false,false,false,0)
    f.controls.force=true
    drive(f,body);f.start(body);f.phase(body,'stop');f.remove(body)
    f.queue:tick()
    drive(f)
    assert(f.parts==1 and f.world.health==50 and f.didRepair==nil)
    assert(f.player.primary==hammer and f.player.secondary==saw)
    assert(hammer.container==f.inventory and saw.container==f.inventory)
end
-- Actual native Wear constructor/complete displaces the prior full-hat slot;
-- world cleanup returns the exact mask and torch and rewears that original item.
for _,editor in ipairs({true,false})do
    local f,primary,secondary,torch,mask,body=prep(editor,false,false,true)
    drive(f,body)
    assert(f.player:getWornItems():contains(mask) and not f.player:getWornItems():contains(f.helmet),'native mask did not displace original helmet')
    f.start(body);f.dispatch(body,'perform');drive(f)
    assert(f.player.primary==primary and f.player.secondary==secondary,'mask cleanup changed independent previous grips')
    assert(torch.container==f.source and mask.container==f.source,'borrowed welding equipment did not return exactly')
    assert(math.abs(torch:getCurrentUsesFloat()-(1-torchUseDelta))<0.00001
        and math.abs(torch:getActualWeight()-(torchWeight-(torchWeight-torchEmptyWeight)*torchUseDelta))<0.00001,'native torch fuel or weight changed')
    assert(f.player:getWornItems():contains(f.helmet) and not f.player:getWornItems():contains(mask),'original displaced headwear was not restored')
end
-- Host's exact Started receipt is captured while current. Its terminal may
-- follow native Done; complete is not dispatched on the client in this model.
for _,editor in ipairs({true,false})do
    local f,primary,secondary,hammer,saw,body=prep(editor,false,true)
    drive(f,body);f.start(body)
    body.toolkitNativeTransaction,body.toolkitNativeKind=117,'ISMoveablesAction'
    f.acknowledge(body,'started')
    assert(body:complete()) -- authoritative server mutation, no client lifecycle
    f.dispatch(body,'perform')
    f.acknowledge(body,'completed')
    drive(f)
    assert(f.player.primary==primary and f.player.secondary==secondary,'exact Host receipt did not restore previous grips')
    assert(hammer.container==f.source and saw.container==f.source,'exact Host receipt did not return borrowed tools')
end
for _,editor in ipairs({true,false})do
    local f,primary,secondary,torch,mask,body=prep(editor,false,true,true)
    drive(f,body);f.start(body)
    body.toolkitNativeTransaction,body.toolkitNativeKind=117,'ISMoveablesAction'
    f.acknowledge(body,'started');assert(body:complete());f.dispatch(body,'perform');f.acknowledge(body,'completed')
    drive(f)
    assert(f.player.primary==primary and f.player.secondary==secondary and f.player:getWornItems():contains(f.helmet),
        'Host wardrobe receipts did not restore previous exact equipment')
    assert(torch.container==f.source and mask.container==f.source,'Host wardrobe receipts did not return borrowed welding equipment')
end
-- Host replicates the scrapped object's removal before native Done. The exact
-- Started receipt retains only this owned body; no local complete callback or
-- queue disappearance is treated as success, and its reader survives.
for _,metal in ipairs({true,false})do
    local f,primary,secondary,tool,second,body,_,props=prep(false,false,true,metal)
    local t=f.env.PZSurvivorToolkit
    f.env.ISInventoryPaneContextMenu.readItem(f.book(998,f.inventory),0)
    local tail=f.queue.queue[#f.queue.queue]
    drive(f,body);f.start(body)
    body.toolkitNativeTransaction,body.toolkitNativeKind=117,'ISMoveablesAction'
    f.acknowledge(body,'started');assert(body:complete());props.removed=true
    assert(not body:isValid(),'native removed target remained valid')
    assert(f.queue.current==body and f.queue.toolkitCancel==body,'native removed-target stop discarded the admitted queue')
    f.remove(body);f.queue:tick()
    assert(f.queue.current==body and tool.container==f.inventory,'pending terminal was inferred from target removal')
    f.acknowledge(body,'completed');f.queue:tick();drive(f,tail)
    assert(f.queue.current==tail and tool.container==f.source and second.container==f.source,'completed removed-target body lost returns or independent reader')
    assert(f.player.primary==primary and f.player.secondary==secondary,'removed-target terminal did not restore previous grips')
    if metal then assert(f.player:getWornItems():contains(f.helmet),'removed-target terminal lost prior headwear')end
end

-- After an admitted Host body loses its target, an opt-out suppresses its
-- optional cleanup while the original completion still owns its queue tail.
do
    local f,_,_,hammer,saw,body,_,props=prep(false,false,true)
    f.env.ISInventoryPaneContextMenu.readItem(f.book(998,f.inventory),0)
    local tail=f.queue.queue[#f.queue.queue]
    drive(f,body);f.start(body)
    body.toolkitNativeTransaction,body.toolkitNativeKind=117,'ISMoveablesAction'
    f.acknowledge(body,'started')
    f.controls.enabled=false
    assert(body:complete());props.removed=true
    assert(not body:isValid() and f.queue.toolkitCancel==body,'opt-out discarded the in-flight native body')
    f.remove(body);f.acknowledge(body,'completed');f.queue:tick();drive(f,tail)
    assert(f.queue.current==tail and hammer.container==f.inventory and saw.container==f.inventory,
        'opt-out lost the independent tail or returned a borrowed tool')
end
-- Removal by somebody else can end this action without a successful terminal.
-- It never earns world outputs/automatic equipment returns or replays scrap.
do
    local f,_,_,hammer,saw,body,_,props=prep(false,false,true)
    drive(f,body);f.start(body)
    body.toolkitNativeTransaction,body.toolkitNativeKind=117,'ISMoveablesAction'
    f.acknowledge(body,'started');props.removed=true
    assert(not body:isValid());f.remove(body);f.acknowledge(body,'canceled');f.queue:tick();drive(f)
    assert(not props.scrapped and hammer.container==f.inventory and saw.container==f.inventory,
        'foreign removal/canceled terminal manufactured outputs or successful returns')
end
-- Missing authority and actual player movement retain native abort/reset.
for _,abort in ipairs({'no-receipt','movement'})do
    local f,_,_,hammer,saw,body,_,props=prep(false,false,true)
    drive(f,body);f.start(body)
    body.toolkitNativeTransaction,body.toolkitNativeKind=117,'ISMoveablesAction'
    if abort=='movement'then f.acknowledge(body,'started');f.controls.moving=true end
    props.removed=true;assert(not body:isValid())
    assert(not f.queue.current and #f.queue.queue==0 and hammer.container==f.inventory and saw.container==f.inventory,
        'unsupported removed-target episode suppressed native abort')
end
-- A later accepted primary choice keeps priority before its native action
-- starts; independent secondary restoration and both source returns still run.
for _,editor in ipairs({true,false})do
    local f,primary,secondary,hammer,saw,body=prep(editor,false)
    drive(f,body)
    local selected=f.tool(995,'Base.Spoon',f.inventory)
    f.env.ISInventoryPaneContextMenu.OnPrimaryWeapon({selected},0)
    local explicit=f.queue.queue[#f.queue.queue]
    assert(explicit.Type=='ISEquipWeaponAction' and explicit.item==selected)
    f.start(body);f.dispatch(body,'perform')
    drive(f,explicit)
    assert(f.player.primary==nil and f.player.secondary==secondary,'older cleanup overrode a newer primary request')
    assert(hammer.container==f.source and saw.container==f.source,'new primary request blocked independent borrowed returns')
    drive(f)
    assert(f.player.primary==selected and f.player.secondary==secondary,'new primary request did not execute natively')
end
-- Reselecting the borrowed tool itself retains that exact hand/location;
-- the independent secondary loan still restores and returns normally.
do
    local f,_,secondary,hammer,saw,body=prep(true,false)
    drive(f,body)
    f.env.ISInventoryPaneContextMenu.OnPrimaryWeapon({hammer},0)
    f.start(body);f.dispatch(body,'perform');drive(f)
    assert(f.player.primary==hammer and hammer.container==f.inventory,'explicit retained tool was returned or displaced')
    assert(f.player.secondary==secondary and saw.container==f.source,'retained primary blocked independent secondary return')
end
-- A full borrowed origin keeps exact tools in root and publishes the
-- existing failed-return notice while independent native work still completes.
do
    local f,primary,secondary,hammer,saw,body=prep(true,false)
    local t=f.env.PZSurvivorToolkit
    local book=f.book(996,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    drive(f,body);f.start(body);f.dispatch(body,'perform');f.source.room=false
    drive(f,nil,true)
    assert(f.player.primary==primary and f.player.secondary==secondary)
    assert(hammer.container==f.inventory and saw.container==f.inventory,'refused native returns changed tool locations')
    local notices=t.ActionQueueExecution.blockedReturns(f.player)
    assert(#notices==2 and f.player.readItem==book,'failed returns disappeared or discarded independent work')
end
-- No complete callback is an unresolved outcome. ForceReequip cannot invent a
-- cancellation, body success, location return or world output from queue loss.
do
    local f,_,_,hammer,saw,body=prep(true,false)
    f.controls.force=true;drive(f,body);f.start(body)
    f.phase(body,'perform');f.remove(body)
    f.env.PZSurvivorToolkit.ActionQueueLifecycle.reset(f.queue)
    f.queue:onCompleted(body)
    drive(f)
    assert(f.player.primary==hammer and f.player.secondary==saw and hammer.container==f.inventory and saw.container==f.inventory,
        'unwitnessed native outcome gained ForceReequip or return authority')
end
-- Ordinary native Stop earns no automatic equipment or location restoration,
-- including when movement ends or the old option remains enabled.
for _,optOut in ipairs({true,false})do
    local f,primary,secondary,hammer,saw,body=prep(false,false)
    f.controls.force=true;drive(f,body);f.start(body);f.controls.moving=true
    f.phase(body,'stop');f.remove(body)
    assert(not f.queue.current and #f.queue.queue==0)
    local function delayed() f.queue:tick() end
    delayed()
    assert(#f.queue.queue==0,'ForceReequip interrupted ongoing movement')
    f.controls.enabled=not optOut;f.controls.moving=false
    delayed()
    drive(f)
    assert(f.player.primary==hammer and f.player.secondary==saw,'ordinary stop restored prior grips')
    assert(hammer.container==f.inventory and saw.container==f.inventory,'ordinary cancellation returned borrowed tool locations')
end
-- R10 uses the unchanged stock selector, toPlayerInventory, equipWeapon and
-- fuel body together. equipWeapon's transferIfNeeded runs while the can is
-- still in the worn bag; the owned preparation must not submit that pickup twice.
-- Only Java movement/path APIs are modeled; this is not a live Host check.
local canScripts=nativeText(NativeActionRoot..'/../scripts/generated/items/normal.txt')
local function refuel(editor,context,partial,kind,held,queued,siphon,batch)
    local take=siphon~=nil
    local bodyType=take and 'ISTakeGasolineFromVehicle' or 'ISAddGasolineToVehicle'
    kind=kind or 'PetrolCan'
    local script=assert(canScripts:match('item '..kind..'%s*(%b{})'))
    local capacity=assert(tonumber(script:match('Capacity%s*=%s*([%d%.]+)')))
    local f=create(batch and batch.hostRebind==true,{p4=false,carried=true,queue=editor,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,
        beforeQueueLoad=function(e,native,nativeFunction)
            e.triggerEvent=function()end;e.sendEquip=function()end
            e.PZSurvivorToolkit.Settings.automaticRestoration=function()return true end
            e.PZSurvivorToolkit.Settings.forceReequip=function()return false end
            e.Fluid={Petrol='Petrol'}
            native('client/Vehicles/TimedActions/ISPathFindAction.lua')
            native('shared/Vehicles/TimedActions/ISAddGasolineToVehicle.lua')
            native('shared/Vehicles/TimedActions/ISTakeGasolineFromVehicle.lua')
            e.ZomboidGlobals={EquippedOrWornEncumbranceMultiplier=1}
            native('client/Vehicles/ISUI/ISVehiclePartMenu.lua')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
            if not CleanUIInventoryContextMenuSource then
                nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')
            end
            e.ISMoveableSpriteProps={}
            nativeFunction('shared/Moveables/ISMoveableSpriteProps.lua','function ISMoveableSpriteProps:walkToAndEquip(')
            if queued or batch then
                e.ISMoveableCursor={}
                e.ISBuildingObject={tryBuild=function()end}
                e.ISDisassembleMenu={}
                e.ISBBQMenu={}
                native('shared/Moveables/ISMoveablesAction.lua')
                nativeFunction('client/ISUI/ISDisassembleMenu.lua','function ISDisassembleMenu.disassemble(')
            end
        end})
    local e,p,q=f.env,f.player,f.queue
    f.client=batch and batch.hostRebind==true
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    local scrap=e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local canInRoot=held or take and (siphon.canHand or siphon.canRoot)
    local canOrigin=canInRoot and f.inventory or f.source
    local can=f.tool(981,'Base.'..kind,canOrigin)
    local initial=take and 0 or capacity
    local fluid={amount=initial,getAmount=function(self)return self.amount end,getCapacity=function()return capacity end,
        getFreeCapacity=function(self)return capacity-self.amount end,isEmpty=function(self)return self.amount==0 end,
        contains=function(self,kind)return kind==e.Fluid.Petrol and self.amount>0 end,
        adjustAmount=function(self,amount)self.amount=amount end,
        addFluid=function(self,kind,amount)assert(kind==e.Fluid.Petrol);self.amount=self.amount+amount end}
    can.getFluidContainer=function()return fluid end
    can.hasTag=function(_,tag)return tag==e.ItemTag.PETROL end
    can.syncItemFields=function(self)self.synced=true end
    local hoseOrigin=take and (siphon.hoseHand or siphon.hoseRoot)and f.inventory or f.source
    local hose=take and f.tool(986,'Base.RubberHose',hoseOrigin)
    if hose then
        local hoseScript=assert(canScripts:match('item RubberHose%s*(%b{})'))
        assert(hoseScript:find('base:siphongas',1,true),'native hose lost its siphoning tag')
        hose.hasTag=function(_,tag)return tag==e.ItemTag.SIPHON_GAS end
        hose.getFluidContainer=function()end
    end
    local primary=held=='primary' and can or f.tool(982,'Base.Pen',f.inventory)
    local secondary=held=='secondary' and can or f.tool(983,'Base.Pencil',f.inventory)
    if take then
        if siphon.emptyHands then primary,secondary=nil,nil end
        if siphon.canHand=='primary'then primary=can elseif siphon.canHand=='secondary'then secondary=can end
        if siphon.hoseHand=='primary'then primary=hose elseif siphon.hoseHand=='secondary'then secondary=hose end
    end
    if primary then primary.getFluidContainer=primary.getFluidContainer or function()end end
    p.primary,p.secondary=primary,secondary
    p.isEquipped=function(self,item)return item==self.primary or item==self.secondary or item==f.bag end
    p.isEquippedClothing=function(_,item)return item==f.bag end
    p.getClothingItem_Back=function()return f.bag end
    f.bag.isEquipped=function()return true end
    f.bag.hasTag=function()return false end
    p.getWornItems=function()
        local values=f.list({{getLocation=function()return 'Back'end,getItem=function()return f.bag end}})
        values.contains=function(_,item)return item==f.bag end
        values.getItem=function(_,slot)if slot=='Back'then return f.bag end end
        return values
    end
    p.hasFullInventory=function()return false end
    p.getFreeInventoryCapacity=function()return 100 end
    p.stopOrTriggerSound=function()end
    p.getPathFindBehavior2=function()return {pathToVehicleArea=function()end,cancel=function()end,reset=function()end}end
    f.inventory.getAllEvalRecurse=function(_,predicate)return f.list(predicate(can)and{can}or{})end
    f.inventory.containsEvalRecurse=function(_,predicate)return predicate(can)end
    f.inventory.getFirstEvalRecurse=function(_,predicate)if predicate(can)then return can end end
    f.inventory.getFirstTagRecurse=function(_,tag)if hose and hose:hasTag(tag)then return hose end end
    e.VehicleUtils={getItems=function()return {},{[e.ItemTag.SIPHON_GAS]=hose and {hose}or nil}end}
    local second,secondFluid,third,thirdFluid,unavailable,unavailableFluid,alternateSource,foreignSource
    if queued or batch then
        local secondOrigin=batch and batch.secondHeld and f.inventory or f.source
        second=f.tool(985,'Base.PetrolCan',secondOrigin)
        secondFluid={amount=initial}
        for key,value in pairs(fluid)do if key~='amount'then secondFluid[key]=value end end
        second.getFluidContainer=function()return secondFluid end
        second.hasTag=can.hasTag;second.syncItemFields=can.syncItemFields
        f.inventory.getAllEvalRecurse=function(_,predicate)
            local values={}
            for _,item in ipairs({can,second})do if predicate(item)then values[#values+1]=item end end
            return f.list(values)
        end
        f.inventory.containsEvalRecurse=function(_,predicate)return predicate(can)or predicate(second)end
        if batch then
            f.inventory.contains=function(_,item,recursive)
                return item.container==f.inventory or recursive==true and item.container
                    and item.container:getOutermostContainer()==f.inventory
            end
            if batch.secondHeld then
                if take then secondary=second;p.secondary=second else primary=second;p.primary=second end
            end
        end
    end
    if batch and batch.skipUnavailable then
        alternateSource={}
        for key,value in pairs(f.source)do alternateSource[key]=value end
        local otherBag=f.tool(988,'Base.Bag_Schoolbag',f.inventory)
        otherBag.class='InventoryContainer'
        otherBag.IsInventoryContainer=function()return true end
        otherBag.getInventory=function()return alternateSource end
        otherBag.getItemContainer=otherBag.getInventory
        otherBag.getWeightReduction=function()return 0 end
        alternateSource.owner=otherBag
        foreignSource={}
        for key,value in pairs(f.source)do foreignSource[key]=value end
        foreignSource.owner=nil;foreignSource.parent=f.world;foreignSource.kind='shelves'
        local function extra(id,origin)
            local item=f.tool(id,'Base.PetrolCan',origin)
            local content={amount=initial}
            for key,value in pairs(fluid)do if key~='amount'then content[key]=value end end
            item.getFluidContainer=function()return content end
            item.hasTag=can.hasTag;item.syncItemFields=can.syncItemFields
            return item,content
        end
        third,thirdFluid=extra(987,alternateSource)
        unavailable,unavailableFluid=extra(989,f.source)
        f.inventory.getAllEvalRecurse=function(_,predicate)
            local values={}
            for _,item in ipairs({can,unavailable,second,third})do
                if f.inventory:contains(item,true)and predicate(item)then values[#values+1]=item end
            end
            return f.list(values)
        end
        assert(f.inventory:contains(third,true)and not f.source:contains(third)
            and alternateSource~=f.source and alternateSource:getContainingItem()==otherBag,
            'alternate carried bag was collapsed into the first source')
    end
    local vehicle={getSquare=function()return f.origin end,isEngineStarted=function()return false end,
        transmitPartModData=function(self)self.transmits=(self.transmits or 0)+1 end}
    local start=take and (partial and 3 or 20)or (partial and 97 or 20)
    if batch and partial then start=take and capacity+3 or 100-capacity-3 end
    local part={amount=start,getVehicle=function()return vehicle end,getId=function()return 'GasTank'end,
        getArea=function()return 'GasTank'end,getContainerCapacity=function()return 100 end,
        getContainerContentAmount=function(self)return self.amount end,
        setContainerContentAmount=function(self,amount)self.amount=amount end}
    vehicle.getPartById=function(_,id)if id=='GasTank'then return part end end
    if queued or batch then
        -- The shared boundary deliberately omits World by default. Load its
        -- unchanged production module here, then run its actual startup hook.
        local worldPath=ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueWorld.lua'
        local chunk=assert(loadfile(worldPath));setfenv(chunk,e);chunk()
        for _,callback in ipairs(f.events.OnGameStart or {})do callback()end
        assert(e.ISMoveableCursor.toolkitQueueInstalled,'actual World startup was not installed')
    end
    if batch then
        local selected=unavailable and {can,unavailable,second,third}or {can,second}
        local callback=take and e.ISVehiclePartMenu.onTakeFuelNew or e.ISVehiclePartMenu.onAddFuelNew
        callback(nil,part,selected,nil,0)
        local book=f.book(984,f.inventory)
        e.ISInventoryPaneContextMenu.readItem(book,0)
        local tail=q.queue[#q.queue]
        local starts,originalStart,nativeRemaining={},f.start
        if batch.hostRebind then
            local originalDispatch=f.dispatch
            f.dispatch=function(action,phase)
                local result=originalDispatch(action,phase)
                if action.Type==bodyType and phase=='perform'then f.acknowledge(action,'completed')end
                return result
            end
        end
        local function replaceQueuedItem(old)
            local content={}
            for key,value in pairs(old:getFluidContainer())do content[key]=value end
            local canonical=f.tool(old:getID(),old:getFullType(),old:getContainer())
            canonical.getFluidContainer=function()return content end
            canonical.hasTag=old.hasTag;canonical.syncItemFields=old.syncItemFields;canonical.synced=old.synced
            old.container=nil
            if p.primary==old then p.primary=canonical end
            if p.secondary==old then p.secondary=canonical end
            -- ActionManager.replaceObjectInQueuedActions recursively rewrites
            -- table VALUES. Native Java userdata, functions and table keys are
            -- opaque; a cached FluidContainer is not an InventoryItem match.
            local seen={}
            local function visit(owner)
                if seen[owner]then return end
                seen[owner]=true
                for key,value in pairs(owner)do
                    if value==old then owner[key]=canonical
                    elseif type(value)=='table'and type(rawget(value,'class'))~='string' then visit(value)end
                end
            end
            for _,action in ipairs(q.queue)do visit(action)end
            local probe={current=old,[old]=true}
            visit(probe)
            assert(probe.current==canonical and probe[old]and not probe[canonical],
                'modeled native value replacement unexpectedly rewrote userdata keys')
            return canonical,content
        end
        p.faceThisObject=function()end
        f.start=function(action)
            if action.Type==bodyType then
                starts[#starts+1]={item=action.item,tankStart=action.tankStart,itemStart=action.itemStart}
                assert(action.item.container==f.inventory and (take and p.secondary==action.item or not take and p.primary==action.item),
                    'native All body began before its exact pickup and equip')
                originalStart(action)
                if batch.hostRebind then
                    action.toolkitNativeTransaction=30+#starts
                    action.toolkitNativeKind=bodyType
                    f.acknowledge(action,'started')
                    assert(e.PZSurvivorToolkit.ActionQueueAcknowledgements.capture(action),'native Host fuel Started receipt was not admitted')
                    -- Authoritative server mutation only; no client complete
                    -- lifecycle is manufactured. The client then sees new
                    -- canonical items before its native perform continuation.
                    assert(action:complete())
                    if #starts==1 then
                        local oldCan,oldSecond=can,second
                        local cached=action.fluidCont
                        can,fluid=replaceQueuedItem(oldCan)
                        second,secondFluid=replaceQueuedItem(oldSecond)
                        assert(action.item==can and action.fluidCont==cached and cached~=can:getFluidContainer(),
                            'native item rebind incorrectly refreshed the cached FluidContainer')
                        assert(action.otherItems[1]==second and second~=oldSecond and second:getID()==oldSecond:getID(),
                            'native queued value rebind lost the selected canonical item')
                    end
                end
                if unavailable and #starts==1 then
                    nativeRemaining=assert(action.otherItems)
                    assert(nativeRemaining[1]==unavailable,'unavailable can was filtered before the native continuation')
                    -- The player loses this later selected can only after the
                    -- click-time IDs and native remaining list were captured.
                    unavailable.container=foreignSource
                end
                -- Installed IsoGameCharacter updates a finishing SP action,
                -- calls perform, then complete. Preserve that order: the real
                -- final fuel update pays before runAgain creates its next body.
                action.action.getJobDelta=function()return 1 end
                action:update()
            else
                originalStart(action)
                if batch.hostRebind and action.Type=='ISReadABook'then
                    assert(action:complete()) -- Authoritative reader effect, no client complete lifecycle.
                end
            end
        end
        drive(f,tail)
        local secondPaid=partial and 3 or capacity
        local total=capacity+secondPaid+(third and capacity or 0)
        local expected=third and {can,second,third}or {can,second}
        assert(#starts==#expected,'native All did not skip exactly the unavailable selected can')
        for index,item in ipairs(expected)do
            assert((starts[index].item==item or batch.hostRebind and starts[index].item:getID()==item:getID()) and starts[index].itemStart==initial
                and starts[index].tankStart==start+(take and -capacity or capacity)*(index-1),
                'native All continuation lost exact IDs or the paid live baseline')
        end
        assert(part.amount==start+(take and -total or total)
            and fluid.amount==initial+(take and capacity or -capacity)
            and secondFluid.amount==initial+(take and secondPaid or -secondPaid),
            'native All lost, duplicated or repaid fuel')
        assert(can.container==canOrigin and second.container==(batch.secondHeld and f.inventory or f.source),
            'native All failed to return a borrowed can or moved an unborrowed can: firstRoot='..tostring(can.container==f.inventory)
                ..' secondRoot='..tostring(second.container==f.inventory)..' heldSecond='..tostring(p.primary==second or p.secondary==second)
                ..' tailCurrent='..tostring(q.current==tail))
        local canMoves,secondMoves=0,0
        for _,effect in ipairs(f.effects)do
            if effect.item==can or batch.hostRebind and effect.item:getID()==can:getID()then canMoves=canMoves+1
            elseif effect.item==second or batch.hostRebind and effect.item:getID()==second:getID()then secondMoves=secondMoves+1 end
        end
        assert(canMoves==2 and secondMoves==(batch.secondHeld and 0 or 2),'native All replayed a pickup or return')
        if third then
            assert(third.container==alternateSource and thirdFluid.amount==0 and third.synced,
                'recursive native continuation lost the third can or its distinct bag origin')
            assert(#nativeRemaining==0,'native continuation left selected candidates unvisited')
            assert(unavailable.container==foreignSource and unavailableFluid.amount==initial and not unavailable.synced,
                'skipped unavailable can was consumed, returned or rebound')
            local thirdMoves,unavailableMoves=0,0
            for _,effect in ipairs(f.effects)do
                if effect.item==third then thirdMoves=thirdMoves+1 elseif effect.item==unavailable then unavailableMoves=unavailableMoves+1 end
            end
            assert(thirdMoves==2 and unavailableMoves==0,'unearned skipped-can return or repeated third-can transfer')
            assert(#e.PZSurvivorToolkit.ActionQueueSettlement.blockedReturns(p)==0,'skipped unavailable can minted a return debt')
        end
        assert(vehicle.transmits==((f.client or take)and #expected or #expected*2),'native All repeated its paid body or suppressed native fuel synchronization')
        assert(p.primary==primary and p.secondary==secondary,'native All changed the exact original grips')
        if take then assert(hose.container==hoseOrigin,'context Take All failed to return the hose')end
        assert(q.current==tail and p:getWornItems():contains(f.bag),'native All lost the independent reader or worn bag')
        assert((editor and #selected==(third and 4 or 2))or(not editor and #selected==0),'All selector changed its established list ownership')
        drive(f)
        assert(p.readItem==book and p.readCount==1,'native All skipped or replayed independent reading')
        return
    end
    if queued then
        e.ISVehiclePartMenu.onAddGasoline(p,part)
        e.ISVehiclePartMenu.onAddGasoline(p,part)
        assert(#q.queue==2 and q.current.Type=='ISQueueActionsAction','fuel clicks expanded before deferred selection')
        local book=f.book(984,f.inventory)
        e.ISInventoryPaneContextMenu.readItem(book,0)
        local tail=q.queue[#q.queue]
        local starts,originalStart={},f.start
        f.start=function(action)
            if action.Type=='ISAddGasolineToVehicle'then
                starts[#starts+1]={item=action.item,tankStart=action.tankStart,itemStart=action.itemStart}
                assert(p.primary==action.item and action.item.container==f.inventory,'queued fuel body lost its paid preparation')
            end
            originalStart(action)
        end
        drive(f,tail)
        assert(#starts==2 and starts[1].item==can and starts[2].item==second
            and starts[1].tankStart==start and starts[2].tankStart==start+capacity
            and starts[1].itemStart==capacity and starts[2].itemStart==capacity,
            'actual deferred selector did not observe the first paid fuel completion')
        assert(part.amount==start+capacity*2 and fluid.amount==0 and secondFluid.amount==0
            and can.synced and second.synced and vehicle.transmits==2,'queued native bodies lost or replayed fuel')
        assert(can.container==f.source and second.container==f.source and p.primary==primary and p.secondary==secondary,
            'queued single-can restoration lost an origin or prior grip')
        assert(q.current==tail and p:getWornItems():contains(f.bag),'queued fuel restoration lost the independent reader or worn bag')
        drive(f)
        assert(p.readItem==book and p.readCount==1,'queued fuel skipped or replayed independent reading')
        return
    end
    local callback
    if take then callback=context and e.ISVehiclePartMenu.onTakeFuelNew or e.ISVehiclePartMenu.onTakeGasoline
    else callback=context and e.ISVehiclePartMenu.onAddFuelNew or e.ISVehiclePartMenu.onAddGasoline end
    local wrapped=scrap.bindRefuel(callback,context,take)
    assert(wrapped~=callback,'single-can native fuel binding was not qualified')
    if context then wrapped(nil,part,nil,can,0)else wrapped(p,part)end
    local body,pickups
    pickups=0
    for _,action in ipairs(q.queue)do
        if action.Type==bodyType then body=action end
        if action.Type=='ISInventoryTransferAction'and action.item==can and action.destContainer==f.inventory then pickups=pickups+1 end
    end
    assert(body and body.item==can and body.part==part and body.tankStart==start,'native fuel body lost the selected can or paid baseline')
    assert(pickups==(canInRoot and 0 or 1),'stock pickup/equip composition duplicated the same can transfer')
    if take then
        local hosePickups=0
        for _,action in ipairs(q.queue)do
            if action.Type=='ISInventoryTransferAction'and action.item==hose and action.destContainer==f.inventory then hosePickups=hosePickups+1 end
        end
        assert(hosePickups==((hoseOrigin==f.source)and 1 or 0),'siphon borrowed an unneeded hose or duplicated its pickup')
    end
    local book=f.book(984,f.inventory)
    e.ISInventoryPaneContextMenu.readItem(book,0)
    local tail=q.queue[#q.queue]
    for _=1,40 do
        local action=q.current
        if not action or action==body then break end
        if action.Type=='ISPathFindAction'then
            action.action.setPathfinding=function()end;action.action.setAllowedWhileDraggingCorpses=function()end
        end
        f.start(action)
        if action.Type=='ISQueueActionsAction'then action:update();if action.action and action.action.forced then f.dispatch(action,'perform')end
        else f.dispatch(action,'perform')end
    end
    assert(q.current==body and can.container==f.inventory,'fuel began before the exact native pickup')
    if take then
        assert(p.secondary==can and p.primary==hose,
            'native siphon preparation used the wrong exact hands')
        assert(hose.container==f.inventory,'siphon lost its hose before the native action')
    else assert(p.primary==can,'fuel began before the exact native equip')end
    assert(part.amount==start and fluid.amount==initial,'preparation spent fuel before the native body')
    local rejectedFullCan=0
    if take and siphon.refuseFullCan then
        -- Java's current capacity check accepts the empty can but refuses it
        -- after filling; the unchanged native transfer validates the return.
        f.source.hasRoomFor=function(_,actor,item)
            item=item or actor
            if item==can and fluid.amount>initial then rejectedFullCan=rejectedFullCan+1;return false end
            return true
        end
        assert(f.source:hasRoomFor(p,can),'empty can did not fit before native filling')
    end
    f.start(body)
    if take and siphon.disableRestoration then
        e.PZSurvivorToolkit.Settings.automaticRestoration=function()return false end
    end
    f.dispatch(body,'perform')
    if take and siphon.disableRestoration then
        local releases={}
        for _,action in ipairs(q.queue) do
            if action.Type=='ISUnequipAction' then releases[#releases+1]=action.item end
        end
        assert(#releases==2 and releases[1]==can and releases[2]==hose,
            'disabled restoration intercepted native siphon releases')
        drive(f)
        assert(not p.primary and not p.secondary and can.container==f.inventory and hose.container==f.inventory
            and p.readItem==book and p.readCount==1,'disabled restoration changed the native outcome')
        return
    end
    if take then
        for _,queuedAction in ipairs(q.queue) do
            assert(queuedAction.Type~='ISUnequipAction' or queuedAction.item~=can and queuedAction.item~=hose,
                'native release would run after automatic siphon restoration')
        end
    end
    drive(f,tail,take and siphon.refuseFullCan)
    local paid=partial and 3 or capacity
    assert(part.amount==start+(take and -paid or paid) and fluid.amount==initial+(take and paid or -paid) and can.synced and vehicle.transmits==1,
        'native single-can completion did not conserve the actual paid fuel')
    assert(p.primary==primary and p.secondary==secondary,'fuel cleanup changed independent prior grips: '..tostring(siphon and siphon.name)..'/'..tostring(editor)..'/'..tostring(context))
    if take and siphon.refuseFullCan then
        local notices=e.PZSurvivorToolkit.ActionQueueSettlement.blockedReturns(p)
        assert(rejectedFullCan>0 and can.container==f.inventory,'refused full can was lost or bypassed native admission')
        assert(#notices==1 and notices[1].itemId==can:getID()and notices[1].state=='blocked',
            'full-can native refusal lost its exact visible return notice')
        local canMoves,hoseMoves=0,0
        for _,effect in ipairs(f.effects)do
            if effect.item==can then canMoves=canMoves+1 elseif effect.item==hose then hoseMoves=hoseMoves+1 end
        end
        assert(canMoves==1 and hoseMoves==2,'refused can replayed a transfer or blocked the independent hose return')
    else assert(can.container==canOrigin,'earned fuel can did not return to its exact origin')end
    if take then assert(hose.container==hoseOrigin,'siphon returned an unborrowed hose or lost its exact origin')end
    assert(p:getWornItems():contains(f.bag)and q.current==tail,'fuel cleanup displaced the bag or lost independent reading')
    drive(f)
    assert(p.readItem==book and p.readCount==1,'independent reading was skipped or replayed')
    if take and siphon.refuseFullCan then
        assert(part.amount==start-paid and fluid.amount==initial+paid and vehicle.transmits==1,
            'failed full-can return repaid or replayed fuel while independent reading completed')
    end
end
for _,editor in ipairs({true,false})do
    for _,context in ipairs({true,false})do
        refuel(editor,context,false)
        refuel(editor,context,true,'JerryCan')
        refuel(editor,context,false,nil,'primary')
        refuel(editor,context,false,nil,'secondary')
    end
end
refuel(true,false,false,nil,nil,true)
-- Both B42.23 menus equip the can in secondary and a hose in primary.
for _,editor in ipairs({true,false})do
    for _,context in ipairs({true,false})do
        for _,scenario in ipairs({
            {name='bag-can-and-hose'},
            {name='empty-hands',emptyHands=true},
            {name='root-hose',hoseRoot=true},
            {name='root-can',canRoot=true},
            {name='hose-already-primary',hoseHand='primary'},
            {name='can-already-secondary',canHand='secondary'},
            {name='can-from-primary',canHand='primary'},
            {name='hose-from-secondary',hoseHand='secondary'},
            {name='crossed-hands',canHand='primary',hoseHand='secondary'},
        })do refuel(editor,context,false,nil,nil,nil,scenario)end
        refuel(editor,context,true,'JerryCan',nil,nil,{name='partial'})
        refuel(editor,context,false,nil,nil,nil,{name='full-can-origin-refused',refuseFullCan=true})
    end
end
refuel(true,true,false,nil,nil,nil,{name='native-cleanup',disableRestoration=true})
-- All menus hand their ordered private list to unchanged native nextItem /
-- runAgain. Include an originally held later can and a partial second payment.
for _,editor in ipairs({true,false})do
    for _,take in ipairs({false,true})do
        local siphon=take and {name='all'}or nil
        refuel(editor,true,false,nil,nil,nil,siphon,{})
        refuel(editor,true,true,nil,nil,nil,siphon,{secondHeld=true})
    end
end
-- Lose a selected later item after dispatch; the native recursive chain skips
-- it and returns only paid cans, including one from another carried bag.
refuel(true,true,false,nil,nil,nil,nil,{skipUnavailable=true})
-- Host packets replace current/selected item values but leave cached fluid
-- references and userdata map keys intact before the native continuation.
refuel(true,true,false,nil,nil,nil,nil,{hostRebind=true})
-- Stock ashes clearing borrows a live CLEAR_ASHES tool through world-menu
-- equip. Execute that producer and ISClearAshes unchanged; only the Java world
-- list/removal and Host delivery are modeled here, not a live multiplayer run.
local function prepAshes(editor,client,grip,emptySecondary)
    local controls={enabled=true,force=false}
    local f=create(client,{p4=false,carried=true,queue=editor,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,
        beforeQueueLoad=function(e,native,nativeFunction)
            e.triggerEvent=function()end;e.sendEquip=function()end
            e.ISMoveableSpriteProps={}
            e.PZSurvivorToolkit.Settings.automaticRestoration=function()return controls.enabled end
            e.PZSurvivorToolkit.Settings.forceReequip=function()return controls.force end
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.onClearAshes = function(')
            if not CleanUIInventoryContextMenuSource then
                nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')
            end
            native('shared/TimedActions/ISClearAshes.lua')
        end})
    local e,p=f.env,f.player
    f.client=client;f.controls=controls
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    local scrap=e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local primary=f.tool(1881,'Base.Pen',f.inventory)
    local secondary=not emptySecondary and f.tool(1882,'Base.Pencil',f.inventory)or nil
    local tool=f.tool(1883,'Base.Broom',grip and f.inventory or f.source)
    tool.hasTag=function(_,tag)return tag==e.ItemTag.CLEAR_ASHES end
    tool.getCondition=function()return 10 end
    if grip=='primary'then primary=tool elseif grip=='secondary'then secondary=tool end
    p.primary,p.secondary=primary,secondary
    p.isEquipped=function(self,item)return self.primary==item or self.secondary==item end
    p.faceThisObject=function(_,object)assert(object and object.class=='IsoObject')end
    p.SetVariable=function()end
    e.BuildingHelper={getShovelAnim=function(item)assert(item==tool);return 'Shovel'end}
    -- The stock full-menu predicate is local. The extracted unchanged callback
    -- receives exactly that lexical predicate, as in the other world fixtures.
    e.predicateClearAshes=function(item)return not item:isBroken()and item:hasTag(e.ItemTag.CLEAR_ASHES)end
    f.inventory.getFirstEvalRecurse=function(_,predicate)
        if (tool.container==f.inventory or tool.container==f.source)and predicate(tool)then return tool end
    end
    e.luautils.walkAdj=function(actor,square)assert(actor==p and (square==f.origin or square==f.adjacent));return true end
    local function pile(square)
        local object={class='IsoObject',square=square}
        object.getSquare=function(self)return self.square end
        object.getObjectIndex=function(self)return square.ashes==self and 0 or -1 end
        object.getSprite=function()return {getName=function()return 'floors_burnt_01_1'end}end
        square.ashes=object
        square.getObjects=function()
            local list=f.list(square.ashes and {square.ashes}or{})
            list.remove=function(_,removed)
                assert(removed==object,'native ashes completion removed a replacement pile')
                if square.ashes==removed then square.ashes=nil;object.removals=(object.removals or 0)+1 end
            end
            return list
        end
        square.transmitRemoveItemFromSquare=function(_,removed)
            assert(removed==object and p.primary==tool and tool.container==f.inventory,
                'native ashes completion ran before its exact tool preparation')
            object.transmits=(object.transmits or 0)+1
        end
        return object
    end
    f.newAshes=pile
    local ashes=pile(f.origin)
    local original=e.ISWorldObjectContextMenu.onClearAshes
    scrap.installAshes()
    assert(e.ISWorldObjectContextMenu.onClearAshes~=original,'reviewed native ashes producer was not bound')
    -- Native ISWorldObjectContextMenuLogic registers addGetUpOption with the
    -- worldobjects target and player/ashes arguments; onGetUpAndThen forwards
    -- that same callback shape after its native get-up preparation.
    e.ISWorldObjectContextMenu.onClearAshes({},0,ashes)
    local body,pickups=nil,0
    for _,action in ipairs(f.queue.queue)do
        if action.toolkitWorldOperation=='clearAshes'then body=action end
        if action.Type=='ISInventoryTransferAction'and action.item==tool and action.destContainer==f.inventory then pickups=pickups+1 end
    end
    assert(body and body.Type=='ISQueueActionsAction'and pickups==(grip and 0 or 1),
        'native ashes selection lost its exact-target gate or duplicated tool pickup')
    f.ashes,f.ashTool=ashes,tool
    return f,primary,secondary,tool,body
end
local function beginAshBody(f,gate)
    drive(f,gate);f.start(gate);gate:update()
    assert(gate.action.forced,'native ashes target gate did not finish')
    f.dispatch(gate,'perform')
    local body=f.queue.current
    assert(body and body.Type=='ISClearAshes'and body.ashes==f.ashes,
        'native ashes target gate lost the selected body or exact pile')
    return body
end
local function ashReader(f)
    local book=f.book(1884,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    return book,f.queue.queue[#f.queue.queue]
end
local function checkAshReader(f,book,tail)
    assert(f.queue.current==tail,'ashes cleanup discarded independent reading')
    if f.client then assert(tail:complete())end
    drive(f)
    assert(f.player.readItem==book and f.player.readCount==1,'ashes skipped or replayed independent reading')
end
local function ashMoves(f,tool)
    local count=0
    for _,effect in ipairs(f.effects)do if effect.item==tool then count=count+1 end end
    return count
end
for _,editor in ipairs({true,false})do
for _,grip in ipairs({false,'primary','secondary'})do
for _,emptySecondary in ipairs({false,true})do
    local f,primary,secondary,tool,body=prepAshes(editor,false,grip,emptySecondary)
    local book,tail=ashReader(f)
    body=beginAshBody(f,body);f.start(body)
    assert(body:isValid()and f.player.primary==tool and tool.container==f.inventory
        and not f.ashes.transmits,'ashes body started without stock preparation or paid early')
    f.dispatch(body,'perform');drive(f,tail)
    assert(f.ashes.removals==1 and f.ashes.transmits==1 and not f.origin.ashes,
        'native ashes completion omitted or replayed world removal')
    assert(tool.container==(grip and f.inventory or f.source)and ashMoves(f,tool)==(grip and 0 or 2)
        and f.player.primary==primary and f.player.secondary==secondary,
        'ashes completion lost tool ownership or exact original grips')
    checkAshReader(f,book,tail)
end
end
end
-- A queued second click must re-evaluate the exact saved object after cleanup.
-- Clearing a different pile proceeds; the same or a replaced pile is skipped.
for _,editor in ipairs({true,false})do
for _,client in ipairs({false,true})do
for _,selection in ipairs({'different','same','replaced'})do
    local f,primary,secondary,tool,first=prepAshes(editor,client)
    local second=selection=='same'and f.ashes or f.newAshes(f.adjacent)
    f.env.ISWorldObjectContextMenu.onClearAshes({},0,second)
    if selection=='replaced'then f.newAshes(f.adjacent)end
    local replacement=f.adjacent.ashes
    local book,tail=ashReader(f)
    local bodies,originalStart={},f.start
    f.start=function(action)
        if action.Type=='ISClearAshes'then bodies[#bodies+1]=action.ashes end
        originalStart(action)
        if client and action.Type=='ISClearAshes'then
            action.toolkitNativeTransaction,action.toolkitNativeKind=119+#bodies,'ISClearAshes'
            f.acknowledge(action,'started');assert(action:complete())
        end
    end
    if client then
        local originalDispatch=f.dispatch
        f.dispatch=function(action,phase)
            local result=originalDispatch(action,phase)
            if action.Type=='ISClearAshes'and phase=='perform'then f.acknowledge(action,'completed')end
            return result
        end
    end
    drive(f,tail)
    assert(#bodies==(selection=='different'and 2 or 1)and bodies[1]==f.ashes
        and f.ashes.removals==1 and (selection~='different'or second.removals==1),
        'ashes series repeated a paid pile or lost a distinct saved target')
    if selection=='replaced'then assert(f.adjacent.ashes==replacement and not replacement.transmits,
        'deferred ashes selection removed a replacement pile')end
    assert(tool.container==f.source and f.player.primary==primary and f.player.secondary==secondary
        and ashMoves(f,tool)==(selection=='different'and 4 or 2),'ashes series lost exact return/equipment ownership')
    checkAshReader(f,book,tail)
end
end
end
-- A pile may be replaced while native pickup/equip is already paid. The
-- target gate unwinds those preparations without running the stale body.
for _,editor in ipairs({true,false})do
    local f,primary,secondary,tool,gate=prepAshes(editor,false)
    local book,tail=ashReader(f)
    drive(f,gate)
    assert(tool.container==f.inventory and f.player.primary==tool,'ash target gate ran before preparation')
    local replacement=f.newAshes(f.origin)
    drive(f,tail)
    assert(not f.ashes.transmits and not replacement.transmits and f.origin.ashes==replacement
        and tool.container==f.source and ashMoves(f,tool)==2
        and f.player.primary==primary and f.player.secondary==secondary,
        'stale ashes body removed a replacement or stranded earned preparation')
    checkAshReader(f,book,tail)
end
-- Stock ISClearAshes never stores .weapon, so its native validator alone
-- cannot detect losing or breaking the selected tool after paid preparation.
for _,editor in ipairs({true,false})do
for _,failure in ipairs({'lost','broken'})do
    local f,_,_,tool,gate=prepAshes(editor,false)
    local book,tail=ashReader(f)
    drive(f,gate)
    if failure=='lost'then
        tool.container=nil;f.player.primary=nil
    else
        tool.isBroken=function()return true end
        tool.getCondition=function()return 0 end
    end
    local bodies,originalStart=0,f.start
    f.start=function(action)
        if action.Type=='ISClearAshes'then bodies=bodies+1 end
        originalStart(action)
    end
    drive(f,tail)
    assert(bodies==0 and not f.ashes.transmits and not f.ashes.removals and f.origin.ashes==f.ashes,
        'missing/broken prepared ash tool reached the unguarded native body')
    if failure=='lost'then assert(tool.container==nil,'ashes cleanup resurrected a lost tool')
    else assert(tool:isBroken()and tool:getCondition()==0,'ashes cleanup repaired a broken tool')end
    checkAshReader(f,book,tail)
end
end
-- Restoration opt-out retires optional cleanup, while a queued native click
-- still executes for its saved pile and live tool. A lost tool cannot turn the
-- same deferred selection into the native body's unguarded bare-hand fallback.
for _,editor in ipairs({true,false})do
for _,lost in ipairs({false,true})do
    local f,primary,secondary,tool=prepAshes(editor,false)
    local second=f.newAshes(f.adjacent)
    f.env.ISWorldObjectContextMenu.onClearAshes({},0,second)
    local selection=f.queue.queue[#f.queue.queue]
    local book,tail=ashReader(f)
    drive(f,selection)
    assert(f.ashes.removals==1 and tool.container==f.source and f.player.primary==primary,
        'first ash operation did not settle before later opt-out')
    f.controls.enabled=false
    if lost then tool.container=nil end
    drive(f,tail)
    assert(second.removals==(not lost and 1 or nil)and f.adjacent.ashes==(lost and second or nil),
        'queued ashes opt-out lost the native click or accepted its missing tool')
    assert(tool.container==(not lost and f.inventory or nil)and f.player.primary==(not lost and tool or primary)
        and f.player.secondary==secondary and ashMoves(f,tool)==(lost and 2 or 3),
        'opt-out minted an optional return or changed unrelated equipment')
    checkAshReader(f,book,tail)
end
end
-- Host world replication may arrive before Done and its authenticated terminal.
-- Native isValid deliberately does not inspect the pile; disappearance alone
-- cannot be treated as this action's completion or authorize an early return.
for _,editor in ipairs({true,false})do
for _,grip in ipairs({false,'primary','secondary'})do
    local f,primary,secondary,tool,body=prepAshes(editor,true,grip)
    local book,tail=ashReader(f)
    body=beginAshBody(f,body);f.start(body)
    body.toolkitNativeTransaction,body.toolkitNativeKind=118,'ISClearAshes'
    f.acknowledge(body,'started')
    assert(body:complete()) -- authority effect, no local completion lifecycle
    assert(body:isValid()and not f.origin.ashes,'native ashes validity/removal contract changed')
    f.dispatch(body,'perform')
    local cleanup=f.queue.current
    if grip=='primary'then
        assert(cleanup==tail and tool.container==f.inventory and ashMoves(f,tool)==0,
            'already-held ash tool manufactured restoration effects')
    else
        assert(cleanup and cleanup~=tail and cleanup.Type=='ISQueueActionsAction'
            and cleanup:waitToStart()and cleanup:waitToStart()and tool.container==f.inventory
            and f.player.primary==tool and not f.player.readItem,
            'replicated ashes removal earned cleanup before the exact terminal')
    end
    f.acknowledge(body,'completed');drive(f,tail)
    assert(f.ashes.transmits==1 and f.ashes.removals==1 and tool.container==(grip and f.inventory or f.source)
        and f.player.primary==primary and f.player.secondary==secondary,
        'Host ashes terminal lost its paid removal, tool ownership or independent grips')
    checkAshReader(f,book,tail)
end
end
-- Native Stop and a canceled receipt never earn a return, including when
-- somebody else has already removed the same pile or ForceReequip is enabled.
for _,client in ipairs({false,true})do
for _,editor in ipairs({true,false})do
for _,force in ipairs({false,true})do
for _,grip in ipairs({false,'primary','secondary'})do
    local f,primary,secondary,tool,body=prepAshes(editor,client,grip)
    f.controls.force=force
    ashReader(f)
    body=beginAshBody(f,body);f.start(body)
    if client then
        body.toolkitNativeTransaction,body.toolkitNativeKind=119,'ISClearAshes'
        f.acknowledge(body,'started')
    end
    f.origin.ashes=nil
    f.phase(body,'stop');f.remove(body)
    if client then f.acknowledge(body,'canceled')end
    f.queue:tick()
    f.queue:tick()
    drive(f)
    local expectedSecondary=secondary
    if grip=='secondary'then expectedSecondary=nil end
    assert(not f.ashes.transmits and not f.ashes.removals and tool.container==f.inventory and ashMoves(f,tool)==(grip and 0 or 1)
        and f.player.primary==tool and f.player.secondary==expectedSecondary
        and not f.player.readItem and not f.queue.current,
        'canceled ashes manufactured payment or automatically restored borrowed gear')
end
end
end
end
string.contains=originalContains
if TestCoverage then TestCoverage('source-contract','passed')end
print('PASS ash clearing, chopping/scything/bush series, furniture repair/dismantling and vehicle fuel add/take chains: paid outcomes, exact returns, independent grips/editor, later intent and guarded cancellation')
