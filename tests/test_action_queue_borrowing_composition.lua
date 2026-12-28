-- Source-backed composition; Java allocation/transport/world state is modeled.
-- This is deliberately not Host authority or packet ordering evidence.
local checks={'plain','singleton-guarded','merge-preserving','return-failure'}
if not NativeActionRoot then
    for _,id in ipairs(checks)do
        if TestCoverage then TestCoverage(id,'skipped','Native Lua source inputs are required.')end
    end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function run(mode,client)
    local f=create(client,{anchored=true});local e=f.env;local toolkit=e.PZSurvivorToolkit
    assert(getmetatable(e)==nil and e._G==e,'composition must model the native plain global environment')
    local watch=e.require('PZSurvivorToolkit/SourceProof').captureBindings({{owner=e,keys={'ISTimedActionQueue','getSpecificPlayer'}}})
    assert(watch and watch(),'composition must retain actual source-owned binding proofs')
    local book=f.book(101)
    e.ISInventoryPaneContextMenu.onLiteratureItems({book},0)
    local q=f.queue
    assert(#q.queue==4 and toolkit.ActionQueueApproach.isContainer(q.queue[1],f.source,f.player),
        'real literature producer must retain the approach/pickup/read/native return order')
    local approach,pickup,reading,returned=unpack(q.queue)
    assert(pickup.Type=='ISInventoryTransferAction'and reading.Type=='ISReadABook'and returned.allowMissingItems==true)
    assert(approach.toolkitQueueOperation==pickup.toolkitQueueOperation and pickup.toolkitQueueOperation==reading.toolkitQueueOperation)
    if mode~='plain'then toolkit.BulkActions.guardTransfer(pickup,mode=='merge-preserving')end
    local pending=assert(toolkit.ActionQueueSettlement.operationState(pickup))
    assert(#pending.borrowings==1 and pending.borrowings[1].state~='active','enqueue must not earn a pickup')
    f.start(approach);f.dispatch(approach,'perform')
    assert(q.current==pickup,'adjacent anchored source did not begin its real native pickup')
    assert(q.current==pickup and pickup.action,'full native first begin failed to reach pickup')
    if client then
        -- This public map is only the Java request-observer lookup hint. Its
        -- publication proves Failure.begin accepted the actual completed
        -- approach history; it grants neither receipt nor refusal authority.
        assert(toolkit.ActionQueueTransferRequests.pending[f.player]==pickup,
            'first client begin failed to publish its request observation after the completed native approach')
        assert(toolkit.ActionQueuePickupFailure.nativeRequestState(pickup)==nil,
            'offline pre-start observation must not fabricate a Java request receipt')
    end
    f.start(pickup);f.deliver(pickup);f.dispatch(pickup,'perform')
    local earned=assert(toolkit.ActionQueueSettlement.operationState(reading))
    assert(#earned.borrowings==1 and earned.borrowings[1].state=='active'and book.container==f.inventory,
        'actual first pickup lifecycle did not earn its borrowing')
    f.dispatch(reading,'perform')
    assert(q.current==returned,'read completion lost native optional return')
    f.start(returned);f.deliver(returned);f.dispatch(returned,'perform')
    assert(book.container==f.source and #q.queue==0,'native source return did not settle its exact borrowed item')
    print('PASS borrowing composition '..mode..': native literature producer, anchored approach, real begin/observers and return')
end
local function merge(mode,client)
    local f=create(client,{anchored=true});local e=f.env;local toolkit=e.PZSurvivorToolkit;local q=f.queue
    f.player.square=f.adjacent
    local one,two=f.book(201),f.book(202)
    local command=toolkit.ActionQueueOperations.command(f.player,e.ISInventoryPaneContextMenu.transferIfNeeded,f.list({one,two}))
    toolkit.ActionQueueOperations.run(function()e.ISTimedActionQueue.add(command)end)
    f.start(command)
    assert(#q.queue==3,'actual native array producer did not enqueue adjacent pickups inside its command')
    local first,child=q.queue[2],q.queue[3]
    if mode~='plain'then
        for _,action in ipairs({first,child})do toolkit.BulkActions.guardTransfer(action,mode=='merge-preserving')end
    end
    f.dispatch(command,'perform')
    assert(q.current==first and first.action and not child.action,'first native pickup must begin synchronously before its sibling')
    f.start(first);f.deliver(first);f.dispatch(first,'perform')
    if mode=='singleton-guarded'then
        assert(q.current==child and child.item==two,'singleton native merge exclusion was lost')
        f.start(child);f.deliver(child);f.dispatch(child,'perform')
    else
        assert(next(child)==nil and q:indexOf(child)==-1,'native grouped pickup must remove and wipe the actual child')
    end
    local earned=assert(toolkit.ActionQueueSettlement.operationState(first)).borrowings
    assert(#earned==0,'ordinary native transfers outside an owned producer acquired borrowing authority')
    assert(one.container==f.inventory and two.container==f.inventory and #f.effects==2 and #q.queue==0,
        'native neighboring pickup effects must occur once each')
end
local function directProducer(singleton,client)
    local f=create(client,{anchored=true});local e=f.env;local toolkit=e.PZSurvivorToolkit;local q=f.queue
    f.player.square=f.adjacent
    local one,two=f.book(501),f.book(502)
    assert(#q.queue==0,'direct native producer must enter an empty queue')
    if singleton then
        -- The shipped producer installs the actual guard before enqueueing.
        -- Neither the transfer constructor nor any begin/observer is replaced.
        local first=toolkit.BulkActions.transfer(f.player,one)
        assert(q.current==first and first.action and #q.queue==1,
            'first real Bulk transfer did not begin before the next producer call')
        toolkit.BulkActions.transfer(f.player,two)
    else
        -- No Operations scope: the actual Approach wrapper consequently keeps
        -- this native synchronous producer synchronous, even with full hooks.
        e.ISInventoryPaneContextMenu.transferIfNeeded(f.player,f.list({one,two}))
    end
    local first,child=q.queue[1],q.queue[2]
    local allocation=f.engineTrace[1]
    assert(#q.queue==2 and first.item==one and child.item==two and first.action and not child.action)
    assert(allocation.event=='native-allocation'and allocation.action==first and allocation.current==first
        and allocation.queueSize==1 and allocation.borrowings==0,
        'full first begin must precede sibling enqueue and Compat post-enqueue pickup preparation')
    assert(first.begin==e.ISBaseTimedAction.begin and first.toolkitQueueOperation~=child.toolkitQueueOperation,
        'direct native additions must keep full begin and their independent operation ownership')
    if singleton then
        assert(first.onCompleteFunc==first.toolkitQueueSafeOnComplete and first.onCompleteFunc~=nil
            and toolkit.BulkActions.isGuardedTransfer(first,e.ISInventoryTransferAction.stop),
            'real Bulk producer lost its pre-enqueue singleton guard')
    else
        assert(first.onCompleteFunc==nil,'plain direct producer acquired a singleton merge sentinel')
    end
    local prepared=assert(toolkit.ActionQueueSettlement.operationState(first)).borrowings
    assert(#prepared==0,'direct native transfer acquired borrowing authority outside an owned producer')
    f.start(first);f.deliver(first);f.dispatch(first,'perform')
    local earned=assert(toolkit.ActionQueueSettlement.operationState(first)).borrowings
    assert(#earned==0 and one.container==f.inventory and two.container==f.source,
        'synchronously begun first pickup failed to earn its exact effect after post-enqueue preparation')
    assert(q.current==child and child.item==two and child.action and next(child)~=nil,
        'independent direct additions must not be merged across operation tokens')
    f.start(child);f.deliver(child);f.dispatch(child,'perform')
    local second=assert(toolkit.ActionQueueSettlement.operationState(child)).borrowings
    assert(#second==0 and two.container==f.inventory and #f.effects==2 and #q.queue==0,
        'direct native sibling lost its own borrowing or repeated a pickup effect')
end
local function stopOrder(mode,client)
    local f=create(client,{anchored=true});local e=f.env;local toolkit=e.PZSurvivorToolkit;local q=f.queue
    e.ISInventoryPaneContextMenu.onLiteratureItems({f.book(401)},0)
    local approach,pickup=unpack(q.queue)
    if mode~='plain'then toolkit.BulkActions.guardTransfer(pickup,mode=='merge-preserving')end
    f.start(approach);f.dispatch(approach,'perform')
    assert(q.current==pickup,'adjacent anchored source did not begin its real native pickup')
    f.start(pickup)
    local token,transaction=pickup.toolkitQueueOperation,pickup.transactionId
    assert(pickup.begin==e.ISBaseTimedAction.begin and toolkit.ActionQueueLifecycle.hasNativeStopBridge(),
        'composition must retain the full production begin and stop bridge')
    if client then f.transactions[transaction].status='rejected'end
    local boundary=#f.engineTrace
    pickup:stop() -- Bulk guard (when selected), native transfer stop, Queue.stop, native Base.stop.
    pickup.action.removed=true
    assert(#q.queue==0 and q.current==nil and token.toolkitCancelled and #f.effects==0,
        'unearned native pickup stop must reset safely without fabricating borrowing effects')
    assert(toolkit.ActionQueueTransferRequests.pending[f.player]==nil,
        'native fallback stop left a stale Java request-observer lookup hint')
    local trace=f.engineTrace
    local guarded=toolkit.BulkActions.isGuardedTransfer(pickup,e.ISInventoryTransferAction.stop)
    if client and guarded then
        assert(trace[boundary+1].event=='transaction-remove'and trace[boundary+1].id==transaction
            and trace[boundary+1].cancelled==false and pickup.transactionId==0,
            'Bulk stop must retire rejected client transaction before native stop cancellation')
        assert(trace[boundary+2].id==0 and trace[boundary+2].cancelled==true,
            'actual native transfer stop must run after Bulk clears its transaction')
    else
        assert(trace[boundary+1].event=='transaction-remove'and trace[boundary+1].id==transaction
            and trace[boundary+1].cancelled==true,'plain native transfer stop did not cancel its own transaction')
    end
    assert(trace[#trace].event=='native-base-cleanup','full Queue.stop must delegate the unhandled stop to native Base.stop')
end
for _,mode in ipairs({'plain','singleton-guarded','merge-preserving'})do
    for _,client in ipairs({false,true})do run(mode,client);merge(mode,client);stopOrder(mode,client)end
    if mode~='merge-preserving'then
        for _,client in ipairs({false,true})do directProducer(mode=='singleton-guarded',client)end
    end
    if TestCoverage then TestCoverage(mode,'passed')end
end
local function returnFailure(mode,client)
    local f=create(client,{anchored=true});local e=f.env;local toolkit=e.PZSurvivorToolkit;local q=f.queue
    local borrowed,tailBook=f.book(301),f.book(302,f.inventory)
    e.ISInventoryPaneContextMenu.onLiteratureItems({borrowed},0)
    e.ISInventoryPaneContextMenu.onLiteratureItems({tailBook},0)
    local approach,pickup,reading,returned,tail=unpack(q.queue)
    assert(returned.allowMissingItems and tail.Type=='ISReadABook'and tail.toolkitQueueOperation~=reading.toolkitQueueOperation)
    if mode~='plain'then toolkit.BulkActions.guardTransfer(pickup,mode=='merge-preserving')end
    f.start(approach);f.dispatch(approach,'perform')
    assert(q.current==pickup,'adjacent anchored source did not begin its real native pickup')
    f.start(pickup);f.deliver(pickup);f.dispatch(pickup,'perform')
    assert(toolkit.ActionQueueSettlement.operationState(reading).borrowings[1].state=='active')
    f.source.room=false
    f.dispatch(reading,'perform')
    assert(q.current==returned and returned.action and not returned:isStarted())
    assert(returned:isValid()==false,'real native admission must reject the now-full return destination')
    returned.action.removed=true -- Java removes invalid actions before start, without stop().
    q:tick()
    assert(q.current==tail and q:indexOf(returned)==-1 and not tail.toolkitQueueOperation.toolkitCancelled,
        'failed optional return discarded the independent native tail')
    assert(borrowed.container==f.inventory and #f.effects==1,'failed return must leave the earned item in the actor root')
    local failures=toolkit.ActionQueueExecution.blockedReturns(f.player)
    assert(#failures==1 and failures[1].state=='blocked'and failures[1].itemId==borrowed:getID(),
        'failed optional return must retain one exact blocked debt')
    local debt=toolkit.ActionQueueSettlement.operationState(reading).borrowings[1]
    assert(debt.state=='active','native admission failure silently settled or waived the earned borrowing')
    f.dispatch(tail,'perform')
    assert(#q.queue==0 and borrowed.container==f.inventory and #f.effects==1,'independent tail replayed the blocked return')
    print('PASS borrowing composition return-failure: exact debt retained, no return effect, independent native tail completed')
end
for _,mode in ipairs({'plain','singleton-guarded','merge-preserving'})do
    for _,client in ipairs({false,true})do returnFailure(mode,client)end
end
-- Reproduce the promoted-reading capture on the genuine earned native shelf
-- return. Java allocation and Host transport remain explicit fixture models.
local function lostPromotedShelf(client,mode)
    local f=create(client,{anchored=true});local e=f.env;local t=e.PZSurvivorToolkit;local q=f.queue
    local book,tailBook=f.book(310),f.book(311,f.inventory)
    e.ISInventoryPaneContextMenu.readItem(book,0)
    e.ISInventoryPaneContextMenu.readItem(tailBook,0)
    local approach,pickup,reader,returned,tail=unpack(q.queue)
    f.start(approach);f.dispatch(approach,'perform')
    f.start(pickup);f.deliver(pickup);f.dispatch(pickup,'perform')
    local path=ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueReading.lua'
    local chunk
    if NativeReadText then chunk=assert(loadstring(NativeReadText(path),'@'..path))
    else chunk=assert(loadfile(path))end
    setfenv(chunk,e);local reading=chunk()
    reading.capture(q,3,3)
    assert(returned.toolkitReadingMove and book.container==f.inventory)
    local adjacent=f.player.square
    f.player.square=f.origin;f.source.room=false
    assert(not t.ActionQueueExecution.returnDestinationUnavailable(returned),
        'distance and full capacity cannot impersonate destruction of the captured shelf')
    f.player.square=adjacent;f.source.room=true
    if mode=='native-missing' then f.source.available=false
    elseif mode=='unlinked-parent' then table.remove(f.world.fixtureObjects,1)
    elseif mode=='replaced-container' then f.world.container={class='ItemContainer'}
    elseif mode=='detached-parent' then f.source.parent=nil
    else error('unknown lost shelf case')end
    assert(mode=='native-missing' or f.source:isExistYet(),
        'fixed-world loss must be detected even when native world sync reports existence')
    reading.skipUnavailable(q)
    assert(q.queue[2]==returned and not returned.toolkitReadingMove.skipped,
        'promoted reading silently removed an earned return before publishing its unpaid debt')
    local effects,submitted=#f.effects,#f.transactions
    f.dispatch(reader,'perform')
    assert(q.current==tail and q:indexOf(returned)==-1 and not returned.action and not returned.started,
        'lost shelf must retain debt and continue the independent tail before native allocation')
    assert(book.container==f.inventory and #f.effects==effects and #f.transactions==submitted,
        'pre-admission refusal moved or recreated the earned book')
    local notices=t.ActionQueueExecution.blockedReturns(f.player)
    assert(#notices==1 and notices[1].itemId==book:getID() and notices[1].state=='blocked'
        and notices[1].reason=='pre-admission', 'lost shelf did not retain the exact unpaid return')
    assert(t.ActionQueueSettlement.operationState(reader).borrowings[1].state=='active',
        'pre-admission refusal fabricated settlement of the earned loan')
    local revision=t.ActionQueueExecution.blockedReturnInfo(f.player).revision
    q:tick();q:tick()
    assert(t.ActionQueueExecution.blockedReturnInfo(f.player).revision==revision and not returned.action,
        'repeated observation replayed or republished a refused return')
    f.dispatch(tail,'perform')
    assert(#q.queue==0 and book.container==f.inventory and #f.effects==effects,
        'independent reading tail replayed the unpaid native shelf return')
    local duplicate=e.ISInventoryTransferUtil.newInventoryTransferAction(f.player,book,f.inventory,f.source)
    duplicate:setAllowMissingItems(true)
    assert(t.ActionQueueSettlement.returnRestorationBlocked(duplicate),
        'the retained unallocated native return must suppress an automatic duplicate')
    assert(t.ActionQueueExecution.keepReturn(f.player,notices[1].id)
        and t.ActionQueueSettlement.operationState(reader).borrowings[1].state=='waived'
        and #t.ActionQueueExecution.blockedReturns(f.player)==0 and #f.effects==effects,
        'explicit Keep must settle only the exact retained debt without replaying transfer')
end
for _,client in ipairs({false,true})do
    for _,mode in ipairs({'native-missing','unlinked-parent','replaced-container','detached-parent'})do
        lostPromotedShelf(client,mode)
    end
end
if TestCoverage then TestCoverage('return-failure','passed')end

-- Real Lua producer/admission and stop paths. The Java request receipt and
-- capacity change are explicit offline inputs, independent of production Lua.
local function submitPickup(f,action)
    local e=f.env
    local receipt=newproxy(true)
    local phase='before'
    local episode,tx=action.action,action.transactionId
    local instance=e.instanceof
    e.instanceof=function(value,kind)
        if value==receipt then return kind=='NativeTransferRequestReceipt' end
        return instance(value,kind)
    end
    getmetatable(receipt).__index={
        getActor=function()return f.player end,getAction=function()return action end,
        getSource=function()return action.srcContainer end,getDestination=function()return action.destContainer end,
        getItems=function()return action.queueList[1].items end,getPhase=function()return phase end,
        getTransaction=function()return tx end,hasNativeHandle=function()return true end,
        matchesTransaction=function(_,row,id)return row==action and id==tx and row.action==episode end,
        isCurrent=function(_,row)return row==action and row.action==episode end,
        claim=function(_,row)return row==action end,hasNestedRequest=function()return false end,
        isWireAmbiguous=function()return false end,
    }
    local toolkit=e.PZSurvivorToolkit
    toolkit.ActionQueueTransferRequests.observe(receipt)
    phase='submitted'
    toolkit.ActionQueueTransferRequests.observe(receipt)
    e.instanceof=instance
    assert(toolkit.ActionQueuePickupFailure.nativeRequestState(action),'expected one exact modeled refusal receipt')
end

local function independentGrab(case)
    local enabled=case~='disabled'
    local f=create(true,{anchored=true,queue=enabled,beforeQueueLoad=function(_,_,nativeFunction)
        nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.onGrabItems = function(')
    end})
    local e,q,t=f.env,f.queue,f.env.PZSurvivorToolkit
    local first=f.book(301)
    local shelf,parent={},{}
    for key,value in pairs(f.source)do shelf[key]=value end
    for key,value in pairs(f.world)do parent[key]=value end
    shelf.parent,parent.container=parent,shelf
    parent.getContainerByIndex=function(self,index)if index==0 then return self.container end end
    f.world.fixtureObjects[2]=parent
    e.SafeHouse={isSafehouseAllowLoot=function()return true end}
    f.player.canAccessContainer=function()return true end
    local source=case=='same-shelf'and f.source or shelf
    local other=f.book(case=='shared-id'and first:getID()or 302,source)
    other.getFluidContainer=function()end
    local menu=e.ISInventoryPaneContextMenu
    menu.onLiteratureItems({first},0)
    local approach,head,reader,returning=unpack(q.queue)
    if approach.Type=='ISInventoryTransferAction'then approach,head,reader,returning=nil,approach,head,reader end
    local before=#q.queue
    t.ActionQueueOperations.run(menu.onGrabItems,{other},0)
    local tail=q.queue[#q.queue]
    local prep=#q.queue==before+2 and q.queue[before+1]or nil
    assert(tail.Type=='ISInventoryTransferAction'and tail.item==other and tail.toolkitQueueOperation~=head.toolkitQueueOperation)
    assert(not enabled or prep and t.ActionQueueApproach.isContainer(prep,source,f.player))
    if approach then f.start(approach);f.dispatch(approach,'perform')end
    assert(q.current==head and not tail.action)
    local eligible=enabled and case~='same-shelf'and case~='shared-id'
    local plan=t.ActionQueueTransferRequests.pending[f.player]
    assert((plan==head)==eligible,case..': unexpected first request observation')
    f.start(head)
    local tx=head.transactionId
    assert(#f.transactions==1 and #f.transactions[tx].items==1 and f.transactions[tx].items[1]==first)
    if eligible then submitPickup(f,head)end
    if case=='owner-lost'then f.world.fixtureObjects[2]=nil end
    if case=='out-of-reach'then f.player.square=f.origin end
    if case=='capacity'then f.inventory.room=false end
    f.transactions[tx].status='rejected'
    f.phase(head,'stop');f.remove(head);q:tick()
    assert(not reader.action and not returning.action and #f.effects==0 and first.container==f.source)
    local kept=eligible and case~='owner-lost'and case~='out-of-reach'
    if not kept then
        assert(#q.queue==0 and not tail.action and other.container==source and #f.transactions==1)
        return
    end
    assert(q.current==prep and #q.queue==2 and q.queue[2]==tail)
    f.start(prep);f.dispatch(prep,'perform')
    assert(q.current==tail and #q.queue==1,'the reviewed adjacent helper added a route')
    assert(tail:isValid()==(case~='capacity'),'native admission ignored current root capacity')
    if case=='capacity'then
        local invalid
        e.DebugType.Action.warn=function(_,message)invalid=message end
        f.remove(tail);q:tick()
        assert(invalid and #q.queue==0 and #f.transactions==1 and #f.effects==0 and other.container==source)
        return
    end
    f.start(tail);f.deliver(tail);f.dispatch(tail,'perform')
    assert(#q.queue==0 and #f.transactions==2 and #f.effects==1 and other.container==f.inventory)
end
for _,case in ipairs({'keep','disabled','same-shelf','shared-id','owner-lost','out-of-reach','capacity'})do
    independentGrab(case)
end
print('Independent native Grab after a refused pickup: exact adjacent shelf pair, queue-off reset, current capacity and lost owner/reachability.')
