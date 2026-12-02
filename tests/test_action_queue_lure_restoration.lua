-- Real stock producer/body and Toolkit settlement; animal digestion, native
-- stop removal and Host transport remain explicit offline engine boundaries.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Lure restoration requires installed game Lua.')end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function fixture(client,options)
    options=options or {}
    local f=create(client,{p4=false,p4Selected=options.provider,carried=true,queue=options.editor~=false,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,
        beforeQueueLoad=function(e,native,nativeFunction)
            e.triggerEvent=function()end;e.sendEquip=function()end
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
            if not CleanUIInventoryContextMenuSource then
                nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')
            end
            e.AnimalContextMenu={}
            nativeFunction('client/ISUI/Animal/ISAnimalContextMenu.lua','AnimalContextMenu.onLure = function(')
            native('shared/TimedActions/Animals/ISLureAnimal.lua')
            e.ISMoveableSpriteProps={}
        end})
    local e,p=f.env,f.player
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local primary=f.tool(3701,'Base.Pen',f.inventory)
    local secondary=f.tool(3702,'Base.Pencil',f.inventory)
    local bait=f.tool(3703,options.kind=='uses'and'Base.AnimalFeedBag'or options.kind=='fluid'and'Base.Bucket'or'Base.Carrots',
        options.carried and f.source or f.inventory)
    bait.class=options.kind and'ComboItem'or'Food';bait.food=-.2;bait.amount=1;bait.uses=10
    bait.getFullName=bait.getFullType; bait.setChef=function()end
    bait.getHungerChange=function(self)return self.food end
    bait.IsDrainable=function()return options.kind=='uses'end
    bait.getCurrentUses=function(self)return self.uses end
    bait.getFluidContainer=function(self)
        if options.kind=='fluid'then return {getAmount=function()return self.amount end}end
    end
    f.inventory.getItemWithIDRecursiv=function(_,id)return f.inventory:getItemById(id)or f.source:getItemById(id)end
    p.primary,p.secondary=options.held and bait or primary,secondary
    p.isEquipped=function(self,item)return self.primary==item or self.secondary==item end
    p.getFullName=function()return 'Test survivor'end
    p.faceThisObject=function()end;p.Say=function()end;p.playerVoiceSound=function()end;p.stopPlayerVoiceSound=function()end
    p.setIsLuringAnimals=function(self,value)self.luring=value end
    p.getWornItems=function()return {size=function()return 0 end,contains=function()return false end,getItem=function()end}end
    e.ZombRand=function()return 0 end;e.getText=function(value)return value end
    e.getGameTime=function()return {getThirtyFPSMultiplier=function()return 1 end,getMultiplier=function()return 1 end}end
    local selected={class='IsoAnimal'}
    local attracted={class='IsoAnimal',distance=1}
    attracted.DistTo=function(self)return self.distance end
    attracted.getCustomName=function()return 'Test animal'end
    local animals={}
    local list={size=function()return #animals end,get=function(_,i)return animals[i+1]end,clear=function()animals={}end}
    p.getLuredAnimals=function()return list end
    p.lureAnimal=function(_,item)
        assert(item==bait);f.lureCalls=(f.lureCalls or 0)+1
        if not options.noAnimal then animals={attracted}end
    end
    local function pay()
        f.payments=(f.payments or 0)+1
        if options.consumed then f.inventory:DoRemoveItem(bait);p.primary=nil
        elseif options.kind=='uses'then bait.uses=bait.uses-1
        elseif options.kind=='fluid'then bait.amount=bait.amount-.1
        else bait.food=bait.food+.1 end
    end
    p.stopLuringAnimals=function(_,success)
        p.luring=false
        if success and #animals>0 and not options.unpaid then pay()end
        animals={}
    end
    e.PZSurvivorToolkit.Settings.forceReequip=function()return true end
    local lure=e.require('PZSurvivorToolkit/ActionQueueLureRestoration')
    local original=e.AnimalContextMenu.onLure
    if options.sourceChanged then
        local input=e.getGameFilesInput
        e.getGameFilesInput=function(path)
            local reader=input(path)
            if path~='media/lua/shared/TimedActions/Animals/ISLureAnimal.lua'then return reader end
            local read=reader.readLine;local extra=false
            reader.readLine=function(self)
                local line=read(self)
                if line~=nil then return line end
                if not extra then extra=true;return '-- changed native body'end
            end
            return reader
        end
    end
    lure.install()
    assert((e.AnimalContextMenu.onLure~=original)==(not options.provider and not options.sourceChanged),'lure source/provider gate failed')
    e.AnimalContextMenu.onLure(selected,p,bait)
    local body,fetch
    for _,row in ipairs(f.queue.queue)do
        if row.Type=='ISLureAnimal'then body=row;break end
        if row.Type=='ISInventoryTransferAction'then
            assert(row.item==bait and row.srcContainer==f.source and row.destContainer==f.inventory,
                'lure preparation transferred an unrelated item')
            fetch=row
        end
    end
    assert(body,'stock lure producer queued no body')
    -- The native menu enumerates root food. It equips from pockets without
    -- fetching; a carried-bag argument is a separate programmatic caller case.
    assert((fetch~=nil)==(options.carried==true),'root menu bait unexpectedly queued an inventory transfer')
    local function receipt(state,result)
        assert(client)
        body.toolkitNativeTransaction,body.toolkitNativeKind=61,body.Type
        for _,callback in ipairs(f.events.OnServerCommand or {})do
            callback('PZSurvivorToolkitActions','State',{protocol=1,player=p:getOnlineID(),transaction=61,kind=body.Type,
                token='00000000-0000-0000-0000-000000000001',state=state,lureOutcome=result})
        end
    end
    local function step()
        local row=assert(f.queue.current)
        if row.Type=='ISQueueActionsAction'then
            row:waitToStart();row:waitToStart();assert(not row:waitToStart(),'lure settlement remained blocked')
        end
        f.start(row)
        if row==body then e.PZSurvivorToolkit.ActionQueueLifecycle.started(row);return end
        if row.Type=='ISQueueActionsAction'then row:update();if row.action.forced then f.dispatch(row,'perform')end;return end
        if row.Type=='ISInventoryTransferAction'then if client then f.deliver(row)end
        elseif client then
            if not row.toolkitNativeTransaction then
                f.transaction=(f.transaction or 30)+1;row.toolkitNativeTransaction,row.toolkitNativeKind=f.transaction,row.Type
                f.acknowledge(row,'started')
            end
            assert(row:complete());f.acknowledge(row,'completed')
        end
        f.dispatch(row,'perform')
    end
    f.body,f.tool,f.primary,f.secondary,f.attracted=body,bait,primary,secondary,attracted
    f.step,f.receipt,f.pay=step,receipt,pay
    return f
end
local function drain(f,untilBody)
    for _=1,60 do if not f.queue.current or untilBody and f.queue.current==f.body then return end;f.step()end
    error('lure chain failed to settle')
end
local function start(f)
    drain(f,true);f.start(f.body)
    f.env.PZSurvivorToolkit.ActionQueueLifecycle.started(f.body)
    if f.env.isClient()then f.receipt('started')end
end
local function natural(f)
    if f.env.isClient()then
        -- Execute the native complete body with separate authoritative proof.
        -- The server's proximity animEvent already paid; its second true call
        -- has an empty attracted list. Transport is deliberately modeled here.
        f.player:stopLuringAnimals(true)
        assert(f.body:complete());f.receipt('completed','completed')
        f.dispatch(f.body,'perform')
    else
        f.body.timerCheck=0;f.body:update()
        assert(f.body.action.stopped,'stock proximity success did not forceStop')
        f.stop(f.body)
    end
end
for _,client in ipairs({false,true})do
    for _,editor in ipairs({false,true})do
        for _,kind in ipairs({'food','uses','fluid','consumed'})do
            local f=fixture(client,{editor=editor,kind=(kind=='uses'or kind=='fluid')and kind or nil,consumed=kind=='consumed'})
            start(f);natural(f);drain(f)
            assert(f.payments==1,'restoration replayed bait consumption')
            assert(f.player.primary==f.primary and f.player.secondary==f.secondary,'successful lure did not restore original hands')
            if kind=='consumed'then assert(f.tool.container==nil,'successful lure recreated consumed bait')
            else assert(f.tool.container==f.inventory,'successful lure moved surviving pocket bait')end
            assert(f.body.animal~=f.attracted,'test did not exercise a different attracted animal')
        end
    end
    for _,paidFirst in ipairs({false,true})do
        local f=fixture(client)
        start(f)
        if paidFirst then f.pay()end
        f.body:forceStop();f.stop(f.body,client)
        if client then f.receipt('canceled')end
        drain(f)
        assert(f.tool.container==f.inventory and f.player.primary==f.tool and f.player.secondary==f.secondary,
            'manual interruption restored bait or overrode native grip')
        assert((f.payments or 0)==(paidFirst and 1 or 0),'interruption replayed bait consumption')
    end
    local explicit=fixture(client)
    start(explicit)
    explicit.env.ISInventoryPaneContextMenu.OnPrimaryWeapon({explicit.tool},0)
    natural(explicit);drain(explicit)
    assert(explicit.player.primary==explicit.tool and explicit.tool.container==explicit.inventory,'lure return overrode newer explicit equipment intent')
    local held=fixture(client,{held=true})
    start(held);natural(held);drain(held)
    assert(held.player.primary==held.tool and held.tool.container==held.inventory,'already held bait acquired a false return')
    local unpaid=fixture(client,{unpaid=true})
    start(unpaid)
    if client then unpaid.body:complete();unpaid.receipt('completed','completed');unpaid.dispatch(unpaid.body,'perform');assert(unpaid.queue.current:waitToStart());assert(unpaid.queue.current:waitToStart());unpaid.advance(30001)
    else natural(unpaid)end
    drain(unpaid)
    assert(unpaid.player.primary==unpaid.tool and unpaid.tool.container==unpaid.inventory,'unpaid natural branch earned restoration')
end
-- Programmatic callers may supply a carried-bag item even though the native
-- menu only lists pocket food. Keep that stock callback path separate.
do
    local f=fixture(true,{carried=true})
    start(f)
    assert(f.tool.container==f.inventory and f.player.primary==f.tool,'programmatic bait fetch did not prepare the exact item')
    natural(f);drain(f)
    assert(f.payments==1 and f.tool.container==f.source and f.player.primary==f.primary and f.player.secondary==f.secondary,
        'programmatic carried-bag bait did not restore its source and original hands')
end
-- Public calls and a close animal cannot forge the private stock update path.
do
    local f=fixture(false)
    start(f);f.body:luredAnimal(f.attracted)
    assert(f.payments==1 and f.tool.container==f.inventory and f.player.primary==f.tool,
        'public luredAnimal callback manufactured restoration')
end
-- Classified success may arrive before replicated item payment. Waiting must
-- preserve the exact receipt instead of rejecting an unpaid first observation.
do
    local f=fixture(true,{unpaid=true})
    start(f);f.body:complete();f.receipt('completed','completed');f.dispatch(f.body,'perform')
    local command=assert(f.queue.current)
    assert(command.Type=='ISQueueActionsAction'and command:waitToStart(),'unpaid Host receipt did not wait for bait delivery')
    f.pay();drain(f)
    assert(f.tool.container==f.inventory and f.player.primary==f.primary,'late Host bait debit lost the earned hand restoration')
end
-- Milk payment consumes fluid, never its vessel. A missing vessel cannot be
-- relabelled as spent bait to restore the previous grip.
do
    local f=fixture(true,{kind='fluid',unpaid=true})
    start(f);f.inventory:DoRemoveItem(f.tool);f.player.primary=nil
    f.body:complete();f.receipt('completed','completed');f.dispatch(f.body,'perform')
    local command=assert(f.queue.current)
    assert(command:waitToStart());assert(command:waitToStart());f.advance(30001);drain(f)
    assert(f.tool.container==nil and f.player.primary==nil and f.player.secondary==f.secondary,
        'lost fluid vessel was certified as consumed bait')
end
for _,result in ipairs({'unfinished','unavailable','missing'})do
    local f=fixture(true)
    start(f);f.player:stopLuringAnimals(true);f.body:complete()
    f.receipt('completed',result~='missing'and result or nil);f.dispatch(f.body,'perform');drain(f)
    assert(f.payments==1 and f.tool.container==f.inventory and f.player.primary==f.tool,
        'missing/negative Host proximity proof earned a return: '..result)
end
for _,options in ipairs({{provider=true},{sourceChanged=true}})do
    local f=fixture(false,options)
    start(f);natural(f);drain(f)
    assert(f.tool.container==f.inventory and f.player.primary==f.tool,'unsupported producer borrowed Toolkit return authority')
end
if TestCoverage then TestCoverage('source-contract','passed')end
print('PASS stock lure payment, SP stop witness, Host outcome/debit ordering, interruptions, spent bait and explicit hand intent')
