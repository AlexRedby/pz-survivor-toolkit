-- Native menu/actions and owned Settlement; quantities and server delivery are
-- explicit offline models. This does not establish live SP/Host transport.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Consumable restoration requires native game Lua.') end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function bottle(f,id,location)
    f.env.Fluid=f.env.Fluid or {Water={}}
    local item=f.tool(id,'Base.WaterBottle',location)
    local fluid={class='FluidContainer',amount=1}
    fluid.getOwner=function()return item end
    fluid.getAmount=function(self)return self.amount end
    fluid.getCapacity=function()return 1 end
    fluid.getTransferRate=function()return 1 end
    fluid.getFilledRatio=function(self)return self.amount end
    fluid.canPlayerEmpty=function()return true end
    fluid.isEmpty=function(self)return self.amount==0 end
    fluid.Empty=function(self)self.amount=0 end
    fluid.adjustAmount=function(self,value)self.amount=value<.0001 and 0 or value end
    fluid.isPureFluid=function(self,kind)return self.amount>0 and kind==f.env.Fluid.Water end
    fluid.isTainted=function()return false end;fluid.isPoisonous=function()return false end
    local properties={getThirstChange=function()return -.5 end}
    for _,name in ipairs({'getFatigueChange','getHungerChange','getStressChange','getUnhappyChange','getCalories','getCarbohydrates',
        'getLipids','getProteins','getAlcohol','getPoison','getFluReduction','getPainReduction','getEnduranceChange','getFoodSicknessChange'})do
        properties[name]=function()return 0 end
    end
    fluid.getProperties=function()return properties end
    fluid.getCustomDrinkSound=function()return ''end
    item.getFluidContainer=function()return fluid end
    item.getPourType=function()return 'Bottle'end
    item.getEatType=function()return 'drink'end
    item.getPourLiquidOnGroundSound=function()return ''end
    item.syncItemFields=function()end
    item.isInPlayerInventory=function()return true end
    return item,fluid
end
local function loan(client,disabled,withTail)
    local f=create(client,{p4=false,carried=true,queue=not disabled,fluids=true})
    local e,t,q=f.env,f.env.PZSurvivorToolkit,f.queue
    e.CharacterActionAnims.Pour='Pour'
    e.Fluid={Water={}}
    e.FluidUtil={getTransferActionTimePerLiter=function()return 100 end,getMinTransferActionTime=function()return 50 end}
    local item,fluid=bottle(f,741)
    local neighbor,neighborFluid=bottle(f,742)
    e.ISFluidContainerMenu.emptyFluidContainer(f.player,fluid)
    local approach,pickup,body=unpack(q.queue)
    if disabled then pickup,body,approach=approach,pickup,nil end
    assert(body and body.Type=='ISFluidEmptyAction'and body.item==nil
        and body.containerObject==fluid,'native pour must retain its wrapper and original duration')
    local state=assert(t.ActionQueueSettlement.operationState(body))
    assert(#state.borrowings==1 and state.borrowings[1].state=='prepare',
        'pour did not enroll its exact unearned vessel loan')
    local tail
    if withTail then
        local other=bottle(f,744,f.inventory)
        tail=e.ISDrinkFluidAction:new(f.player,other,.25)
        e.ISTimedActionQueue.add(tail)
    end
    if approach then f.start(approach);f.dispatch(approach,'perform')end
    f.start(pickup);f.deliver(pickup);f.dispatch(pickup,'perform')
    local returned=q.queue[2]
    assert(q.current==body and returned and returned.item==item and returned.destContainer==f.source
        and returned.srcContainer==f.inventory and #q.queue==(withTail and 3 or 2) and (not tail or q.queue[3]==tail),
        'only completed pickup may insert one vessel return: '..tostring(t.ActionQueueSettlement.operationState(body).optionalReturnDetail))
    assert(neighbor.container==f.source and neighborFluid.amount==1 and fluid.amount==1,
        'preparation consumed fluid or borrowed a same-type neighbor')
    f.item,f.fluid,f.body,f.returned,f.neighbor,f.neighborFluid,f.tail=item,fluid,body,returned,neighbor,neighborFluid,tail
    return f
end
for _,client in ipairs({false,true})do
    for _,disabled in ipairs({false,true})do
        local f=loan(client,disabled)
        local q,t=f.queue,f.env.PZSurvivorToolkit
        f.start(f.body)
        f.body.action.class='LuaTimedActionNew';f.body.action.delta=.9999995231628418
        f.body.action.getJobDelta=function(self)return self.delta end
        if client then assert(f.body:isValid());f.fluid.amount=0 else f.body:update()end
        assert(f.fluid.amount==0 and f.body:isValid(),'native self-pruning must retain the exact active empty action')
        if client then assert(f.body:complete())end -- Modeled authoritative native completion.
        f.dispatch(f.body,'perform')
        local final=t.ActionQueueSettlement.operationState(f.body)
        assert(f.fluid.amount==0 and q.current==f.returned,'native emptying lost its vessel return: '..tostring(final.optionalReturnState)..':'..tostring(final.optionalReturnDetail))
        f.start(f.returned);f.deliver(f.returned);f.dispatch(f.returned,'perform')
        assert(#q.queue==0 and f.item.container==f.source and f.fluid.amount==0
            and f.neighbor.container==f.source and f.neighborFluid.amount==1 and #f.effects==2,
            'pour must return only the same empty vessel, without restoring fluid or moving its neighbor')
        assert(t.ActionQueueSettlement.operationState(f.body).borrowings[1].state=='completed')
    end
end

do
    local f=loan(false,false,true)
    local policy=f.env.PZSurvivorToolkit.ActionQueuePolicy
    assert(policy.returnFailureIndependent(f.queue,f.returned),'exact pending root water drink must be independent')
    local selected,fluid=f.tail.item,f.tail.fluidContainer
    f.tail.item,f.tail.fluidContainer=f.item,f.fluid
    assert(not policy.returnFailureIndependent(f.queue,f.returned),'a drink sharing the borrowed vessel must retain its dependency')
    f.tail.item,f.tail.fluidContainer=selected,fluid
    selected.container=f.source
    assert(not policy.returnFailureIndependent(f.queue,f.returned),'an unfetched drink must not acquire a root consumption certificate')
    selected.container=f.inventory
    local tainted=fluid.isTainted;fluid.isTainted=function()return true end
    assert(not policy.returnFailureIndependent(f.queue,f.returned),'unsupported fluid properties must not qualify a drink suffix')
    fluid.isTainted=tainted
    local callbacks=0;f.tail.onCompleteFunc=function()callbacks=callbacks+1 end
    assert(not policy.returnFailureIndependent(f.queue,f.returned)and callbacks==0,'foreign callbacks must remain opaque')
    f.tail.onCompleteFunc=nil
    f.start(f.body);f.dispatch(f.body,'perform')
    local state=f.env.PZSurvivorToolkit.ActionQueueSettlement.operationState(f.body)
    assert(f.queue.current==f.returned,'independent drink tail blocked vessel return: '..tostring(state.optionalReturnDetail))
    f.start(f.returned);f.deliver(f.returned);f.dispatch(f.returned,'perform')
    assert(f.queue.current==f.tail and f.item.container==f.source and f.fluid.amount==0,
        'vessel return must finish before the independent native drink')
end

do
    local f=create(false,{p4=false,p4Selected=true,carried=true,fluids=true})
    f.env.FluidUtil={getTransferActionTimePerLiter=function()return 100 end,getMinTransferActionTime=function()return 50 end}
    local item,fluid=bottle(f,743)
    f.env.ISFluidContainerMenu.emptyFluidContainer(f.player,fluid)
    local body=f.queue.queue[#f.queue.queue]
    local state=f.env.PZSurvivorToolkit.ActionQueueSettlement.operationState(body)
    assert(not state or #state.borrowings==0,'a selected P4 provider with a delayed global must keep sole restoration ownership')
    assert(item.container==f.source and fluid.amount==1,'provider detection must not spend or transfer a vessel itself')
end

-- Eating already owns its native return. Exercise that producer unchanged:
-- the modeled Java Eat boundary decreases the exact ID or removes it entirely.
local function food(f,id)
    local value=f.tool(id,'Base.Cereal')
    value.class,value.hunger='Food',.4
    value.getBaseHunger=function()return -.4 end
    value.getHungerChange=function(self)return -self.hunger end;value.getHungChange=value.getHungerChange
    value.getEatType=function()return 'EatSmall'end
    value.getThirstChange=function()return 0 end
    value.getFullName=value.getFullType
    value.setChef=function()end
    value.getEatTime=function()return 0 end
    for _,name in ipairs({'getRequireInHandOrInventory','getCustomMenuOption','getCustomEatSound',
        'getScriptItem','getReplaceOnCooked','getFluidContainer'})do value[name]=function()end end
    return value
end
for _,client in ipairs({false,true})do
    for _,disabled in ipairs({false,true})do
        for _,meal in ipairs({{portion=.25,spent=.1},{portion=1,spent=.4},{portion=1,spent=0}})do
            local portion=meal.portion
            local f=create(client,{p4=false,carried=true,queue=not disabled,consumables=true})
            local e,t,q=f.env,f.env.PZSurvivorToolkit,f.queue
            f.player.getFullName=function()return 'Test Survivor'end
            for _,name in ipairs({'getFirstTagEvalRecurse','getFirstTypeEvalRecurse'})do f.inventory[name]=function()end end
            local item,neighbor=food(f,751),food(f,752)
            f.player.Eat=function(_,actual,part)
                assert(actual==item,'native Eat changed selected food identity')
                assert(part==portion);actual.hunger=math.max(0,actual.hunger-meal.spent)
                if actual.hunger<.01 then actual.container=nil end
                actual.eaten=(actual.eaten or 0)+1
            end
            e.CharacterActionAnims.Eat='Eat'
            t.ActionQueueOperations.run(e.ISInventoryPaneContextMenu.eatItem,item,portion,0)
            local approach,pickup,body,returned=unpack(q.queue)
            if disabled then pickup,body,returned,approach=approach,pickup,body,nil end
            assert(body.Type=='ISEatFoodAction'and returned.item==item and returned.allowMissingItems
                and returned.destContainer==f.source,'eating must preserve exactly its existing native return')
            local other=bottle(f,753,f.inventory)
            local tail=e.ISDrinkFluidAction:new(f.player,other,.25)
            e.ISTimedActionQueue.add(tail)
            local unrelatedReturn
            if not client and disabled and meal.spent==.4 then
                local absent=food(f,754);absent.container=nil
                unrelatedReturn=e.ISInventoryTransferUtil.newInventoryTransferAction(f.player,absent,f.inventory,f.source)
                unrelatedReturn:setAllowMissingItems(true);e.ISTimedActionQueue.add(unrelatedReturn)
            end
            if approach then f.start(approach);f.dispatch(approach,'perform')end
            f.start(pickup);f.deliver(pickup);f.dispatch(pickup,'perform')
            f.start(body)
            if client then assert(body:complete())end
            f.dispatch(body,'perform')
            assert(item.eaten==1,'eating must complete once before its existing return')
            local skipped=not client and disabled and meal.spent==.4
            if skipped then
                assert(q.current==tail and returned.action==nil,'proved absent SP return must be retired before native allocation')
            else
                assert(q.current==returned,'surviving food must retain its original native return')
                f.start(returned)
            end
            if meal.spent==.4 and client then
                -- Model the server acknowledging a request for an absent item;
                -- no transfer effect is delivered to the Lua client.
                f.transactions[returned.transactionId].status='done'
            elseif not skipped then f.deliver(returned)end
            if not skipped then f.dispatch(returned,'perform')end
            assert(#q.queue==(unrelatedReturn and 2 or 1)and q.current==tail and tail.action
                and(not unrelatedReturn or q.queue[2]==unrelatedReturn and unrelatedReturn.action==nil)
                and neighbor.container==f.source and neighbor.hunger==.4 and item.eaten==1,
                'native food return moved a same-type neighbor or replayed eating')
            if meal.spent==.4 then
                assert(item.container==nil and item.hunger==0 and #f.effects==1,
                    'fully consumed food must never be recreated or replaced by its neighbor')
            else
                assert(item.container==f.source and math.abs(item.hunger-(.4-meal.spent))<.000001 and #f.effects==2,
                    'native food return must preserve the exact remaining portion')
            end
        end
    end
end

for _,provider in ipairs({'selected','global'})do
    local f=create(false,{p4=false,p4Selected=provider=='selected',carried=true,queue=false,consumables=true})
    local e,t=f.env,f.env.PZSurvivorToolkit
    for _,name in ipairs({'getFirstTagEvalRecurse','getFirstTypeEvalRecurse'})do f.inventory[name]=function()end end
    f.player.getFullName=function()return 'Test Survivor'end
    local selected=food(f,761)
    t.ActionQueueOperations.run(e.ISInventoryPaneContextMenu.eatItem,selected,1,0)
    local pickup,body=unpack(f.queue.queue)
    f.start(pickup);f.deliver(pickup);f.dispatch(pickup,'perform')
    if provider=='global'then e.P4TidyUpMeister={}end
    assert(not t.ActionQueueRestoration.nativeReturnCompletion(body),
        'selected or active P4 must retain native food completion ownership')
end

do
    local f=loan(false,false)
    local t=f.env.PZSurvivorToolkit
    assert(not t.ActionQueueSettlement.beginIndependentRestoration({actor=f.player,pickup=f.body},f.body),
        'a forged episode must never acquire independent restoration authority')
    local calls=0
    assert(not t.ActionQueueSettlement.planOptionalReturn(f.body,function()return true end,{},function()calls=calls+1;return f.neighbor end)
        and calls==0,'foreign resolver must be rejected before invocation')
end
-- Personal opt-out retires an intentional still-queued empty-vessel return
-- quietly. Native emptying remains paid and an independent drink stays queued.
for _,disabled in ipairs({false,true})do
    local f=loan(false,disabled,true)
    f.player:getModData().P4TidyUpMeister.doNotReequip=true
    f.start(f.body);f.dispatch(f.body,'perform')
    assert(f.fluid.amount==0 and f.queue.current==f.tail and not f.returned.action
        and f.item.container==f.inventory and #f.effects==1,
        'personal opt-out started a new empty-vessel return or lost the paid native pour')
    assert(#f.env.PZSurvivorToolkit.ActionQueueSettlement.blockedReturns(f.player)==0,
        'intentional empty-vessel opt-out became a failed return notice')
end
for _,disabled in ipairs({false,true})do
    local f=loan(true,disabled,true)
    f.start(f.body);assert(f.body:complete());f.dispatch(f.body,'perform')
    f.start(f.returned)
    local transaction=assert(f.transactions[f.returned.transactionId])
    assert(transaction.status=='pending','empty-vessel return did not submit its native transaction')
    f.player:getModData().P4TidyUpMeister.doNotReequip=true
    f.deliver(f.returned);f.dispatch(f.returned,'perform')
    assert(transaction.status=='done'and f.item.container==f.source and f.fluid.amount==0
        and f.queue.current==f.tail and #f.effects==2,
        'personal opt-out interrupted or replayed an executing empty-vessel return')
end
assert(loadfile(ProjectRoot..'/tests/support/dry_restoration.lua'))()
if TestCoverage then TestCoverage('source-contract','passed')end
print('PASS consumable restoration native food portions, no resurrection, empty vessel, exact neighbors and editor modes')
