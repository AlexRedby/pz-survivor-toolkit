-- Native menu, action and Toolkit lifecycle; item Use and Host delivery are
-- modeled Java boundaries. This does not establish live network transport.
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function prepared(client,editor,uses,replacement)
    local f,output,proofReady
    local tickets={}
    local function watch(actor,item)
        assert(actor==f.player and item.container==f.inventory,'native watch requires the physically earned towel')
        local ticket={};tickets[ticket]=item;return ticket
    end
    local function exactOutput(ticket)
        assert(tickets[ticket],'output lookup requires its exact native watch ticket')
        return replacement~='missing-proof'and (replacement~='delayed-proof'or proofReady)and output or nil
    end
    f=create(client,{p4=false,carried=true,queue=editor,fluids=true,
        beforeQueueLoad=function(e,native,nativeFunction)
            e.toolkitWatchDryTowel,e.toolkitDryTowelOutput=watch,exactOutput
            local nativeName=e.getClassSimpleName
            e.getClassSimpleName=function(value)
                if value==watch or value==exactOutput then return 'LuaJavaInvoker'end
                return nativeName(value)
            end
            native('shared/TimedActions/ISDryMyself.lua')
            nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.dryMyself = function(')
            nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.onDryMyself = function(')
        end})
    local e,t,q=f.env,f.env.PZSurvivorToolkit,f.queue
    f.player.hasTimedActions=function(self)return not self:getCharacterActions():isEmpty()end
    local wetness=80
    e.CharacterStat.WETNESS='wetness'
    e.getTimeInMillis=function()return 100000 end
    e.sendDamage=function()end
    f.player.getStats=function()return {get=function(_,kind)return kind==e.CharacterStat.WETNESS and wetness or 0 end}end
    local bodyDamage=f.player:getBodyDamage()
    bodyDamage.decreaseBodyWetness=function(_,amount)wetness=wetness-amount end
    f.player.getBodyDamage=function()return bodyDamage end
    local function towel(id,location,count)
        local item=f.tool(id,'Base.BathTowel',location)
        item.class,item.uses='DrainableComboItem',count or 3
        item.getCurrentUsesFloat=function(self)return self.uses/10 end
        item.getCurrentUses=function(self)return self.uses end
        item.getUseDelta=function()return .1 end
        item.Use=function(self)
            assert(self.container==f.inventory and self.uses>0,'Use must spend only the physically borrowed towel')
            self.uses=self.uses-1;self.used=(self.used or 0)+1
            if self.uses==0 and replacement then
                -- Model native ItemUser.Use's exact Java result, not an
                -- inventory snapshot or a same-type item selection.
                self.container=nil
                output=f.tool(775,'Base.BathTowelWet',f.inventory)
                output.favorite=true
                if client then
                    for _,queued in ipairs(q.queue)do
                        if queued.Type=='ISDryMyself'and queued.item==self then queued.item=output end
                    end
                end
            end
        end
        item.UseAndSync=item.Use
        return item
    end
    local item,neighbor=towel(771,nil,uses),towel(772)
    local decoy=f.tool(773,'Base.BathTowelWet',f.inventory)
    e.ISInventoryPaneContextMenu.onDryMyself({item},0)
    local approach,pickup,body=unpack(q.queue)
    if not editor then pickup,body,approach=approach,pickup,nil end
    assert(body and body.Type=='ISDryMyself'and body.item==item and body.maxTime==200,
        'native drying producer changed the selected towel or duration')
    local state=assert(t.ActionQueueSettlement.operationState(body))
    assert(#state.borrowings==1 and state.borrowings[1].state=='prepare',
        'drying production must prepare, never earn, its exact towel loan')
    local tailItem=f.book(774,f.inventory)
    e.ISInventoryPaneContextMenu.readItem(tailItem,0)
    local tail=q.queue[#q.queue]
    assert(tail.Type=='ISReadABook'and tail.toolkitQueueOperation~=body.toolkitQueueOperation)
    local function pickupTowel()
        if approach then f.start(approach);f.dispatch(approach,'perform')end
        f.start(pickup);f.deliver(pickup);f.dispatch(pickup,'perform')
        assert(q.current==body and item.container==f.inventory,
            'completed native pickup did not deliver the exact selected towel')
    end
    local function paidUse()
        if client then
            -- Model one authoritative native server tick and its item/wetness
            -- delivery; retain the shipped animEvent and useAndDry callbacks.
            local server=e.isServer;e.isServer=function()return true end
            body:animEvent('serverTick');e.isServer=server
        else body:update()end
        assert(item.used==1 and item.uses==(uses or 3)-1 and wetness==72,
            'native drying must pay one exact towel use and its wetness effect')
    end
    local function settle(expected,tailCanceled)
        expected=expected or item
        local returned=q.current
        local state=t.ActionQueueSettlement.operationState(body)
        assert(returned and returned.Type=='ISInventoryTransferAction'and returned.item==expected
            and returned.srcContainer==f.inventory and returned.destContainer==f.source,
            'drying did not retain its exact earned towel return: '..tostring(client)..':'..tostring(editor)..':'
                ..tostring(state and state.optionalReturnState)..':'..tostring(state and state.optionalReturnDetail)
                ..':current='..tostring(returned and returned.Type))
        f.start(returned);f.deliver(returned);f.dispatch(returned,'perform')
        assert((tailCanceled and q.current==nil or not tailCanceled and q.current==tail)
            and expected.container==f.source and neighbor.container==f.source
            and neighbor.uses==3 and decoy.container==f.inventory and #f.effects==2,
            'drying restoration moved a neighbor or decoy, replayed pickup, or lost the independent tail')
        if not tailCanceled then
            f.start(tail);if client then assert(tail:complete())end;f.dispatch(tail,'perform')
            assert(#q.queue==0 and f.player.readItem==tailItem,'independent tail must remain executable after drying')
        else assert(not tail.action and not f.player.readItem,'native stop must retain its canceled independent tail')end
    end
    f.item,f.body,f.pickup,f.approach,f.tail,f.neighbor,f.decoy=item,body,pickup,approach,tail,neighbor,decoy
    f.pickupTowel,f.paidUse,f.settle,f.wetness=pickupTowel,paidUse,settle,function()return wetness end
    f.output=function()return output end
    f.releaseProof=function()proofReady=true end
    return f
end

for _,client in ipairs({false,true})do
    for _,editor in ipairs({false,true})do
        for _,phase in ipairs({'after-pickup','after-use','complete'})do
            if editor or phase=='complete'then
                local f=prepared(client,editor)
                local q,t=f.queue,f.env.PZSurvivorToolkit
                f.pickupTowel();f.start(f.body)
                if phase~='after-pickup'then f.paidUse()end
                if phase=='complete'then
                    if client then assert(f.body:complete())end
                    f.dispatch(f.body,'perform')
                else
                    local ok,why=t.ActionQueue.cancelOperation(q,f.body)
                    assert(ok,'native drying cancellation refused at '..phase..': '..tostring(why))
                    f.stop(f.body)
                end
                f.settle()
                assert(f.item.uses==(phase=='after-pickup'and 3 or 2)
                    and f.wetness()==(phase=='after-pickup'and 80 or 72),
                    'restoration refunded or replayed paid native drying effects')
            end
        end
        -- The in-flight pickup is finish-step work. Cancel its group before
        -- delivery, then let the real transfer finish and settle exactly once.
        if editor then
            local f=prepared(client,editor)
            if f.approach then f.start(f.approach);f.dispatch(f.approach,'perform')end
            f.start(f.pickup)
            local ok,why=f.env.PZSurvivorToolkit.ActionQueue.cancelOperation(f.queue,f.body)
            assert(ok,'pre-pickup drying cancellation refused: '..tostring(why))
            f.deliver(f.pickup);f.dispatch(f.pickup,'perform')
            f.settle()
            assert(not f.body.action and f.item.uses==3 and f.wetness()==80,
                'cancellation before pickup must never allocate or pay the drying body')
        end
    end
end
-- In SP the final Use invalidates the running dry action before perform.
-- The editor preserves the independent tail after this stationary native stop.
for _,proof in ipairs({'exact-output','missing-proof'})do
    local f=prepared(false,true,1,proof)
    f.pickupTowel();f.start(f.body);f.paidUse()
    assert(not f.body:isValid(),'native exhausted drying remained valid')
    f.phase(f.body,'stop');f.remove(f.body);f.queue:tick()
    if proof=='exact-output' then f.settle(f.output())
    else
        assert(f.queue.current==f.tail and f.output().container==f.inventory and f.decoy.container==f.inventory
            and f.item.container==nil and #f.effects==1,'unproven output was moved or the independent tail was lost')
    end
end
-- Ordinary movement Stop clears unrelated queue work. Its paid native towel
-- loan is returned after movement ends, even with the editor disabled.
for _,client in ipairs({false,true})do
    for _,stage in ipairs({'before-use','partial-use','wet-output'})do
        local paid=stage~='before-use'
        local f=prepared(client,false,stage=='wet-output'and 1 or 3,stage=='wet-output'and 'exact-output'or nil)
        f.pickupTowel();f.start(f.body)
        if paid then f.paidUse()end
        local previousTicks=#(f.events.OnTick or {})
        f.player.isPlayerMoving=function()return true end
        f.phase(f.body,'stop')
        local ticks=f.events.OnTick
        assert(ticks and #ticks==previousTicks+1,'earned native dry stop did not register its deferred return')
        local returnTick=ticks[#ticks]
        f.player.isPlayerMoving=function()return false end
        returnTick()
        assert(#f.queue.queue==0,'native dry restoration advanced before Java removed the stopped body')
        f.player.isPlayerMoving=function()return true end
        f.remove(f.body);f.queue:tick()
        local expected=stage=='wet-output'and f.output()or f.item
        assert(#f.queue.queue==0 and expected.container==f.inventory and f.neighbor.container==f.source
            and f.decoy.container==f.inventory and #f.effects==1 and not f.tail.action
            and f.item.uses==(stage=='wet-output'and 0 or paid and 2 or 3) and f.wetness()==(paid and 72 or 80),
            'ordinary native drying stop refunded paid effects, moved a neighbor, or revived canceled queue work')
        returnTick()
        assert(#f.queue.queue==0,'native dry restoration must wait until movement ends')
        f.player.isPlayerMoving=function()return false end
        returnTick()
        f.settle(expected,true)
    end
end
-- Capacity is checked when movement ends: the bag can fill while the player walks.
do
    local f=prepared(false,false)
    f.pickupTowel();f.start(f.body);f.paidUse()
    f.phase(f.body,'stop')
    local ticks=f.events.OnTick
    local deferred=ticks[#ticks]
    f.remove(f.body);f.queue:tick()
    f.source.room=false
    deferred()
    assert(#f.queue.queue==0 and f.item.container==f.inventory and f.item.uses==2
        and f.neighbor.container==f.source and not f.tail.action,
        'a full bag accepted the towel or revived the cleared work')
end
for _,client in ipairs({false,true})do
    local f=prepared(client,false)
    f.start(f.pickup)
    f.phase(f.pickup,'stop');f.remove(f.pickup);f.queue:tick()
    assert(#f.queue.queue==0 and f.item.container==f.source and #f.effects==0
        and not f.body.action and f.item.uses==3 and f.wetness()==80,
        'stopped unearned native pickup fabricated a towel debt or paid drying effect')
end
for _,client in ipairs({false,true})do
    for _,editor in ipairs({false,true})do
        for _,proof in ipairs({'exact-output','missing-proof','delayed-proof'})do
            local f=prepared(client,editor,1,proof)
            f.pickupTowel();f.start(f.body);f.paidUse()
            local output=assert(f.output())
            assert(output~=f.decoy and f.item.container==nil and output.container==f.inventory,
                'native exhaustion must create its exact wet output without recreating the dry towel')
            if client then assert(f.body.item==output,'Host fixture must retain native queued-item rebinding')end
            if client then assert(f.body:complete())end
            f.dispatch(f.body,'perform')
            if proof=='delayed-proof'and client then
                assert(f.queue.current==f.body and f.body.action.removed,
                    'Host drying must wait for its delayed exact wet output receipt')
                f.releaseProof();f.queue:tick()
                f.settle(output)
            elseif proof=='exact-output'then f.settle(output)
            else
                if client then
                    assert(f.queue.current==f.body,'Host missing receipt must wait before bounded retirement')
                    f.advance(30001);f.queue:tick()
                end
                assert(f.queue.current==f.tail and output.container==f.inventory and f.decoy.container==f.inventory
                    and f.neighbor.container==f.source and #f.effects==1,
                    'missing exact output proof must leave wet output and decoys alone and preserve the independent tail')
                f.start(f.tail);if client then assert(f.tail:complete())end;f.dispatch(f.tail,'perform')
                assert(#f.queue.queue==0,'missing output proof stranded the independent tail')
            end
            assert(f.item.uses==0 and f.item.container==nil and f.item.used==1 and f.wetness()==72,
                'wet output restoration refunded, replayed or resurrected the spent dry towel')
        end
    end
end
print('PASS dry restoration native producer, paid uses, cancellation, completion, exact identity and editor modes')
