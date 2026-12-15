-- Actual Workshop menu/handlers, stock treatment callbacks and full Toolkit
-- queue/restoration. Java inventory, consumption and body state are modeled;
-- this offline composition does not establish live SP/Host transport.
if not NativeActionRoot or not MiniHealthTreatmentSourcePath or not MiniHealthSandboxSourcePath then
    if TestCoverage then TestCoverage('source-contract','skipped','Mini Health restoration requires game Lua and Workshop sources.') end
    return
end
local function text(path)
    if NativeReadText then return NativeReadText(path):gsub('\r','') end
    local file=assert(io.open(path),'missing source: '..path)
    local value=file:read('*a');file:close();return value:gsub('\r','')
end
local treatmentPath='media/lua/client/MiniHealthPlus/MiniHealthTreatments.lua'
local sandboxPath='media/lua/shared/MHP_Sandbox.lua'
local normal=text(NativeActionRoot..'/../scripts/generated/items/normal.txt')
local drainables=text(NativeActionRoot..'/../scripts/generated/items/drainable.txt')
local disinfectant=assert(normal:match('item Disinfectant%s*(%b{})'))
local wipes=assert(drainables:match('item AlcoholWipes%s*(%b{})'))
assert(disinfectant:find('component FluidContainer',1,true)and disinfectant:find('Capacity = 0.5',1,true)
    and wipes:find('ItemType = base:drainable',1,true)and wipes:find('AlcoholPower = 4.0',1,true)
    and wipes:find('UseDelta = 0.2',1,true),'native medical script identities changed')
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function fixture(editor,client)
    return create(client,{p4=false,carried=true,health=true,queue=editor,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,
        externalSources={
            ['MiniHealthPlus/MiniHealthTreatments']={mod='MiniHealthPlus',path=treatmentPath,source=text(MiniHealthTreatmentSourcePath)},
            MHP_Sandbox={mod='MiniHealthPlus',path=sandboxPath,source=text(MiniHealthSandboxSourcePath)},
        },
        beforeQueueLoad=function(e,native,nativeFunction)
            -- UI classes are loaded from stock sources; the unused body-panel
            -- renderers are modeled UI boundaries, not treatment callbacks.
            native('client/ISUI/ISPanelJoypad.lua')
            e.ISBodyPartPanel=e.ISPanel;e.ISScrollingListBox=e.ISPanel
            native('client/XpSystem/ISUI/ISHealthPanel.lua')
            nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.getContainers = function(',CleanUIInventoryContextMenuSource)
            e.ArrayList.new=function()
                local values={}
                return {add=function(_,item)values[#values+1]=item end,size=function()return #values end,get=function(_,i)return values[i+1]end,
                    contains=function(_,item)for _,value in ipairs(values)do if value==item then return true end end;return false end}
            end
            local actor=e.getSpecificPlayer(0)
            local bags={{inventory=actor:getInventory()}}
            local all=actor:getInventory():getItems()
            for i=0,all:size()-1 do bags[#bags+1]={inventory=all:get(i):getInventory()}end
            e.getPlayerInventory=function()return {inventory=actor:getInventory(),inventoryPane={inventoryPage={backpacks=bags}},refreshBackpacks=function()end}end
            e.getPlayerLoot=function()return {inventoryPane={inventoryPage={backpacks={}}}}end
            e.getPlayerInfoPanel=function()end
            e.ISMedicalCheckAction={getHealthWindowForPlayer=function()end}
            e.Perks={Doctor=1};e.ComponentType={FluidContainer=1};e.BodyPartType.Groin=9
            actor.getCharacterGender=function()return 'male'end;actor.isHealthCheat=function()return false end
            local hand={}
            for _,name in ipairs({'getBandageModel','getBiteWoundModel','getScratchWoundModel','getCutWoundModel'})do hand[name]=function()return ''end end
            e.BodyPartType.Hand_L=hand;e.BodyPartType.ToIndex=function(part)return part==hand and 1 or part end
            e.CharacterActionAnims.Bandage='Bandage'
            e.getScriptManager=function()return {FindItem=function()return {
                getReplaceOnUse=function()end,getReplaceOnDeplete=function()end,getOnBreak=function()end}end}end
            e.syncBodyPart=function()end;e.sendItemStats=function()end
            e.SandboxVars={MHP={EnableReplaceBandage=false}}
            e.TwisTonFire_MHP={handle={player=actor,playerIndex=0}}
            e.require('MiniHealthPlus/MiniHealthTreatments')
        end})
end
local function wound(f)
    local body={class='BodyPart',alcohol=0,pain=0,wrapped=false}
    for _,name in ipairs({'stitched','bandaged','deepWounded','isDeepWounded','bitten','bleeding','isBurnt','isCut','haveGlass','haveBullet','isInfectedWound',
        'isNeedBurnWash','isGetBandageXp'})do body[name]=function()return false end end
    for _,name in ipairs({'getDeepWoundTime','getFractureTime','getSplintFactor','getPlantainFactor','getComfreyFactor','getGarlicFactor','getBandageLife','getBleedingTime','getPain'})do
        body[name]=function()return 0 end
    end
    body.HasInjury=function()return true end;body.scratched=function()return true end
    body.getType=function()return f.env.BodyPartType.Hand_L end;body.getIndex=function()return 1 end
    body.getBandageType=function()end;body.getSplintItem=function()return ''end
    body.getAlcoholLevel=function(self)return self.alcohol end;body.setAlcoholLevel=function(self,value)self.alcohol=value end
    body.getAdditionalPain=function(self)return self.pain end;body.setAdditionalPain=function(self,value)self.pain=value end
    body.manipulatingUsername=function()end;body.setManipulatingUsername=function()end
    f.player.getBodyDamage=function()return {getBodyPart=function()return body end,
        SetBandaged=function(_,index,wrapped,life,alcohol,kind)
            assert(index==body:getIndex());body.wrapped,body.life,body.bandageType=wrapped,life,kind
        end}end
    return body
end
local function supply(f,id,kind,uses)
    local item=f.tool(id,'Base.'..kind)
    item.class=kind=='AlcoholWipes'and 'DrainableComboItem'or 'ComboItem'
    item.uses=uses
    item.getBandagePower=function()return kind=='Bandage'and 4 or 0 end
    item.getAlcoholPower=function()return kind=='AlcoholWipes'and 4 or 0 end
    item.IsDrainable=function()return kind=='AlcoholWipes'end
    item.getCurrentUses=function(self)return self.uses end
    item.getCurrentUsesFloat=item.getCurrentUses
    item.getUseDelta=function()return .2 end
    item.hasComponent=function()return kind=='Disinfectant'end
    if kind=='Disinfectant'then
        local fluid={class='FluidContainer',amount=uses}
        fluid.getOwner=function()return item end
        fluid.getAmount=function(self)return self.amount end
        fluid.getCapacity=function()return .5 end
        fluid.getProperties=function(self)return {getAlcohol=function()return self.amount end}end
        fluid.adjustAmount=function(self,amount)self.amount=amount end
        item.getFluidContainer=function()return fluid end
    end
    item.UseAndSync=function(self)
        assert(self.container==f.inventory and self.uses>0)
        self.uses=self.uses-1
        if self.uses==0 then f.inventory:DoRemoveItem(self)end
    end
    item.getModule=function()return 'Base'end
    item.isAlcoholic=function()return false end;item.isInfected=function()return false end
    return item
end
local function request(f,body,kind,argument)
    local context={options={}}
    function context:addOption(name,target,callback,...)
        local option={name=name,target=target,onSelect=callback,args={...}}
        self.options[#self.options+1]=option;return option
    end
    function context:getNew()return self end
    function context:addSubMenu()end
    f.env.TwisTonFire_MHP.MiniHealthTreatment:doBodyPartContextMenu(body,context)
    for _,option in ipairs(context.options)do
        if option.target and option.target.Type==kind and (not argument or option.args[1]==argument)then
            option.onSelect(option.target,unpack(option.args))
            return assert(f.queue.current)
        end
    end
    error('actual Mini Health menu did not expose '..kind)
end
local function prepared(editor,client,case)
    local f=fixture(editor,client)
    local e,t,q=f.env,f.env.PZSurvivorToolkit,f.queue
    f.bag.IsInventoryContainer=function()return true end
    f.bag.isBroken=function()return false end;f.bag.hasTag=function()return false end
    local body=wound(f)
    local exact=supply(f,870,case.kind,case.uses)
    local decoy=supply(f,871,case.kind,case.kind=='Disinfectant'and .5 or 5)
    f.inventory.Remove=f.inventory.DoRemoveItem
    f.player.playerVoiceSound=function()end
    e.ZombRandFloat=function(low)return low end
    local pending=request(f,body,case.handler)
    local book=f.book(872,f.inventory)
    book.getBandagePower=function()return 0 end;book.hasComponent=function()return false end;book.IsDrainable=function()return false end
    e.ISInventoryPaneContextMenu.readItem(book,0)
    local tail=q.queue[#q.queue]
    assert(pending.Type=='HealthPanelAction'and pending~=tail and tail.Type=='ISReadABook')
    if editor then assert(t.ActionQueueHealth.inspect(pending),'actual MHP menu request was not captured')end
    f.start(pending);f.dispatch(pending,'perform')
    local pickup,child=q.queue[1],q.queue[2]
    assert(pickup.Type=='ISInventoryTransferAction'and pickup.item==exact
        and child.Type==(case.kind=='Bandage'and 'ISApplyBandage'or 'ISDisinfect')
        and (child.item or child.alcohol)==exact and q.queue[#q.queue]==tail,
        'actual MHP expansion lost its exact preparation, native child or existing tail')
    f.start(pickup);if client then f.deliver(pickup)end
    if client and case.canonical then
        local original=exact
        local replacement=supply(f,case.reject=='id'and 879 or original:getID(),case.reject=='type'and'AlcoholWipes'or case.kind,case.uses)
        f.source:DoRemoveItem(replacement);f.inventory:DoRemoveItem(original)
        -- Java replication replaces the proxy; it is not an extra paid move.
        replacement.container=case.reject=='destination'and f.source or f.inventory
        if not case.reject then child.alcohol=replacement end
        pickup.item=replacement
        for _,group in ipairs(pickup.queueList)do for i,item in ipairs(group.items)do if item==original then group.items[i]=replacement end end end
        exact=replacement
    end
    f.dispatch(pickup,'perform')
    if case.reject then
        assert(q.current~=child and child.action==nil and body.alcohol==0 and #f.effects==1,
            'canonical medical pickup accepted a wrong ID, type or destination')
        return f,exact,decoy,body,child,tail
    end
    assert(exact.container==f.inventory and decoy.container==f.source,'native pickup used a same-type decoy')
    if case.handler=='HDisinfect'then
        local state=assert(t.ActionQueueSettlement.operationState(child))
        assert(#state.borrowings==1 and state.borrowings[1].state=='active','health expansion did not earn its exact carried supply loan')
    end
    assert(q.current==child and q.queue[#q.queue]==tail,'health restoration lost the treatment or tail')
    return f,exact,decoy,body,child,tail
end
local function finishGate(f,tail,label)
    for _=1,6 do
        local action=f.queue.current
        if not action or action==tail or action.Type~="ISQueueActionsAction"then return end
        -- Every owned command waits one native frame for SP complete().
        if action:waitToStart()then
            assert(not action:waitToStart(),"settled health cleanup kept waiting: "..tostring(label))
        end
        f.start(action);action:update()
        assert(action.action.forced,"settled health cleanup did not complete")
        f.dispatch(action,"perform")
    end
    error("health cleanup repeated instead of releasing its native return")
end
for _,client in ipairs({false,true})do
for _,editor in ipairs({true,false})do
    for _,case in ipairs({{kind='AlcoholWipes',uses=3,handler='HDisinfect'},
                          {kind='AlcoholWipes',uses=1,handler='HDisinfect'},
                          {kind='Disinfectant',uses=.3,handler='HDisinfect'},
                          {kind='Disinfectant',uses=.3,handler='HDisinfect',canonical=true},
                          {kind='Disinfectant',uses=.16,handler='HDisinfect'},
                          {kind='Disinfectant',uses=.3,handler='HDisinfect',control='full'},
                          {kind='Disinfectant',uses=.3,handler='HDisinfect',control='changed'},
                          {kind='Disinfectant',uses=.3,handler='HDisinfect',control='dropped'},
                          {kind='Bandage',uses=1,handler='HApplyBandage'}})do
        local f,exact,decoy,body,child,tail=prepared(editor,client,case)
        local e,q=f.env,f.queue
        f.start(child)
        -- In Host the authoritative completion is delivered separately from
        -- client perform. Keep both stock callbacks and actual receipt consumer.
        local replicate
        if client then
            assert(child:complete())
            if case.handler=='HDisinfect'then
                -- Keep authoritative body effects, but delay the separate
                -- quantity/removal packet until after Done and its receipt.
                local uses,location=exact.uses,exact.container
                local fluid=exact.getFluidContainer and exact:getFluidContainer()
                local amount=fluid and fluid:getAmount()
                exact.uses,exact.container=case.uses,f.inventory
                if fluid then fluid.amount=case.uses end
                replicate=function()
                    exact.uses,exact.container=uses,location
                    if fluid then fluid.amount=amount end
                end
            end
        end
        f.dispatch(child,'perform')
        if case.handler=='HDisinfect'then
            assert(body.alcohol==4 and body.pain>0,'stock disinfectant completion changed')
        else assert(body.wrapped and body.bandageType=='Base.Bandage','stock bandaging completion changed')end
        local survives=case.kind=='Disinfectant'or case.kind=='AlcoholWipes'and case.uses>1
        if case.control=='full'then f.source.room=false
        elseif case.control=='dropped'then f.bag.container=nil end
        if case.handler=='HDisinfect'then
            local cleanup=q.current
            assert(cleanup~=tail and cleanup.Type=='ISQueueActionsAction','native health cleanup gate was lost')
            if client then
                assert(cleanup:waitToStart()and cleanup:waitToStart()and #f.effects==1,'client returned a supply before its terminal receipt')
                f.acknowledge(child,'completed')
                assert(cleanup:waitToStart()and #f.effects==1,'terminal receipt invented residual quantity before replication')
                if case.kind=='AlcoholWipes'and case.uses==1 then
                    -- Host can replicate zero uses before the consumed item's
                    -- removal. That transient root object is not a remainder.
                    exact.uses=0
                    finishGate(f,tail,'last wipe before removal')
                    assert(q.current==tail and exact.container==f.inventory and #f.effects==1
                        and decoy.container==f.source,'zero-use wipe was physically returned before its removal packet')
                end
                replicate()
            end
            if case.kind=='Disinfectant'then
                assert(math.abs(exact:getFluidContainer():getAmount()-(case.uses-.15))<.000001,'native treatment did not consume its actual fluid dose')
            else assert(exact.uses==case.uses-1,'native treatment did not consume one exact wipe')end
            if case.control=='changed'then
                f.duringReturnLookup(f.source,function()exact:getFluidContainer():adjustAmount(.1)end)
            end
            finishGate(f,tail,tostring(client).."/"..tostring(editor).."/"..case.kind.."/"..case.uses)
            if case.control=='changed'then
                assert(exact:getFluidContainer():getAmount()==.1,'missing quantity change during return lookup')
            end
        end
        local returns=survives and not case.control
        if returns then
            local returned=q.current
            assert(returned.Type=='ISInventoryTransferAction'and returned.item==exact
                and returned.srcContainer==f.inventory and returned.destContainer==f.source and q.queue[2]==tail,
                'remaining disinfectant must return exactly once before the existing tail')
            f.start(returned);if client then f.deliver(returned)end;f.dispatch(returned,'perform')
        end
        assert(q.current==tail and exact.container==(returns and f.source or survives and f.inventory or nil)
            and decoy.container==f.source and decoy.uses==(case.kind=='Disinfectant'and .5 or 5)
            and (not decoy.getFluidContainer or decoy:getFluidContainer():getAmount()==.5)and #f.effects==(returns and 2 or 1),
            'exhausted/consumed supply was recreated, decoy moved, return duplicated or tail lost')
        f.start(tail);if client then assert(tail:complete())end;f.dispatch(tail,'perform')
        assert(#q.queue==0 and f.player.readCount==1,'original tail did not complete exactly once')
    end
end
end
-- Canonical MP replacement must never invent a different paid item or owner.
for _,editor in ipairs({true,false})do
    for _,fault in ipairs({'id','type','destination'})do
        prepared(editor,true,{kind='Disinfectant',uses=.3,handler='HDisinfect',canonical=true,reject=fault})
    end
end
-- A normal Stop after actual pickup earns no treatment or residual. The
-- exact supply and its quantity survive the native stop and owned cleanup.
for _,client in ipairs({false,true})do
for _,editor in ipairs({true,false})do
    local f,exact,decoy,body,child,tail=prepared(editor,client,{kind='Disinfectant',uses=.3,handler='HDisinfect'})
    f.start(child)
    f.phase(child,'stop');f.remove(child)
    if client then f.acknowledge(child,'canceled')end
    f.queue:tick();finishGate(f,tail,'normal stop')
    local action=f.queue.current
    if action and action.Type=='ISInventoryTransferAction'then
        assert(action.item==exact and action.srcContainer==f.inventory and action.destContainer==f.source,'Stop chose a foreign physical return')
        f.start(action);if client then f.deliver(action)end;f.dispatch(action,'perform')
        finishGate(f,tail,'normal stop return')
    end
    assert(exact.container==f.inventory or exact.container==f.source)
    assert(decoy.container==f.source and exact:getFluidContainer():getAmount()==.3 and body.alcohol==0
        and #f.effects<3,'stopped treatment replayed, created a residual or moved a decoy: '..tostring(client)..'/'..tostring(editor))
    assert(not f.queue.current or f.queue.current==tail,'Stop replayed the health treatment')
    if f.queue.current==tail then
        f.start(tail);if client then assert(tail:complete())end;f.dispatch(tail,'perform')
    end
    assert(#f.queue.queue==0,'Stop retained a treatment after cleanup')
end
end
-- The queue editor's group cancel removes the treatment group after its
-- actual pickup, while retaining the unrelated native read.
for _,client in ipairs({false,true})do
    local f,exact,decoy,body,child,tail=prepared(true,client,{kind='Disinfectant',uses=.3,handler='HDisinfect'})
    f.start(child)
    local ok,reason,decision=f.env.PZSurvivorToolkit.ActionQueue.cancelOperation(f.queue,child)
    if not ok then
        local rows={}
        for _,row in ipairs(f.queue.queue)do
            local contract,source=f.env.PZSurvivorToolkit.ActionQueuePolicy.inspect(row)
            rows[#rows+1]=row.Type..'/'..tostring(source)..'/known='..tostring(contract and contract.knownInputs)
                ..'/cancel='..tostring(contract and contract.cancelWaiting)..'/deferred='..tostring(contract and contract.deferred)
        end
        error('health group cancel rejected: '..tostring(reason)..'; blocker='..tostring(decision and decision.blocker and decision.blocker.Type)..'; '..table.concat(rows,', '))
    end
    assert(child.action.stopped,'health group cancel failed to request native Stop')
    f.stop(child,true)
    if client then f.acknowledge(child,'canceled');f.queue:tick()end
    finishGate(f,tail,'group cancel')
    local action=f.queue.current
    if action and action.Type=='ISInventoryTransferAction'then
        assert(action.item==exact and action.srcContainer==f.inventory and action.destContainer==f.source,'group cancel returned a foreign supply')
        f.start(action);if client then f.deliver(action)end;f.dispatch(action,'perform')
        finishGate(f,tail,'group cancel return')
    end
    assert(f.queue.current==tail and body.alcohol==0 and exact:getFluidContainer():getAmount()==.3
        and (exact.container==f.inventory or exact.container==f.source)and decoy.container==f.source and #f.effects<3,'group cancel replayed treatment, altered quantity or lost the independent read')
    f.start(tail);if client then assert(tail:complete())end;f.dispatch(tail,'perform')
    assert(#f.queue.queue==0 and f.player.readCount==1,'group cancel did not release its original read tail')
end
-- Actual MHP HStitch passes only Thread to the stock treatment when Needle
-- and Thread are separate. Needle has no timed treatment or consumption.
local threadScript=assert(drainables:match('item Thread%s*(%b{})'))
local sutureScript=assert(normal:match('item SutureNeedle%s*(%b{})'))
assert(threadScript:find('ItemType = base:drainable',1,true)and threadScript:find('UseDelta = 0.05',1,true)
    and sutureScript:find('ItemType = base:normal',1,true),'native stitch supply identities changed')
local function stitchSupply(f,id,kind,uses,location)
    local item=supply(f,id,kind,uses)
    item.container=location
    item.class=kind=='Thread'and 'DrainableComboItem'or 'ComboItem'
    item.IsDrainable=function()return kind=='Thread'end
    item.getUseDelta=function()return .05 end
    item.UseAndSync=function(self)
        assert(kind~='Needle','stock treatment consumed its reusable sewing needle')
        assert(self.container==f.inventory and self.uses>0)
        self.useCalls=(self.useCalls or 0)+1;self.uses=self.uses-1
        if self.uses==0 then f.inventory:DoRemoveItem(self)end
    end
    return item
end
local function stitchPrepared(editor,client,case)
    local f=fixture(editor,client)
    local e,q=f.env,f.queue
    local body=wound(f)
    body.deepWounded=function()return not body.sewn end;body.isDeepWounded=body.deepWounded
    body.stitched=function()return body.sewn==true end
    body.isGetStitchXp=function()return false end
    body.setStitched=function(self,value)self.sewn=value end
    body.setStitchTime=function(self,value)self.stitchTime=value end
    body.setInfectedWound=function(self,value)self.infected=value end
    e.ResourceLocation={of=function(value)return value end};e.ItemTag.get=function(value)return value end
    e.Capability={CanMedicalCheat=1};f.player.getRole=function()return {hasCapability=function()return false end}end
    e.ZombRandFloat=function(low)return low end;e.ZombRand=function()return 1 end
    local bag2,source2=f.createCarriedBag(9010)
    local backpacks=e.getPlayerInventory().inventoryPane.inventoryPage.backpacks
    backpacks[#backpacks+1]={inventory=source2}
    local needleSource=case.pocket and f.inventory or f.source
    local combined=case.kind=='SutureNeedle'
    local needle=stitchSupply(f,880,combined and 'SutureNeedle'or 'Needle',1,needleSource)
    local thread=combined and needle or stitchSupply(f,881,'Thread',case.uses,source2)
    local decoyNeedle=stitchSupply(f,882,combined and 'SutureNeedle'or 'Needle',1,needleSource)
    local decoyThread=combined and decoyNeedle or stitchSupply(f,883,'Thread',5,source2)
    local pending=request(f,body,'HStitch')
    local book=f.book(884,f.inventory)
    e.ISInventoryPaneContextMenu.readItem(book,0)
    local tail=q.queue[#q.queue]
    if editor then assert(e.PZSurvivorToolkit.ActionQueueHealth.inspect(pending),'actual HStitch request was not captured')end
    f.start(pending);f.dispatch(pending,'perform')
    local pickups,child={},nil
    for _,action in ipairs(q.queue)do
        if action.Type=='ISStitch'then assert(not child,'MHP invented a second stitch treatment');child=action
        elseif action.Type=='ISInventoryTransferAction'then pickups[#pickups+1]=action end
    end
    assert(child and child.item==thread and child.doIt and q.queue[#q.queue]==tail,
        'actual HStitch lost its single stock treatment, selected thread or read tail')
    assert(#pickups==(combined and (case.pocket and 0 or 1)or (case.pocket and 1 or 2)),
        'actual HStitch pickup shape changed')
    for index,action in ipairs(pickups)do
        local expected=not combined and not case.pocket and index==1 and needle or thread
        assert(action.item==expected and action.destContainer==f.inventory,
            'HStitch used a same-type decoy or invented a preparation')
    end
    return {f=f,body=body,needle=needle,thread=thread,needleSource=needleSource,threadSource=combined and needleSource or source2,
        decoyNeedle=decoyNeedle,decoyThread=decoyThread,child=child,tail=tail,pickups=pickups,bag2=bag2}
end
local function stitchPickup(s,action,client)
    assert(s.f.queue.current==action)
    s.f.start(action);if client then s.f.deliver(action)end;s.f.dispatch(action,'perform')
end
local function stitchCleanup(s,client)
    local f=s.f
    local returned={}
    for _=1,12 do
        finishGate(f,s.tail,'stitch')
        local action=f.queue.current
        if action==s.tail or not action then return returned end
        assert(action.Type=='ISInventoryTransferAction','stitch cleanup replayed a treatment')
        assert(not returned[action.item],'stitch cleanup returned an exact ID twice')
        assert(action.item==s.needle or action.item==s.thread,'stitch cleanup returned a same-type decoy')
        local source=action.item==s.needle and s.needleSource or s.threadSource
        assert(action.srcContainer==f.inventory and action.destContainer==source,'stitch supply returned to the wrong bag')
        returned[action.item]=true
        stitchPickup(s,action,client)
    end
    error('stitch cleanup did not release its read tail')
end
-- Select a needle while the treatment is in progress. A menu can also
-- change the selected instance on an existing row during bag resolution.
local function selectNeedle(s,late)
    local f=s.f
    local item=late and stitchSupply(f,885,'Needle',1,f.inventory)or s.needle
    f.env.ISInventoryPaneContextMenu.OnPrimaryWeapon({item},0)
    s.equip=f.queue.queue[#f.queue.queue]
    assert(s.equip.Type=='ISEquipWeaponAction'and s.equip.item==item)
    if late then
        f.duringReturnLookup(s.needleSource,function()s.equip.item=s.needle end)
    end
end
local function stitchTail(s,client,editor)
    local f=s.f
    assert(f.queue.current==s.tail,'stitch lost its independent read tail: '..tostring(client)..'/'..tostring(editor)..'/'..tostring(f.queue.current and f.queue.current.Type))
    f.start(s.tail);if client then assert(s.tail:complete())end;f.dispatch(s.tail,'perform')
    if s.equip then
        assert(f.queue.current==s.equip and s.equip.item==s.needle,'lost the later needle selection')
        f.start(s.equip);if client then assert(s.equip:complete())end;f.dispatch(s.equip,'perform')
        assert(f.player.primary==s.needle,'later manual equip did not receive the selected needle')
    end
    assert(#f.queue.queue==0 and f.player.readCount==1,'stitch read tail did not finish exactly once')
    assert(s.decoyNeedle.container==s.needleSource and s.decoyThread.container==s.threadSource
        and s.decoyNeedle.uses==1 and s.decoyThread.uses==(s.thread==s.needle and 1 or 5),
        'stitch moved or consumed an identical unselected supply')
end
for _,client in ipairs({false,true})do
for _,editor in ipairs({true,false})do
    for _,case in ipairs({{kind='Thread',uses=3},{kind='Thread',uses=1},
                          {kind='Thread',uses=3,keep='late'},{kind='Thread',uses=3,keep='queued'},
                          {kind='Thread',uses=3,pocket=true},{kind='SutureNeedle',uses=1}})do
        local s=stitchPrepared(editor,client,case)
        local f=s.f
        for _,pickup in ipairs(s.pickups)do stitchPickup(s,pickup,client)end
        assert(f.queue.current==s.child and s.needle.container==f.inventory and s.thread.container==f.inventory)
        f.start(s.child)
        if case.keep then selectNeedle(s,case.keep=='late')end
        local residual,location
        if client then
            assert(s.child:complete())
            if case.kind=='Thread'then
                residual,location=s.thread.uses,s.thread.container
                s.thread.uses=case.uses;s.thread.container=f.inventory
            end
        end
        f.dispatch(s.child,'perform')
        assert(s.body.sewn and s.body.stitchTime>0 and s.body.pain>0,'stock stitch body effect was lost')
        if client and case.kind=='Thread'then
            local cleanup=f.queue.current
            assert(cleanup.Type=='ISQueueActionsAction'and cleanup:waitToStart()and cleanup:waitToStart(),
                'Host stitch returned supplies before its terminal receipt')
            f.acknowledge(s.child,'completed')
            assert(cleanup:waitToStart(),'Host stitch invented residual quantity before replication')
            s.thread.uses,s.thread.container=residual,location
        end
        local returned=stitchCleanup(s,client)
        assert(s.thread.uses==(case.kind=='Thread'and case.uses-1 or 0)and s.thread.useCalls==1,
            'stock stitch did not consume exactly one use of its selected item')
        if case.kind=='Thread'then
            assert(s.needle.uses==1 and not s.needle.useCalls,'reusable needle was consumed')
            if case.keep then
                assert(s.needle.container==f.inventory and not returned[s.needle],
                    'returned a needle needed by a later equip: '..case.keep)
            else
                assert(s.needle.container==s.needleSource and returned[s.needle]==(not case.pocket or nil),
                    'stitch left a borrowed needle or moved a pocket item')
            end
            assert(s.thread.container==(case.uses>1 and s.threadSource or nil)
                and returned[s.thread]==(case.uses>1 or nil),'thread residual was lost or depleted thread recreated')
        else assert(not s.needle.container and not returned[s.needle],'consumed combined needle was recreated')end
        stitchTail(s,client,editor)
    end
    -- Cancel after both pickups: no stock complete may consume the thread.
    local s=stitchPrepared(editor,client,{kind='Thread',uses=3})
    for _,pickup in ipairs(s.pickups)do stitchPickup(s,pickup,client)end
    s.f.start(s.child)
    if editor then
        local ok,reason=s.f.env.PZSurvivorToolkit.ActionQueue.cancelOperation(s.f.queue,s.child)
        assert(ok,'HStitch group cancel rejected: '..tostring(reason));s.f.stop(s.child,true)
    else s.f.phase(s.child,'stop');s.f.remove(s.child);s.f.queue:tick()end
    if client then s.f.acknowledge(s.child,'canceled');s.f.queue:tick()end
    stitchCleanup(s,client)
    assert(not s.body.sewn and s.thread.uses==3 and s.needle.uses==1 and not s.thread.useCalls
        and not s.needle.useCalls,'canceled stitch applied treatment or consumed its supplies')
    if editor or s.f.queue.current==s.tail then stitchTail(s,client,editor)
    else assert(not s.f.queue.current and #s.f.queue.queue==0,'native Stop replayed canceled stitch')end
end
end
-- Cancel during partially completed preparation lets the current native pickup
-- finish, then drops the treatment while retaining the unrelated read.
for _,client in ipairs({false,true})do
    local s=stitchPrepared(true,client,{kind='Thread',uses=3})
    stitchPickup(s,s.pickups[1],client)
    local nextPickup=s.pickups[2]
    s.f.start(nextPickup)
    local ok,reason=s.f.env.PZSurvivorToolkit.ActionQueue.cancelOperation(s.f.queue,nextPickup)
    assert(ok,'partial HStitch preparation cancel rejected: '..tostring(reason))
    assert(not nextPickup.action.stopped,'in-flight preparation bypassed its native finish-step policy')
    if client then s.f.deliver(nextPickup)end;s.f.dispatch(nextPickup,'perform')
    stitchCleanup(s,client)
    assert(not s.body.sewn and (s.thread.container==s.threadSource or s.thread.container==s.f.inventory)and s.thread.uses==3
        and not s.thread.useCalls and s.needle.uses==1 and not s.needle.useCalls,
        'partial HStitch preparation cancellation consumed or replayed a supply')
    stitchTail(s,client,true)
end
-- Keep the actual menu/handler and stock native treatment callbacks. Only Java
-- body, inventory, ReplaceOnUse and server delivery are modeled at their seams.
local burnScript=assert(normal:match('item Bandage%s*(%b{})'))
local dirtyKind=assert(burnScript:match('ReplaceOnUse%s*=%s*([%w_.]+)'))
local tweezerScript=assert(normal:match('item Tweezers%s*(%b{})'))
assert(burnScript:find('BandagePower = 4.0',1,true)and dirtyKind=='Base.BandageDirty'
    and tweezerScript:find('ItemType = base:normal',1,true)
    and tweezerScript:find('base:removebullet;base:removeglass',1,true),
    'native burn material or extraction tool script changed')
local medicalCases={
    {handler='HCleanBurn',action='ISCleanBurn',kind='Bandage',pain=60,xp=10},
    {handler='HRemoveGlass',action='ISRemoveGlass',kind='Tweezers',pain=30,xp=15},
    {handler='HRemoveGlass',action='ISRemoveGlass',kind='Tweezers',hands=true,pain=60,xp=15},
    {handler='HRemoveBullet',action='ISRemoveBullet',kind='Tweezers',pain=80,xp=20},
}
local function medicalPrepared(editor,client,case)
    local f=fixture(editor,client)
    local e,q=f.env,f.queue
    e.Capability={CanMedicalCheat=1};f.player.getRole=function()return {hasCapability=function()return false end}end
    e.addXp=function(actor,perk,amount)
        assert(actor==f.player and perk==e.Perks.Doctor);actor.medicalXp=(actor.medicalXp or 0)+amount
    end
    local body=wound(f)
    body.glass=case.handler=='HRemoveGlass';body.bullet=case.handler=='HRemoveBullet';body.burnWash=case.handler=='HCleanBurn'
    body.haveGlass=function(self)return self.glass end;body.setHaveGlass=function(self,value)self.glass=value end
    body.haveBullet=function(self)return self.bullet end
    body.setHaveBullet=function(self,value,level)assert(level==0);self.bullet=value end
    body.isNeedBurnWash=function(self)return self.burnWash end
    body.setNeedBurnWash=function(self,value)self.burnWash=value end
    local exact=supply(f,890,case.kind,1)
    local decoy=supply(f,891,case.kind,1)
    exact.UseAndSync=function(self)
        assert(case.handler=='HCleanBurn','stock extraction treatment consumed its reusable tool')
        assert(self.container==f.inventory and self.uses==1)
        self.uses=0;self.useCalls=(self.useCalls or 0)+1
        -- InventoryItem.UseAndSync uses ReplaceOnUse, producing a fresh dirty
        -- bandage in the same pocket before removing the depleted clean one.
        local dirty=f.tool(892,dirtyKind)
        dirty.container=nil;f.inventory:AddItem(dirty);f.dirtyBandage=dirty
        f.inventory:DoRemoveItem(self)
    end
    e.getScriptManager=function()return {FindItem=function(_,kind)return {
        getReplaceOnUse=function()if kind=='Base.Bandage'then return dirtyKind end end,
        getReplaceOnDeplete=function()end,getOnBreak=function()end}end}end
    local pending=request(f,body,case.handler,case.hands and 'Hands'or 'Base.'..case.kind)
    local book=f.book(893,f.inventory)
    book.getBandagePower=function()return 0 end;book.hasComponent=function()return false end;book.IsDrainable=function()return false end
    e.ISInventoryPaneContextMenu.readItem(book,0)
    local tail=q.queue[#q.queue]
    if editor then assert(e.PZSurvivorToolkit.ActionQueueHealth.inspect(pending),'actual medical menu request was not captured')end
    f.start(pending);f.dispatch(pending,'perform')
    local child,pickup
    for _,action in ipairs(q.queue)do
        if action.Type==case.action then assert(not child,'Mini Health duplicated its stock treatment');child=action
        elseif action.Type=='ISInventoryTransferAction'then assert(not pickup,'Mini Health invented an extra pickup');pickup=action end
    end
    assert(child and child.bodyPart==body and child.character==f.player and child.otherPlayer==f.player,
        'Mini Health lost its selected treatment or patient')
    if case.hands then
        assert(not pickup and child.handPain==true and exact.container==f.source,
            'bare glass removal borrowed a tool or lost its actual hand cost')
    else
        assert(pickup and q.current==pickup and pickup.item==exact and pickup.srcContainer==f.source
            and pickup.destContainer==f.inventory,'actual medical pickup selected a same-type decoy')
        f.start(pickup);if client then f.deliver(pickup)end;f.dispatch(pickup,'perform')
        if case.handler=='HCleanBurn'then assert(child.bandage==exact,'burn treatment lost its exact material')
        else assert(child.item==nil and child.handPain==nil,'extraction invented a native tool field or bare-hand penalty')end
    end
    return f,body,exact,decoy,child,tail
end
local function medicalRead(f,tail,client)
    assert(f.queue.current==tail,'medical action lost its independent read tail')
    f.start(tail);if client then assert(tail:complete())end;f.dispatch(tail,'perform')
end
for _,client in ipairs({false,true})do
for _,editor in ipairs({true,false})do
for _,case in ipairs(medicalCases)do
    local f,body,exact,decoy,child,tail=medicalPrepared(editor,client,case)
    -- MHP's bare-glass branch uses add(), while Toolkit's existing lifecycle
    -- wrapper may place that same child ahead of the unrelated read.
    if f.queue.current==tail then medicalRead(f,tail,client)end
    assert(f.queue.current==child,'medical preparation lost its stock treatment')
    f.start(child);if client then assert(child:complete())end;f.dispatch(child,'perform')
    assert(body.pain==case.pain and f.player.medicalXp==case.xp,'native medical pain or XP cost changed')
    assert(not body.glass and not body.bullet and not body.burnWash,'native treatment did not remove its wound condition')
    local toolReturn=case.handler~='HCleanBurn'and not case.hands
    if toolReturn then
        assert(exact.uses==1 and not exact.useCalls,'extraction consumed its reusable tool')
        local cleanup=f.queue.current
        assert(cleanup and cleanup.Type=='ISQueueActionsAction','extraction lost its owned tool cleanup')
        if client then
            assert(cleanup:waitToStart()and cleanup:waitToStart()and exact.container==f.inventory,
                'Host extraction returned its tool before a terminal receipt')
            f.acknowledge(child,'completed')
        end
        finishGate(f,tail,'medical extraction')
        local returned=f.queue.current
        assert(returned and returned.Type=='ISInventoryTransferAction'and returned.item==exact
            and returned.srcContainer==f.inventory and returned.destContainer==f.source,
            'extraction failed to return its exact tool to its own bag')
        f.start(returned);if client then f.deliver(returned)end;f.dispatch(returned,'perform')
        assert(exact.container==f.source,'extraction tool return did not settle')
    elseif case.handler=='HCleanBurn'then
        assert(not exact.container and exact.uses==0 and exact.useCalls==1
            and f.dirtyBandage and f.dirtyBandage~=exact and f.dirtyBandage:getID()~=exact:getID()
            and f.dirtyBandage:getFullType()==dirtyKind and f.dirtyBandage.container==f.inventory,
            'burn cleaning recreated a clean bandage or moved its native dirty replacement')
        assert(f.queue.current==tail,'consumed burn material invented a restoration')
    else
        assert(exact.container==f.source and exact.uses==1 and not exact.useCalls,
            'bare glass removal moved or consumed an available tool')
    end
    if f.queue.current==tail then medicalRead(f,tail,client)end
    assert(not f.queue.current and #f.queue.queue==0 and f.player.readCount==1
        and decoy.container==f.source and decoy.uses==1 and not decoy.useCalls,
        'medical treatment duplicated, altered a decoy or lost the independent tail')
end
end
end
print('PASS actual Mini Health menu: exact fluid/wipe residuals, consumed wipes/bandage, stitch/burn/glass/bullet native effects and exact tool returns, delayed Host receipt and quantity replication; both editor modes preserve native treatment, decoy and read tail')
if TestCoverage then TestCoverage('source-contract','passed') end
