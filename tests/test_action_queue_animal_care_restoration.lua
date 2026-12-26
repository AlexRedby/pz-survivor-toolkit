-- Stock care producers and native bodies with shared queue/loan settlement.
-- Java animal digestion, wool storage, fluids and network delivery are doubles.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Animal care requires installed game Lua.') end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function fixture(kind,client,options)
    options=options or {}
    local f=create(client,{p4=false,carried=true,queue=options.editor~=false,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,
        beforeQueueLoad=function(e,native,nativeFunction)
            e.triggerEvent=function()end;e.sendEquip=function()end
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
            if not CleanUIInventoryContextMenuSource then
                nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')
            end
            native('client/TimedActions/WalkToTimedActionF.lua')
            e.AnimalContextMenu={}
            for _,method in ipairs({'doFeedFromHandMenu','onFeedAnimalFood','onGiveWater','onShearAnimal','onMilkAnimal'}) do
                nativeFunction('client/ISUI/Animal/ISAnimalContextMenu.lua','AnimalContextMenu.'..method..' = function(')
            end
            for _,name in ipairs({'ISFeedAnimalFromHand','ISGiveWaterToAnimal','ISShearAnimal'}) do
                native('shared/TimedActions/Animals/'..name..'.lua')
            end
            native('shared/TimedActions/ISPickupDung.lua')
            e.ISPickDungCursor=e.ISBaseObject:derive('ISPickDungCursor')
            nativeFunction('server/Animal/ISPickDungCursor.lua','function ISPickDungCursor:create(')
            e.ISMoveableSpriteProps={}
        end})
    local e,p=f.env,f.player
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local scrap=e.PZSurvivorToolkit.ActionQueueWorldScrap
    local dispatch=scrap.animalCare
    scrap.animalCare=function(callback,actor,target,binding,...)
        f.careTarget,f.careBinding=target,binding
        return dispatch(callback,actor,target,binding,...)
    end
    local care=e.require('PZSurvivorToolkit/ActionQueueAnimalCareRestoration')
    e.PZSurvivorToolkit.Settings.forceReequip=function()return options.force==true end
    local primary=f.tool(3401,'Base.Pen',f.inventory)
    local secondary=f.tool(3402,'Base.Pencil',f.inventory)
    local tool=f.tool(3403,kind=='feed' and 'Base.Carrot' or kind=='dung' and 'Base.Rake'
        or kind=='water' and 'Base.Bucket' or options.electric and 'Base.SheepElectricShears' or 'Base.SheepShears',
        options.held and f.inventory or f.source)
    tool.food=-.2;tool.amount=options.waterAmount or 1;tool.uses=500;tool.condition=10
    tool.getFluidContainer=function(self)
        if kind=='water' then return {getAmount=function()return self.amount end,
            getCapacity=function()return 1 end,isEmpty=function()return self.amount==0 end,
            removeFluid=function(_,amount)self.amount=math.max(0,self.amount-amount)end}end
    end
    tool.IsDrainable=function()return options.electric==true end
    tool.getHungerChange=function(self)return self.food end
    tool.getFullName=tool.getFullType
    tool.setChef=function()end
    tool.getWorldItem=function()end
    tool.getCondition=function(self)return self.condition end
    tool.getCurrentUses=function(self)return self.uses end
    if kind=='feed' then tool.class='Food' end
    if kind=='dung' then
        tool.class='HandWeapon';tool.getCategory=function()return 'Weapon'end
        tool.isTwoHandWeapon=function()return true end;tool.getSwingAnim=function()return 'Rake'end
    end
    p.primary,p.secondary=options.held and tool or primary,secondary
    p.isEquipped=function(self,item)return self.primary==item or self.secondary==item end
    p.faceThisObject=function()end;p.stopOrTriggerSound=function()end;p.setIsAiming=function()end
    p.setVariable=function()end
    p.getFullName=function()return 'Test survivor'end
    p.DistToSquared=function()return 1 end
    p.getPathFindBehavior2=function()return {pathToLocationF=function()end,cancel=function()end}end
    p.getWornItems=function()return {size=function()return 0 end,contains=function()return false end,getItem=function()end}end
    e.CharacterStat={HUNGER='hunger',THIRST='thirst'}
    e.Perks={Husbandry='Husbandry'}
    e.addXp=function()end;e.sendServerCommandV=function()end;e.sendFeedAnimalFromHand=function()end
    e.sendServerCommand=function()end;e.sendAddItemsToContainer=function()end
    e.luautils.walkAdj=function()return true end
    local sq=f.origin
    sq.dung=true;sq.checkHaveDung=function(self)return self.dung end
    sq.removeAllDung=function(self)self.dung=false;f.dungOutputs=(f.dungOutputs or 0)+1;return {}end
    e.getSquare=function(x,y,z)if x==sq:getX() and y==sq:getY() and z==sq:getZ()then return sq end end
    f.inventory.AddItems=function(_,items)return items end
    f.inventory.getItemWithIDRecursiv=function(_,id)return f.inventory:getItemById(id) or f.source:getItemById(id)end
    local animal={class='IsoAnimal',hunger=.4,thirst=options.thirst or .4,wool=3,blocked=false}
    animal.getBehavior=function()return {setBlockMovement=function(_,value)animal.blocked=value end}end
    animal.getSquare=function()return sq end;animal.isExistInTheWorld=function()return true end
    animal.getVehicle=function()end
    animal.getAttachmentWorldPos=function()return {x=function()return 0 end,y=function()return 0 end,z=function()return 0 end}end
    animal.getStats=function()return {get=function(_,stat)return animal[stat]end,
        remove=function(_,stat,amount)animal[stat]=math.max(0,animal[stat]-amount)end}end
    animal.getData=function()return {getWoolQuantity=function()return animal.wool end,
        getMaxSize=function()return 1 end,getMinSize=function()return 0 end,getSize=function()return .5 end}end
    animal.getStress=function()return 0 end;animal.getThirst=function()return animal.thirst end
    animal.getThirstBoost=function()return 1 end;animal.getFeedByHandAnim=function()return 'FeedAnimal'end
    animal.getOnlineID=function()return 35 end
    animal.feedFromHand=function(_,actor,item)
        assert(actor==p and item==tool);animal.hunger=0;f.feedings=(f.feedings or 0)+1
        if options.consumed then f.inventory:DoRemoveItem(item);p.primary=nil
        else item.food=-.1 end
    end
    animal.shearAnimal=function(_,actor,item)
        assert(actor==p and item==tool);animal.wool=animal.wool-1
        if animal.wool<1 then f.ownShearTerminal=true end
        f.woolOutputs=(f.woolOutputs or 0)+1
        if options.electric then item.uses=item.uses-1 end
        item.condition=item.condition-1
        return true
    end
    -- Model the optional server fact on its existing receipt, without accepting
    -- live target state as attribution to this exact actor/action.
    local acknowledge=f.acknowledge
    f.acknowledge=function(action,state)
        if action.Type~='ISShearAnimal' or state~='completed' then return acknowledge(action,state)end
        for _,callback in ipairs(f.events.OnServerCommand or {})do
            callback('PZSurvivorToolkitActions','State',{protocol=1,player=p:getOnlineID(),
                transaction=action.toolkitNativeTransaction,kind=action.toolkitNativeKind,
                token='00000000-0000-0000-0000-000000000001',state=state,
                shearOutcome=not options.missingOutcome and (f.ownShearTerminal and 'completed' or 'unfinished') or nil})
        end
    end
    local original=e.AnimalContextMenu.onFeedAnimalFood
    local milk=e.AnimalContextMenu.onMilkAnimal
    care.install()
    assert(e.AnimalContextMenu.onFeedAnimalFood~=original,'care restoration did not bind')
    assert(e.AnimalContextMenu.onMilkAnimal==milk,'milking acquired an unborrowed bucket return')
    if options.manual then f.manualPickup,f.manualEquip=f.queueManualEquip(tool) end
    if kind=='dung' then
        local cursor=setmetatable({character=p,rake=tool,radius=1},e.ISPickDungCursor)
        e.ISPickDungCursor.__index=e.ISPickDungCursor
        cursor:create(sq:getX(),sq:getY(),sq:getZ(),false,'')
    elseif kind=='shear' then e.AnimalContextMenu.onShearAnimal(animal,p,tool)
    else e.AnimalContextMenu[kind=='feed' and 'onFeedAnimalFood' or 'onGiveWater'](p,animal,tool)end
    local body
    for _,row in ipairs(f.queue.queue) do
        if row.Type=='ISFeedAnimalFromHand' or row.Type=='ISGiveWaterToAnimal'
            or row.Type=='ISShearAnimal' or row.Type=='ISPickupDung' then body=row end
    end
    assert(body,'native care producer queued no body')
    local function step()
        local row=assert(f.queue.current)
        if options.manual and row.item==tool then
            if row.Type=='ISInventoryTransferAction' then
                assert(row==f.manualPickup,'shearing queued a second shears transfer')
            elseif row.Type=='ISEquipWeaponAction' then
                assert(row==f.manualEquip,'shearing queued a second shears equip')
            end
        end
        if row.Type=='ISQueueActionsAction' then
            row:waitToStart()
            if options.interrupted then row:waitToStart()end
            assert(not row:waitToStart(),'care cleanup remained blocked')
        end
        if row.Type=='ISWalkToTimedActionF' then row.action.setAllowedWhileDraggingCorpses=function()end end
        if not (row==body and f.prestarted) then
            f.start(row)
            if row==body then e.PZSurvivorToolkit.ActionQueueLifecycle.started(row)end
        end
        if row.Type=='ISQueueActionsAction' then row:update();if row.action.forced then f.dispatch(row,'perform')end;return end
        if row.Type=='ISInventoryTransferAction' then
            if client then f.deliver(row)end
        elseif client and row.Type~='ISWalkToTimedActionF' and row.Type~='ISWalkToTimedAction' then
            if not row.toolkitNativeTransaction then
                f.transaction=(f.transaction or 30)+1;row.toolkitNativeTransaction,row.toolkitNativeKind=f.transaction,row.Type
                f.acknowledge(row,'started')
            end
            assert(row:complete());f.acknowledge(row,'completed')
        end
        f.dispatch(row,'perform')
    end
    f.toolFactory=f.tool
    f.step=step;f.body=body;f.tool=tool;f.primary=primary;f.secondary=secondary;f.animal=animal;f.kind=kind
    return f
end
local function drain(f,untilAction)
    for _=1,60 do if not f.queue.current or f.queue.current==untilAction then return end;f.step()end
    error('native care chain failed to settle')
end
local function startCare(f,client)
    f.start(f.body)
    f.env.PZSurvivorToolkit.ActionQueueLifecycle.started(f.body)
    f.prestarted=true
    if f.kind=='shear' then
        -- The actual native update pays incrementally; Java creates
        -- floor wool and applies wear outside this Lua harness.
        for _=1,3 do
            if client then f.animal:shearAnimal(f.player,f.tool)
            else f.body.timer=f.body.timer+f.body.timePerLiter;f.body:update()end
        end
    end
end
for _,client in ipairs({false,true})do
    for _,editor in ipairs({false,true})do
        -- The shear menu queues its approach directly and preserves the
        -- previous native inventory command in either editor mode.
        local manual=fixture('shear',client,{editor=editor,manual=true})
        assert(manual.queue.current==manual.manualPickup and manual.queue:indexOf(manual.manualEquip)>0,
            'shearing menu did not preserve the pending manual preparation')
        local book=manual.book(3412,manual.inventory)
        manual.env.ISInventoryPaneContextMenu.readItem(book,0)
        drain(manual,manual.body)
        assert(manual.queue.current==manual.body and manual.player.primary==manual.tool)
        startCare(manual,client)
        drain(manual)
        assert(manual.animal.wool==0 and manual.woolOutputs==3 and manual.tool.condition==7,
            'manual shears preparation interrupted or repeated the native shearing')
        assert(#manual.effects==1 and manual.effects[1].item==manual.tool and manual.tool.container==manual.inventory
            and manual.player.primary==manual.tool and manual.player.secondary==manual.secondary,
            'shearing returned the manual tool or changed its grip')
        assert(manual.player.readItem==book and manual.player.readCount==1,'shearing lost the independent reading')
    end
end
for _,client in ipairs({false,true})do
    for _,kind in ipairs({'feed','shear','dung'})do
        for _,editor in ipairs({false,true})do
            local f=fixture(kind,client,{editor=editor})
            drain(f,f.body)
            assert(f.player.primary==f.tool and f.tool.container==f.inventory,'care preparation lost the exact borrowed input')
            startCare(f,client)
            drain(f)
            assert(f.player.primary==f.primary and f.player.secondary==f.secondary and f.tool.container==f.source,
                'care completion failed to restore hands and return the exact surviving input: '..kind)
            assert(kind~='feed' or f.feedings==1 and f.tool.food==-.1,'feeding replayed digestion or erased the native partial food')
            assert(kind~='shear' or f.woolOutputs==3 and f.animal.wool==0,'shearing replayed yield')
            assert(kind~='dung' or f.dungOutputs==1 and not f.origin.dung,'raking replayed output')
        end
    end
    local f=fixture('feed',client,{consumed=true})
    drain(f)
    assert(f.feedings==1 and f.tool.container==nil and f.player.primary==f.primary and f.player.secondary==f.secondary,
        'consumed food was returned, recreated or blocked the earned hand restoration client='..tostring(client)
            ..' feeding='..tostring(f.feedings)..' container='..tostring(f.tool.container)
            ..' primary='..tostring(f.player.primary and f.player.primary:getFullType())
            ..' secondary='..tostring(f.player.secondary and f.player.secondary:getFullType()))
end
-- The menu already stops the next animal before a single step in its
-- operation runs. Even an untouched tail is not an effect-free deletion.
for _,client in ipairs({false,true})do
    for _,kind in ipairs({'feed','shear'})do
        local f=fixture(kind,client,{held=true})
        local env,q,p=f.env,f.queue,f.player
        local api,policy=env.PZSurvivorToolkit.ActionQueue,env.PZSurvivorToolkit.ActionQueuePolicy
        local other=setmetatable({blocked=false},{__index=f.animal})
        local changes=0
        other.getBehavior=function()return {setBlockMovement=function(_,blocked)
            other.blocked=blocked;changes=changes+1
        end}end
        if kind=='feed' then env.AnimalContextMenu.onFeedAnimalFood(p,other,f.tool)
        else env.AnimalContextMenu.onShearAnimal(other,p,f.tool)end
        local walk,body=q.queue[#q.queue-1],q.queue[#q.queue]
        local token=body.toolkitQueueOperation
        assert(other.blocked and changes==1 and not token.toolkitStarted and not walk.action
            and not body.action and walk.toolkitQueueOperation==token and body.animal==other)
        local contract,source=policy.inspect(body)
        assert(source=='toolkit.animal-care' and contract.targets[other] and contract.items[f.tool:getID()]
            and contract.positions[p] and contract.hands==p and contract.equipment==p)
        assert(contract.knownInputs==false and contract.unknownOutputs and not contract.edit
            and not contract.cancelWaiting and contract.cancelOperation==false)
        for _,decision in ipairs({policy.previewCancel(q,body,false),policy.evaluateCancel(q,walk,true),
                policy.previewMove(q,body,f.body,false),policy.evaluateMove(q,walk,f.body,false)})do
            assert(decision.reason=='edit_animal_care' and decision.blocker==body and not decision.allowed,
                kind..' missing animal protection: '..tostring(decision.reason))
        end
        assert(not api.cancel(q,body) and not api.cancelOperation(q,walk) and not api.move(q,body,f.body,false))
        assert(q.queue[#q.queue]==body and q.queue[#q.queue-1]==walk and not token.toolkitCancelled
            and other.blocked and changes==1 and not f.feedings and not f.woolOutputs)
        -- An old descriptor, a copied marker or a changed callback cannot
        -- authenticate another target or make native work editable.
        contract.cancelOperation=true;contract.cancelWaiting=true
        local copy=setmetatable({},getmetatable(body))
        for key,value in pairs(body)do copy[key]=value end
        assert(not policy.inspect(copy))
        local field=kind=='feed' and 'food' or 'shear'
        for key,value in pairs({animal=f.animal,[field]=f.primary,toolkitQueueOperation={},
                onCompleteFunc=function()error('preview executed a callback')end})do
            local before=body[key];body[key]=value
            assert(not policy.inspect(body) and not api.cancel(q,body),kind..' stale binding: '..key)
            body[key]=before
        end
        walk.toolkitQueueOperation={}
        assert(not policy.inspect(body) and not api.cancel(q,body))
        walk.toolkitQueueOperation=token
        assert(policy.inspect(body).cancelOperation==false and other.blocked and changes==1)
        if kind=='feed' then
            -- A carried animal uses the same body without a movement block.
            local carried=setmetatable({isExistInTheWorld=function()return false end,
                getVehicle=function()return nil end},{__index=other})
            env.AnimalContextMenu.onFeedAnimalFood(p,carried,f.tool)
            local feed=q.queue[#q.queue]
            assert(feed.animal==carried and changes==1 and not policy.inspect(feed))
            assert(policy.previewCancel(q,feed,false).reason~='edit_animal_care' and not api.cancel(q,feed))
        end
    end
end
-- Feeding a carried animal appends only the feed body. The animal item is
-- in both hands. Only a direct solid meal gets a supported queue contract.
local function carriedFixture(client,change,editor)
    local f=fixture('feed',client,{held=true,editor=editor})
    local p,env=f.player,f.env
    local held=f.toolFactory(3405,'Base.Animal',f.inventory)
    held.class='AnimalInventoryItem'
    local a=setmetatable({blocked=false,dead=false,id=77},{__index=f.animal})
    a.getAnimalID=function(self)return self.id end
    a.isDead=function(self)return self.dead end
    a.isExistInTheWorld=function()return false end
    a.getBehavior=function()return {setBlockMovement=function()error('carried menu stopped the animal')end}end
    held.getAnimal=function(self)return self.animal end
    held.animal=a
    p.primary,p.secondary=held,held
    if change then change(f,held,a) end
    local n=#f.queue.queue
    env.AnimalContextMenu.onFeedAnimalFood(p,a,f.tool)
    local body=f.queue.queue[n+1]
    assert(#f.queue.queue==n+1 and not body.action)
    assert(body.Type==(f.wornMeal and 'PZSurvivorToolkitFeedFromBag' or 'ISFeedAnimalFromHand'),body.Type)
    return f,held,a,body
end
for _,client in ipairs({false,true})do
    local f,held,a,body=carriedFixture(client)
    local q,p=f.queue,f.player
    local api,policy=f.env.PZSurvivorToolkit.ActionQueue,f.env.PZSurvivorToolkit.ActionQueuePolicy
    local c,source=policy.inspect(body)
    assert(source=='toolkit.animal-care' and c and c.carriedFeed and not c.animalMovement
        and c.items[held:getID()] and c.items[f.tool:getID()] and c.targets[a] and c.hands==p
        and c.knownInputs==false and c.unknownOutputs and not c.edit and c.cancelOperation==false,
        'missing carried animal and food dependency')
    local token=body.toolkitQueueOperation
    for _,decision in ipairs({policy.previewCancel(q,body,false),policy.evaluateCancel(q,body,true),
            policy.previewMove(q,body,f.body,false)})do
        assert(not decision.allowed and decision.reason=='edit_carried_feed' and decision.blocker==body,
            tostring(decision.reason))
    end
    assert(not api.cancel(q,body) and not api.cancelOperation(q,body) and not api.move(q,body,f.body,false))
    assert(q.queue[#q.queue]==body and not token.toolkitCancelled and f.tool.food==-.2 and a.hunger==.4)
    local function stale(object,key,value)
        local old=object[key]
        object[key]=value
        assert(not policy.inspect(body) and not api.cancel(q,body),'accepted stale carried '..key)
        object[key]=old
    end
    stale(p,'primary',nil);stale(p,'secondary',f.secondary)
    stale(held,'container',f.source);stale(held,'animal',f.animal)
    stale(a,'id',78);stale(a,'dead',true);stale(a,'getVehicle',function()return {}end)
    stale(a,'isExistInTheWorld',function()return true end)
    stale(body,'animal',f.animal);stale(body,'food',f.primary)
    stale(body,'toolkitQueueOperation',{});stale(body,'onCompleteFunc',function()error('preview callback')end)
    stale(f.tool,'food',-.1);stale(f.tool,'container',f.source)
    assert(policy.inspect(body).carriedFeed)
    -- Same animal and selected food can be referenced by a later operation.
    f.env.AnimalContextMenu.onFeedAnimalFood(p,a,f.tool)
    local later=q.queue[#q.queue]
    assert(later~=body and policy.inspect(later).items[held:getID()] and not api.cancelOperation(q,body))
    f.tool.food=-.1
    assert(not policy.inspect(later) and not policy.inspect(body))
    -- Only the solid food actually selected in a still worn bag can use
    -- this route. Equipping the food would release the animal.
    local function fromBag(b,held,animal)
        local source=b.source
        local bag=source:getContainingItem()
        b.wornMeal=true
        bag.equipped=true
        b.player.isEquippedClothing=function(_,item)return item==bag and bag.equipped end
        animal.getBehavior=function()return {setBlockMovement=function(_,value)b.blocked=value end}end
        b.tool.container=source
        b.tool.getFoodType=function()return 'Vegetables'end
        b.tool.isRotten=function(self)return self.rotten==true end
        b.tool.isSpice=function()return false end
        b.tool.isAnimalFeed=function()return false end
        animal.getEatTypePossibleFromHand=function()
            b.dietLookups=(b.dietLookups or 0)+1
            return b.list({'Vegetables'})
        end
    end
    if not client then
        local function pair(editor)
            -- SP can call StartAction for the next row from inside perform, before
            -- the engine calls complete on the first row. No walk separates these.
            local b,_,hen=carriedFixture(false,fromBag,editor)
            local q,p=b.queue,b.player
            q:resetQueue()
            local sounds=0
            p.playSound=function()sounds=sounds+1;return 9 end
            p.StartAction=function(_,native)b.start(native:getTable())end
            local choose=b.env.AnimalContextMenu.onFeedAnimalFood
            choose(p,hen,b.tool)
            choose(p,hen,b.tool)
            local first,second=q.queue[1],q.queue[2]
            assert(q.current==first and first.startedMeal and not second.action and sounds==1)
            b.dispatch(first,'perform')
            assert(q.current==second and b.feedings==1 and b.tool.food==-.1)
            assert(not second.startedMeal and sounds==1 and not b.blocked and second:getDuration()==1,
                'the full animal started a second feeding timer or sound')
            b.dispatch(second,'perform')
            assert(not q.current and b.feedings==1 and b.tool.food==-.1 and not b.blocked)
        end
        pair(true);pair(false)
    end
    -- The submenu keeps the exact reference from menu creation until click.
    -- The same carrot may already have been eaten by a preceding command.
    do
        local b,_,hen=carriedFixture(client,fromBag)
        local e,p=b.env,b.player
        local click
        b.inventory.getAllEvalRecurse=function(_,eligible)
            assert(eligible(b.tool))
            return b.list({b.tool})
        end
        local menu={addOption=function(_,_,actor,callback,animal,food)
            if callback then
                assert(actor==p and animal==hen and food==b.tool)
                click=function()callback(actor,animal,food)end
            end
            return {}
        end,addSubMenu=function()end}
        e.ISContextMenu.getNew=function()return menu end
        e.AnimalContextMenu.doFeedFromHandMenu(p,hen,menu)
        local count=#b.queue.queue
        b.source:DoRemoveItem(b.tool)
        local other=b.toolFactory(3406,b.tool:getFullType(),b.inventory)
        assert(click)()
        assert(#b.queue.queue==count and not b.feedings and other:getContainer()==b.inventory,
            'the stale menu appended a missing or substitute meal')
        -- A world object is not proof that the meal was consumed.
        b.tool.getWorldItem=function()return {}end
        click()
        local unclaimed=b.queue.queue[count+1]
        assert(unclaimed and unclaimed.Type=='ISFeedAnimalFromHand' and unclaimed.food==b.tool)
    end
    for _,editor in ipairs({true,false})do
        local b,carrier,hen,feed=carriedFixture(client,fromBag,editor)
        local pack=b.source:getContainingItem()
        assert(not b.inventory:contains(b.tool) and feed:isValid(),'worn carrot rejected by the carried meal')
        assert(feed.food==b.tool and feed.animal==hen and not b.env.PZSurvivorToolkit.ActionQueuePolicy.inspect(feed))
        if editor then
            local api=b.env.PZSurvivorToolkit.ActionQueue
            local verdict=b.env.PZSurvivorToolkit.ActionQueuePolicy.previewCancel(b.queue,feed,false)
            assert(not verdict.allowed and verdict.reason=='edit_unknown',tostring(verdict.reason))
            assert(not api.cancel(b.queue,feed) and not api.move(b.queue,feed,b.body,false))
        end
        for _=1,20 do assert(feed:isValid()) end
        assert(b.dietLookups==1,'recreated the hand-feeding menu diet during validation')
        local env=b.env
        local nativeClient,nativeServer=env.isClient,env.isServer
        -- Host recreates the body from the serialized arguments. Its own
        -- acceptance must be checked again when the native timer expires.
        local function authority(original)
            local action=env.PZSurvivorToolkitFeedFromBag:new(b.player,original.holderID,
                original.animalID,original.bagID,original.foodID,original.foodType)
            action.netAction={}
            action:serverStart()
            return action
        end
        env.isClient=function()return false end
        env.isServer=function()return client end
        local function reject(object,field,value)
            local action=authority(feed)
            assert(action.food==b.tool and action.animal==hen)
            if client then assert(action.accepted==action.netAction) end
            local old=object[field];object[field]=value
            assert(action:complete() and not b.feedings,'stale bag feed paid '..field)
            object[field]=old
            assert(action:complete() and not b.feedings,'skipped meal was replayed')
        end
        reject(pack,'equipped',false);reject(pack,'container',nil);reject(b.player,'secondary',nil)
        reject(carrier,'animal',b.animal);reject(hen,'dead',true);reject(hen,'id',78)
        reject(b.tool,'container',nil);reject(b.tool,'food',0);reject(b.tool,'rotten',true)
        reject(b.tool,'container',b.inventory);reject(b.tool,'id',8437);reject(pack,'id',8458)
        reject(b.tool,'getFoodType',function()return 'Meat'end)
        reject(b.tool,'getFluidContainer',function()return {}end)
        reject(b.tool,'isAnimalFeed',function()return true end)
        reject(b.animal,'hunger',0)
        reject(env.ISFeedAnimalFromHand,'complete',function()error('changed completion')end)
        if client then
            local wrong=authority(feed)
            wrong.netAction={}
            assert(wrong:complete() and not b.feedings)
            wrong=authority(feed)
            wrong.accepted=nil
            assert(wrong:complete() and not b.feedings)
        end
        -- Transferring this same item before the timer begins preserves the
        -- stock main-inventory route, including the fresh-food requirement.
        local function moveBeforeBegin(spoiled)
            local pending=authority(feed)
            local begin=env.ISBaseTimedAction.begin
            env.ISBaseTimedAction.begin=function(action)assert(action==pending)end
            b.tool.container=b.inventory;b.tool.rotten=spoiled
            pending:begin()
            env.ISBaseTimedAction.begin=begin
            assert(pending.bagID==0 and pending:getDuration()==(spoiled and 1 or 150))
            if client then pending=authority(pending)end
            assert(pending:complete() and pending:complete())
            b.tool.container=b.source;b.tool.rotten=nil
        end
        moveBeforeBegin(true);assert(not b.feedings)
        moveBeforeBegin(false);assert(b.feedings==1)
        -- The menu was built while the hen was hungry. A paid portion can make
        -- another queued choice invalid even though the same carrot remains.
        local full=authority(feed)
        assert(hen:getStats():get(env.CharacterStat.HUNGER)==0 and full:complete() and b.feedings==1,'full hen received an extra meal')
        b.animal.hunger=.2
        local before=authority(feed)
        b.tool.food=-.07
        assert(before:complete() and before:complete() and b.feedings==2,'same partial carrot failed or replayed')
        env.isClient,env.isServer=nativeClient,nativeServer
        assert(b.player.primary==carrier and b.player.secondary==carrier and b.tool.container==b.source)
        -- A late change to a foreign class cannot acquire an already running
        -- meal's sound or movement block.
        b.animal.hunger=.2
        local oldDuration=env.ISFeedAnimalFromHand.getDuration
        env.ISFeedAnimalFromHand.getDuration=function()error('unreviewed duration')end
        local invalid=env.PZSurvivorToolkitFeedFromBag:new(b.player,feed.holderID,
            feed.animalID,feed.bagID,feed.foodID,feed.foodType)
        assert(not invalid.food and invalid:getDuration()==1)
        env.ISFeedAnimalFromHand.getDuration=oldDuration
        local stopped
        b.player.playSound=function()return 37 end
        b.player.getEmitter=function()return {isPlaying=function(_,id)return id==37 end,
            stopOrTriggerSound=function(_,id)stopped=id end}end
        local originalStop,originalSound,base=env.ISFeedAnimalFromHand.stop,
            env.ISFeedAnimalFromHand.stopSound,env.ISBaseTimedAction.stop
        env.ISBaseTimedAction.stop=function(action)assert(action==feed)end
        feed:start()
        assert(b.blocked and feed.sound==37)
        env.ISFeedAnimalFromHand.stop=function()error('unreviewed stop')end
        env.ISFeedAnimalFromHand.stopSound=function()error('unreviewed sound cleanup')end
        feed:stop()
        assert(stopped==37 and b.blocked==false and b.feedings==2)
        env.ISFeedAnimalFromHand.stop,env.ISFeedAnimalFromHand.stopSound,env.ISBaseTimedAction.stop=originalStop,originalSound,base
    end
    -- A later transfer cannot retroactively authenticate a bag selection.
    local bag,_,_,pending=carriedFixture(client,function(b)b.tool.container=b.source end)
    assert(not pending:isValid())
    bag.tool.container=bag.inventory
    assert(pending:isValid() and not bag.env.PZSurvivorToolkit.ActionQueuePolicy.inspect(pending))
end
-- Walk.stop resets the entire queue. An unstarted care body receives only
-- forceCancel, so the stock menu's movement flag outlives even an empty queue.
-- A later local interaction may have written the very same flag in between.
for _,client in ipairs({false,true})do
    for _,kind in ipairs({'feed','shear'})do
        for _,competing in ipairs({false,true})do
            local f=fixture(kind,client,{held=true})
            local q,a=f.queue,f.animal
            local walk=q.current
            assert(walk.Type=='ISWalkToTimedActionF' and a.blocked and not f.body.action)
            walk.action.setAllowedWhileDraggingCorpses=function()end
            f.start(walk)
            local writes=0
            a.getBehavior=function()return {setBlockMovement=function(_,flag)
                writes=writes+1;a.blocked=flag
            end}end
            local peerQueue,peerBody
            if competing then
                -- A second local actor has its own queue and inventory.
                local peer=fixture(kind,client,{held=true})
                peer.player.getOnlineID=function()return 2 end
                peer.player.getPlayerNum=function()return 1 end
                f.env.getSpecificPlayer=function(index)return index==1 and peer.player or f.player end
                local menu=f.env.AnimalContextMenu
                if kind=='feed' then menu.onFeedAnimalFood(peer.player,a,peer.tool)
                else menu.onShearAnimal(a,peer.player,peer.tool)end
                peerQueue=f.env.ISTimedActionQueue.queues[peer.player]
                peerBody=peerQueue.queue[#peerQueue.queue]
                assert(peerQueue~=q and peerBody.animal==a and peerBody.character==peer.player
                    and peerBody.Type==f.body.Type and writes==1 and a.blocked)
            end
            local before=writes
            assert(not f.env.PZSurvivorToolkit.ActionQueue.cancel(q,f.body))
            walk:forceStop();f.stop(walk,true)
            if competing then assert(peerQueue.queue[#peerQueue.queue]==peerBody) end
            assert(not q.current and #q.queue==0 and a.blocked and writes==before
                and not f.feedings and not f.woolOutputs,'approach stop changed the shared hold or paid work')
        end
    end
end
-- Exercise the installed server callbacks on two transactions sharing one
-- authoritative animal. No network scheduler or actual peer admission is
-- assumed here. A stop from the first actor clears even the newer hold.
do
    local f=fixture('shear',true,{held=true})
    local e=f.env
    local other=setmetatable({getOnlineID=function()return 2 end},{__index=f.player})
    local shared=setmetatable({blocked=false},{__index=f.animal})
    shared.getBehavior=function(self)return {setBlockMovement=function(_,value)self.blocked=value end}end
    e.isServer=function()return true end
    e.isClient=function()return false end
    local scheduled={}
    e.emulateAnimEvent=function(net,_,event)assert(event=='update');scheduled[net]=true end
    local function start(actor,tool)
        local body=e.ISShearAnimal:new(actor,shared,tool)
        body.netAction={}
        body:serverStart()
        assert(scheduled[body.netAction] and shared.blocked)
        return body
    end
    local first=start(f.player,f.tool)
    local second=start(other,f.toolFactory(3404,'Base.SheepShears',f.inventory))
    first:serverStop()
    assert(not shared.blocked and scheduled[second.netAction] and not f.woolOutputs)
end
-- After the pickup the next menu sees food already in hand. It queues
-- no second transfer. Native isValid needs the remaining food in root.
for _,client in ipairs({false,true})do
    for _,editor in ipairs({false,true})do
        for _,selection in ipairs({'same','other','reselected'})do
            local f=fixture('feed',client,{editor=editor})
            drain(f,f.body)
            local p,tool=f.player,f.tool
            local other=setmetatable({},{__index=f.animal})
            local paid=0
            other.feedFromHand=function(_,actor,item)
                assert(actor==p and item==tool and item.food==-.1)
                paid=paid+1
            end
            f.env.AnimalContextMenu.onFeedAnimalFood(p,other,tool)
            local nextFeed
            for _,row in ipairs(f.queue.queue)do
                if row.Type=='ISFeedAnimalFromHand' and row.animal==other then nextFeed=row end
            end
            assert(nextFeed and nextFeed.food==tool)
            if editor then
                local policy=f.env.PZSurvivorToolkit.ActionQueuePolicy
                assert(policy.cancelReason(f.queue,nextFeed) and policy.moveReason(f.queue,nextFeed,f.body,false),
                    'a pending input dependency granted queue edits')
            end
            if selection~='same' then nextFeed.food=f.toolFactory(3404,tool:getFullType(),f.inventory) end
            local reselected=false
            if selection=='reselected' then
                -- Destination resolution can reenter after the pending input scan.
                -- Keep the same queue and body, changing only the selected food.
                local equipped,exists=p.isEquipped,f.source.isExistYet
                p.isEquipped=function(self,item)
                    if item==tool and self.primary==f.primary then
                        self.isEquipped=equipped
                        f.source.isExistYet=function(source)
                            source.isExistYet=exists
                            nextFeed.food=tool
                            reselected=true
                            return exists(source)
                        end
                    end
                    return equipped(self,item)
                end
            end
            drain(f,nextFeed)
            assert(selection~='reselected' or reselected,'return did not resolve the source after hand restoration')
            assert(f.queue.current==nextFeed and f.feedings==1 and paid==0)
            assert(p.primary==f.primary and p.secondary==f.secondary,'later feed changed hand restoration')
            if selection=='other' then
                assert(tool.container==f.source,'another food instance kept the original pickup')
            else
                assert(tool.container==f.inventory and nextFeed:isValid(),'early return invalidated the pending feed: '..selection)
                drain(f)
                assert(paid==1 and f.feedings==1,'repeated feed was lost or replayed')
            end
        end
    end
end
-- Shearing has the same root requirement but stores its input in shear.
for _,client in ipairs({false,true})do
    local f=fixture('shear',client)
    drain(f,f.body)
    local other=setmetatable({},{__index=f.animal})
    f.env.AnimalContextMenu.onShearAnimal(other,f.player,f.tool)
    local nextShear
    for _,row in ipairs(f.queue.queue)do
        if row.Type=='ISShearAnimal' and row.animal==other then nextShear=row end
    end
    assert(nextShear and nextShear.shear==f.tool)
    startCare(f,client)
    drain(f,nextShear)
    f.player:getSquare().DistTo=function()return 1 end
    assert(f.queue.current==nextShear and nextShear:isValid(),'early return invalidated the pending shear')
end
-- Interruption keeps the actual native grip and location, including when the
-- legacy ForceReequip option is enabled. No stopped work is paid or replayed.
for _,client in ipairs({false,true})do
    for _,kind in ipairs({'feed','shear','dung'})do
        for _,force in ipairs({false,true})do
            local f=fixture(kind,client,{force=force})
            drain(f,f.body);f.start(f.body)
            f.env.PZSurvivorToolkit.ActionQueueLifecycle.started(f.body)
            if client then
                f.body.toolkitNativeTransaction,f.body.toolkitNativeKind=61,f.body.Type
                f.acknowledge(f.body,'started')
            end
            local tickBoundary=#(f.events.OnTick or {})
            f.body:forceStop();f.stop(f.body,client)
            local function poll()
                local callbacks={}
                for index=tickBoundary+1,#(f.events.OnTick or {})do callbacks[#callbacks+1]=f.events.OnTick[index]end
                for _,callback in ipairs(callbacks)do callback()end
            end
            poll()
            if client then
                assert(f.player.primary==f.tool,'care Stop restored hands before the authoritative canceled receipt')
                f.acknowledge(f.body,'canceled');poll()
            end
            drain(f)
            assert(not f.feedings and not f.woolOutputs and not f.dungOutputs and f.tool.container==f.inventory,
                'care Stop replayed gameplay or returned the borrowing')
            assert(f.player.primary==f.tool and f.player.secondary==(kind=='dung' and f.tool or f.secondary),
                'care Stop changed the native grip: '..kind..' '..tostring(client)..' '..tostring(force))
        end
        -- A later explicit request keeps the selected item and remains
        -- authoritative even if it is the very item borrowed for care.
        local f=fixture(kind,client)
        drain(f,f.body)
        f.env.ISInventoryPaneContextMenu.OnPrimaryWeapon({f.tool},0)
        f.start(f.body);f.env.PZSurvivorToolkit.ActionQueueLifecycle.started(f.body);f.prestarted=true
        if kind=='shear' then for _=1,3 do f.animal:shearAnimal(f.player,f.tool)end end
        drain(f)
        assert(f.player.primary==f.tool and f.tool.container==f.inventory,'care return overrode newer explicit equipment intent')
    end
    local held=fixture('feed',client,{held=true})
    drain(held)
    assert(held.player.primary==held.tool and held.tool.container==held.inventory,'already held feed acquired a false bag return')
    local electric=fixture('shear',client,{electric=true})
    drain(electric,electric.body);electric.start(electric.body)
    electric.env.PZSurvivorToolkit.ActionQueueLifecycle.started(electric.body);electric.prestarted=true
    for _=1,3 do
        if client then electric.animal:shearAnimal(electric.player,electric.tool)
        else electric.body.timer=electric.body.timer+electric.body.timePerLiter;electric.body:update()end
    end
    drain(electric)
    assert(electric.tool.container==electric.source and electric.tool.uses==497 and electric.tool.condition==7,
        'electric shears were replaced, recharged or repaired during return')
end
-- The Host may forceComplete on a stressed sheep. Partial native wool output
-- does not turn that interruption into completed shearing or a tool return.
for _,client in ipairs({false,true})do
    local f=fixture('shear',client,{interrupted=true,force=true})
    drain(f,f.body);f.start(f.body)
    f.env.PZSurvivorToolkit.ActionQueueLifecycle.started(f.body);f.prestarted=true
    f.animal:shearAnimal(f.player,f.tool)
    if client then drain(f)
    else f.body:forceStop();f.stop(f.body);drain(f)end
    assert(f.woolOutputs==1 and f.animal.wool==2 and f.tool.container==f.inventory and f.player.primary==f.tool,
        'partial shearing converted native stress Stop/Complete into a normal return')
end
-- Only the reviewed native SP update can earn a normal end through forceStop.
-- Empty-vessel and quenched-thirst endings carry actual final payment proof.
for _,ending in ipairs({'quenched','empty'})do
    local f=fixture('water',false,{thirst=ending=='quenched' and .05 or .4,
        waterAmount=ending=='empty' and .025 or 1})
    drain(f,f.body);f.start(f.body)
    f.env.PZSurvivorToolkit.ActionQueueLifecycle.started(f.body)
    local snapshot=f.careBinding.observeStarted(f.body,f.careTarget)
    assert(snapshot and not f.careBinding.normalStop(f.body,f.careTarget,snapshot,f.queue))
    f.body.timer=f.body.timePerUse;f.body:update()
    assert(f.body.action.stopped and f.careBinding.normalStop(f.body,f.careTarget,snapshot,f.queue),
        'native final watering update did not expose its private normal-stop proof: '..ending)
    local native=f.body.action;f.body.action={}
    assert(not f.careBinding.normalStop(f.body,f.careTarget,snapshot,f.queue),'foreign native action reused a watering proof')
    f.body.action=native
end
do
    local f=fixture('water',false)
    drain(f,f.body);f.start(f.body)
    f.env.PZSurvivorToolkit.ActionQueueLifecycle.started(f.body)
    local snapshot=f.careBinding.observeStarted(f.body,f.careTarget)
    f.body.timer=f.body.timePerUse;f.body:update()
    assert(not f.body.action.stopped and f.tool.amount==.95)
    f.body:forceStop()
    assert(not f.careBinding.normalStop(f.body,f.careTarget,snapshot,f.queue),
        'manual stop after a paid sip manufactured normal watering completion')
end
-- The native SP stop is admitted as completed work only through that proof.
-- Host still uses its ordinary completed body and exact terminal receipt.
for _,client in ipairs({false,true})do
    local f=fixture('water',client,{thirst=.05})
    drain(f,f.body);f.start(f.body)
    f.env.PZSurvivorToolkit.ActionQueueLifecycle.started(f.body);f.prestarted=true
    if client then
        f.animal:getStats():remove(f.env.CharacterStat.THIRST,.05)
        f.tool:getFluidContainer():removeFluid(.05,false)
        drain(f)
    else
        f.body.timer=f.body.timePerUse;f.body:update()
        f.stop(f.body);drain(f)
    end
    assert(f.tool.container==f.source and f.player.primary==f.primary and f.player.secondary==f.secondary
        and f.tool.amount==.95 and f.animal.thirst==0,
        'normal watering failed to return the same paid vessel and original hands: '..tostring(client))
    local interrupted=fixture('water',client,{force=true})
    drain(interrupted,interrupted.body);interrupted.start(interrupted.body)
    interrupted.env.PZSurvivorToolkit.ActionQueueLifecycle.started(interrupted.body)
    if client then
        interrupted.body.toolkitNativeTransaction,interrupted.body.toolkitNativeKind=61,interrupted.body.Type
        interrupted.acknowledge(interrupted.body,'started')
        interrupted.animal:getStats():remove(interrupted.env.CharacterStat.THIRST,.05)
        interrupted.tool:getFluidContainer():removeFluid(.05,false)
    else interrupted.body.timer=interrupted.body.timePerUse;interrupted.body:update()end
    interrupted.body:forceStop();interrupted.stop(interrupted.body);drain(interrupted)
    assert(interrupted.tool.container==interrupted.inventory and interrupted.player.primary==interrupted.tool
        and interrupted.player.secondary==interrupted.secondary and interrupted.tool.amount==.95,
        'interrupted watering returned the vessel or replayed a paid sip')
end
-- Another actor finishing after our stressed Done cannot change our sealed result.
local raced=fixture('shear',true,{interrupted=true})
drain(raced,raced.body);raced.start(raced.body)
raced.env.PZSurvivorToolkit.ActionQueueLifecycle.started(raced.body);raced.prestarted=true
raced.animal:shearAnimal(raced.player,raced.tool)
raced.step() -- Own partial work receives Done/unfinished.
raced.animal.wool=0 -- A different player's later paid work on the same ewe.
drain(raced)
assert(raced.tool.container==raced.inventory and raced.player.primary==raced.tool,
    'another actor completed the shared ewe and falsely earned our interrupted return')
-- An old/unsupported server has no authoritative payment field. Never poll the
-- shared target to manufacture it, and do not leave the independent tail waiting.
local absent=fixture('shear',true,{missingOutcome=true})
drain(absent,absent.body);absent.start(absent.body)
absent.env.PZSurvivorToolkit.ActionQueueLifecycle.started(absent.body);absent.prestarted=true
for _=1,3 do absent.animal:shearAnimal(absent.player,absent.tool)end
drain(absent)
assert(absent.tool.container==absent.inventory and absent.player.primary==absent.tool,
    'missing server payment evidence earned a return from mutable shared wool')
if TestCoverage then TestCoverage('source-contract','passed','Stock feed, shear and rake producers, earned bag returns, partial/consumed food, retained output and independent hands; Java effects and transport remain explicit bounds.')end
print('Animal care restoration: native producers and settlement passed.')
