-- Stock menu callbacks and timed actions, real Toolkit Settlement and cleanup.
-- Java inventory, metadata transport and fishing UI are explicit offline bounds.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Fishing requires installed game Lua.')end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
-- Explicit Java binary32 boundary; the production proof calls native
-- PZMath.clampFloat and the stock body calls native drainable setters/getters.
local function single(value)
    if value==0 then return 0 end
    local _,exponent=math.frexp(math.abs(value))
    local step=2^(exponent-24)
    local scaled=value/step;local integer=math.floor(scaled)
    local fraction=scaled-integer
    if fraction>0.5 or fraction==0.5 and integer%2~=0 then integer=integer+1 end
    return integer*step
end
local lineDeltas={['Base.FishingLine']=0.1,['Base.Twine']=0.2,['Base.PremiumFishingLine']=0.25}
local drainableScripts
if NativeReadText then drainableScripts=NativeReadText(NativeActionRoot..'/../scripts/generated/items/drainable.txt')
else
    local file=assert(io.open(NativeActionRoot..'/../scripts/generated/items/drainable.txt'))
    drainableScripts=file:read('*a');file:close()
end
for kind,delta in pairs(lineDeltas)do
    local name=assert(kind:match('Base%.(.*)'))
    local block=assert(drainableScripts:match('item '..name..'%s*(%b{})'))
    assert(tonumber(block:match('UseDelta%s*=%s*([%d%.]+)'))==delta
        and block:find('base:fishingline',1,true),'native fishing line item cost changed '..kind)
end
local function drainable(item,kind,last)
    local delta=single(assert(lineDeltas[kind]))
    item.class='DrainableComboItem';item.useDelta=delta
    item.uses=last and 1 or math.floor(single(1/delta))
    item.getUseDelta=function(self)return self.useDelta end
    item.getCurrentUses=function(self)return self.uses end
    item.getCurrentUsesFloat=function(self)return single(self.uses*self.useDelta)end
    item.setUsedDelta=function(self,value)
        local narrowed=math.min(1,math.max(0,single(value)))
        self.uses=math.floor(single(narrowed/self.useDelta)+0.5)
    end
    return item
end
local function fixture(editor,method,options)
    options=options or {}
    local f=create(options.client==true,{p4=false,carried=true,queue=editor,belt=options.hotbar,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,
        beforeQueueLoad=function(e,native,nativeFunction)
            e.triggerEvent=function()end;e.sendEquip=function()end
            for _,name in ipairs({'addLure','removeLure','changeHook','changeLine'})do
                nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.'..name..' = function(',CleanUIInventoryContextMenuSource)
            end
            for _,name in ipairs({'AIAttachLureAction','AIRemoveLureAction','ISChangeFishingRodEquip'})do
                native('shared/TimedActions/Fishing/TimedActions/'..name..'.lua')
            end
            e.Fishing={lure={All={['Base.Worm']={amountOfFoodHunger=-1},['Base.FishingTackle']={amountOfFoodHunger=-1},
                ['Base.Cheese']={amountOfFoodHunger=5}}},IsArtificalLure=function(kind)return kind=='Base.FishingTackle'end}
            e.ItemTag.FISHING_LINE='FishingLine'
            e.PZMath={clampFloat=function(value,minimum,maximum)
                return math.min(single(maximum),math.max(single(minimum),single(value)))
            end}
            e.Translator={getText=function(text)return text end}
            e.sendAddItemToContainer=function()end;e.sendRemoveItemFromContainer=function()end
            e.syncItemModData=function()end;e.syncItemFields=function()end
            e.DebugType={Action='Action'};e.log=function()end
            native('client/ServerCommands.lua')
        end})
    local e,p=f.env,f.player
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    local adapter=e.require('PZSurvivorToolkit/ActionQueueFishingRestoration')
    assert(adapter.install(),'native fishing producers not installed')
    local primary=f.tool(2101,'Base.Book',f.inventory)
    primary.class='Literature' -- Actual Java class of the native fixture baseline.
    local secondary=options.book and f.book(2102,f.inventory)or f.weapon(2102,'Base.Pencil','Stab')
    if options.shared then
        primary=f.tool(2121,'Base.TestTwoHandItem',f.inventory)
        primary.isRequiresEquippedBothHands=function()return true end
        secondary=primary
    end
    if options.untrusted then e.ISInventoryPaneContextMenu.unequipItem=function()end end
    local rod=f.tool(2103,'Base.FishingRod',(options.held or options.queuedRod==true)and f.inventory or f.source)
    local kind=method=='changeLine'and(options.lineType or'Base.FishingLine')or method=='changeHook'and'Base.FishingHook'
        or options.food and'Base.Cheese'or'Base.Worm'
    local item=method~='removeLure'and f.tool(2104,kind,f.source)or nil
    local md={fishing_Lure=method=='removeLure'and'Base.FishingTackle'or nil}
    rod.getModData=function()return md end
    rod.getScriptItem=function()return {getDisplayName=function()return 'FishingRod'end,getName=function()return 'FishingRod'end}end
    rod.setName=function(self,name)self.name=name end;rod.syncItemFields=function()end
    if item then
        item.hasTag=function(_,tag)return lineDeltas[kind]~=nil and tag==e.ItemTag.FISHING_LINE end
        item.hunger=options.depleteFood and -0.03125 or -0.20000000298023224
        item.getHungChange=function(self)return self.hunger end;item.setHungChange=function(self,value)
            -- Java Food stores IEEE binary32; native Lua computes the dose in
            -- double precision before this setter narrows the result.
            if kind=='Base.Cheese'then
                self.hunger=single(value)
            else self.hunger=value end
        end
        if method=='changeLine'then drainable(item,kind,options.deplete)end
    end
    p.primary,p.secondary=options.empty and nil or primary,options.empty and nil or secondary
    -- Lua's and/or cannot preserve nil; set empty baseline explicitly.
    if options.empty then p.primary,p.secondary=nil,nil end
    if options.held=='secondary'then p.secondary=rod
    elseif options.held then p.primary=rod end
    p.isEquipped=function(self,value)return self.primary==value or self.secondary==value end
    p.getWornItems=function()return {size=function()return 0 end,contains=function()return false end,getItem=function()end}end
    p.getEmitter=function()return {isPlaying=function()return false end,playSound=function()return 1 end,stopSound=function()end}end
    p.isSitOnGround=function()return false end;p.stopOrTriggerSound=function()end;p.playSound=function()return 1 end
    f.inventory.Remove=f.inventory.DoRemoveItem
    f.inventory.getItemWithIDRecursiv=function(self,id)
        return self:getItemById(id)or f.source:getItemById(id)
    end
    local add=f.inventory.AddItem
    f.inventory.AddItem=function(self,value)
        if type(value)=='string'then
            assert(value=='Base.FishingTackle','unexpected generated fishing output')
            local output=f.tool(2105,value,self);f.output=output;return output
        end
        return add(self,value)
    end
    f.rod,f.item,f.primary,f.secondary,f.md=rod,item,primary,secondary,md
    f.client=options.client==true
    local before=e.ISInventoryPaneContextMenu[method]
    assert(adapter.original(method,before)and e.getFilenameOfClosure(adapter.original(method,before)):find('ISInventoryPaneContextMenu.lua',1,true))
    if options.hotbar then
        local model=options.withBag and 'Shovel Back with Bag' or 'Shovel Back'
        rod.class='HandWeapon'
        rod.getCondition=function()return 3 end
        rod.getSwingAnim=function()return 'Bat'end
        rod.isTwoHandWeapon=function()return true end
        rod.getAttachedToModel=function()return model end
        rod.getAttachedSlot=function()return 1 end
        rod.getAttachedSlotType=function()return 'Back'end
        rod.getAttachmentType=function()return 'Shovel'end
        f.hotbar.availableSlot[1]={slotType='Back',def={name='Back',type='Back',animset='back',attachments={Shovel='Shovel Back'}}}
        f.hotbar.replacements=options.withBag and {Shovel=model}or{}
        f.hotbar.attachedItems[1]=rod
        if not options.held then p:setAttachedItem(model,rod)end
    end
    if options.queuedRod then
        if options.withdraw then e.ISInventoryPaneContextMenu.readItem(f.book(2111,f.inventory),0)end
        f.manualPickup,f.manual=f.queueManualEquip(rod)
        assert(p.primary~=rod)
        if options.hotbar then
            assert(f.manual.fromHotbar and f.manual.hotbar==f.hotbar and not f.manual.twoHands)
            assert(p:getAttachedItem(rod:getAttachedToModel())==rod)
        end
        assert((f.manualPickup~=nil)==(options.queuedRod=='bag'))
        local function repack()
            if f.repacked then return end
            assert(p.primary==rod and rod.container==f.inventory)
            p:setPrimaryHandItem(primary)
            f.inventory:DoRemoveItem(rod)
            f.source:AddItem(rod)
            f.repacked=true
        end
        if options.repacked then f.afterEquip(rod,repack)end
        f.repack=repack
    end
    e.ISInventoryPaneContextMenu[method](0,rod,item)
    return f
end
local function replacePriorSecondary(f)
    local prior=f.secondary
    assert(f.player.secondary~=prior,'fishing preparation did not displace the prior hand item')
    f.inventory:DoRemoveItem(prior)
    return f.weapon(prior:getID(),prior:getFullType(),prior:getSwingAnim())
end
local function advance(f,a)
    f.start(a)
    if a.Type=='ISQueueActionsAction'then a:update();assert(a.action.forced,'fishing cleanup blocked')end
    if f.client and a.Type=='ISInventoryTransferAction'and not a.dontAdd then f.deliver(a)end
    f.dispatch(a,'perform')
end
local function drive(f,untilAction)
    for index=1,70 do
        local a=f.queue.current
        if not a or a==untilAction then return end
        advance(f,a)
    end
    error('fishing restoration did not settle')
end
-- The previous player command can satisfy an equip after the menu has
-- queued it. Native Complete rejects even a primary-only duplicate.
local function onlyManualRod(f)
    local equipped,pickedUp
    for _,event in ipairs(f.engineTrace)do
        local row=event.action
        if event.event=='native-allocation'and row.item==f.rod then
            if row.Type=='ISInventoryTransferAction'then
                assert(not pickedUp and row==f.manualPickup,'fishing repeated the manual rod pickup')
                pickedUp=row
            elseif row.Type=='ISEquipWeaponAction'then
                assert(not equipped and row==f.manual,'fishing allocated another equip for a rod already in primary')
                equipped=row
            end
        end
    end
    assert(equipped and pickedUp==f.manualPickup,'the manual rod request did not reach the engine')
    if f.manual.fromHotbar then
        assert(f.hotbar.attachedItems[1]==f.rod and not f.player:getAttachedItem(f.rod:getAttachedToModel()),
            'manual fishing equip must preserve the icon and remove its model')
    end
end
for _,editor in ipairs({true,false})do
for _,options in ipairs({{queuedRod=true},{queuedRod=true,hotbar=true},{queuedRod='bag'},{queuedRod='bag',repacked=true}})do
    local f=fixture(editor,'changeLine',options)
    local book=f.book(2131,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    local body
    for _,row in ipairs(f.queue.queue)do if row.Type=='ISChangeFishingRodEquip'then body=row end end
    drive(f,assert(body))
    if not options.repacked then onlyManualRod(f)end
    assert(f.queue.current==body and f.player.primary==f.rod and f.player.secondary==f.item)
    drive(f)
    assert(f.md.fishing_LineType==f.item:getFullType()and f.item:getCurrentUses()==9 and f.item.container==f.source,
        'the queued rod lost or replayed line work')
    local source=options.repacked and f.source or f.inventory
    local primary=options.repacked and f.primary or f.rod
    assert(f.rod.container==source and f.player.primary==primary and f.player.secondary==f.secondary
        and f.player.readItem==book and f.player.readCount==1,'the manual grip, borrowed rod or unrelated reader was lost')
end
end

-- A redundant grip can still have native work. A withdrawn or displaced
-- request, a different Back assignment, or a model that still needs to
-- come off must keep the original automatic Equip.
for _,mode in ipairs({'withdraw','lost-hand','model','slot','other-model'})do
    local f=fixture(true,'changeLine',{queuedRod=true,hotbar=true,withdraw=mode=='withdraw'})
    if mode=='withdraw'then
        f.queue:removeFromQueue(f.manual)
    else
        local changed
        f.afterEquip(f.rod,function()
            if changed then return end
            changed=true
            if mode=='lost-hand'then f.player:setPrimaryHandItem(f.primary)
            elseif mode=='slot'then f.hotbar.attachedItems[1]=nil
            elseif mode=='other-model'then f.player:setAttachedItem('Other',f.rod)
            else f.player:setAttachedItem(f.rod:getAttachedToModel(),f.rod)end
        end)
    end
    local body
    for _,row in ipairs(f.queue.queue)do if row.Type=='ISChangeFishingRodEquip'then body=row end end
    drive(f,assert(body))
    local got
    for _,event in ipairs(f.engineTrace)do
        local row=event.action
        if event.event=='native-allocation'and row.Type=='ISEquipWeaponAction'and row.item==f.rod and row~=f.manual then
            assert(not got and row.fromHotbar and row.primary and not row.twoHands)
            got=true
        end
    end
    assert(got and f.player.primary==f.rod and not f.player:getAttachedItems():contains(f.rod),
        'missing automatic rod equip after '..mode)
end

-- The four inventory menus share the same primary-only preparation.
for _,method in ipairs({'changeLine','changeHook','addLure','removeLure'})do
    local f=fixture(true,method,{held=true,hotbar=true})
    local body
    for _,row in ipairs(f.queue.queue)do
        if row.Type=='ISChangeFishingRodEquip'or row.Type=='AIAttachLureAction'or row.Type=='AIRemoveLureAction'then body=row end
    end
    drive(f,assert(body))
    for _,event in ipairs(f.engineTrace)do
        assert(event.event~='native-allocation'or event.action.Type~='ISEquipWeaponAction'or event.action.item~=f.rod,
            'an already held rod was equipped again for '..method)
    end
    drive(f)
    assert(f.player.primary==f.rod and f.player.secondary==f.secondary and f.hotbar.attachedItems[1]==f.rod
        and not f.player:getAttachedItems():contains(f.rod),'hotbar hands changed after '..method)
end

-- A container hook can move the tool or reset the queue while the
-- second pickup checks the source. Never reuse the pre-hook location.
for _,mode in ipairs({'repack','reset'})do
    local f=fixture(true,'changeLine',{queuedRod='bag'})
    local check
    for i,row in ipairs(f.queue.queue)do
        if row.Type=='ISChangeFishingRodEquip'then check=f.queue.queue[i-2]end
    end
    drive(f,assert(check))
    assert(check.Type=='ISQueueActionsAction'and f.player.primary==f.rod and f.player.secondary==f.item)
    local original=f.source.getContainingItem
    function f.source:getContainingItem()
        self.getContainingItem=original
        if mode=='repack'then f.repack()else f.queue:resetQueue()end
        return original(self)
    end
    f.start(check)
    if mode=='reset'then
        assert(not f.queue.current and #f.queue.queue==0,'a late pickup lookup reopened the cancelled queue')
    else
        local pickup=f.queue.queue[2]
        assert(f.repacked and pickup and pickup.Type=='ISInventoryTransferAction'and pickup.item==f.rod,
            'lost a required pickup after the source check moved the rod')
    end
end

for _,editor in ipairs({true,false})do
for _,method in ipairs({'addLure','removeLure','changeHook','changeLine'})do
for _,options in ipairs({{}, {empty=true}, {later=true}, {food=true}, {deplete=true}})do
    local f=fixture(editor,method,options)
    local body
    for _,a in ipairs(f.queue.queue)do if a.Type=='AIAttachLureAction'or a.Type=='AIRemoveLureAction'or a.Type=='ISChangeFishingRodEquip'then body=a end end
    assert(body,'real selected producer queued no fishing body')
    local e,p=f.env,f.player
    local later=options.later and f.tool(2106,'Base.Hammer',f.inventory)or nil
    if later then e.ISInventoryPaneContextMenu.OnPrimaryWeapon({later},0)end
    local book=f.book(2107,f.inventory);e.ISInventoryPaneContextMenu.readItem(book,0)
    local tail=f.queue.queue[#f.queue.queue]
    drive(f,body)
    assert(f.rod.container==f.inventory and (not f.item or f.item.container==f.inventory),'native fishing preparation did not borrow selected exact items')
    drive(f,tail)
    assert(p.primary==(later or not options.empty and f.primary or nil),'fishing lost prior primary or explicit later intent '..method..'/'..tostring(editor))
    assert(p.secondary==(not options.empty and f.secondary or nil),'fishing lost prior secondary '..method..'/'..tostring(editor))
    assert(f.rod.container==f.source,'borrowed rod did not return '..method)
    if method=='changeHook'or method=='addLure'and not options.food or method=='changeLine'and options.deplete then
        assert(f.item.container==nil,'consumed fishing material was resurrected '..method)
    elseif f.item then
        assert(f.item.container==f.source,'fishing residue did not return to exact source '..method)
        if method=='changeLine'then assert(f.item:getCurrentUses()==9 and f.item:getCurrentUsesFloat()==0.9000000357627869,'native line quantization changed')end
        if method=='addLure'then assert(f.item.hunger==-0.15000000596046448,'Java float food bait dose changed')end
    end
    if method=='removeLure'then assert(f.output and f.output.container==f.inventory,'new artificial bait must remain a native pocket output')end
end
end
end
-- Native equipWeapon requests just the primary hand for the rod. Even if
-- that was true at the menu, a two-handed grip at execution needs an equip.
for _,grip in ipairs({'primary','both','other','disabled','reset'})do
    local manual=grip=='other'or grip=='reset'
    local f=fixture(true,'changeLine',{held=not manual,queuedRod=manual})
    local check,body
    for i,row in ipairs(f.queue.queue)do
        if row.Type=='ISChangeFishingRodEquip'then check,body=f.queue.queue[i-1],row end
    end
    assert(check and check.Type=='ISQueueActionsAction')
    drive(f,check)
    assert(f.queue.current==check and f.player.primary==f.rod and f.player.secondary==f.item)
    if grip=='disabled'then f.env.PZSurvivorToolkit.Settings.automaticRestoration=function()return false end end
    if grip=='both'then f.player.secondary=f.rod end
    if grip=='other'then
        -- The manual request succeeded, but a different rod is now in hand.
        f.player:setPrimaryHandItem(f.tool(2132,'Base.FishingRod',f.inventory))
    end
    if grip=='reset'then
        local get=f.inventory.getItemById
        function f.inventory:getItemById(id)
            if id~=f.rod:getID()then return get(self,id)end
            self.getItemById=get
            f.queue:resetQueue()
        end
        f.start(check)
        assert(not f.queue.current and #f.queue.queue==0,'a late gear lookup reopened the cancelled queue')
    else
        advance(f,check)
        local nextRow=f.queue.current
        if grip=='both'or grip=='other'then
            assert(nextRow.Type=='ISEquipWeaponAction' and nextRow.item==f.rod and nextRow.primary and not nextRow.twoHands,
                'lost the native single-hand request after the rod grip changed')
        else
            assert(nextRow==body,'already satisfied rod equip was repeated')
            if grip=='primary'then
                drive(f)
                assert(f.player.primary==f.rod and f.player.secondary==f.secondary and f.item.container==f.source,
                    'cleanup failed to release the extra rod grip and restore the original secondary')
            end
        end
    end
end

-- The native body moved the rod into primary. If the displaced book is
-- gone, there is no primary equip to free the rod before restoring it.
for _,missing in ipairs({true,false})do
    local f=fixture(true,'addLure',{held='secondary'})
    local body
    for _,a in ipairs(f.queue.queue)do if a.Type=='AIAttachLureAction'then body=a end end
    drive(f,assert(body))
    if missing then f.inventory:DoRemoveItem(f.primary)end
    advance(f,body)
    local pending
    f.beforeAllocation('ISEquipWeaponAction',f.rod,function(row)
        pending=row
        assert(not row.primary and not f.player.secondary)
        if missing then
            assert(f.player.primary==f.rod,'native primary rod was not retained')
        else
            assert(f.player.primary==f.primary,'expected the original book back before the rod')
            f.player.primary=f.rod
        end
    end)
    drive(f)
    assert(pending,'secondary rod restoration never reached admission')
    if missing then
        assert(pending.action and not f.player.primary and f.player.secondary==f.rod,
            'lost the legitimate rod return from the native temporary grip')
    else
        assert(not pending.action and f.player.primary==f.rod and not f.player.secondary,
            'an already released rod was reclaimed from the new primary grip')
    end
end

-- Only Host can replace a displaced hand item with a fresh inventory proxy.
for _,editor in ipairs({true,false})do
    local f=fixture(editor,'addLure',{})
    local body
    for _,a in ipairs(f.queue.queue)do if a.Type=='AIAttachLureAction'then body=a end end
    drive(f,assert(body))
    local replacement=replacePriorSecondary(f)
    drive(f)
    assert(f.player.secondary==nil and replacement.container==f.inventory,
        'SP equipped a different object with the prior secondary ID and type')
    assert(f.player.primary==f.primary and f.rod.container==f.source,
        'missing secondary blocked independent primary and rod restoration')
end
-- A delayed native fishing packet arrives after client perform but before the
-- authenticated terminal. Transport uses explicit delivery; packet handlers,
-- body callbacks and shared receipt/cleanup policy are the actual sources.
for _,editor in ipairs({true,false})do
for _,scenario in ipairs({{method='addLure'},{method='removeLure'},{method='changeHook'},{method='changeLine'},
    {method='changeLine',queuedRod=true},{method='changeLine',queuedRod=true,hotbar=true,withBag=true},
    {method='changeLine',queuedRod='bag'},
    {method='changeLine',queuedRod='bag',repacked=true},
    {method='addLure',spent=true},{method='changeLine',spent=true},{method='addLure',proxy=true},
    {method='changeLine',late=true},{method='changeLine',late=true,proxy=true},
    {method='changeLine',late=true,pistol=true},{method='changeLine',late=true,rifle=true}})do
    local method=scenario.method
    local f=fixture(editor,method,{client=true,food=method=='addLure',queuedRod=scenario.queuedRod,repacked=scenario.repacked,
        hotbar=scenario.hotbar,withBag=scenario.withBag,
        deplete=scenario.spent and method=='changeLine',depleteFood=scenario.spent and method=='addLure'})
    local e,p=f.env,f.player
    e.getPlayerByOnlineID=function(id)if id==p:getOnlineID()then return p end end
    e.getItemName=function(kind)return kind end
    local body
    for _,a in ipairs(f.queue.queue)do if a.Type=='AIAttachLureAction'or a.Type=='AIRemoveLureAction'or a.Type=='ISChangeFishingRodEquip'then body=a end end
    local function emit(module,name,args)for _,callback in ipairs(f.events.OnServerCommand or {})do callback(module,name,args)end end
    local function start(a)
        if a.Type~='ISEquipWeaponAction'and a.Type~='ISInventoryTransferAction'and a.Type~='ISQueueActionsAction'then
            f.transaction=(f.transaction or 20)+1;a.toolkitNativeTransaction=f.transaction;a.toolkitNativeKind=a.Type
        end
        f.start(a)
        if a.Type~='ISEquipWeaponAction'and a.Type~='ISInventoryTransferAction'and a.Type~='ISQueueActionsAction'then f.acknowledge(a,'started')end
    end
    local function hostDrive(untilAction)
        for i=1,80 do
            local a=f.queue.current
            if not a or a==untilAction then return end
            start(a)
            if a.Type=='ISInventoryTransferAction'and not a.dontAdd then f.deliver(a)end
            if a.Type=='ISEquipWeaponAction'or a.Type=='ISUnequipAction'then
                local ok=a:complete();f.acknowledge(a,ok and'completed'or'rejected')
            end
            if a.Type=='ISQueueActionsAction'then a:update();assert(a.action.forced,'Host fishing cleanup did not finish')end
            f.dispatch(a,'perform')
        end
        error('Host fishing did not settle')
    end
    hostDrive(body)
    local manual=scenario.queuedRod and not scenario.repacked
    if manual then onlyManualRod(f)end
    if scenario.repacked then assert(f.repacked and f.rod.container==f.inventory and p.primary==f.rod)end
    local expectedSecondary=scenario.proxy and replacePriorSecondary(f)or f.secondary
    start(body)
    local hungry=f.item and f.item.hunger
    assert(body:complete(),'native fishing server result failed')
    local output=f.output
    if scenario.spent then
        assert(f.item.container==nil,'native server did not consume the final bait/line use')
        -- Metadata/count arrives before the client remove-item packet. Keep
        -- that still-present empty mirror until explicit removal below.
        f.inventory:AddItem(f.item)
    end
    local delayedHand=(method=='changeHook'or method=='changeLine')and p.secondary or nil
    if delayedHand then p.secondary=nil end
    -- Keep distinct server/client views explicit. The real client fishing
    -- handler applies these values, not a synthetic restore-side mutation.
    if method=='addLure'then f.item.hunger=hungry;f.md.fishing_Lure=nil end
    if method=='removeLure'then f.md.fishing_Lure='Base.FishingTackle'end
    f.dispatch(body,'perform')
    assert(f.queue.queue[2]and f.queue.queue[2].Type=='ISQueueActionsAction','Host body lost its waiting cleanup')
    assert(p.primary==f.rod,'Host fishing restored before packet/authority')
    local command=method=='addLure'and'attachLure'or method
    local args={playerOnlineId=p:getOnlineID(),rodId=f.rod:getID(),lureId=f.item and f.item:getID()or output and output:getID()or -1,
        lureFullType=f.item and f.item:getFullType()}
    if method=='addLure'or method=='removeLure'then
        local wrong={};for k,v in pairs(args)do wrong[k]=v end;wrong.rodId=-991
        -- Only observer is invoked for an unrelated packet; its native handler
        -- would need that foreign rod, outside this single-actor Java boundary.
        local listener=f.events.OnServerCommand[#f.events.OnServerCommand]
        listener('fishing',command,wrong)
        emit('fishing',command,args)
    end
    f.acknowledge(body,'completed');f.queue:tick()
    if delayedHand then
        local cleanup=assert(f.queue.current)
        assert(cleanup.Type=='ISQueueActionsAction'and cleanup:waitToStart()
            and p.primary==f.rod and p.secondary==nil and f.rod.container==f.inventory,
            'Host paid metadata released cleanup before final native hand replication')
        -- Separate authoritative hand delivery after metadata and terminal ACK.
        p:setSecondaryHandItem(delayedHand);f.queue:tick()
    end
    if scenario.spent then
        local cleanup=assert(f.queue.current)
        assert(cleanup.Type=='ISQueueActionsAction'and cleanup:waitToStart()and f.item.container==f.inventory
            and f.rod.container==f.inventory,'alive empty fishing item was accepted as a consumed item')
        f.inventory:DoRemoveItem(f.item);f.queue:tick()
    end
    local skipped,expectedPrimary=nil,manual and f.rod or f.primary
    if scenario.late then
        f.beforeAllocation('ISEquipWeaponAction',expectedSecondary,function(row)
            skipped=row
            if scenario.rifle or scenario.pistol then
                if scenario.rifle then
                    -- Only primary has replicated so far, but the rifle still needs both hands.
                    expectedPrimary=f.weapon(2126,'Base.HuntingRifle','Rifle')
                    expectedPrimary.isTwoHandWeapon=function()return true end
                    expectedPrimary.isRequiresEquippedBothHands=function()return true end
                else
                    expectedPrimary=f.weapon(2126,'Base.Pistol','Handgun')
                end
                expectedSecondary=nil
                p:setPrimaryHandItem(expectedPrimary)
            elseif scenario.proxy then
                -- The hand still names the previous replica of the moved item.
                expectedPrimary,expectedSecondary=f.secondary,nil
                p:setPrimaryHandItem(expectedPrimary)
            else
                expectedSecondary=f.tool(2122,'Base.Pen',f.inventory)
                p:setSecondaryHandItem(expectedSecondary)
            end
        end)
    end
    local book=f.book(2110,f.inventory);e.ISInventoryPaneContextMenu.readItem(book,0)
    local tail=f.queue.queue[#f.queue.queue]
    hostDrive(tail)
    assert(not scenario.late or skipped and not skipped.action,'late Host hand update lost to a queued equip')
    assert(f.queue.current==tail and p.primary==expectedPrimary and p.secondary==expectedSecondary,'Host fishing lost exact baseline '..method..'/'..tostring(editor)..' hands='..tostring(p.primary and p.primary:getFullType())..'/'..tostring(p.secondary and p.secondary:getFullType()))
    assert(f.rod.container==(manual and f.inventory or f.source),'Host rod left its original container '..method)
    if scenario.queuedRod then assert(f.item:getCurrentUses()==9,'Host repeated or skipped the line change')end
    if method=='removeLure'then assert(output.container==f.inventory,'Host native artificial output moved')
    elseif method=='changeHook'or scenario.spent then assert(f.item.container==nil,'Host consumed fishing input was recreated')
    else assert(f.item.container==f.source,'Host native residue did not return '..method)end
end
end

-- Vanilla line choices have different native useDelta. Premium's exact half
-- tie retains all uses; Twine's last use is consumed despite delta>0.125.
for _,editor in ipairs({true,false})do
for _,spec in ipairs({{kind='Base.Twine',uses=4,delta=0.800000011920929},
    {kind='Base.PremiumFishingLine',uses=4,delta=1},
    {kind='Base.Twine',last=true,uses=0,delta=0},
    {kind='Base.PremiumFishingLine',last=true,uses=1,delta=0.25}})do
    local f=fixture(editor,'changeLine',{lineType=spec.kind,deplete=spec.last})
    local e,p=f.env,f.player
    local book=f.book(2120,f.inventory);e.ISInventoryPaneContextMenu.readItem(book,0)
    local tail=f.queue.queue[#f.queue.queue]
    drive(f,tail)
    assert(f.queue.current==tail and p.primary==f.primary and p.secondary==f.secondary
        and f.rod.container==f.source and f.md.fishing_LineType==spec.kind,'native alternative line result lost its terminal hand/rod proof')
    local destination=spec.uses>0 and f.source or nil
    assert(f.item:getCurrentUses()==spec.uses and f.item:getCurrentUsesFloat()==spec.delta
        and f.item.container==destination,'native line integer quantization/depletion differs '..spec.kind)
end
end

-- A later menu using the already borrowed rod postpones the original loan's
-- cleanup until the second source-bound operation and its cleanup have settled.
for _,editor in ipairs({true,false})do
    local f=fixture(editor,'addLure',{})
    local e,p=f.env,f.player
    local first
    for _,a in ipairs(f.queue.queue)do if a.Type=='AIAttachLureAction'then first=a end end
    drive(f,first)
    local line=drainable(f.tool(2112,'Base.FishingLine',f.source),'Base.FishingLine')
    line.hasTag=function(_,tag)return tag==e.ItemTag.FISHING_LINE end
    e.ISInventoryPaneContextMenu.changeLine(0,f.rod,line)
    local second
    for _,a in ipairs(f.queue.queue)do if a.Type=='ISChangeFishingRodEquip'then second=a end end
    local book=f.book(2113,f.inventory);e.ISInventoryPaneContextMenu.readItem(book,0)
    local tail=f.queue.queue[#f.queue.queue]
    drive(f,second)
    assert(f.queue.current==second and f.rod.container==f.inventory and p.primary==f.rod,'first loan returned or old hands restored before the second rod use')
    drive(f,tail)
    assert(f.queue.current==tail and f.rod.container==f.source and line.container==f.source,'continued native rod/residue loan did not settle rod='..tostring(f.rod.container and f.rod.container.kind)..' line='..tostring(line.container and line.container.kind)..' hands='..tostring(p.primary and p.primary:getFullType())..'/'..tostring(p.secondary and p.secondary:getFullType()))
    assert(p.primary==f.primary and p.secondary==f.secondary,'continued fishing did not restore original hands')
end

-- A third active native menu must retain all earlier earned cleanup, rather
-- than moving only the nearest owner's return past the newest consumer.
for _,editor in ipairs({true,false})do
    local f=fixture(editor,'addLure',{})
    local e,p=f.env,f.player
    local function body(kind)
        for _,a in ipairs(f.queue.queue)do if a.Type==kind then return a end end
    end
    drive(f,assert(body('AIAttachLureAction')))
    local line=drainable(f.tool(2117,'Base.FishingLine',f.source),'Base.FishingLine')
    line.hasTag=function(_,tag)return tag==e.ItemTag.FISHING_LINE end
    e.ISInventoryPaneContextMenu.changeLine(0,f.rod,line)
    drive(f,assert(body('ISChangeFishingRodEquip')))
    local hook=f.tool(2118,'Base.Paperclip',f.source)
    e.ISInventoryPaneContextMenu.changeHook(0,f.rod,hook)
    local third
    for _,a in ipairs(f.queue.queue)do if a.Type=='ISChangeFishingRodEquip'and a.item==hook then third=a end end
    local book=f.book(2119,f.inventory);e.ISInventoryPaneContextMenu.readItem(book,0)
    local tail=f.queue.queue[#f.queue.queue]
    drive(f,assert(third))
    assert(f.queue.current==third and f.rod.container==f.inventory and p.primary==f.rod,
        'an ancestor returned the rod or restored old hands before the last fishing body')
    drive(f,tail)
    assert(f.queue.current==tail and f.rod.container==f.source and line.container==f.source and hook.container==nil
        and p.primary==f.primary and p.secondary==f.secondary,'active fishing chain lost earned debt, material charge or original hands')
end

-- A later explicit choice of the borrowed rod or surviving line keeps that
-- exact object in pockets for the native equip, without reviving spent items.
for _,editor in ipairs({true,false})do
for _,choice in ipairs({'rod','line'})do
    local f=fixture(editor,'changeLine',{})
    local e,p=f.env,f.player
    local body
    for _,a in ipairs(f.queue.queue)do if a.Type=='ISChangeFishingRodEquip'then body=a end end
    drive(f,body)
    if choice=='rod'then e.ISInventoryPaneContextMenu.OnPrimaryWeapon({f.rod},0)
    else e.ISInventoryPaneContextMenu.OnSecondWeapon({f.item},0)end
    local book=f.book(2116,f.inventory);e.ISInventoryPaneContextMenu.readItem(book,0)
    local tail=f.queue.queue[#f.queue.queue]
    drive(f,tail)
    assert(f.queue.current==tail,'later explicit fishing equip dropped the unrelated tail')
    assert(p.primary==(choice=='rod'and f.rod or f.primary)
        and p.secondary==(choice=='line'and f.item or f.secondary),'later explicit fishing choice lost its requested slot')
    assert(f.rod.container==(choice=='rod'and f.inventory or f.source)
        and f.item.container==(choice=='line'and f.inventory or f.source),'explicit selected fishing identity returned early')
end
end

-- The bag lookup may reenter after the first dependency check. Change only
-- the selected instance on an existing row, without changing queue length.
for _,editor in ipairs({true,false})do
    local f=fixture(editor,'changeLine',{})
    local p=f.player
    local body
    for _,a in ipairs(f.queue.queue)do if a.Type=='ISChangeFishingRodEquip'then body=a end end
    drive(f,assert(body))
    local other=f.tool(2123,f.item:getFullType(),f.inventory)
    f.env.ISInventoryPaneContextMenu.OnSecondWeapon({other},0)
    local manual=f.queue.queue[#f.queue.queue]
    assert(manual.Type=='ISEquipWeaponAction'and manual.item==other)
    local equipped,exists=p.isEquipped,f.source.isExistYet
    p.isEquipped=function(self,item)
        if item==f.item and self.primary==f.primary then
            self.isEquipped=equipped
            f.source.isExistYet=function(source)
                source.isExistYet=exists
                manual.item=f.item
                return exists(source)
            end
        end
        return equipped(self,item)
    end
    drive(f,manual)
    assert(f.queue.current==manual and manual.item==f.item,'missing reselection during line return')
    assert(f.item.container==f.inventory,'returned a line selected during bag lookup')
    assert(f.rod.container==f.source and p.primary==f.primary,'line dependency blocked independent cleanup')
    drive(f)
    assert(p.secondary==f.item,'lost the later line equip')
end

local function startLineCleanup(editor,options)
    local f=fixture(editor,'changeLine',options)
    local body
    for _,a in ipairs(f.queue.queue)do if a.Type=='ISChangeFishingRodEquip'then body=a end end
    drive(f,assert(body))
    advance(f,body)
    advance(f,assert(f.queue.current))
    local first=f.queue.current
    assert(first.Type=='ISEquipWeaponAction'and first.item==f.primary,'expected primary cleanup first')
    return f
end

-- A menu request can arrive while a different slot is being restored.
-- Check before the manual equip runs, since its final state hides extra equips.
for _,editor in ipairs({true,false})do
    local f=startLineCleanup(editor)
    local e,p=f.env,f.player
    e.ISInventoryPaneContextMenu.OnSecondWeapon({f.item},0)
    local manual=f.queue.queue[#f.queue.queue]
    assert(manual.Type=='ISEquipWeaponAction'and manual.item==f.item)
    drive(f,manual)
    assert(f.queue.current==manual and p.primary==f.primary and f.item.container==f.inventory,
        'fishing cleanup lost the manual line equip or independent primary')
    assert(p.secondary~=f.secondary,'restored the old secondary after a newer menu request')
    drive(f)
    assert(p.secondary==f.item and f.rod.container==f.source,'manual line equip or rod return failed')
end

-- A physical update can arrive before or after queuing the second equip.
for _,late in ipairs({false,true})do
    local f=startLineCleanup(true)
    advance(f,f.queue.current)
    local chosen=f.tool(2122,'Base.Pen',f.inventory)
    local skipped
    if late then
        f.beforeAllocation('ISEquipWeaponAction',f.secondary,function(row)
            skipped=row
            f.player.secondary=chosen
        end)
    else
        f.player.secondary=chosen
    end
    drive(f)
    assert(not late or skipped and not skipped.action,'stale fishing grip reached native allocation')
    assert(f.player.secondary==chosen and f.player.primary==f.primary and f.rod.container==f.source
        and f.item.container==f.source,'fishing cleanup replaced a new hand or lost the rod or line return')
end

-- Equipping the old secondary would take it out of the primary hand.
for _,late in ipairs({false,true})do
    local f=startLineCleanup(true)
    advance(f,f.queue.current)
    local skipped
    if late then
        f.beforeAllocation('ISEquipWeaponAction',f.secondary,function(row)
            skipped=row
            f.player.primary=f.secondary
        end)
    else
        f.player.primary=f.secondary
    end
    local book=f.book(2124,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    drive(f)
    assert(not late or skipped and not skipped.action,'automatic fishing equip took a moved item')
    assert(f.player.primary==f.secondary and not f.player.secondary,'fishing moved the pencil out of the new hand')
    assert(f.rod.container==f.source and f.item.container==f.source and f.player.readItem==book and f.player.readCount==1,
        'cross-hand choice lost the rod, line or independent reader')
end

-- B42 clears a primary handgun when equipping a secondary HandWeapon.
-- Passive items and pairs of ordinary weapons still work independently.
for _,case in ipairs({'pistol','book','axe','generator'})do
    local f=startLineCleanup(true,{book=case=='book'})
    advance(f,f.queue.current)
    local selected
    if case=='generator'then
        selected=f.tool(2126,'Base.Generator',f.inventory)
        selected.isForceDropHeavyItem=function()return true end
        selected.isRequiresEquippedBothHands=function()return true end
    elseif case=='axe'then
        selected=f.weapon(2126,'Base.Axe','Bat')
        selected.isTwoHandWeapon=function()return true end
    else
        selected=f.weapon(2126,'Base.Pistol','Handgun')
    end
    f.player.primary=selected
    local expected=(case=='axe'or case=='book')and f.secondary or nil
    drive(f)
    assert(f.player.primary==selected and selected.container==f.inventory and f.player.secondary==expected,
        'fishing restored incompatible grips or refused compatible ones '..case)
    assert(f.rod.container==f.source and f.item.container==f.source,'primary weapon blocked fishing loan returns')
end

-- A changed destination is not the native request made by this cleanup.
for _,field in ipairs({'primary','twoHands'})do
    local f=startLineCleanup(true)
    advance(f,f.queue.current)
    local skipped
    f.beforeAllocation('ISEquipWeaponAction',f.secondary,function(row)
        assert(not row.primary and not row.twoHands)
        skipped=row
        row[field]=true
    end)
    local book=f.book(2125,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    drive(f)
    assert(skipped and not skipped.action and f.player.primary==f.primary and not f.player.secondary,
        'fishing restored a changed hand request '..field)
    assert(f.rod.container==f.source and f.item.container==f.source and f.player.readItem==book and f.player.readCount==1,
        'changed fishing equip blocked the independent reader or bag returns')
end

-- A single prior grip needs both slots, even for a secondary-only request.
for _,requested in ipairs({false,true})do
    local f=fixture(true,'changeLine',{shared=true})
    local body
    for _,a in ipairs(f.queue.queue)do if a.Type=='ISChangeFishingRodEquip'then body=a end end
    drive(f,assert(body))
    if requested then f.env.ISInventoryPaneContextMenu.OnSecondWeapon({f.item},0)end
    drive(f)
    if requested then
        assert(f.player.primary==nil and f.player.secondary==f.item,'shared grip superseded a manual secondary')
    else
        assert(f.player.primary==f.primary and f.player.secondary==f.primary,'lost unchanged shared grip')
    end
    assert(f.rod.container==f.source,'shared grip blocked rod return')
end

-- Losing the observer before the menu opens is different from zero requests.
do
    local f=fixture(true,'changeLine',{untrusted=true})
    assert(f.env.PZSurvivorToolkit.ActionQueueTidyIntent.primaryRequestRevision(f.player)==nil)
    drive(f)
    assert(f.player.primary==f.rod and f.player.secondary==f.rod,
        'unavailable hand intent authorized an automatic hand change')
    assert(f.item.container==f.source,'unavailable hand intent blocked an independent line return')
end

-- Native primary-hand events destroy the live fishing manager. Its own
-- disable() charges bait only for an actual fish on a live rod; restoration
-- must leave that stock branch, model reset and event/UI teardown intact.
local function stockText(relative)
    local path=NativeActionRoot..'/'..relative
    if NativeReadText then return NativeReadText(path):gsub('\r','')end
    local file=assert(io.open(path));local source=file:read('*a');file:close();return source:gsub('\r','')
end
for _,caught in ipairs({false,true})do
    local calls={}
    local event={Add=function()end,Remove=function()calls.removed=true end}
    local env={Fishing={},Events={OnTick=event,OnFishingActionMPUpdate=event,OnGameStart=event,OnEquipPrimary=event},
        ItemTag={FISHING_ROD='FishingRod'},isMultiplayer=function()return false end,
        getCore=function()return {setDisplayCursor=function()calls.cursor=true end}end}
    setmetatable(env,{__index=_G})
    for _,relative in ipairs({'client/Fishing/FishingManager.lua','client/Fishing/FishingHandler.lua'})do
        local chunk=assert(loadstring(stockText(relative),'@'..relative));setfenv(chunk,env);chunk()
    end
    local player={isLocal=function()return true end,getPlayerNum=function()return 0 end,setVariable=function(_,name,value)
        assert(name=='FishingFinished'and value==true);calls.finished=true
    end}
    local rod={bobber={fish=caught and {}or nil},rodItem={},consumeLure=function()calls.consumed=true end,
        resetItemModel=function()calls.model=true end,destroy=function()calls.rodDestroyed=true end}
    local manager=setmetatable({player=player,fishingRod=rod,states={ReelIn={}},
        state={destroy=function()calls.stateDestroyed=true end},tensionUI={setVisible=function(_,value)assert(value==false)end,
            removeFromUIManager=function()calls.uiRemoved=true end}}, {__index=env.Fishing.FishingManager})
    env.Fishing.ManagerInstances[0]=manager
    env.Fishing.Handler.onEquipPrimary(player,{hasTag=function()return false end})
    assert((calls.consumed==true)==caught and calls.model and calls.rodDestroyed and calls.finished
        and calls.stateDestroyed and calls.removed and calls.uiRemoved and calls.cursor
        and env.Fishing.ManagerInstances[0]==nil,'native fishing destroy/conditional bait charge changed')
end

-- Native Stop retires the normal queue receipt. Its matching Host terminal
-- never grants automatic bag or grip restoration for unfinished work.
for _, client in ipairs({false, true}) do
    for _, scenario in ipairs({'ordinary','force','later-manual'}) do
        local f = fixture(true, 'changeLine', {client=client})
        local env, actor = f.env, f.player
        env.PZSurvivorToolkit.Settings.forceReequip = function() return scenario ~= 'ordinary' end
        local body
        for _, row in ipairs(f.queue.queue) do
            if row.Type == 'ISChangeFishingRodEquip' then body = row end
        end
        assert(body)
        for _ = 1, 25 do
            local row = assert(f.queue.current)
            if row == body then break end
            f.start(row)
            if row.Type == 'ISQueueActionsAction' then row:update() end
            if client and row.Type == 'ISInventoryTransferAction' and not row.dontAdd then f.deliver(row) end
            if client and row.Type == 'ISEquipWeaponAction' then
                assert(row:complete())
                f.acknowledge(row, 'completed')
            end
            f.dispatch(row, 'perform')
        end
        assert(f.queue.current == body and actor.primary == f.rod and actor.secondary == f.item)
        f.start(body)
        env.PZSurvivorToolkit.ActionQueueLifecycle.started(body)
        if client then
            body.toolkitNativeTransaction, body.toolkitNativeKind = 51, body.Type
            f.acknowledge(body, 'started')
        end
        local oldUses = f.item:getCurrentUses()
        body:forceStop()
        f.stop(body, true)
        local function tick() f.queue:tick() end
        local manual
        if scenario == 'later-manual' then
            manual = f.tool(2115, 'Base.Hammer', f.inventory)
            env.ISInventoryPaneContextMenu.OnPrimaryWeapon({manual}, 0)
        end
        if client then
            for _, callback in ipairs(f.events.OnServerCommand) do
                callback('PZSurvivorToolkitActions','State',{protocol=1,player=actor:getOnlineID(),
                    transaction=51,kind=body.Type,token='00000000-0000-0000-0000-000000000002',state='canceled'})
            end
            tick()
            assert(actor.primary == f.rod and actor.secondary == f.item, 'foreign cancellation receipt restored fishing grip')
            f.acknowledge(body,'canceled')
        end
        tick()
        while f.queue.current do
            local row = f.queue.current
            assert(row.Type == 'ISEquipWeaponAction', 'fishing stop tried to replay or return inventory')
            f.start(row)
            if client then assert(row:complete()); f.acknowledge(row, 'completed') end
            f.dispatch(row, 'perform')
        end
        assert(actor.primary == (manual or f.rod))
        assert(actor.secondary == f.item)
        assert(f.item.container == f.inventory and f.rod.container == f.inventory
            and f.item:getCurrentUses() == oldUses and not f.md.fishing_LineType,
            'fishing cancellation changed gear or tackle')
    end
end

if TestCoverage then TestCoverage('source-contract','passed','Stock SP/Host fishing menus/actions and client packets; consumed and residual exact IDs, native output, empty hands, delayed packet, continued rod and explicit equip with editor on/off; P4 ownership preserved.')end
print('Fishing restoration: native menu outcomes, exact residue returns and explicit hand intent passed.')
