-- Execute unchanged stock producers, bodies and ButcheringUtil. Java corpse,
-- definitions, UI and Host transport are explicit offline boundaries.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Animal restoration requires installed game Lua.') end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function fixture(kind,client,options)
    options=options or {}
    local f=create(client,{p4=false,carried=true,queue=options.editor~=false,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,
        beforeQueueLoad=function(e,native,nativeFunction)
            e.triggerEvent=function()end;e.sendEquip=function()end
            if options.manual then
                nativeFunction('shared/luautils.lua','function luautils.walkAdj(')
                nativeFunction('shared/luautils.lua','luautils.getCorrectSquareForWall = function(')
            end
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
            if not CleanUIInventoryContextMenuSource then
                nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')
            end
            native('shared/Definitions/animal/ButcheringUtil.lua')
            e.AnimalContextMenu={};e.ISButcherHookUI={};e.AnimalDefinitions={};e.AnimalPartsDefinitions={animals={}}
            nativeFunction('client/ISUI/Animal/ISAnimalContextMenu.lua','AnimalContextMenu.onButcherAnimal = function(')
            nativeFunction('client/ISUI/Animal/ISAnimalContextMenu.lua','AnimalContextMenu.onButcherAnimalFromInv = function(')
            native('shared/TimedActions/Animals/ISButcherAnimal.lua')
            for _,suffix in ipairs({'Leather','Head','Meat'}) do
                nativeFunction('client/ISUI/Animal/ISButcherHookUI.lua','function ISButcherHookUI:onRemove'..suffix..'(')
                native('shared/TimedActions/Animals/ISRemove'..suffix..'FromAnimal.lua')
            end
            for _,kind in ipairs({'ISCutAnimalOnHook','ISGatherBloodFromAnimal'}) do
                native('shared/TimedActions/Animals/'..kind..'.lua')
            end
            for _,method in ipairs({'onBleedAnimal','onSelectBucketForBlood'}) do
                nativeFunction('client/ISUI/Animal/ISButcherHookUI.lua','function ISButcherHookUI:'..method..'(')
            end
            e.ISMoveableSpriteProps={}
        end})
    local e,p=f.env,f.player
    local server
    if client then
        -- Real Host completes on a separate server. Ground ButcheringUtil
        -- explicitly refuses client mutation, so execute its unchanged body
        -- and utility against the shared Java-boundary doubles in that role.
        server={}
        for key,value in pairs(e)do server[key]=value end
        server._G=server;server.isClient=function()return false end;server.isServer=function()return true end
        for _,path in ipairs({'shared/Definitions/animal/ButcheringUtil.lua','shared/TimedActions/Animals/ISButcherAnimal.lua'})do
            local chunk=assert(loadfile(NativeActionRoot..'/'..path));setfenv(chunk,server);chunk()
        end
    end
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent');e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local primary=not options.empty and f.tool(3501,'Base.Pen',f.inventory)or nil
    local secondary=not options.empty and f.tool(3502,'Base.Pencil',f.inventory)or nil
    local knife=f.tool(3503,'Base.HuntingKnife',options.held and f.inventory or f.source)
    knife.class='HandWeapon';knife.getCategory=function()return 'Weapon'end
    knife.getSwingAnim=function()return 'Stab'end;knife.getCondition=function()return 10 end;knife.isBroken=function()return options.broken==true end
    knife.hasTag=function(_,tag)return tag==e.ItemTag.BUTCHER_ANIMAL end
    p.primary,p.secondary=options.held and knife or primary,secondary
    p.isEquipped=function(self,item)return self.primary==item or self.secondary==item end
    p.isSecondaryHandItem=function(self,item)return self.secondary==item end
    p.faceThisObject=function()end;p.getPerkLevel=function()return 0 end;p.shouldBeTurning=function()return false end
    p.SetVariable=function()end;p.reportEvent=function()end;p.addBlood=function()end
    local getWorn=p.getWornItems
    p.getWornItems=function(self)local worn=getWorn(self);worn.contains=function()return false end;return worn end
    f.inventory.getFirstTagEvalRecurse=function(_,tag,predicate)
        if tag==e.ItemTag.BUTCHER_ANIMAL and knife.container and predicate(knife)then return knife end
    end
    e.PZSurvivorToolkit.Settings.forceReequip=function()return true end
    e.Perks={Butchering='Butchering'}
    if options.manual then
        e.IsoFlagType={collideN='collideN',collideW='collideW'}
        f.origin.has=function()return false end
        assert(e.require('PZSurvivorToolkit/ActionQueueApproach').install())
    else
        e.luautils.walkAdj=function()return not options.unreachable end
    end
    e.syncVisuals=function()end;e.syncClothingFields=function()end;e.sendHumanVisual=function()end
    e.addBloodSplat=function()end;e.ZombRand=function()return 0 end;e.ZombRandFloat=function()return 0 end
    e.round=function(value)return value end;e.addXp=function()end
    e.AnimalAvatarDefinition={hen={}}
    e.AnimalPartsDefinitions.animals.henwhite={parts={},xpPerItem=1,noSkeleton=options.noSkeleton==true}
    e.AnimalDefinitions.getDef=function()return {getBreedByName=function()return {getFeatherItem=function()end}end}end
    local square=f.origin
    local body={class=kind=='ground'and'IsoDeadBody'or'IsoAnimal',index=0,
        data={parts=true,head=true,leather=true,BloodQty=0,animalRotStage=0,meatRatio=1,AnimalType='hen'}}
    body.getModData=function(self)return self.data end;body.getSquare=function(self)if self.index>=0 then return square end end
    body.getStaticMovingObjectIndex=function(self)return self.index end
    body.getObjectIDAsLong=function()return 123 end;body.hasAnimalParts=function(self)return self.data.parts==true end
    body.getCarcassName=function()return 'henwhite'end;body.getTypeAndBreed=body.getCarcassName
    body.getAnimalType=function()return 'hen'end;body.getBreed=function()return 'white'end
    body.getAnimalSize=function()return 1 end;body.isAnimalSkeleton=function(self)return self.data.skeleton~=nil end
    body.changeRotStage=function(self,value)self.data.animalRotStage=self.data.animalRotStage+value end
    body.invalidateCorpse=function()f.invalidations=(f.invalidations or 0)+1 end
    body.transmitModData=function()f.transmissions=(f.transmissions or 0)+1 end
    square.removeCorpse=function(_,candidate)assert(candidate==body);body.index=-1 end
    local hook={animal=body}
    hook.getSquare=function()return square end;hook.getObjectIndex=function()return 0 end
    hook.getAnimal=function(self)return self.animal end;hook.getUsingPlayer=function()end
    hook.setLuaHook=function()end
    hook.setPlayRemovingBloodSound=function()end
    hook.isRemovingBlood=function(self)return self.draining==true end
    hook.startRemovingBlood=function(self) self.draining=not options.noDrain end
    if kind=='bleed' then body.data.BloodQty=2 end
    if kind=='gather' then body.data.BloodQty=1 end
    local ui={chr=p,animal3D=body,knife=knife,hook=hook,resetCorpse=function()end,
        updateCorpseDatas=function()end,updateProgressBar=function()end}
    if kind=='gather' then
        -- Java fluid storage is the boundary; the selected-vessel producer,
        -- duration, dose timing and both stop paths below execute stock Lua.
        e.Fluid={AnimalBlood='AnimalBlood'};e.FluidType=e.Fluid
        local function vessel(id)
            local item=f.tool(id,'Base.Bucket',f.inventory)
            local fluid={amount=0,capacity=10}
            fluid.getAmount=function(self)return self.amount end
            fluid.getCapacity=function(self)return self.capacity end
            fluid.getSpecificFluidAmount=function(self,kind)assert(kind==e.Fluid.AnimalBlood);return self.amount end
            fluid.isFull=function(self)return self.amount>=self.capacity end
            fluid.addFluid=function(self,kind,amount)
                assert(kind==e.FluidType.AnimalBlood and amount>0 and self.amount+amount<=self.capacity)
                self.amount=self.amount+amount
            end
            item.getFluidContainer=function()return fluid end
            item.sendSyncEntity=function()f.bloodPayments=(f.bloodPayments or 0)+1 end
            return item,fluid
        end
        f.vessel,f.fluid=vessel(3510);f.decoy,f.decoyFluid=vessel(3511)
        ui.getBuckets=function()return f.list({f.vessel,f.decoy})end
        f.inventory.getFirstAvailableFluidContainer=function(_,kind)
            assert(kind=='AnimalBlood')
            if not f.fluid:isFull()then return f.vessel end
            if not f.decoyFluid:isFull()then return f.decoy end
        end
    end
    local restoration=e.require('PZSurvivorToolkit/ActionQueueAnimalRestoration')
    if options.bridge~=false then
        local before=#(f.events.OnGameStart or {})
        e.require('PZSurvivorToolkit/ActionQueueAnimals')
        if options.installFirst then restoration.install()end
        for index=before+1,#f.events.OnGameStart do f.events.OnGameStart[index]()end
        if options.repeatStartup then
            local installed=e.AnimalContextMenu.onButcherAnimal
            for index=before+1,#f.events.OnGameStart do f.events.OnGameStart[index]()end
            assert(e.AnimalContextMenu.onButcherAnimal==installed,'repeated startup nested the deferred animal producer')
        end
    end
    local inventoryProducer=e.AnimalContextMenu.onButcherAnimalFromInv
    assert(restoration.install()==true,'animal restoration did not bind')
    assert(e.AnimalContextMenu.onButcherAnimalFromInv==inventoryProducer,'inventory drop-only variant gained knife restoration')
    if options.manual then f.manualPickup,f.manualEquip=f.queueManualEquip(knife) end
    if kind=='ground'then e.AnimalContextMenu.onButcherAnimal(body,p,knife)
    elseif kind=='bleed' then e.ISButcherHookUI.onBleedAnimal(ui)
    elseif kind=='gather' then e.ISButcherHookUI.onSelectBucketForBlood(ui,f.vessel)
    else e.ISButcherHookUI['onRemove'..kind](ui)end
    f.body,f.knife,f.primary,f.secondary,f.target,f.hook=body,knife,primary,secondary,body,hook
    f.kind,f.client,f.options=kind,client,options
    local bodyType=kind=='ground'and'ISButcherAnimal'or kind=='bleed'and'ISCutAnimalOnHook'or kind=='gather'and'ISGatherBloodFromAnimal'or'ISRemove'..kind..'FromAnimal'
    local function findBody()
        for _,row in ipairs(f.queue.queue)do if row.Type==bodyType then f.action=row;return row end end
    end
    local function step()
        local row=assert(f.queue.current)
        if options.manual and row.item==knife then
            if row.Type=='ISInventoryTransferAction' then
                assert(row==f.manualPickup,'hook work queued a second knife transfer')
            elseif row.Type=='ISEquipWeaponAction' then
                assert(row==f.manualEquip,'hook work queued a second knife equip')
            end
        end
        findBody()
        if row.Type=='ISInventoryTransferAction'then f.advance(1000)end
        for attempt=1,3 do if not row:waitToStart()then break end;assert(attempt<3,'native animal row blocked: '..row.Type..'/'..kind..'/'..tostring(client)..'/'..tostring(options.editor))end
        f.start(row)
        if row==f.action then
            e.PZSurvivorToolkit.ActionQueueLifecycle.started(row)
            if client then
                row.toolkitNativeTransaction,row.toolkitNativeKind=61,row.Type;f.acknowledge(row,'started')
                if options.rebind then
                    local old=f.knife;old.container=nil
                    local canonical=f.tool(old:getID(),old:getFullType(),f.inventory)
                    canonical.class=old.class;canonical.getCategory=old.getCategory;canonical.getSwingAnim=old.getSwingAnim;canonical.getCondition=old.getCondition
                    canonical.hasTag=old.hasTag
                    p.primary,f.knife=canonical,canonical
                end
            end
            f.bodies=(f.bodies or 0)+1
        end
        if client then
            if row.Type=='ISInventoryTransferAction'then if row.transactionId~=0 then f.deliver(row)end
            elseif row.Type~='ISQueueActionsAction'then
                if not row.toolkitNativeTransaction then
                    row.toolkitNativeTransaction,row.toolkitNativeKind=62,row.Type;f.acknowledge(row,'started')
                end
                local success
                if row==f.action and kind=='ground'then
                    server.AnimalDefinitions,server.AnimalPartsDefinitions=e.AnimalDefinitions,e.AnimalPartsDefinitions
                    server.AnimalAvatarDefinition=e.AnimalAvatarDefinition
                    for _,key in ipairs({'Perks','round','ZombRand','ZombRandFloat','syncVisuals','syncClothingFields','sendHumanVisual','addBloodSplat','addXp'})do server[key]=e[key]end
                    success=server.ISButcherAnimal.complete(row)
                else local ignored;ignored,success=f.phase(row,'complete')end
                if options.ambiguous and row==f.action then body.data.parts=true;body.data.skeleton=nil;body.index=0 end
                f.acknowledge(row,success and 'completed'or'rejected')
            end
        end
        f.dispatch(row,'perform')
        if options.replaceKnife and row==f.action then
            f.inventory:DoRemoveItem(f.knife)
            f.replacement=f.tool(3509,'Base.HuntingKnife',f.inventory)
            p.primary=f.replacement
        end
        if options.foreignHook and row==f.action then hook.animal={}end
        if not client and options.ambiguous and row==f.action then body.data.parts=true;body.data.skeleton=nil;body.index=0 end
    end
    f.step,f.findBody=step,findBody
    return f
end
local function drain(f,untilBody)
    for _=1,80 do
        if not f.queue.current then return end
        if untilBody and f.findBody()==f.queue.current then return end
        f.step()
    end
    error('native animal restoration did not settle')
end
local function expireUnpaid(f)
    if f.queue.current then
        f.queue.current:waitToStart();f.queue.current:waitToStart();f.advance(30001)
    end
    drain(f)
end
for _,client in ipairs({false,true})do
    -- The hook button dispatches immediately. The enabled editor queues its
    -- native approach, preserving the manual pickup ahead of the hook work.
    local manual=fixture('Leather',client,{editor=true,manual=true})
    assert(manual.queue.current==manual.manualPickup and manual.queue:indexOf(manual.manualEquip)>0,
        'hook button did not preserve the pending manual preparation')
    local book=manual.book(3512,manual.inventory)
    manual.env.ISInventoryPaneContextMenu.readItem(book,0)
    drain(manual)
    assert(manual.bodies==1 and manual.target.data.leather==nil and manual.target.data.skinned,
        'manual knife preparation interrupted or repeated the native hook work')
    assert(#manual.effects==1 and manual.effects[1].item==manual.knife and manual.knife.container==manual.inventory
        and manual.player.primary==manual.knife and manual.player.secondary==manual.secondary,
        'hook work returned the manual knife or changed its grip')
    assert(manual.player.readItem==book and manual.player.readCount==1,'hook work lost the independent reading')
end
for _,client in ipairs({false,true})do
    for _,editor in ipairs({false,true})do
        for _,kind in ipairs({'ground','Leather','Head','Meat','bleed'})do
            local f=fixture(kind,client,{editor=editor})
            drain(f,true)
            assert(f.action and f.knife.container==f.inventory and f.player.primary==f.knife,
                'stock butchery did not borrow/equip its selected knife')
            assert(f.player.secondary==f.secondary,'single-hand knife preparation changed secondary grip')
            local state=assert(f.env.PZSurvivorToolkit.ActionQueueSettlement.operationState(f.action))
            assert(#state.borrowings==1 and state.borrowings[1].state=='active','knife pickup did not earn exact loan')
            drain(f)
            assert(f.knife.container==f.source and f.player.primary==f.primary and f.player.secondary==f.secondary,
                'paid animal body did not restore exact borrowed knife and prior grip: '..kind..'/'..tostring(client)..'/'..tostring(editor))
            assert(f.bodies==1,'animal cleanup replayed its native body')
            if kind=='ground'then assert(f.target.data.parts==nil and f.target.data.skeleton=='true'and f.invalidations==1)
            elseif kind=='bleed'then assert(f.hook:isRemovingBlood() and f.target.data.BloodQty==2)
            elseif kind=='Leather'then assert(f.target.data.leather==nil and f.target.data.skinned)
            elseif kind=='Head'then assert(f.target.data.head==nil and f.target.data.headless)
            else assert(f.target.data.parts==nil and f.target.data.BloodQty==0)end
        end
    end
    for _,options in ipairs({{empty=true},{noSkeleton=true},{rebind=client},{bridge=false},{installFirst=true},{repeatStartup=true}})do
        local f=fixture('ground',client,options);drain(f)
        assert(f.bodies==1 and f.knife.container==f.source and f.player.primary==f.primary and f.player.secondary==f.secondary)
        if options.noSkeleton then assert(f.target.index==-1 and f.invalidations==1,'native no-skeleton corpse removal changed')end
    end
    local held=fixture('ground',client,{held=true});drain(held)
    assert(held.knife.container==held.inventory and held.player.primary==held.knife,'already held knife gained a bag return')
    local noDrain=fixture('bleed',client,{noDrain=true})
    drain(noDrain,true);noDrain.step();expireUnpaid(noDrain)
    assert(noDrain.knife.container==noDrain.inventory and noDrain.player.primary==noDrain.knife,
        'cut with no native drain incorrectly returned the knife')
    local blocked=fixture('ground',client,{unreachable=true});drain(blocked)
    assert(not blocked.bodies and blocked.knife.container==blocked.source,'failed approach borrowed a knife')
    local ambiguous=fixture('ground',client,{ambiguous=true});drain(ambiguous,true);ambiguous.step()
    expireUnpaid(ambiguous)
    assert(ambiguous.knife.container==ambiguous.inventory and ambiguous.player.primary==ambiguous.knife,
        'unconfirmed native result earned a bag or grip return')
    local missing=fixture('ground',client,{replaceKnife=true});drain(missing,true);missing.step();expireUnpaid(missing)
    assert(missing.knife.container==nil and missing.player.primary==missing.replacement
        and missing.replacement.container==missing.inventory,'same-type replacement knife paid another exact input loan')
    local switched=fixture('Meat',client,{foreignHook=true});drain(switched,true);switched.step();expireUnpaid(switched)
    assert(switched.knife.container==switched.inventory and switched.player.primary==switched.knife,
        'replacement hook animal paid a different admitted corpse')
    for _,retain in ipairs({false,true})do
        local f=fixture('ground',client);drain(f,true)
        local selected=retain and f.knife or f.tool(3504,'Base.Spoon',f.inventory)
        f.env.ISInventoryPaneContextMenu.OnPrimaryWeapon({selected},0)
        drain(f)
        assert(f.player.primary==selected and f.player.secondary==f.secondary,'old butchery cleanup replaced explicit hand intent')
        assert(f.knife.container==(retain and f.inventory or f.source),'new knife choice lost exact loan location')
    end
    -- An unfinished native body grants no automatic cleanup, including while
    -- the old ForceReequip option is enabled. Keep its exact tool in the root.
    for _,editor in ipairs({false,true})do
        local f=fixture('ground',client,{editor=editor});drain(f,true)
        f.start(f.action);f.env.PZSurvivorToolkit.ActionQueueLifecycle.started(f.action)
        if client then f.action.toolkitNativeTransaction,f.action.toolkitNativeKind=63,f.action.Type;f.acknowledge(f.action,'started')end
        local tickBoundary=#f.events.OnTick
        f.action:forceStop();f.stop(f.action)
        for index=tickBoundary+1,#f.events.OnTick do f.events.OnTick[index]()end
        drain(f)
        assert(f.knife.container==f.inventory and f.player.primary==f.knife and f.player.secondary==f.secondary,
            'unfinished animal cancellation restored its bag or grip')
        assert(f.target.data.parts==true and not f.target.data.skeleton,'cancellation paid or replayed butchery')
    end
end
-- SP gathering normally ends inside the stock updateBucket's forceStop. A
-- manual stop after an earlier paid dose must not acquire that private proof.
for _,editor in ipairs({false,true})do
    local function beginGather()
        local f=fixture('gather',false,{editor=editor})
        drain(f,true)
        local action=assert(f.action)
        assert(action.Type=='ISGatherBloodFromAnimal'and action.bucket==f.vessel
            and action.body==f.target and action.hook==f.hook,'stock gather changed its selected vessel or corpse')
        assert(action.maxTime==62 and action.timer==0 and action.lastTimer==0,
            'stock gather duration or initial timing changed')
        assert(f.knife.container==f.inventory and f.player.primary==f.knife and f.player.secondary==f.secondary,
            'cut preparation did not retain the exact borrowed knife for gathering')
        assert(not f.hook:isRemovingBlood()and f.target.data.BloodQty==1 and f.fluid.amount==0,
            'the selected-vessel cut drained blood before native gathering')
        f.start(action);f.env.PZSurvivorToolkit.ActionQueueLifecycle.started(action)
        return f,action
    end
    local function dose(f,action)
        -- Advance the existing unit-multiplier game clock through one native
        -- dose period; never call addFluid or debit BloodQty from the test.
        for _=1,action.timePerLiter do action:update()end
        assert(f.decoyFluid.amount==0 and f.vessel.container==f.inventory and f.decoy.container==f.inventory,
            'gathering substituted, moved or filled another ordinary vessel')
    end
    local f,action=beginGather()
    dose(f,action)
    assert(f.fluid.amount==.5 and f.target.data.BloodQty==.5 and f.bloodPayments==1,
        'first stock gather dose did not debit the corpse into its exact selected vessel')
    assert(f.queue.current==action and not f.queue.toolkitCancel and f.knife.container==f.inventory,
        'partial gathered blood prematurely earned knife restoration')
    dose(f,action)
    assert(f.fluid.amount==1 and f.target.data.BloodQty==0 and f.bloodPayments==2,
        'stock final gather dose was lost or replayed')
    assert(f.queue.current==action and f.queue.toolkitCancel==action and f.queue.toolkitCancelStopped
        and f.knife.container==f.inventory and f.player.primary==f.knife,
        'native SP final update did not classify its synchronous paid stop or returned before native removal')
    -- Java episode removal is modeled explicitly. Do not invent a native
    -- forceStop request: this stock class calls base stop synchronously.
    -- The empty carcass now fails the stock validator. Java may deliver stop
    -- once more on this same native action before removing it.
    assert(not action:isValid())
    action:stop()
    f.remove(action);f.queue:tick();drain(f)
    assert(f.knife.container==f.source and f.player.primary==f.primary and f.player.secondary==f.secondary,
        'normal selected-vessel gather failed to return the same knife and original hands')
    assert(f.fluid.amount==1 and f.target.data.BloodQty==0 and f.bloodPayments==2 and f.decoyFluid.amount==0,
        'normal gather cleanup replayed a paid blood dose')

    local interrupted,stopped=beginGather()
    dose(interrupted,stopped)
    stopped:forceStop()
    interrupted.remove(stopped);interrupted.queue:tick();drain(interrupted)
    assert(interrupted.knife.container==interrupted.inventory and interrupted.player.primary==interrupted.knife
        and interrupted.player.secondary==interrupted.secondary,
        'manual gather stop after a paid dose restored the knife or previous grip')
    assert(interrupted.fluid.amount==.5 and interrupted.target.data.BloodQty==.5 and interrupted.bloodPayments==1
        and interrupted.decoyFluid.amount==0 and interrupted.vessel.container==interrupted.inventory,
        'manual gather stop lost or replayed its actual partial blood')
end
if TestCoverage then TestCoverage('source-contract','passed')end
print('Native ground/hook butchery: exact selected knife/vessel, paid endpoints, native gather stop, manual intent and unfinished cancellation passed.')
