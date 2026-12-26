-- Native source-backed queue/receipt composition; Java delivery is modeled by
-- the shared fixture. This does not establish live Host transport or rendering.
if not NativeActionRoot then return end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local originalContains=string.contains
string.contains=originalContains or function(value,part)return value:find(part,1,true)~=nil end
local function prepared(editorEnabled,kind)
 kind=kind or {tool='Base.Razor',body='ISTrimBeard',style='Moustache'}
 local f=create(kind.client==true,{p4=false,carried=true,razor=true,queue=editorEnabled})
 local e,q,t=f.env,f.queue,f.env.PZSurvivorToolkit
 local previous,secondary
 if kind.empty then secondary=f.tool(810,'Base.Pen',f.inventory)
 elseif kind.required then
  previous=f.tool(810,'Base.StoneWheelSmall',f.inventory)
  previous.isRequiresEquippedBothHands=function()return true end
  secondary=previous
 elseif kind.axeGrip then
  previous=f.tool(810,'Base.Axe',f.inventory)
  previous.class='HandWeapon'
  previous.getSwingAnim=function()return 'Heavy'end
  previous.isTwoHandWeapon=function()return true end
  secondary=kind.axeGrip=='both' and previous or f.tool(814,'Base.Pen',f.inventory)
 else previous=f.tool(810,'Base.Pen',f.inventory) end
 f.player.secondary=secondary
 -- Native trim prefers a razor and haircut prefers scissors. Neither may
 -- switch to an earlier inventory candidate once the menu has chosen.
 local spare,other
 if kind.alternative then
  other=f.tool(815,kind.alternative,f.inventory)
  spare=f.tool(816,kind.tool,f.inventory)
  spare.isBroken=function()return true end
 end
 local razor=f.tool(811,kind.tool)
 f.player.primary=previous
 if kind.body=='ISCutHair'then e.ISCharacterScreen.onCutHair(f.player,kind.style,300)
 else e.ISCharacterScreen.onTrimBeard(f.player,kind.style)end
 local approach,pickup,equip,body,cleanup
 if editorEnabled == false then
  assert(#q.queue==4,kind.tool..' '..kind.body..': editor-off pickup/equip/groom/restore expected; got '..#q.queue)
  pickup,equip,body,cleanup=unpack(q.queue)
 else
  assert(#q.queue==5,kind.tool..' '..kind.body..': expected approach/pickup/equip/groom/owned restoration; got '..#q.queue)
  approach,pickup,equip,body,cleanup=unpack(q.queue)
  assert(t.ActionQueueApproach.isContainer(approach,f.source,f.player))
 end
 assert(pickup.Type=='ISInventoryTransferAction'and equip.Type=='ISEquipWeaponAction'and body.Type==kind.body and body.item==razor and body.maxTime==300)
 assert(pickup.item==razor and equip.item==razor,'preparation and grooming chose different tools')
 if spare then spare.isBroken=function()return false end end
 assert(pickup.toolkitQueueOperation==equip.toolkitQueueOperation and equip.toolkitQueueOperation==body.toolkitQueueOperation
  and body.toolkitQueueOperation==cleanup.toolkitQueueOperation,'native operation lost its single ownership token')
 local state=assert(t.ActionQueueSettlement.operationState(pickup))
 assert(#state.borrowings==1 and state.borrowings[1].state=='prepare','menu production earned a physical loan')
 if approach then f.start(approach);f.dispatch(approach,'perform') end
 f.start(pickup);f.deliver(pickup);f.dispatch(pickup,'perform')
 f.start(equip)
 if kind.client then assert(equip:complete());f.acknowledge(equip,'completed') end
 f.dispatch(equip,'perform')
 assert(f.player.primary==razor and razor.container==f.inventory,'native preparation did not put the exact borrowed tool in the primary hand')
 state=assert(t.ActionQueueSettlement.operationState(body))
 assert(state.borrowings[1].state=='active','only actual native pickup may earn the carried tool loan')
 f.start(body)
 return f,previous,razor,body,cleanup,secondary,spare,other
end
-- A second native menu command uses the scissors already in the player's hand.
-- Keep its token independent, and return the paid loan only after its last use.
for _, variant in ipairs({{editor=true, room=false, cancel=true}, {editor=true, room=true, cancel=true},
    {editor=false, room=false}, {editor=false, room=true}, {editor=true, room=false}, {editor=true, room=true},
    {editor=true, room=true, chain=true}, {editor=true, room=true, chain=true, cancel=true}}) do
    local editor = variant.editor
    local run, previous, scissors, first, cleanup = prepared(editor, {tool='Base.Scissors', body='ISTrimBeard', style='Moustache'})
    local q, api = run.queue, run.env.PZSurvivorToolkit
    run.env.ISCharacterScreen.onCutHair(run.player, 'Bald', 300)
    local second = q.queue[#q.queue]
    assert(second.Type == 'ISCutHair' and second.item == scissors and second.toolkitQueueOperation ~= first.toolkitQueueOperation)
    local third
    if variant.chain then
        run.env.ISCharacterScreen.onCutHair(run.player, 'Fabian', 300)
        third = q.queue[#q.queue]
        assert(third ~= second and third.item == scissors and third.toolkitQueueOperation ~= second.toolkitQueueOperation)
    end
    run.env.ISInventoryPaneContextMenu.readItem(run.book(812,run.inventory), 0)
    local tail = q.queue[#q.queue]
    if variant.cancel then
        local ok, reason = api.ActionQueue.cancelOperation(q, first)
        assert(ok, 'shared scissors cancellation: '..tostring(reason))
        run.stop(first, true)
    else
        run.dispatch(first,'perform')
    end
    assert(q.current == second and q.queue[2] == (variant.cancel and (third or tail) or cleanup)
        and run.player.primary == scissors, 'shared consumer lost its exact tool or independent tail')
    run.start(second)
    run.source.room=variant.room
    run.dispatch(second,'perform')
    assert(run.player:getHumanVisual().hair=='Bald' and (run.player:getHumanVisual().beard=='Moustache')==(variant.cancel~=true))
    if third then
        assert(q.current==third and q.queue[2]==(variant.cancel and tail or cleanup)
            and run.player.primary==scissors, 'cleanup displaced the last consumer')
        run.start(third);run.dispatch(third,'perform')
        assert(run.player:getHumanVisual().hair=='Fabian', 'last consumer did not run')
    end
    if variant.cancel then
        assert(q.current==tail and q:indexOf(cleanup)==-1 and not cleanup.action
            and scissors.container==run.inventory and run.player.primary==scissors,
            'canceled first consumer restored old hands or returned its retired loan')
        assert(#api.ActionQueueExecution.blockedReturns(run.player)==0,'independent haircut inherited a canceled loan debt')
        run.dispatch(tail,'perform')
        assert(#run.effects==1 and #q.queue==0,'independent haircut replayed canceled cleanup')
    else
        assert(q.current==cleanup)
        run.start(cleanup);run.dispatch(cleanup,'perform')
        local hand=q.current
        assert(hand.Type=='ISEquipWeaponAction' and hand.item==previous)
        run.start(hand);run.dispatch(hand,'perform')
        local continuation=q.current
        run.start(continuation);run.dispatch(continuation,'perform')
        local transfer=q.current
        assert(transfer.Type=='ISInventoryTransferAction' and transfer.item==scissors)
        if variant.room then
            assert(transfer:isValid())
            run.start(transfer);run.dispatch(transfer,'perform')
        else
            assert(not transfer:isValid())
            run.remove(transfer);q:tick()
        end
        assert(q.current==tail and scissors.container==(variant.room and run.source or run.inventory) and run.player.primary==previous)
        local debts=api.ActionQueueExecution.blockedReturns(run.player)
        assert(variant.room and #debts==0 or not variant.room and #debts==1 and debts[1].itemId==scissors:getID() and debts[1].state=='blocked')
        run.dispatch(tail,'perform')
        assert(#run.effects==(variant.room and 2 or 1) and #q.queue==0, 'shared loan produced duplicate transfers')
    end
end
-- Inventory lookup can reenter the queue. An intervening reader must not be
-- overwritten by a stale swap or skipped when checking a group cancellation.
for _,mode in ipairs({'advance','cancel'}) do
    local run, _, scissors, first, cleanup = prepared(true, {tool='Base.Scissors', body='ISTrimBeard', style='Moustache'})
    local env, q = run.env, run.queue
    env.ISCharacterScreen.onCutHair(run.player,'Bald',300)
    local second = q.queue[3]
    env.ISInventoryPaneContextMenu.readItem(run.book(812,run.inventory),0)
    local reader = q.queue[4]
    local shared = env.require('PZSurvivorToolkit/ActionQueueSharedTool')
    assert(reader and shared.survivesCancel(q,first,cleanup,second))
    local lookup = run.inventory.getItemById
    run.inventory.getItemById = function(self,id)
        if id == scissors:getID() then
            self.getItemById = lookup
            q.queue[3], q.queue[4] = reader, second
        end
        return lookup(self,id)
    end
    if mode=='cancel' then
        assert(not shared.survivesCancel(q,first,cleanup,second), 'cancellation skipped the new intervening action')
    else
        shared.beforeAdvance(q,first)
    end
    assert(run.inventory.getItemById==lookup, 'fixture did not reenter during lookup')
    assert(q.queue[1]==first and q.queue[2]==cleanup and q.queue[3]==reader and q.queue[4]==second,
        'stale tool handoff lost or duplicated a pending action')
end
-- The inventory lookup can return the requested scissors even though the
-- primary hand, item location or next action changed during that lookup.
for _,change in ipairs({'hand','container','callback'}) do
    local run, previous, scissors, first, cleanup = prepared(true, {tool='Base.Scissors', body='ISTrimBeard', style='Moustache'})
    local env, q = run.env, run.queue
    env.ISCharacterScreen.onCutHair(run.player,'Bald',300)
    local second = q.queue[3]
    local shared = env.require('PZSurvivorToolkit/ActionQueueSharedTool')
    assert(shared.survivesCancel(q,first,cleanup,second))
    local lookup = run.inventory.getItemById
    run.inventory.getItemById = function(self,id)
        local found = lookup(self,id)
        if found == scissors then
            self.getItemById = lookup
            if change == 'hand' then run.player.primary = previous
            elseif change == 'container' then scissors.container = run.source
            else second.perform = function() error('foreign action executed') end end
        end
        return found
    end
    shared.beforeAdvance(q,first)
    assert(run.inventory.getItemById == lookup and q.queue[2] == cleanup and q.queue[3] == second,
        change..': stale scissors lookup delayed the return')
    assert(not shared.survivesCancel(q,first,cleanup,second), change..': stale consumer retained a cancelled loan')
end
-- Host may replace a borrowed item during replication. The new primary
-- and the pending action must still both point to the inventory object.
for _,client in ipairs({false,true}) do
    local run, _, scissors, first, cleanup = prepared(true, {
        tool='Base.Scissors', body='ISTrimBeard', style='Moustache', client=client})
    local env, q = run.env, run.queue
    env.ISCharacterScreen.onCutHair(run.player,'Bald',300)
    local second = q.queue[3]
    local shared = env.require('PZSurvivorToolkit/ActionQueueSharedTool')
    assert(shared.survivesCancel(q,first,cleanup,second))
    scissors.container = nil
    local replica = run.tool(scissors:getID(),'Base.Scissors',run.inventory)
    run.player.primary = replica
    assert(not shared.survivesCancel(q,first,cleanup,second), 'stale action kept the tool')
    second.item = replica
    assert(shared.survivesCancel(q,first,cleanup,second) == client, 'unexpected replica ownership')
end
-- Similar items and lookalike actions cannot claim this private loan. Recheck
-- a real enrolment if the native action changes before the first one completes.
for _, change in ipairs({'other-scissors', 'foreign-body', 'changed-style', 'intervening-action'}) do
    local run, _, scissors, first, cleanup = prepared(true, {tool='Base.Scissors', body='ISTrimBeard', style='Moustache'})
    local env, q = run.env, run.queue
    if change == 'intervening-action' then
        local book=run.book(812,run.inventory)
        book.isBroken=function()return false end
        book.hasTag=function()return false end
        env.ISInventoryPaneContextMenu.readItem(book,0)
    end
    if change == 'foreign-body' then
        env.ISTimedActionQueue.add(env.ISCutHair:new(run.player,'Bald',scissors,300))
    else
        env.ISCharacterScreen.onCutHair(run.player,'Bald',300)
    end
    local second = q.queue[#q.queue]
    if change == 'other-scissors' then second.item = run.tool(990,'Base.Scissors',run.inventory) end
    if change == 'changed-style' then second.hairStyle = 'GreasedBack' end
    local shared = env.require('PZSurvivorToolkit/ActionQueueSharedTool')
    assert(not shared.survivesCancel(q,first,cleanup,second), change..': unrelated action claimed a paid loan')
    run.dispatch(first,'perform')
    assert(q.current==cleanup,change..': moved cleanup past unrelated or changed work')
end
for _,kind in ipairs({
 {tool='Base.Razor',body='ISTrimBeard',style='Moustache',axeGrip='both'},
 {tool='Base.Razor',body='ISTrimBeard',style='Moustache',required=true},
 {tool='Base.Scissors',body='ISCutHair',style='Fabian',axeGrip='primary'},
 {tool='Base.Razor',body='ISTrimBeard',style='Moustache',alternative='Base.Scissors'},
 {tool='Base.Scissors',body='ISTrimBeard',style='Moustache'},
 {tool='Base.Scissors',body='ISCutHair',style='Bald',empty=true},
 {tool='Base.Razor',body='ISTrimBeard',style='Moustache',empty=true},
 {tool='Base.Scissors',body='ISCutHair',style='Fabian',alternative='Base.Razor'},
})do
for _, editorEnabled in ipairs({true, false}) do
 local f,previous,razor,body,cleanup,secondary,spare,other=prepared(editorEnabled,kind)
 local q,t=f.queue,f.env.PZSurvivorToolkit
 f.dispatch(body,'perform')
 local visual=f.player:getHumanVisual()
 assert((kind.body=='ISTrimBeard'and visual.beard==kind.style or kind.body=='ISCutHair'and visual.hair==kind.style)
  and q.current==cleanup,'native grooming effect or owned cleanup order changed')
 if kind.body=='ISCutHair'then
  assert(f.player.hairGrowthResets==1 and visual.nonAttached==nil,'native haircut growth/model cleanup changed')
  if kind.style=='Bald'then assert(visual.hairColor==visual.naturalHairColor,'native Bald natural hair color was not restored')end
 end
 f.start(cleanup);f.dispatch(cleanup,'perform')
 local restored=q.current
 assert(#q.queue==2 and restored.Type==(kind.empty and 'ISUnequipAction' or 'ISEquipWeaponAction')
  and restored.item==(previous or razor),'owned cleanup must issue one matching hand action')
 f.start(restored);f.dispatch(restored,'perform')
 assert(f.player.primary==previous and f.player.secondary==secondary and razor.container==f.inventory,'hand state or borrowed item location differs before return')
 local returnCommand=q.current
 f.start(returnCommand);f.dispatch(returnCommand,'perform')
 local returned=q.current
 assert(#q.queue==1 and returned.Type=='ISInventoryTransferAction'and returned.item==razor
  and returned.srcContainer==f.inventory and returned.destContainer==f.source,'earned native restore must precede the exact borrowed return')
 f.start(returned);f.dispatch(returned,'perform')
 if spare then assert(spare.container==f.inventory and other.container==f.inventory,'cleanup moved an unselected tool') end
 local state=assert(t.ActionQueueSettlement.operationState(body))
 assert(#q.queue==0 and razor.container==f.source and f.player.primary==previous and #f.effects==2
  and #state.borrowings==1 and state.borrowings[1].state=='completed'
  and f.effects[1].item==razor and f.effects[1].destination==f.inventory
  and f.effects[2].item==razor and f.effects[2].destination==f.source,'native return failed to settle exactly one earned tool loan')
end
end

-- Native equip drops a heavy held item into the world. Neither its old grip
-- nor a one-slot replica of a mandatory grip can authorize an inventory restore.
do
 local f=create(false,{p4=false,carried=true,razor=true})
 local item=f.tool(810,'Base.StoneAnvil',f.inventory)
 item.isRequiresEquippedBothHands=function()return true end
 item.isForceDropHeavyItem=function()return true end
 f.player.primary,f.player.secondary=item,item
 local hands=f.env.PZSurvivorToolkit.ActionQueueEquip.restorationHands
 assert(hands(f.player)==nil)
 f.player.primary,f.player.secondary=nil,nil
 assert(hands(f.player,item,true)==nil)
 item.isForceDropHeavyItem=function()return false end
 f.player.primary=item
 assert(hands(f.player)==nil)
end

-- The native Bald callback also permits a tool-less body. It must run without
-- earning a hand intent, a physical loan, or an owned restoration command.
for _,editorEnabled in ipairs({true,false})do
 local f=create(false,{p4=false,carried=true,razor=true,queue=editorEnabled})
 local previous=f.tool(810,'Base.Pen',f.inventory)
 f.player.primary=previous
 f.env.ISCharacterScreen.onCutHair(f.player,'Bald',300)
 local body=f.queue.current
 assert(#f.queue.queue==1 and body.Type=='ISCutHair'and body.item==nil and body.maxTime==300,
  'tool-less native haircut acquired preparation or restoration work')
 f.start(body);f.dispatch(body,'perform')
 local state=f.env.PZSurvivorToolkit.ActionQueueSettlement.operationState(body)
 assert(#f.queue.queue==0 and #f.effects==0 and f.player.primary==previous
  and f.player:getHumanVisual().hair=='Bald'and(not state or #state.borrowings==0),
  'tool-less native haircut earned a loan or modified the prior hand')
end

local g,old,borrowed,trim,parent=prepared()
local selected=g.tool(812,'Base.Pencil',g.inventory)
local intent=g.env.PZSurvivorToolkit.ActionQueueTidyIntent
local revision=intent.primaryRequestRevision(g.player)
g.env.ISInventoryPaneContextMenu.OnPrimaryWeapon({selected},0)
assert(intent.primaryRequestRevision(g.player)~=revision,'actual explicit primary producer did not retain the later user choice')
local chosen=g.queue.queue[#g.queue.queue]
assert(chosen.Type=='ISEquipWeaponAction'and chosen.item==selected,'explicit native primary callback did not queue its chosen item')
g.dispatch(trim,'perform');g.start(parent);g.dispatch(parent,'perform')
assert(g.queue.current==chosen and #g.queue.queue==1,'automatic restoration overrode the later explicit primary choice')
g.start(chosen);g.dispatch(chosen,'perform')
local remaining=assert(g.env.PZSurvivorToolkit.ActionQueueSettlement.operationState(trim))
assert(g.player.primary==selected and borrowed.container==g.inventory and #g.effects==1 and #g.queue.queue==0
 and remaining.borrowings[1].state=='active','later explicit choice replayed restoration or silently paid the unreturned loan')

-- A later secondary choice leaves a one-handed primary return independent.
do
 local f,previous,tool,body,cleanup=prepared(true)
 local pen=f.tool(813,'Base.Pencil',f.inventory)
 f.env.ISInventoryPaneContextMenu.OnSecondWeapon({pen},0)
 local choice=f.queue.queue[#f.queue.queue]
 assert(choice.item==pen and not choice.primary)
 f.dispatch(body,'perform')
 for _,kind in ipairs({'ISQueueActionsAction','ISEquipWeaponAction','ISQueueActionsAction','ISInventoryTransferAction'})do
  local row=f.queue.current
  assert(row.Type==kind and row~=choice,'secondary choice displaced the primary return')
  f.start(row);f.dispatch(row,'perform')
 end
 assert(f.queue.current==choice and f.player.primary==previous and tool.container==f.source)
 f.start(choice);f.dispatch(choice,'perform')
 assert(f.player.secondary==pen and f.player.primary==previous and not f.queue.current)
end

-- A secondary-only request is still pending when the older cleanup runs.
-- Restoring a shared grip would overwrite that later choice.
local h,axe,razor,body,cleanup=prepared(true,{tool='Base.Razor',body='ISTrimBeard',style='Moustache',axeGrip='both'})
local pen=h.tool(813,'Base.Pen',h.inventory)
local requests=h.env.PZSurvivorToolkit.ActionQueueTidyIntent
local primaryRevision=requests.primaryRequestRevision(h.player)
local bothRevision=requests.handRequestRevision(h.player,true)
h.env.ISInventoryPaneContextMenu.OnSecondWeapon({pen},0)
local choice=h.queue.queue[#h.queue.queue]
assert(choice.item==pen and not choice.primary and requests.primaryRequestRevision(h.player)==primaryRevision
 and requests.handRequestRevision(h.player,true)~=bothRevision)
h.dispatch(body,'perform');h.start(cleanup);h.dispatch(cleanup,'perform')
assert(h.queue.current==choice and #h.queue.queue==1)
h.start(choice);h.dispatch(choice,'perform')
assert(h.player.secondary==pen and h.player.primary==razor and razor.container==h.inventory and axe.container==h.inventory)

-- Cancel after the real pickup/equip, while the native trim is active.
-- The completed preparation remains native state; unfinished work earns no
-- automatic hand/location restoration. Independent reading still runs.
for _,individual in ipairs({false,true})do
 local canceled,oldPrimary,borrowedRazor,active,cleanup=prepared()
 local toolkit=canceled.env.PZSurvivorToolkit
 canceled.env.ISInventoryPaneContextMenu.readItem(canceled.book(812,canceled.inventory),0)
 local reader=canceled.queue.queue[#canceled.queue.queue]
 local callback=individual and toolkit.ActionQueue.cancel or toolkit.ActionQueue.cancelOperation
 local ok,why=callback(canceled.queue,active)
 assert(ok,'active native trim cancellation refused: '..tostring(why))
 canceled.stop(active,true)
 while canceled.queue.current~=reader do
  local row=assert(canceled.queue.current,'unfinished grooming discarded independent reading')
  assert(row.Type=='ISQueueActionsAction','unfinished grooming replayed a grip or inventory return')
  canceled.start(row);canceled.dispatch(row,'perform')
 end
 canceled.dispatch(reader,'perform')
 assert(#canceled.queue.queue==0 and #canceled.effects==1 and borrowedRazor.container==canceled.inventory
  and canceled.player.primary==borrowedRazor and canceled.player:getHumanVisual().beard~='Moustache'
  and oldPrimary.container==canceled.inventory and #toolkit.ActionQueueSettlement.blockedReturns(canceled.player)==0)
end

-- The container can change after the razor was borrowed. Only the location
-- obligation is waived by Keep; native hand restoration has already finished.
for _, obstacle in ipairs({'unavailable', 'full', 'full-empty-hand'}) do
    local empty = obstacle == 'full-empty-hand'
    local kind = empty and {tool='Base.Razor', body='ISTrimBeard', style='Moustache', empty=true} or nil
    local run, hammer, tool, grooming, restore, secondary = prepared(not empty, kind)
    local queue, execution = run.queue, run.env.PZSurvivorToolkit.ActionQueueExecution
    if obstacle == 'unavailable' then run.bag.container = nil else run.source.room = false end
    run.env.ISInventoryPaneContextMenu.readItem(run.book(812, run.inventory), 0)
    local tail = queue.queue[#queue.queue]
    assert(tail.Type == 'ISReadABook')
    run.dispatch(grooming, 'perform')
    run.start(restore); run.dispatch(restore, 'perform')
    local hand = queue.current
    assert(hand.Type == (empty and 'ISUnequipAction' or 'ISEquipWeaponAction') and hand.item == (hammer or tool))
    run.start(hand); run.dispatch(hand, 'perform')
    local continuation = queue.current
    run.start(continuation); run.dispatch(continuation, 'perform')
    if obstacle ~= 'unavailable' then
        local transfer = queue.current
        assert(transfer.Type == 'ISInventoryTransferAction' and transfer.item == tool and not transfer:isValid())
        run.remove(transfer)
        queue:tick()
    end
    assert(queue.current == tail and tool.container == run.inventory and run.player.primary == hammer and run.player.secondary == secondary,
        obstacle .. ': blocked return interrupted independent work')
    local debts = execution.blockedReturns(run.player)
    assert(#debts == 1 and debts[1].itemId == tool:getID() and debts[1].state == 'blocked',
        obstacle .. ': missing unpaid return')
    assert(execution.keepReturn(run.player, debts[1].id) and #execution.blockedReturns(run.player) == 0,
        obstacle .. ': cannot keep borrowed razor')
    run.dispatch(tail, 'perform')
    assert(#queue.queue == 0 and #run.effects == 1 and tool.container == run.inventory)
end

-- Changing the personal preference after an earned borrow stops only future
-- Toolkit cleanup. It must preserve the paid native grooming and independent read.
for _,editor in ipairs({true,false})do
    local f,previous,tool,body,cleanup,secondary=prepared(editor)
    local book=f.book(890,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    local tail=f.queue.queue[#f.queue.queue]
    f.player:getModData().P4TidyUpMeister.doNotReequip=true
    f.dispatch(body,'perform')
    f.start(cleanup);f.dispatch(cleanup,'perform')
    assert(f.queue.current==tail and tool.container==f.inventory and f.player.primary==tool and f.player.secondary==secondary,
        'late personal opt-out created new grooming restoration or discarded native work')
    f.dispatch(tail,'perform')
    assert(f.player.readItem==book and #f.effects==1 and f.player:getHumanVisual().beard=='Moustache',
        'late personal opt-out replayed the borrow or lost a paid native effect')
end
-- Once the exact return transfer has started, opt-out cannot cancel or replay
-- it. A later own grooming cleanup, already queued, still observes the opt-out.
do
    local f,previous,tool,body,cleanup=prepared(true)
    local e,q=f.env,f.queue
    local scissors=f.tool(891,'Base.Scissors')
    e.ISCharacterScreen.onCutHair(f.player,'Bald',300)
    local laterBody,laterCleanup=q.queue[#q.queue-1],q.queue[#q.queue]
    assert(laterBody.Type=='ISCutHair'and laterBody.item==scissors and laterCleanup.Type=='ISQueueActionsAction')
    f.dispatch(body,'perform')
    f.start(cleanup);f.dispatch(cleanup,'perform')
    local hand=q.current;f.start(hand);f.dispatch(hand,'perform')
    local nextStep=q.current;f.start(nextStep);f.dispatch(nextStep,'perform')
    local returned=q.current
    assert(returned.Type=='ISInventoryTransferAction'and returned.item==tool)
    f.start(returned)
    f.player:getModData().P4TidyUpMeister.doNotReequip=true
    f.dispatch(returned,'perform')
    assert(tool.container==f.source and #f.effects==2,'personal opt-out interrupted an admitted native return')
    while q.current and q.current~=laterBody do
        local action=q.current;f.start(action);f.dispatch(action,'perform')
    end
    f.start(laterBody);f.dispatch(laterBody,'perform')
    f.start(laterCleanup);f.dispatch(laterCleanup,'perform')
    assert(not q.current and scissors.container==f.inventory and f.player.primary==scissors and tool.container==f.source,
        'a new queued cleanup ignored opt-out after a preceding return settled')
    assert(#f.effects==3 and f.player:getHumanVisual().hair=='Bald','active-return opt-out replayed payment or lost later native grooming')
end
local function beltTools(editor,occupied)
 local f=create(false,{p4=false,razor=true,queue=editor,belt=true})
 local t=f.env.PZSurvivorToolkit
 local scissors=f.tool(851,'Base.Scissors',f.inventory)
 scissors.getCondition=function()return 3 end
 local secondary=f.tool(852,'Base.Pen',f.inventory)
 local previous=occupied and f.tool(855,'Base.Hammer',f.inventory) or nil
 f.player.primary,f.player.secondary=previous,secondary
 local slot=f.hotbar.availableSlot[2].def
 f.hotbar:attachItem(scissors,slot.attachments.Screwdriver,2,slot,false)
 assert(t.ActionQueueRazorRestoration.enabled(f.player),'default P4-free startup did not enable native belt tools')
 return f,scissors,secondary,slot,previous
end

-- A native Equip that reaches complete with the same grip returns false.
-- It must not erase the selected haircut/trim or the independent next choice.
for _,editor in ipairs({true,false})do
 for _,cut in ipairs({true,false})do
  local f,scissors,secondary,slot=beltTools(editor,true)
  local q,screen=f.queue,f.env.ISCharacterScreen
  local _,manual=f.queueManualEquip(scissors)
  f.start(manual)
  if cut then screen.onCutHair(f.player,'Bald',300)else screen.onTrimBeard(f.player,'Moustache')end
  local nextTool=f.tool(856,'Base.Screwdriver',f.inventory)
  local _,tail=f.queueManualEquip(nextTool)
  f.dispatch(manual,'perform')
  for _=1,10 do
   if q.current==tail then break end
   local row=assert(q.current,'pending scissors lost the next manual choice')
   assert(row.Type~='ISEquipWeaponAction'and row.Type~='ISUnequipAction','repeated or restored the manual belt grip')
   f.start(row);f.dispatch(row,'perform')
  end
  assert(q.current==tail,'pending scissors failed to reach the next choice')
  local visual=f.player:getHumanVisual()
  assert((cut and visual.hair=='Bald'and f.player.hairGrowthResets==1 or not cut and visual.beard=='Moustache')
   and f.player.primary==scissors and f.player.secondary==secondary and f.hotbar.attachedItems[2]==scissors
   and not f.player:getAttachedItem(slot.attachments.Screwdriver)and #f.effects==0,'paid grooming changed the manual grip')
  f.start(tail);f.dispatch(tail,'perform')
  assert(not q.current and f.player.primary==nextTool and f.player.secondary==secondary)
 end
end
-- If the manual row was removed, or lost its effect, the original Equip
-- must still work. Only this real automatic grip earns hand restoration.
for _,withdraw in ipairs({true,false})do
 for _,editor in ipairs({true,false})do
  local f,scissors,secondary,_,previous=beltTools(editor,true)
  local q,menu=f.queue,f.env.ISInventoryPaneContextMenu
  if withdraw then menu.readItem(f.book(857,f.inventory),0)end
  local _,manual=f.queueManualEquip(scissors)
  f.env.ISCharacterScreen.onTrimBeard(f.player,'Moustache')
  if withdraw then
   q:removeFromQueue(manual)
  else
   local changed=false
   f.afterEquip(scissors,function()
    if changed then return end
    changed=true
    f.player:setPrimaryHandItem(previous)
   end)
  end
  local equipped,restored=false,false
  for _=1,12 do
   local row=q.current
   if not row then break end
   if row.Type=='ISEquipWeaponAction'and row~=manual then
    if row.item==scissors then
     assert(not equipped and row.fromHotbar and row.primary and not row.twoHands)
     equipped=true
    else
     assert(equipped and not restored and row.item==previous)
     restored=true
    end
   end
   f.start(row);f.dispatch(row,'perform')
  end
  assert(not q.current and equipped and restored and f.player.primary==previous and f.player.secondary==secondary
   and f.player:getHumanVisual().beard=='Moustache'and f.hotbar.attachedItems[2]==scissors
   and #f.effects==0,'missing native belt preparation or its earned cleanup')
 end
end
string.contains=originalContains

local function finishBeltTrim(editor,occupied)
 local f,scissors,secondary,slot,previous=beltTools(editor,occupied)
 local e,q,t=f.env,f.queue,f.env.PZSurvivorToolkit
 e.ISCharacterScreen.onTrimBeard(f.player,'Moustache')
 assert(#q.queue==3,'belt grooming added a pickup/borrowed-return continuation or lost its cleanup')
 local equip,body,cleanup=unpack(q.queue)
 assert(equip.Type=='ISEquipWeaponAction'and equip.fromHotbar and equip.item==scissors
  and body.Type=='ISTrimBeard'and cleanup.Type=='ISQueueActionsAction')
 local state=assert(t.ActionQueueSettlement.operationState(equip))
 assert(#state.borrowings==0,'a root belt tool acquired borrowed-transfer debt')
 f.start(equip);f.dispatch(equip,'perform')
 assert(f.player.primary==scissors and f.player.secondary==secondary
  and f.player:getAttachedItem(slot.attachments.Screwdriver)==nil)
 f.start(body);f.dispatch(body,'perform')
 assert(q.current==cleanup)
 return f,scissors,secondary,slot,body,cleanup,previous
end

-- The shipped P4-free startup path must also restore an originally empty hand
-- with the editor disabled. This native root-inventory pair earns no transfer.
do
 local f,scissors,secondary,slot,body,cleanup=finishBeltTrim(false,false)
 local q,t=f.queue,f.env.PZSurvivorToolkit
 f.start(cleanup);f.dispatch(cleanup,'perform')
 local restore=q.current
 assert(#q.queue==1 and restore.Type=='ISUnequipAction'and restore.fromHotbar and restore.item==scissors,
  'empty hand cleanup must issue exactly the native belt unequip, without a return transfer')
 f.start(restore);f.dispatch(restore,'perform')
 assert(#q.queue==0 and f.player.primary==nil and f.player.secondary==secondary
  and scissors.container==f.inventory and scissors:getAttachedSlot()==2
  and f.hotbar.attachedItems[2]==scissors and f.player:getAttachedItem(slot.attachments.Screwdriver)==scissors,
  'native belt unequip did not restore original assignment and independent secondary hand')
 assert(#f.effects==0 and #t.ActionQueueSettlement.operationState(body).borrowings==0,
  'root belt cleanup performed an inventory transfer')
end

-- A manual primary choice made after the belt return was queued supersedes it.
-- Observe the grip and attachment before the manual equip can hide the return.
for _,occupied in ipairs({false,true})do
 local f,scissors,secondary,slot,body,cleanup,previous=finishBeltTrim(occupied,occupied)
 local e,p,q,t=f.env,f.player,f.queue,f.env.PZSurvivorToolkit
 local selected=f.tool(853,'Base.Pencil',f.inventory)
 local attachment=slot.attachments.Screwdriver
 e.ISInventoryPaneContextMenu.readItem(f.book(854,f.inventory),0)
 local reader=q.queue[#q.queue]
 assert(reader.Type=='ISReadABook')

 local restore,choice
 f.beforeAllocation(previous and 'ISEquipWeaponAction' or 'ISUnequipAction',previous or scissors,function(row)
  assert(previous or row.fromHotbar)
  restore=row
  local intent=t.ActionQueueTidyIntent
  local revision=intent.primaryRequestRevision(p)
  e.ISInventoryPaneContextMenu.OnPrimaryWeapon({selected},0)
  choice=q.queue[#q.queue]
  assert(revision~=nil and intent.primaryRequestRevision(p)~=revision
   and choice.Type=='ISEquipWeaponAction'and choice.primary and choice.item==selected)
 end)
 f.start(cleanup);f.dispatch(cleanup,'perform')
 assert(restore and choice,'manual choice missed the pending belt return')
 assert(q.current==reader,'late belt return lost independent reading')
 assert(p.primary==scissors and p:getAttachedItem(attachment)==nil,
  'obsolete belt return removed the scissors and reattached them before the manual equip')
 assert(not restore.action,'obsolete belt return received a native action')
 f.start(reader);f.dispatch(reader,'perform')
 assert(q.current==choice,'independent reading lost the manual equip')
 f.start(choice);f.dispatch(choice,'perform')
 assert(not q.current and p.primary==selected and p.secondary==secondary)
 assert(#f.effects==0 and #t.ActionQueueSettlement.operationState(body).borrowings==0
  and #t.ActionQueueSettlement.blockedReturns(p)==0,'root belt cleanup moved an item or created return debt')
end

-- The hand and slot are still correct, but the action no longer belongs
-- to the hotbar that selected these scissors.
do
 local f,scissors,secondary,slot,body,cleanup=finishBeltTrim(true,false)
 local q,p=f.queue,f.player
 local book=f.book(856,f.inventory)
 f.env.ISInventoryPaneContextMenu.readItem(book,0)
 local reader=q.queue[#q.queue]
 local changed
 f.beforeAllocation('ISUnequipAction',scissors,function(row)
  assert(row.fromHotbar and row.hotbar==f.hotbar)
  changed=row
  row.hotbar={}
 end)
 f.start(cleanup);f.dispatch(cleanup,'perform')
 assert(changed and not changed.action and q.current==reader,'belt cleanup accepted a different hotbar')
 assert(p.primary==scissors and p.secondary==secondary and not p:getAttachedItem(slot.attachments.Screwdriver))
 f.start(reader);f.dispatch(reader,'perform')
 assert(not q.current and p.readItem==book and p.readCount==1 and #f.effects==0
  and #f.env.PZSurvivorToolkit.ActionQueueSettlement.blockedReturns(p)==0,
  'a rejected belt cleanup moved an item, created return debt or disrupted reading')
end

-- Root belt tools keep their native detached grip after an unfinished step.
for _,individual in ipairs({false,true})do
 local f=create(false,{p4=false,razor=true,queue=true,belt=true})
 local e,q,t=f.env,f.queue,f.env.PZSurvivorToolkit
 local scissors=f.tool(861,'Base.Scissors',f.inventory)
 local secondary=f.tool(862,'Base.Pen',f.inventory);f.player.secondary=secondary
 local slot=f.hotbar.availableSlot[2].def
 f.hotbar:attachItem(scissors,slot.attachments.Screwdriver,2,slot,false)
 e.ISCharacterScreen.onTrimBeard(f.player,'Moustache')
 local equip,body,cleanup=unpack(q.queue)
 assert(equip.Type=='ISEquipWeaponAction'and equip.fromHotbar and body.Type=='ISTrimBeard')
 f.start(equip);f.dispatch(equip,'perform');f.start(body)
 e.ISInventoryPaneContextMenu.readItem(f.book(863,f.inventory),0)
 local reader=q.queue[#q.queue]
 local callback=individual and t.ActionQueue.cancel or t.ActionQueue.cancelOperation
 local ok,reason=callback(q,body);assert(ok,'unfinished belt cancel refused: '..tostring(reason))
 f.stop(body,true)
 while q.current~=reader do
  local row=assert(q.current,'unfinished belt cancel lost independent reader')
  assert(row.Type=='ISQueueActionsAction','unfinished belt cancel restored/reattached its tool')
  f.start(row);f.dispatch(row,'perform')
 end
 f.dispatch(reader,'perform')
 assert(not q.current and f.player.primary==scissors and f.player.secondary==secondary
  and scissors.container==f.inventory and scissors:getAttachedSlot()==2
  and f.hotbar.attachedItems[2]==scissors and f.player:getAttachedItem(slot.attachments.Screwdriver)==nil
  and f.player:getHumanVisual().beard~='Moustache'and #f.effects==0
  and #t.ActionQueueSettlement.blockedReturns(f.player)==0,'unfinished belt cleanup changed native state or created debt')
end
print('PASS native completed grooming returns, unfinished row/group and belt cancellation, shared consumers and later intent')
