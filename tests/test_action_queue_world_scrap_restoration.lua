-- Source-backed native transfer/equip/world-body composition. World routing and
-- Java delivery use the shared test boundary; this is not a live Host check.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','World scrap restoration requires --game or --native-action-root.')end
    return
end
local originalContains=string.contains
string.contains=originalContains or function(value,part)return value:find(part,1,true)~=nil end
local create,nativeText,drive,modelClothing=assert(loadfile(ProjectRoot..'/tests/support/world_restoration.lua'))()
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
    local saw,wornSlots
    if metal then
        local locations=e.ItemBodyLocation
        local slot=locations.FULL_HAT
        wornSlots=modelClothing(f)
        local maskSlot=locations.MASK_FULL
        -- Model the three exclusive relationships declared in BodyLocations.lua.
        local headwear={[slot]=true,[maskSlot]=true,[locations.HAT]=true}
        local function exclusive(left,right)
            return left~=right and headwear[left]==true and headwear[right]==true
        end
        local group={getLocation=function(_,location)return headwear[location] or location==locations.SHIRT end,
            isMultiItem=function()return false end,isExclusive=function(_,left,right)return exclusive(left,right) end}
        p.getBodyLocationGroup=function()return group end
        p.setWornItem=function(_,location,item)
            for occupied in pairs(wornSlots)do
                if exclusive(location,occupied) then wornSlots[occupied]=nil end
            end
            wornSlots[location]=item
        end
        saw=f.clothing(994,'Base.WeldingMask',maskSlot,f.source)
        f.helmet=f.clothing(997,'Base.Hat_CrashHelmetFULL',slot)
        wornSlots[slot]=f.helmet
        p.getHumanVisual=function()return {getHairModel=function()return 'Short'end}end
        hammer.class='DrainableComboItem';hammer.usesFloat=1
        hammer.getCategory=function()return 'Drainable'end
        hammer.getCurrentUsesFloat=function(self)return self.usesFloat end
        hammer.getCurrentUses=function(self)return math.floor(self.usesFloat/torchUseDelta+0.00001)end
        hammer.getWeight=function(self)return torchEmptyWeight+(torchWeight-torchEmptyWeight)*self.usesFloat end
        hammer.getActualWeight=hammer.getWeight;hammer.getUnequippedWeight=hammer.getWeight
        local originalTag=hammer.hasTag
        hammer.hasTag=function(self,tag)return tag==e.ItemTag.BLOW_TORCH or originalTag(self,tag)end
    else
        saw=f.tool(994,'Base.Saw')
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
        local replica=f.clothing(saw:getID(),saw:getFullType(),saw:getBodyLocation())
        assert(validation(observedWear)==(client==true),'CleanUI stale-item branch changed its native mode semantics')
        local scoped=t.ActionQueuePolicy.inspect(observedWear)
        assert(not t.ActionQueueClothing.ordinaryClothing(observedWear,true)
            and(not scoped or scoped.edit==nil and scoped.unknownOutputs==true),
            'stale mismatched garment gained clothing edit authority')
        -- Both objects can still report the root. Read its current references
        -- explicitly, even when ID, type, and body slot are indistinguishable.
        local recursive,rootItem=f.inventory.getItemById,f.inventory.getItemWithID
        local bodyGroup,visual=p.getBodyLocationGroup,p.getHumanVisual
        local slot=saw:getBodyLocation()
        local head=e.ItemBodyLocation.FULL_HAT
        local worn=wornSlots[head];wornSlots[head]=nil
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
        wornSlots[head]=worn;replica.container=nil;saw.container=location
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
local Placement=assert(loadfile(ProjectRoot..'/tests/support/queued_cursor.lua'))()

-- Stock chopping pays during animation events, not complete(). Model only the
-- Java tree hit/removal; execute the installed callback and body unchanged.
local function prepChop(editor,emptySecondary,client,held,manual)
    local controls={force=false}
    local f=create(client==true,{p4=false,carried=true,queue=editor,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,
        beforeQueueLoad=function(e,native,nativeFunction)
            e.triggerEvent=function()end;e.sendEquip=function()end
            e.PZSurvivorToolkit.Settings.forceReequip=function()return controls.force end
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.doChopTree = function(')
            if manual then
                nativeFunction('shared/luautils.lua','function luautils.walkAdj(')
                nativeFunction('shared/luautils.lua','luautils.getCorrectSquareForWall = function(')
                nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.onChopTree = function(')
                native('server/BuildingObjects/ISBuildingObject.lua')
                native('server/BuildingObjects/ISChopTreeCursor.lua')
            end
            if not CleanUIInventoryContextMenuSource then
                nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')
            end
            e.ISMoveableSpriteProps={}
            nativeFunction('shared/Moveables/ISMoveableSpriteProps.lua','function ISMoveableSpriteProps:walkToAndEquip(')
            nativeFunction('shared/Moveables/ISMoveableSpriteProps.lua','function ISMoveableSpriteProps:hasScrapTool(')
            native('shared/TimedActions/ISChopTreeAction.lua')
            if manual then Placement.load(e,native,nativeFunction)end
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
    if manual then
        e.IsoFlagType={collideN='collideN',collideW='collideW'}
        e.showDebugInfoInChat=function()end
        f.origin.has=function()return false end
    else
        e.luautils.walkAdj=function(actor,square,adjacent)
            assert(actor==p and (square==f.origin or square==f.adjacent)and adjacent==true);return true
        end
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
    if manual then
        Placement.withGrip(f,drive,axe,'primary',f.origin,e.ISWorldObjectContextMenu.onChopTree,nil,p,tree)
    else
        e.ISWorldObjectContextMenu.doChopTree(p,tree)
    end
    local body,pickups
    pickups=0
    for _,action in ipairs(f.queue.queue)do
        if action.Type=='ISChopTreeAction'then body=action end
        if action.Type=='ISInventoryTransferAction'and action.item==axe and action.destContainer==f.inventory then pickups=pickups+1 end
    end
    assert(body and body.tree==tree,'chop producer changed its exact tree')
    assert(pickups==(held and 0 or 1),manual and 'tree cursor queued a second axe transfer'
        or 'chop producer duplicated native axe selection/pickup')
    return f,primary,secondary,axe,body
end
do
    local f,_,secondary,axe=prepChop(true,false,false,false,true)
    local book=f.book(966,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    drive(f)
    assert(f.tree.hits==2 and f.tree.index==-1 and f.strain==2,'manual axe overlap altered chopping')
    assert(#f.effects==1 and axe.container==f.inventory and f.player.primary==axe and f.player.secondary==secondary,
        'chopping returned the manual axe or changed its grip')
    assert(f.player.readItem==book and f.player.readCount==2,'chop cursor lost the independent reader')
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
-- Stock complete() returns true regardless of the animation's result.
-- Deliver a premature SP finish to check that the standing tree earns no return.
do
    local f,_,secondary,axe,body=prepChop(true,false)
    local book=f.book(966,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    local tail=f.queue.queue[#f.queue.queue]
    drive(f,body);f.start(body);body:animEvent('ChopTree',nil)
    f.dispatch(body,'perform');drive(f,tail)
    assert(f.tree.hits==1 and f.tree.index==0 and not body.action.forced
        and axe.container==f.inventory and f.player.primary==axe and f.player.secondary==secondary,
        'early native completion on a standing tree earned an axe return')
    drive(f)
    assert(f.player.readItem==book and f.player.readCount==1,'early chop completion lost the independent reader')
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
for _,manual in ipairs({false,true})do
    local f,primary,secondary,axe,body=prepChop(manual,false,true,false,manual)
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
    assert(axe.container==(manual and f.inventory or f.source) and f.player.primary==(manual and axe or primary)
        and f.player.secondary==secondary and f.queue.current==tail,
        'Host chopping terminal lost the selected axe, exact grips or independent reader')
    assert(tail:complete());drive(f)
    assert(f.player.readItem==book and f.player.readCount==(manual and 2 or 1),'Host chopping skipped or replayed its independent reader')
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
local function prepScythe(editor,hand,client,manual)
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
            if manual then
                Placement.load(e,native,nativeFunction)
                nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.onScytheGrass = function(')
            end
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
        local square=manual and x==0 and y==0 and f.origin
            or {getX=function()return x end,getY=function()return y end,getZ=function()return 0 end}
        square.grass=true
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
    f.nativeScytheCreate=cursor.create
    scrap.installPlants()
    return f,primary,secondary,cutter,cursor,squares,ripe,immature
end
local function manualMowing(f,cutter,square)
    local e=f.env
    e.IsoUtils={DistanceTo=function(x,y,otherX,otherY)return math.sqrt((x-otherX)^2+(y-otherY)^2)end}
    e.getCell=function()return {getGridSquare=function(_,x,y,z)return e.getSquare(x,y,z)end}end
    Placement.withGrip(f,drive,cutter,'primary',square,e.ISWorldObjectContextMenu.onScytheGrass,f.player,cutter)
end
for _,editor in ipairs({false,true})do
    local f,_,secondary,cutter,_,squares,ripe=prepScythe(editor,true,false,true)
    local square=squares['0:0']
    manualMowing(f,cutter,square)
    local book=f.book(990,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    drive(f)
    assert(not square.grass and ripe.harvested and f.grassSynced==3,'manual hand scythe overlap altered mowing')
    local moves=0
    for _,effect in ipairs(f.effects)do if effect.item==cutter then moves=moves+1 end end
    assert(moves==1 and cutter.container==f.inventory and f.player.primary==cutter and f.player.secondary==secondary,
        'mowing returned the manual cutter or changed its grip')
    assert(f.player.readItem==book and f.player.readCount==2,'mowing cursor lost the independent reader')
end

-- The approach keeps the native cursor identity after an equip override.
-- Mowing then uses stock equip and leaves the borrowed cutter in hand.
do
    local f,_,_,cutter,cursor,squares=prepScythe(true)
    local e=f.env
    local scrap=e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local wrapper,native=e.ISScytheGrassCursor.create,f.nativeScytheCreate
    assert(wrapper~=native and scrap.nativeScytheCreate(wrapper)==native and not scrap.nativeScytheCreate(native),
        'scythe approach did not recognize exactly the installed cursor wrapper')

    local menu=e.ISInventoryPaneContextMenu
    local equip,calls=menu.equipWeapon,0
    menu.equipWeapon=function(...)
        calls=calls+1
        return equip(...)
    end
    assert(scrap.nativeScytheCreate(wrapper)==native,'scythe approach lost its cursor after equip override')
    cursor:create(0,0,0,false,nil)
    drive(f)
    assert(calls==1 and not squares['0:0'].grass and cutter.container==f.inventory
        and f.player.primary==cutter and f.player.secondary==cutter,
        'scythe equip override did not complete native mowing with the tool still equipped')

    e.ISScytheGrassCursor.create=function(...)return wrapper(...)end
    assert(not scrap.nativeScytheCreate(wrapper) and not scrap.nativeScytheCreate(cursor.create),
        'scythe approach accepted a stale or foreign cursor wrapper')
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
-- The selected scythe occupied only primary before the native menu
-- borrowed the other slot. Once another secondary replaces the extra grip,
-- a redundant one-hand equip would be rejected by the native action.
for _,late in ipairs({false,true})do
    local f,_,secondary,cutter,cursor,squares=prepScythe(true)
    f.source:DoRemoveItem(cutter)
    f.inventory:AddItem(cutter)
    f.player.primary=cutter
    cursor:create(0,0,0,false,nil)
    local skipped
    if late then
        local body
        for _,action in ipairs(f.queue.queue)do if action.Type=='ISScything'then body=action end end
        drive(f,assert(body))
        secondary=f.tool(979,'Base.Screwdriver',f.inventory)
        f.beforeAllocation('ISEquipWeaponAction',cutter,function(row)
            skipped=row
            f.player.secondary=secondary
        end)
    end
    local book=f.book(990,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    drive(f)
    assert(not late or skipped and not skipped.action,'redundant scythe grip reached native allocation')
    assert(not squares['0:0'].grass and f.player.primary==cutter and f.player.secondary==secondary
        and f.player.readItem==book and f.player.readCount==1,'temporary scythe grip displaced a hand or blocked reading')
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
-- A secondary choice made after primary restoration must win over the
-- continuation, even if the secondary equip has already been queued.
for _,choice in ipairs({'queued','late','moved','activation','pistol'})do
    local f,primary,secondary,cutter,cursor,squares=prepScythe(true)
    if choice=='pistol'then
        secondary=f.weapon(976,'Base.Hammer','Bat')
        f.player.secondary=secondary
    end
    cursor:create(0,0,0,false,nil)
    local body
    for _,action in ipairs(f.queue.queue)do if action.Type=='ISScything'then body=action end end
    assert(body,'scything body missing before split-grip restoration')
    drive(f,body);f.start(body);f.dispatch(body,'perform')
    local cleanup=f.queue.current
    assert(cleanup and cleanup.Type=='ISQueueActionsAction','scything cleanup missing')
    f.start(cleanup);cleanup:update()
    assert(cleanup.action.forced,'scything cleanup did not schedule its first grip')
    f.dispatch(cleanup,'perform')
    local firstGrip=f.queue.current
    assert(firstGrip and firstGrip.Type=='ISEquipWeaponAction'and firstGrip.primary and firstGrip.item==primary,
        'scything cleanup did not restore primary first')
    f.start(firstGrip);f.dispatch(firstGrip,'perform')
    assert(not squares['0:0'].grass and f.player.primary==primary and not f.player.secondary
        and cutter.container==f.inventory,'scything cleanup overtook the secondary choice checkpoint')

    local menu=f.env.ISInventoryPaneContextMenu
    local selected=f.tool(974,'Base.Screwdriver',f.inventory)
    local skipped
    if choice~='queued'then
        local expectedPrimary,expectedSecondary=primary,selected
        if choice=='moved'then expectedPrimary,expectedSecondary=secondary,nil end
        if choice=='pistol'then expectedPrimary,expectedSecondary=f.weapon(977,'Base.Pistol','Handgun'),nil end
        if choice=='activation'then
            expectedSecondary=nil
            secondary.isActivated=function()error('forced activation reached native Equip')end
        end
        f.beforeAllocation('ISEquipWeaponAction',secondary,function(row)
            skipped=row
            if choice=='activation'then row.alwaysTurnOn=true
            else f.player.primary,f.player.secondary=expectedPrimary,expectedSecondary end
        end)
        local book=f.book(990,f.inventory)
        menu.readItem(book,0)
        drive(f)
        assert(skipped and not skipped.action and f.player.primary==expectedPrimary and f.player.secondary==expectedSecondary,
            'queued scythe cleanup replaced the new hand choice '..choice)
        assert(cutter.container==f.source and f.player.readItem==book and f.player.readCount==1,
            'late grip choice blocked the cutter return or independent reader')
    else
        menu.OnSecondWeapon({selected},0)
        local explicit=f.queue.queue[#f.queue.queue]
        assert(explicit.Type=='ISEquipWeaponAction'and not explicit.primary and explicit.item==selected,
            'native menu did not queue the new secondary choice')
        local book=f.book(990,f.inventory)
        menu.readItem(book,0)
        drive(f,explicit)
        assert(f.queue.current==explicit and f.player.primary==primary and not f.player.secondary
            and cutter.container==f.source,'the older secondary grip ran or the cutter return was lost')
        drive(f)
        assert(f.player.primary==primary and f.player.secondary==selected and f.player.readItem==book and f.player.readCount==1,
            'the new secondary choice disrupted the restored primary or independent reader')
    end
end
-- Client native Done can precede the terminal acknowledgement. The unchanged
-- body pays on the modeled authority, while cleanup waits for exact completion.
for _,manual in ipairs({false,true})do
    local f,primary,secondary,cutter,cursor,squares=prepScythe(false,manual,true,manual)
    if manual then manualMowing(f,cutter,squares['0:0'])
    else cursor:create(0,0,0,false,nil)end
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
        and f.player.primary==cutter and f.player.secondary==(manual and secondary or cutter),
        'Host scything restored equipment before its terminal acknowledgement')
    f.acknowledge(body,'completed');drive(f,tail)
    assert(cutter.container==(manual and f.inventory or f.source) and f.player.primary==(manual and cutter or primary)
        and f.player.secondary==secondary and f.queue.current==tail,
        'Host scything terminal lost the selected cutter, exact grips or independent reader')
    assert(tail:complete());drive(f)
    assert(f.player.readItem==book and f.player.readCount==(manual and 2 or 1),'Host scything lost its independent reader')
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
-- A manual same-slot or exclusive Wear queued after mask removal supersedes
-- the helmet restore. Check before the manual Wear can replace that helmet.
local function checkWeldingWear(editor, typeName, location, when)
    local f,primary,secondary,torch,mask,body,cleanup=prep(editor,false,false,true)
    local p,q=f.player,f.queue
    local locations=f.env.ItemBodyLocation
    local slot=locations.FULL_HAT
    drive(f,body)
    assert(p:getWornItem(locations.MASK_FULL)==mask and p:getWornItem(slot)==nil,
        'welding mask did not displace the full helmet')
    f.start(body);f.dispatch(body,'perform')
    drive(f,cleanup)
    assert(q.current==cleanup,'welding cleanup was lost after scrap')
    f.start(cleanup);cleanup:update()
    assert(cleanup.action.forced,'welding cleanup did not schedule mask removal')
    f.dispatch(cleanup,'perform')
    local release=q.current
    assert(release and release.Type=='ISUnequipAction' and release.item==mask,'native mask removal was not next')
    f.start(release);f.dispatch(release,'perform')
    assert(p:getWornItem(locations.MASK_FULL)==nil and mask.container==f.inventory,
        'native mask removal did not free the borrowed mask for return')

    local selectedSlot=locations[location]
    local selected=f.clothing(999,typeName,selectedSlot)
    local expectedHelmet=selectedSlot==locations.SHIRT and f.helmet or nil
    local skipped,book
    if when=='worn' then
        p:setWornItem(selectedSlot,selected)
    elseif when=='before-start' then
        -- The restore is queued but has not entered the native action yet.
        book=f.book(1000,f.inventory)
        f.env.ISInventoryPaneContextMenu.readItem(book,0)
        f.beforeAllocation('ISWearClothing',f.helmet,function(row)
            skipped=row
            p:setWornItem(selectedSlot,selected)
        end)
    else
        f.env.ISInventoryPaneContextMenu.wearItem(selected,0)
        local explicit=q.queue[#q.queue]
        assert(explicit.Type=='ISWearClothing' and explicit.item==selected,'native menu did not queue the selected clothing')
        drive(f,explicit)
        assert(q.current==explicit and p:getWornItem(slot)==expectedHelmet,
            'wrong helmet restoration before wearing '..typeName)
    end
    drive(f)
    assert(p.primary==primary and p.secondary==secondary and torch.container==f.source and mask.container==f.source,
        'the clothing choice blocked independent hand restoration or borrowed returns')
    if book then
        assert(skipped and not skipped.action and p.readItem==book and p.readCount==1,
            'late headwear choice allocated the stale Wear or lost independent reading')
        skipped:begin()
        assert(not skipped.action and not q.current,'late begin revived a refused helmet restoration')
    end
    assert(p:getWornItem(selectedSlot)==selected,'the selected clothing did not remain worn: '..typeName)
    if selectedSlot~=slot then
        assert(p:getWornItem(slot)==expectedHelmet,'wrong helmet restoration after wearing '..typeName)
    end
end
for _,editor in ipairs({true,false})do
    checkWeldingWear(editor,'Base.Hat_CrashHelmetFULL_Black','FULL_HAT','queued')
    checkWeldingWear(editor,'Base.Shirt_Denim','SHIRT','queued')
    for _,when in ipairs({'queued','worn','before-start'}) do
        checkWeldingWear(editor,'Base.Hat_BaseballCap','HAT',when)
    end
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
-- The old primary may be replicated while both borrowed tools are in hand.
-- A stale inventory index must not put an unrelated or moved item in its place.
for _,replacement in ipairs({'proxy','different-type','moved'}) do
    local f,primary,secondary,hammer,saw,body=prep(true,false,true)
    drive(f,body);f.start(body)
    body.toolkitNativeTransaction,body.toolkitNativeKind=117,'ISMoveablesAction'
    f.acknowledge(body,'started');assert(body:complete());f.dispatch(body,'perform')
    primary.container=nil
    local kind=replacement=='different-type' and 'Base.Pencil' or primary:getFullType()
    local current=f.tool(primary:getID(),kind,f.inventory)
    if replacement=='moved' then
        current.container=f.source
        local lookup=f.inventory.getItemById
        f.inventory.getItemById=function(self,id)
            if id==current:getID() then return current end
            return lookup(self,id)
        end
    end
    f.acknowledge(body,'completed');drive(f)
    if replacement=='proxy' then
        assert(f.player.primary==current and hammer.container==f.source,'Host lost the replicated previous item')
    else
        assert(f.player.primary==hammer and hammer.container==f.inventory,'invalid replacement displaced the tool')
    end
    assert(f.player.secondary==secondary and saw.container==f.source,'primary replacement blocked the other hand')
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
-- Once the first cleanup leaves the queue, the pending click alone must
-- keep subsequent tool selection deferred, even when its own pile is gone.
do
    local f,primary,secondary,tool=prepAshes(true,false)
    local clear=f.env.ISWorldObjectContextMenu.onClearAshes
    clear({},0,f.ashes)
    local pending=f.queue.queue[#f.queue.queue]
    drive(f,pending)
    assert(#f.queue.queue==1 and f.queue.current==pending and f.ashes.removals==1 and tool.container==f.source,
        'expected only the repeated click to remain after returning the broom')
    local nextPile=f.newAshes(f.adjacent)
    clear({},0,nextPile)
    local queued=f.queue.queue[2]
    assert(#f.queue.queue==2 and f.queue.current==pending and queued.Type=='ISQueueActionsAction'
        and queued.toolkitWorldOperation=='clearAshes','selected the next broom before the pending click ran')
    local book,tail=ashReader(f)
    drive(f,tail)
    assert(f.ashes.removals==1 and nextPile.removals==1 and tool.container==f.source and ashMoves(f,tool)==4
        and f.player.primary==primary and f.player.secondary==secondary,
        'chained selection replayed the cleared pile or lost the next sweep and tool return')
    checkAshReader(f,book,tail)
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
print('PASS ash clearing, chopping/scything/bush series and furniture repair/dismantling: paid outcomes, exact returns, independent grips/editor, later intent and guarded cancellation')
