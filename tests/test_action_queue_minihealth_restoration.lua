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
local function request(f,body,kind)
    local context={options={}}
    function context:addOption(name,target,callback,...)
        local option={name=name,target=target,onSelect=callback,args={...}}
        self.options[#self.options+1]=option;return option
    end
    function context:getNew()return self end
    function context:addSubMenu()end
    f.env.TwisTonFire_MHP.MiniHealthTreatment:doBodyPartContextMenu(body,context)
    for _,option in ipairs(context.options)do
        if option.target and option.target.Type==kind then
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
    f.start(pickup);if client then f.deliver(pickup)end;f.dispatch(pickup,'perform')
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
                          {kind='Disinfectant',uses=.16,handler='HDisinfect'},
                          {kind='Disinfectant',uses=.3,handler='HDisinfect',control='full'},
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
            finishGate(f,tail,tostring(client).."/"..tostring(editor).."/"..case.kind.."/"..case.uses)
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
print('PASS actual Mini Health menu: exact fluid/wipe residuals, consumed wipes/bandage, delayed Host receipt and quantity replication; both editor modes preserve native treatment, decoy and read tail')
if TestCoverage then TestCoverage('source-contract','passed') end
