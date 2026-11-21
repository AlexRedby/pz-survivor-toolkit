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
local function prep(editor,empty,client,metal,repairRoll,bush)
    local controls={enabled=true,force=false,moving=false}
    local f=create(client==true,{p4=false,carried=true,queue=editor,cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,beforeQueueLoad=function(e,native,nativeFunction)
        e.triggerEvent=function()end;e.sendEquip=function()end
        e.PZSurvivorToolkit.Settings.automaticRestoration=function()return controls.enabled end
        e.PZSurvivorToolkit.Settings.forceReequip=function()return controls.force end
        nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
        nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
        if not CleanUIInventoryContextMenuSource then nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')end
        if bush then
            native('shared/TimedActions/ISRemoveBush.lua')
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
        e.WeaponCategory={AXE='axe'}
        e.addSound=function()end
        e.ZombRand=function()return 0 end
        hammer.getScriptItem=function()return {containsWeaponCategory=function()return true end}end
        hammer.getCondition=function()return 10 end
        local function plot(square)
            local object={getProperties=function()return {has=function()return true end}end}
            object.getSprite=function()return object end
            square.plant=object
            square.getObjects=function()return f.list({square.plant})end
            square.transmitRemoveItemFromSquare=function(_,removed)
                assert(removed==object and p.primary==hammer,'cut executed with the wrong item')
                square.plant=nil
            end
            square.AddWorldInventoryItem=function()end
            return square
        end
        local first,second=plot(f.origin),plot(f.adjacent)
        local function cut(square)e.ISWorldObjectContextMenu.doRemovePlant(p,square,false)end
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
        assert(not t.ActionQueueClothing.matchesWearBinding(observedWear),'CleanUI receipt broadened generic Wear binding')
        local unrelated=e.ISWearClothing:new(p,saw,50);unrelated.isValid=observedWear.isValid
        assert(not t.ActionQueuePolicy.inspect(unrelated),'copied CleanUI validator gained generic queue edit permission')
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
            f.dispatch(a,'perform')
        end
        end
    end
    error('world restore did not settle')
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
-- the object. With the option enabled only the prepared grips are restored.
do
    local f,primary,secondary,hammer,saw,body=prep(false,false,false,false,0)
    f.controls.force=true
    drive(f,body);f.start(body);f.phase(body,'stop');f.remove(body)
    local ticks=f.events.OnTick
    ticks[#ticks]()
    drive(f)
    assert(f.parts==1 and f.world.health==50 and f.didRepair==nil)
    assert(f.player.primary==primary and f.player.secondary==secondary)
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
-- Real ordinary stop pays no location/clothing debt. The optional hands-only
-- continuation waits for stationary state and rechecks opt-out before enqueue.
for _,optOut in ipairs({true,false})do
    local f,primary,secondary,hammer,saw,body=prep(false,false)
    f.controls.force=true;drive(f,body);f.start(body);f.controls.moving=true
    f.phase(body,'stop');f.remove(body)
    assert(not f.queue.current and #f.queue.queue==0)
    local ticks=f.events.OnTick
    local delayed=ticks[#ticks]
    delayed()
    assert(#f.queue.queue==0,'ForceReequip interrupted ongoing movement')
    f.controls.enabled=not optOut;f.controls.moving=false
    delayed()
    drive(f)
    if optOut then assert(f.player.primary==hammer and f.player.secondary==saw,'late opt-out was ignored')
    else assert(f.player.primary==primary and f.player.secondary==secondary,'ordinary stop did not restore prior grips')end
    assert(hammer.container==f.inventory and saw.container==f.inventory,'ordinary cancellation returned borrowed tool locations')
end
string.contains=originalContains
if TestCoverage then TestCoverage('source-contract','passed')end
print('PASS bush series, furniture repair and dismantling: paid outcomes, exact returns, independent grips/editor, later intent and guarded cancellation')
