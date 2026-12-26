-- Execute installed B42 cleaning producers and timed actions unchanged. Java
-- fluid storage/world effects and transport are explicit offline boundaries.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Cleaning restoration requires --game or --native-action-root.')end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local Placement=assert(loadfile(ProjectRoot..'/tests/support/queued_cursor.lua'))()
local function text(path)
    if NativeReadText then return NativeReadText(path):gsub('\r','')end
    local file=assert(io.open(path));local source=file:read('*a');file:close();return source:gsub('\r','')
end
local defines=text(NativeActionRoot..'/shared/defines.lua')
local bloodCost=assert(tonumber(defines:match('CleanBloodBleachAmount%s*=%s*([%d%.]+)')))
local graffitiCost=assert(tonumber(defines:match('CleanGraffitiPetrolAmount%s*=%s*([%d%.]+)')))
local itemScripts=text(NativeActionRoot..'/../scripts/generated/items/normal.txt')
local clothBlock=assert(text(NativeActionRoot..'/../scripts/generated/items/drainable.txt'):match('item DishCloth%s*(%b{})'))
assert(clothBlock:find('ItemType = base:drainable',1,true)and clothBlock:find('ReplaceOnDeplete = Base.DishClothWet',1,true)
    and clothBlock:find('UseDelta = 0.1',1,true),'native one-hand cleaning tool contract changed')
local mopBlock=assert(text(NativeActionRoot..'/../scripts/generated/items/weapon.txt'):match('item Mop%s*(%b{})'))
local mopSwing=assert(mopBlock:match('SwingAnim%s*=%s*(%w+)'))
assert(mopBlock:find('ItemType = base:weapon',1,true)and mopBlock:find('TwoHandWeapon = true',1,true),
    'native two-hand cleaning tool contract changed')
for _,kind in ipairs({'Bleach','PetrolCan'})do
    local block=assert(itemScripts:match('item '..kind..'%s*(%b{})'))
    assert(block:find('ItemType = base:normal',1,true)and block:find('component FluidContainer',1,true)
        and not block:find('ReplaceOnDeplete',1,true),'native cleaning fluid item depletion contract changed')
end
local function prep(kind,options)
    options=options or {}
    local controls={force=options.force==true}
    local f=create(options.client==true,{p4=false,carried=true,queue=options.editor~=false,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,
        beforeQueueLoad=function(e,native,nativeFunction)
            e.triggerEvent=function()end;e.sendEquip=function()end
            if options.manual then
                nativeFunction('shared/luautils.lua','function luautils.walkAdj(')
                nativeFunction('shared/luautils.lua','luautils.getCorrectSquareForWall = function(')
                local handler=kind=='blood'and'onCleanBlood'or'onCleanGraffiti'
                nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.'..handler..'(')
                Placement.load(e,native,nativeFunction)
            end
            e.PZSurvivorToolkit.Settings.forceReequip=function()return controls.force end
            for _,signature in ipairs({'function predicateCleaningLiquid(', 'function predicateNotBroken(',
                'function ISWorldObjectContextMenu.transferIfNeeded(', 'ISWorldObjectContextMenu.equip = function(',
                'function ISWorldObjectContextMenu.canCleanBlood(', 'function ISWorldObjectContextMenu.doCleanBlood(',
                'function ISWorldObjectContextMenu.canCleanGraffiti(', 'function ISWorldObjectContextMenu.doCleanGraffiti('})do
                nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua',signature)
            end
            if not CleanUIInventoryContextMenuSource then
                nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')
            end
            e.ISMoveableSpriteProps={}
            nativeFunction('shared/Moveables/ISMoveableSpriteProps.lua','function ISMoveableSpriteProps:walkToAndEquip(')
            nativeFunction('shared/Moveables/ISMoveableSpriteProps.lua','function ISMoveableSpriteProps:hasScrapTool(')
            native('shared/TimedActions/ISCleanBlood.lua');native('shared/TimedActions/ISCleanGraffiti.lua')
            native('server/BuildingObjects/ISBuildingObject.lua')
            native('server/BuildingObjects/ISCleanBloodCursor.lua');native('server/BuildingObjects/ISCleanGraffitiCursor.lua')
        end})
    local e,p=f.env,f.player
    f.client=options.client==true;f.controls=controls
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    local scrap=e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local primary,secondary=f.tool(1401,'Base.Pen',f.inventory),f.tool(1402,'Base.Pencil',f.inventory)
    local tool=f.tool(1403,options.twoHanded and 'Base.Mop'or'Base.DishCloth',options.heldTool and f.inventory or f.source)
    tool.class=options.twoHanded and 'HandWeapon'or'DrainableComboItem'
    tool.getCategory=function()return options.twoHanded and'Weapon'or'Drainable'end
    tool.getCurrentUsesFloat=function()return 1 end;tool.getCurrentUses=function()return 10 end
    tool.getUseDelta=function()return 0.1 end
    tool.Use=function()error('native cleaning must not consume or wet the drainable cloth')end
    tool.isTwoHandWeapon=function()return options.twoHanded==true end
    if options.twoHanded then tool.getSwingAnim=function()return mopSwing end end
    tool.hasTag=function(_,tag)return tag==e.ItemTag.CLEAN_STAINS end
    local cleaner=f.tool(1404,kind=='blood'and'Base.Bleach'or'Base.PetrolCan',options.heldCleaner and f.inventory or f.source)
    local cost=kind=='blood'and bloodCost or graffitiCost
    local fluid={amount=options.exact and cost or cost*2,kind=kind=='blood'and'Bleach'or'Petrol',capacity=kind=='blood'and 1 or 10}
    fluid.getAmount=function(self)return self.amount end;fluid.getCapacity=function(self)return self.capacity end
    fluid.contains=function(self,value)return value==self.kind and self.amount>0 end
    fluid.adjustAmount=function(self,amount)
        assert(amount<self.amount,'native cleaner charge was not paid exactly once')
        -- Java FluidContainer.adjustAmount clamps to [0, capacity]. Emptying
        -- its fluid instances leaves this InventoryItem and component intact.
        self.amount=math.max(0,math.min(self.capacity,amount));f.payments=(f.payments or 0)+1
    end
    cleaner.getFluidContainer=function()return fluid end
    cleaner.hasComponent=function(_,value)return value==e.ComponentType.FluidContainer end
    cleaner.syncItemFields=function(self)assert(self==cleaner);f.synced=(f.synced or 0)+1 end
    e.sendItemStats=function(item)assert(item==cleaner);f.synced=(f.synced or 0)+1 end
    e.Fluid={Bleach='Bleach',CleaningLiquid='CleaningLiquid',Petrol='Petrol'}
    e.ComponentType={FluidContainer='FluidContainer'}
    e.ZomboidGlobals={CleanBloodBleachAmount=bloodCost,CleanGraffitiPetrolAmount=graffitiCost}
    for _,item in ipairs({primary,secondary,tool})do item.getFluidContainer=function()end;item.hasComponent=function()return false end end
    p.primary=options.heldTool and tool or primary
    p.secondary=options.heldCleaner and cleaner or options.heldTool and options.twoHanded and tool or secondary
    local originalPrimary,originalSecondary=p.primary,p.secondary
    p.isEquipped=function(self,item)return item==self.primary or item==self.secondary end
    p.faceLocation=function()end;p.faceThisObject=function()end;p.stopOrTriggerSound=function()end
    p.getWornItems=function()return {size=function()return 0 end,contains=function()return false end,getItem=function()end}end
    local candidates={tool,cleaner,primary,secondary}
    local function candidate(predicate,recurse)
        for _,item in ipairs(candidates)do
            if (item.container==f.inventory or recurse and item.container==f.source)and predicate(item)then return item end
        end
    end
    f.inventory.getFirstEvalRecurse=function(_,predicate)return candidate(predicate,true)end
    f.inventory.containsEvalRecurse=function(_,predicate)return candidate(predicate,true)~=nil end
    f.inventory.getFirstTagEvalRecurse=function(_,tag,predicate)return candidate(function(item)return item:hasTag(tag)and predicate(item)end,true)end
    f.inventory.containsTagEvalRecurse=function(self,tag,predicate)return self:getFirstTagEvalRecurse(tag,predicate)~=nil end
    f.inventory.containsTagEval=function(_,tag,predicate)return candidate(function(item)return item:hasTag(tag)and predicate(item)end,false)~=nil end
    local square=f.origin;square.dirty=true
    square.haveStains=function(self)return self.dirty end;square.haveGraffiti=square.haveStains
    square.haveBloodWall=function()return false end;square.haveGrimeWall=function()return false end
    square.haveBloodFloor=function(self)return self.dirty end;square.haveGrimeFloor=square.haveBloodFloor
    square.getGraffitiObject=function()return f.world end
    square.removeBlood=function(self,a,b)
        assert(a==false and b==false and kind=='blood'and f.payments==1 and not f.bloodRemoved)
        self.dirty=false;f.bloodRemoved=true
    end
    square.removeGrime=function(self)assert(kind=='blood'and f.bloodRemoved and not f.grimeRemoved);f.grimeRemoved=true end
    square.removeGraffiti=function(self)assert(kind=='graffiti'and f.payments==1 and self.dirty);self.dirty=false;f.graffitiRemoved=true end
    if options.manual then
        e.IsoFlagType={collideN='collideN',collideW='collideW'}
        square.has=function()return false end
    else
        e.luautils.walkAdj=function()return true end
    end
    e.getWorld=function()return {getCell=e.getCell}end;e.showDebugInfoInChat=function()end
    scrap.installCleaning()
    local cursor=(kind=='blood'and e.ISCleanBloodCursor or e.ISCleanGraffitiCursor):new('','',p)
    local function enqueue(targetSquare)
        local selected=targetSquare or square
        if options.direct then
            e.ISWorldObjectContextMenu[kind=='blood'and'doCleanBlood'or'doCleanGraffiti'](p,selected)
        else cursor:create(square:getX(),square:getY(),square:getZ(),false,nil)end
        local body
        for _,action in ipairs(f.queue.queue)do if action.Type==(kind=='blood'and'ISCleanBlood'or'ISCleanGraffiti')then body=action end end
        return body
    end
    f.originalPrimary,f.originalSecondary=originalPrimary,originalSecondary
    f.cleanTool,f.cleaner,f.fluid,f.square,f.cost=tool,cleaner,fluid,square,cost
    f.initial=fluid.amount
    f.enqueue=enqueue;f.candidates=candidates
    return f
end
local function drive(f,untilAction)
    for n=1,40 do
        local action=f.queue.current
        if not action or action==untilAction then return end
        if action.Type=='ISCleanBlood'or action.Type=='ISCleanGraffiti'or action.Type=='ISInventoryTransferAction'then
            assert(action:isValid(),'unexpected invalid native cleaning chain action: '..action.Type)
        end
        f.start(action)
        if action.Type=='ISQueueActionsAction'then
            action:update();if action.action.forced then f.dispatch(action,'perform')end
        elseif action.Type=='ISInventoryTransferAction'then
            -- Native perform() can merge the next pickup, advance self.item
            -- and retain this same executor. Only its final pass calls base
            -- perform; do not model Java removal between retained iterations.
            for iteration=1,20 do
                if f.client then f.deliver(action)end
                f.phase(action,'perform')
                if not f.client then f.phase(action,'complete')end
                if #action.queueList==0 then f.remove(action);f.queue:tick();break end
                assert(f.queue.current==action and not action.action.removed and action:isValid(),
                    'native merged transfer lost its retained executor or next item')
                assert(iteration<20,'native merged cleaning pickup did not settle')
            end
        else
            if f.client and action.Type=='ISEquipWeaponAction'then local ok=action:complete();f.acknowledge(action,ok and'completed'or'rejected')end
            f.dispatch(action,'perform')
        end
    end
    error('native cleaning chain failed to settle')
end
local function tail(f)
    local book=f.book(1405,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    return f.queue.queue[#f.queue.queue],book
end
local function unchanged(f)
    assert(f.fluid.amount==f.initial and not f.payments and f.square.dirty and not f.synced,
        'preparation or cancellation paid a cleaning effect')
end
local function sparePetrol(f)
    local decoy=f.tool(1406,'Base.PetrolCan',f.inventory)
    local decoyFluid={amount=f.cost*2}
    decoyFluid.getAmount=function(self)return self.amount end
    decoyFluid.contains=function(_,value)return value==f.env.Fluid.Petrol end
    decoy.getFluidContainer=function()return decoyFluid end
    f.candidates[#f.candidates+1]=decoy
    return decoy,decoyFluid
end
local function manualCleaning(kind,client,grip,scenario)
    local both=grip=='both'
    local bottle=grip=='secondary'
    local cleared=scenario=='walk-cleared'
    local f=prep(kind,{manual=true,editor=not cleared,client=client,exact=true,twoHanded=both})
    local menu=f.env.ISWorldObjectContextMenu
    local select=kind=='blood' and menu.onCleanBlood or menu.onCleanGraffiti
    local item=bottle and f.cleaner or f.cleanTool
    if cleared then
        local pickup,equip=Placement.click(f,drive,item,grip,f.square,select,{},f.square,0)
        assert(f.queue:indexOf(pickup)<1 and f.queue:indexOf(equip)<1 and item.container==f.source,
            'the native approach did not clear the unstarted manual equipment')
    else
        Placement.withGrip(f,drive,item,grip,f.square,select,{},f.square,0)
    end
    local body
    for _,row in ipairs(f.queue.queue)do
        if row.Type=='ISCleanBlood'or row.Type=='ISCleanGraffiti'then assert(not body);body=row end
    end
    assert(body and body.cleaner==f.cleaner and body.square==f.square,'cleaning lost the selected inputs')
    local reader,book=tail(f)
    drive(f,body);unchanged(f)
    assert(f.queue.current==body and f.player.primary==f.cleanTool
        and f.player.secondary==(both and f.cleanTool or f.cleaner),'cleaning lost the required grips')
    if client then
        f.start(body)
        body.toolkitNativeTransaction,body.toolkitNativeKind=114,body.Type;f.acknowledge(body,'started')
        assert(body:complete());f.dispatch(body,'perform')
        local cleanup=f.queue.current
        assert(cleanup and cleanup.Type=='ISQueueActionsAction' and cleanup:waitToStart() and cleanup:waitToStart()
            and f.cleaner.container==f.inventory and f.cleanTool.container==f.inventory,
            'cleaning returned a borrowed item before the exact Host receipt')
        if scenario=='no-terminal' then
            f.advance(31000)
            assert(not cleanup:waitToStart(),'Host cleanup did not release its wait after timeout')
        else
            f.acknowledge(body,'completed')
        end
    end
    drive(f,reader)
    assert(f.payments==1 and f.synced==1 and f.fluid.amount==0 and not f.square.dirty,'cleaning skipped or repeated the final dose')
    if scenario=='no-terminal' then
        assert(f.cleanTool.container==f.inventory and f.cleaner.container==f.inventory
            and f.player.primary==f.cleanTool and f.player.secondary==f.cleaner,
            'unconfirmed cleaning granted a return')
    elseif cleared then
        assert(f.cleanTool.container==f.source and f.cleaner.container==f.source
            and f.player.primary==f.originalPrimary and f.player.secondary==f.originalSecondary,
            'cleared manual equipment displaced a real cleaning pickup')
    else
        assert(f.cleanTool.container==(bottle and f.source or f.inventory)
            and f.cleaner.container==(bottle and f.inventory or f.source)
            and f.player.primary==(bottle and f.originalPrimary or f.cleanTool)
            and f.player.secondary==(both and f.cleanTool or bottle and f.cleaner or f.originalSecondary),
            'cleaning did not return just the borrowed item or reassigned the manual grip')
    end
    assert(f.queue.current==reader)
    if client then assert(reader:complete())end
    drive(f)
    assert(f.player.readItem==book and f.player.readCount==2,'cleaning lost or repeated the independent reading')
end
for _,kind in ipairs({'blood','graffiti'})do
    for _,client in ipairs({false,true})do
        for _,grip in ipairs({'primary','secondary','both'})do manualCleaning(kind,client,grip)end
        manualCleaning(kind,client,'primary',client and 'no-terminal' or 'walk-cleared')
    end
end
for _,kind in ipairs({'blood','graffiti'})do
for _,editor in ipairs({true,false})do
for _,twoHanded in ipairs({false,true})do
for _,held in ipairs({'neither','tool','cleaner','both'})do
    local f=prep(kind,{editor=editor,twoHanded=twoHanded,heldTool=held=='tool'or held=='both',heldCleaner=held=='cleaner'or held=='both'})
    local case=kind..' editor='..tostring(editor)..' twoHanded='..tostring(twoHanded)..' held='..held
    local body=assert(f.enqueue(),'native cleaning body missing')
    local reader,book=tail(f)
    drive(f,body);unchanged(f)
    assert(body.cleaner==f.cleaner and body.square==f.square and f.cleanTool.container==f.inventory and f.cleaner.container==f.inventory,
        'native cleaning replaced its selected tool, cleaner or target: '..case)
    assert(f.player.primary==f.cleanTool and f.player.secondary==(twoHanded and f.cleanTool or f.cleaner),
        'native cleaning started without its stock tool/cleaner grips')
    drive(f,reader)
    assert(f.payments==1 and f.synced==1 and f.fluid.amount==f.cost and not f.square.dirty,
        'successful cleaning skipped or replayed native charge/sync/world effects')
    assert(f.player.primary==f.originalPrimary and f.player.secondary==f.originalSecondary,
        'cleaning lost the exact independent original hand grips: '..case)
    assert(f.cleanTool.container==((held=='tool'or held=='both')and f.inventory or f.source)
        and f.cleaner.container==((held=='cleaner'or held=='both')and f.inventory or f.source),
        'cleaning failed to return only its borrowed tool/cleaner')
    assert(f.queue.current==reader,'cleaning discarded its independent reader')
    drive(f);assert(f.player.readItem==book and f.player.readCount==1,'cleaning skipped or replayed its independent reader')
end
end
end
-- Exact native payment empties a normal fluid item; it does not remove it,
-- convert its type, resurrect fluid or exempt the now-empty bottle from return.
for _,twoHanded in ipairs({false,true})do
for _,heldCleaner in ipairs({false,true})do
    local f=prep(kind,{exact=true,twoHanded=twoHanded,direct=true,heldCleaner=heldCleaner})
    f.enqueue();local reader=tail(f);drive(f,reader)
    assert(f.fluid.amount==0 and f.payments==1 and f.synced==1 and f.cleaner:getFluidContainer()==f.fluid
        and f.cleaner:getID()==1404 and f.cleaner:getFullType()==(kind=='blood'and'Base.Bleach'or'Base.PetrolCan')
        and f.cleaner.container==(heldCleaner and f.inventory or f.source)and f.cleanTool.container==f.source,
        'exact cleaner depletion lost or transformed the original empty fluid item')
    assert(f.player.primary==f.originalPrimary and f.player.secondary==f.originalSecondary,'exact depletion lost the original grips')
end
end
-- A second queued target selects resources after the first cleanup. An
-- empty or positive underdose skips only that deferred request; a funded
-- second target still executes if the clicked object is present. Fully preheld
-- items may create no return row.
local deferredCases={{charges=1},{charges=1.5},{charges=2}}
if kind=='graffiti'then deferredCases[#deferredCases+1]={charges=2,replaceTarget=true}end
for _,twoHanded in ipairs({false,true})do
for _,preheld in ipairs({false,true})do
for _,case in ipairs(deferredCases)do
    local f=prep(kind,{twoHanded=twoHanded,direct=true,heldTool=preheld,heldCleaner=preheld})
    local charges=case.charges
    f.fluid.amount=f.cost*charges
    local firstBody=assert(f.enqueue())
    local second={}
    for key,value in pairs(f.square)do second[key]=value end
    second.dirty=true;second.getX=function()return 1 end
    local object={getSquare=function()return second end,getObjectIndex=function()return 0 end}
    second.getGraffitiObject=function()return object end
    second.removeBlood=function(self,a,b)
        assert(kind=='blood'and a==false and b==false and self.dirty and f.payments==2)
        self.dirty=false;f.secondCleaned=true
    end
    second.removeGrime=function()assert(kind=='blood'and f.secondCleaned);f.secondGrimeRemoved=true end
    second.removeGraffiti=function(self)
        assert(kind=='graffiti'and self.dirty and f.payments==2);self.dirty=false;f.secondCleaned=true
    end
    f.enqueue(second)
    local deferred=f.queue.queue[#f.queue.queue]
    local definitions=f.env.PZSurvivorToolkit.ActionQueueDefinitions
    local expected=definitions.resolve(firstBody)
    assert(deferred.Type=='ISQueueActionsAction'and definitions.resolve(deferred)==expected
        and expected.key=='UI_PZSurvivorToolkit_queue_native_'..firstBody.Type,
        'deferred cleaning lost its native translated presentation')
    local reader,book=tail(f)
    local bodies=0
    for _,action in ipairs(f.queue.queue)do if action.Type=='ISCleanBlood'or action.Type=='ISCleanGraffiti'then bodies=bodies+1 end end
    assert(bodies==1,'second cleaning selected its native resources before the preceding cleanup')
    local spare,spareFluid
    if kind=='graffiti' and charges==1.5 then
        -- The stock menu still selects the short can ahead of a full spare.
        drive(f,deferred)
        spare,spareFluid=sparePetrol(f)
        assert(f.env.ISWorldObjectContextMenu.canCleanGraffiti(f.player,second))
    elseif case.replaceTarget then
        drive(f,deferred)
        assert(f.queue.current==deferred and f.payments==1 and f.fluid.amount==f.cost,
            'fixture did not reach a funded deferred graffiti request')
        local replacement={getSquare=object.getSquare,getObjectIndex=object.getObjectIndex}
        second.getGraffitiObject=function()return replacement end
        assert(f.env.ISWorldObjectContextMenu.canCleanGraffiti(f.player,second),
            'replacement graffiti must still be eligible for native cleaning')
    end
    drive(f,reader)
    local cleaned=charges==2 and not case.replaceTarget
    local paid=cleaned and 2 or 1
    assert(f.payments==paid and f.synced==paid and math.abs(f.fluid.amount-f.cost*(charges-paid))<0.000000001
        and second.dirty==(not cleaned) and (f.secondCleaned==true)==cleaned,
        'deferred cleaning charged an underfunded or replaced target, or skipped an eligible target')
    if spare then
        assert(spare.container==f.inventory and spareFluid.amount==f.cost*2,'deferred cleaning used the spare petrol can')
    end
    if kind=='blood'then assert((f.secondGrimeRemoved==true)==cleaned,'second blood cleaning lost native grime removal')end
    local location=preheld and f.inventory or f.source
    assert(f.cleanTool.container==location and f.cleaner.container==location
        and f.player.primary==f.originalPrimary and f.player.secondary==f.originalSecondary,
        'deferred cleaning lost its exact borrowed returns or independent prior grips')
    drive(f);assert(f.player.readItem==book and f.player.readCount==1,'deferred cleaning lost its independent reader')
end
end
end
-- Ordinary native Stop cancels the whole queue. It pays no cleaning effect
-- or automatic bag/grip restoration, regardless of the obsolete option.
for _,twoHanded in ipairs({false,true})do
for _,force in ipairs({false,true})do
    local f=prep(kind,{force=force,twoHanded=twoHanded})
    local body=assert(f.enqueue());local reader,book=tail(f)
    drive(f,body);f.start(body);f.phase(body,'stop');f.remove(body);f.queue:tick()
    f.queue:tick()
    drive(f);unchanged(f)
    assert(f.cleanTool.container==f.inventory and f.cleaner.container==f.inventory,
        'canceled cleaning returned an unearned borrowed tool/cleaner')
    assert(f.player.primary==f.cleanTool
        and f.player.secondary==(twoHanded and f.cleanTool or f.cleaner),'cleaning cancellation automatically restored old grips')
    assert(not f.queue.current and not f.player.readItem and not f.player.readCount,
        'ordinary native cleaning cancellation retained or replayed its canceled reader')
end
end
-- Stock graffiti validity accepts any sufficiently full inventory can while
-- complete() charges the selected one. A funded decoy cannot grant restoration
-- credit to the short selected can or to its associated borrowed cleaning tool.
if kind=='graffiti'then
    local f=prep(kind,{direct=true})
    f.fluid.amount=f.cost/2
    local decoy,decoyFluid=sparePetrol(f)
    local body=assert(f.enqueue());local reader,book=tail(f)
    assert(body.cleaner==f.cleaner,'native producer replaced the selected short can with the decoy')
    drive(f,body)
    assert(body:isValid(),'fixture failed to exercise native any-can validity')
    drive(f,reader)
    assert(f.payments==1 and f.fluid.amount==0 and decoyFluid.amount==f.cost*2 and decoy.container==f.inventory
        and not f.square.dirty,'native underfunded cleaning charged the decoy or lost its world effect')
    assert(f.cleanTool.container==f.inventory and f.cleaner.container==f.inventory
        and f.player.primary==f.cleanTool and f.player.secondary==f.cleaner,
        'a funded decoy earned restoration for an underfunded selected can')
    drive(f);assert(f.player.readItem==book and f.player.readCount==1,'underfunded cleaning lost the independent reader')
end
-- Host Done may precede terminal authority. The unchanged complete() runs only
-- in the modeled server step; the client cleanup waits for its exact receipt.
do
    local f=prep(kind,{client=true,editor=false,twoHanded=true,exact=true})
    local body=assert(f.enqueue());local reader,book=tail(f)
    drive(f,body);f.start(body)
    body.toolkitNativeTransaction,body.toolkitNativeKind=110,body.Type;f.acknowledge(body,'started')
    assert(body:complete());f.dispatch(body,'perform')
    local cleanup=f.queue.current
    assert(cleanup and cleanup~=reader and cleanup.Type=='ISQueueActionsAction'and cleanup:waitToStart(),
        'Host cleaning omitted the terminal wait')
    assert(f.cleanTool.container==f.inventory and f.cleaner.container==f.inventory
        and f.player.primary==f.cleanTool and f.player.secondary==f.cleanTool,'Host cleaning returned equipment before authority')
    f.acknowledge(body,'completed');drive(f,reader)
    assert(f.fluid.amount==0 and f.payments==1 and f.cleanTool.container==f.source and f.cleaner.container==f.source
        and f.player.primary==f.originalPrimary and f.player.secondary==f.originalSecondary,
        'Host cleaning lost its earned empty bottle or prior grips: '..kind)
    assert(reader:complete());drive(f);assert(f.player.readItem==book and f.player.readCount==1,'Host cleaning lost its independent reader')
end
-- Fluid stats can arrive before the target-cleared update because stock
-- complete() sends item stats before removing stains/graffiti. A native
-- invalidity Stop must preserve this exact started operation for its terminal;
-- depletion observed in isolation cannot grant paid return ownership.
for _,editor in ipairs({true,false})do
for _,terminal in ipairs({'completed','canceled'})do
    local f=prep(kind,{client=true,editor=editor,exact=true})
    local body=assert(f.enqueue());local reader,book=tail(f)
    drive(f,body);f.start(body)
    body.toolkitNativeTransaction,body.toolkitNativeKind=111,body.Type;f.acknowledge(body,'started')
    if terminal=='completed'then
        assert(body:complete()) -- Authority pays stock effects once.
        f.square.dirty=true -- Client has received fluid stats, but not target removal.
    else
        f.fluid.amount=0 -- A foreign/replicated depletion is not this operation's success.
    end
    assert(f.square.dirty and not body:isValid(),'fixture did not model fluid-before-target native invalidity')
    f.phase(body,'stop') -- Java Stop precedes native Done and the terminal packet.
    assert(f.queue.current==body and f.queue.toolkitCancel==body,
        'Host last-dose invalidity discarded the operation before its exact terminal')
    f.remove(body);f.queue:tick()
    assert(f.queue.current==body and f.cleanTool.container==f.inventory and f.cleaner.container==f.inventory
        and not f.player.readItem,'Host last-dose invalidity inferred success from fluid depletion')
    f.acknowledge(body,terminal);f.queue:tick();drive(f,reader)
    local location=terminal=='completed'and f.source or f.inventory
    assert(f.cleanTool.container==location and f.cleaner.container==location,
        'Host last-dose terminal granted or lost borrowed return ownership')
    if terminal=='completed'then
        f.square.dirty=false -- Deliver the later authoritative target packet.
        assert(f.payments==1 and f.player.primary==f.originalPrimary and f.player.secondary==f.originalSecondary,
            'Host last-dose completion lost native payment or prior grips')
    else
        assert(not f.payments and f.square.dirty and f.player.primary==f.cleanTool and f.player.secondary==f.cleaner,
            'Host canceled last-dose race manufactured a native effect or hand restoration')
    end
    assert(f.queue.current==reader,'Host last-dose terminal lost its independent reader')
    assert(reader:complete());drive(f)
    assert(f.player.readItem==book and f.player.readCount==1,'Host last-dose race skipped or replayed its independent reader')
end
end
end
-- A matching last dose is insufficient if a different graffiti object has
-- already appeared on this square. A late terminal must not revive the queue.
do
    local f=prep('graffiti',{client=true,editor=false,exact=true})
    local body=assert(f.enqueue())
    tail(f)
    drive(f,body);f.start(body)
    body.toolkitNativeTransaction,body.toolkitNativeKind=112,body.Type
    f.acknowledge(body,'started')
    local replacement={getSquare=function()return f.square end,getObjectIndex=function()return 0 end}
    f.square.getGraffitiObject=function()return replacement end
    f.fluid.amount=0
    assert(f.square:haveGraffiti() and not body:isValid(),'expected last-dose invalidity on replaced graffiti')
    f.phase(body,'stop')
    assert(not f.queue.toolkitOutcomeWait and not f.queue.toolkitCancel,
        'Host kept a completion wait for a different graffiti object')
    f.remove(body);f.queue:tick()
    assert(not f.queue.current and #f.queue.queue==0,'replacement graffiti did not take the native stop path')
    f.acknowledge(body,'completed');f.queue:tick()
    assert(not f.queue.current and not f.player.readItem and not f.payments
        and f.square:haveGraffiti() and f.square:getGraffitiObject()==replacement
        and f.cleanTool.container==f.inventory and f.cleaner.container==f.inventory
        and f.player.primary==f.cleanTool and f.player.secondary==f.cleaner,
        'late completion restored gear or resumed work after a native stop')
end
if TestCoverage then TestCoverage('source-contract','passed')end
print('PASS source-backed blood/graffiti cleanup: stock selection/grips, paid fluid/world effects, exact empty bottle return, cancellation and Host terminal wait')
