-- Native fishing owns consumption, rod metadata and FishingManager callbacks.
-- Settlement owns earned transfers and native cleanup; this adapter only binds
-- those effects to one exact menu selection and its terminal body.
local Toolkit=PZSurvivorToolkit
local Proof=require 'PZSurvivorToolkit/SourceProof'
local FishingReturn={}
Toolkit.ActionQueueFishingRestoration=FishingReturn
local active,installed
local bodyMarker,commandMarker={},{}
local bindings={}
local waiting,using,canceled={},{},{}
local expected
local specs={addLure={body='AIAttachLureAction',hash=1836422616},
    removeLure={body='AIRemoveLureAction',hash=1193896827},
    changeHook={body='ISChangeFishingRodEquip',hash=122780507},
    changeLine={body='ISChangeFishingRodEquip',hash=122780507}}
local function enabled(actor)
    return Toolkit.Settings and Toolkit.Settings.automaticRestoration(actor)==true
end
local function ref(item)return item and {item=item,id=item:getID(),kind=item:getFullType()}or false end
local function same(item,saved)
    return item and saved and item:getID()==saved.id and item:getFullType()==saved.kind or not item and not saved
end
local function root(e,saved)
    if not saved then return end
    local item=e.inventory:getItemById(saved.id)
    if same(item,saved)and item:getContainer()==e.inventory and (isClient()or item==saved.item)then return item end
end
local function live(e)
    local p=e.actor
    return PZSurvivorToolkit==Toolkit and Toolkit.ActionQueueFishingRestoration==FishingReturn
        and enabled(p)and e.binding.current()and getSpecificPlayer(p:getPlayerNum())==p
        and p:getOnlineID()==e.online and not p:isDead()and not p:isAsleep()and p:getInventory()==e.inventory
        and ISTimedActionQueue.queues[p]==e.queue
end
local function native(e,a)
    if a.character~=e.actor or a.onStartFunc or a.onCompleteFunc or a.onCancelFunc then return false end
    if a.Type==e.binding.body then
        if getmetatable(a)~=e.binding.class or not same(a.rod,e.rod)
            or e.item and not same(a.lure or a.item,e.item)then return false end
        for _,key in ipairs(e.binding.methods)do if a[key]~=e.binding.class[key]then return false end end
        return e.binding.current()
    end
    return Toolkit.ActionQueuePolicy.matchesNative(a)
end
local function hand(actor,primary)
    if primary then return actor:getPrimaryHandItem()end
    return actor:getSecondaryHandItem()
end
local function revisions(e,primary)
    local intent=Toolkit.ActionQueueTidyIntent
    if primary then return intent.handRequestRevision(e.actor,false)end
    return intent.secondaryRequestRevision(e.actor)
end
-- Hand-only restoration is observation, not the generic editor's projected
-- equip permission. A passive book/map/food can occupy a native hand even
-- though the projection helper intentionally admits fewer Java item classes.
local function passiveHands(e)
    local actor,inventory=e.actor,e.inventory
    local function row(item)
        if not item then return false end
        if not instanceof(item,'InventoryItem')or item:getContainer()~=inventory
            or inventory:getItemById(item:getID())~=item or item:getAttachedSlot()~=-1
            or item:isForceDropHeavyItem()or item:canBeActivated()or item:getWorldItem()
            or item:getIsCraftingConsumed()or item:hasTag(ItemTag.REPLACE_PRIMARY)
            or item:hasTag(ItemTag.WEARABLE)or actor:isEquippedClothing(item)
            or item:isRequiresEquippedBothHands()then return end
        local weapon=instanceof(item,'HandWeapon')
        if weapon and item:getSwingAnim()=='Handgun'then return end
        return {item=item,requiresBoth=false,handWeapon=weapon,handgun=false}
    end
    local primary,secondary=actor:getPrimaryHandItem(),actor:getSecondaryHandItem()
    local left,right=row(primary),row(secondary)
    if left==nil or right==nil or primary and primary==secondary
        or actor:getPrimaryHandItem()~=primary or actor:getSecondaryHandItem()~=secondary then return end
    return {primary=left,secondary=right}
end
local function checkpoint(e)
    if e.before then return e.before end
    local hands=Toolkit.ActionQueueEquip.restorationHands(e.actor)or passiveHands(e)
    if not hands then
        -- The preceding proven fishing body can hold a normal rod in both
        -- slots. This native outcome is not a generic two-hand item trait.
        local previous=e.previous
        local primary,secondary
        if previous then primary,secondary=expected(previous)end
        if not previous or not previous.paidLatched or e.actor:getPrimaryHandItem()~=primary
            or e.actor:getSecondaryHandItem()~=secondary then return end
        e.before={primary=ref(primary),secondary=ref(secondary)}
        e.shared=primary~=nil and primary==secondary
        return e.before
    end
    e.before={primary=ref(hands.primary and hands.primary.item),secondary=ref(hands.secondary and hands.secondary.item)}
    e.shared=hands.primary and hands.secondary and hands.primary.item==hands.secondary.item or false
    return e.before
end
local function consumed(e)
    if not e.item then return false end
    if e.inventory:getItemWithIDRecursiv(e.item.id)then return false end
    local original=e.snapshot and e.snapshot.input
    if not original or not same(original,e.item)then return false end
    local container=original:getContainer()
    return container==nil
end
local function nearFloat(value,expected)
    return type(value)=='number'and math.abs(value-expected)<=math.max(math.abs(expected),1)*0.00000006
end
-- DrainableComboItem stores integer uses. Native setUsedDelta narrows to
-- binary32, clamps, divides in binary32, then Math.round(float) chooses uses.
-- The native clamp bridge performs those float conversions without mutating
-- a gameplay item or creating a substitute.
local function lineSnapshot(item)
    if not item or not instanceof(item,'DrainableComboItem')then return end
    local uses,delta,amount=item:getCurrentUses(),item:getUseDelta(),item:getCurrentUsesFloat()
    if type(uses)~='number'or uses<0 or uses>2147483647 or uses%1~=0
        or type(delta)~='number'or delta~=delta or delta<=0 or delta>1
        or type(amount)~='number'or amount~=amount or amount<0 or amount>=math.huge then return end
    local target=PZMath.clampFloat(amount-0.125,0,1)
    local quotient=PZMath.clampFloat(target/delta,0,2147483647)
    local expectedUses=math.min(2147483647,math.floor(quotient+0.5))
    return {input=item,uses=uses,useDelta=delta,expectedUses=expectedUses}
end
local function paid(e)
    if not live(e)or not e.completed or not e.snapshot or not e.body or not native(e,e.body)then return false end
    if isClient()then
        if not e.receipt or Toolkit.ActionQueueAcknowledgements.observe(e.body,e.receipt)~='completed'then return false end
        if (e.method=='addLure'or e.method=='removeLure')and not e.command then return false end
    end
    local rod,item=root(e,e.rod),root(e,e.item)
    if not rod then return false end
    if e.paidLatched then return true end
    local data,s=rod:getModData(),e.snapshot
    if e.method=='addLure'then
        if data.fishing_Lure~=e.item.kind then return false end
        local hunger=s.hunger+s.dose/100
        if s.dose==-1 or hunger>=0 then return consumed(e)end
        return item and nearFloat(item:getHungChange(),hunger)
    elseif e.method=='removeLure'then
        if data.fishing_Lure~=nil then return false end
        -- In Host this command may equip the newly created artificial lure.
        -- Wait for the exact packet and item, never infer a replacement ID.
        if isClient()and e.command.lureId and e.command.lureId~=-1 then
            local output=e.inventory:getItemById(e.command.lureId)
            if not output or output:getContainer()~=e.inventory or output:getFullType()~=s.lure then return false end
            e.output=ref(output)
        end
        return true
    elseif e.method=='changeHook'then return data.fishing_HookType==e.item.kind and consumed(e)
    else
        if data.fishing_LineType~=e.item.kind or data.fishing_LineCondition~=1 then return false end
        if s.expectedUses==0 then return consumed(e)end
        return item and item:getUseDelta()==s.useDelta and item:getCurrentUses()==s.expectedUses
    end
end
expected=function(e)
    local rod=root(e,e.rod)
    local secondary
    if e.method=='changeHook'or e.method=='changeLine'then secondary=rod
    elseif e.method=='removeLure'and isClient()then secondary=root(e,e.output)end
    return rod,secondary
end
local function command(e,callback,ready)
    local a=Toolkit.ActionQueueOperations.command(e.actor,callback,{}, {ready=ready})
    a[commandMarker]=function(row)return row==a and row.addActionsFunction==callback end
    return a
end
local function pendingItem(e,item)
    for i=2,#e.queue.queue do
        local a=e.queue.queue[i]
        for _,field in ipairs({'item','rod','lure'})do
            local value=a[field]
            if value and instanceof(value,'InventoryItem')and same(value,ref(item))then return true end
        end
    end
    return false
end
local function restore(e,parent)
    if not paid(e)or not e.before then return end
    local p,settlement,ops=e.actor,Toolkit.ActionQueueSettlement,Toolkit.ActionQueueOperations
    local expectedPrimary,expectedSecondary=expected(e)
    -- Only the native outcome of this body can authorize restoring its slots.
    if p:getPrimaryHandItem()~=expectedPrimary or p:getSecondaryHandItem()~=expectedSecondary then return end
    local primary,secondary=revisions(e,true)==e.primaryRevision,revisions(e,false)==e.secondaryRevision
    if e.shared and not (primary and secondary)then primary,secondary=false,false end
    local function returns()
        if not paid(e)then return end
        for _,loan in ipairs(e.loans)do
            local item=root(e,loan.item)
            if item and not p:isEquipped(item)and not pendingItem(e,item)then settlement.enqueueBorrowedReturn(loan.handle)end
        end
    end
    local slots={{primary=true,allowed=primary},{primary=false,allowed=secondary}}
    local cursor=0
    local function step(owner)
        cursor=cursor+1
        local slot=slots[cursor]
        if not slot then returns();return end
        local isPrimary=slot.primary
        local saved=e.before.secondary;if isPrimary then saved=e.before.primary end
        local previous=root(e,saved)
        local current=hand(p,isPrimary)
        local chosenRevision=revisions(e,isPrimary)
        local release=not slot.allowed and current and (same(current,e.rod)or same(current,e.item))
        if release then previous,saved=nil,false end
        local continuation
        continuation=command(e,function()step(continuation)end)
        ops.adopt(continuation,parent.toolkitQueueOperation)
        if not settlement.inheritCleanup(continuation,owner)then return end
        local normalize=isPrimary and previous and current==previous and p:getSecondaryHandItem()==previous and not e.shared
        if (slot.allowed or release)and (not saved or previous)and (current~=previous or normalize)and not (e.shared and not isPrimary)then
            local a=previous and ISEquipWeaponAction:new(p,previous,50,isPrimary,e.shared)
                or current and ISUnequipAction:new(p,current,50)
            if a then
                local function guard(row)
                    return row==a and paid(e)and native(e,row)and revisions(e,isPrimary)==chosenRevision
                        and (hand(p,isPrimary))==current
                        and (not saved or root(e,saved)==previous)
                end
                ops.adopt(a,parent.toolkitQueueOperation)
                if settlement.inheritCleanup(a,owner)then
                    local selected=ref(a.item)
                    local function bound(row)return row==a and live(e)and native(e,row)and same(row.item,selected)end
                    local effect=settlement.observeCleanupEffect(a,{guard=bound,sourceGuard=bound,admit=guard,
                        capture=function()return {item=ref(current)}end,
                        observed=function()return (hand(p,isPrimary))==previous
                            and (not e.shared or p:getSecondaryHandItem()==previous)end})
                    if effect then ISTimedActionQueue.add(a)end
                end
            end
        end
        ISTimedActionQueue.add(continuation)
    end
    step(parent)
end
function FishingReturn.ownsPreparation(e,a)
    return e~=nil and active==e and e.current==a and live(e)
end
local function observe(a)
    local e=active
    if not e or e.invalid or e.finalizing or e.seen[a]or a.ignoreAction then return end
    if a.Type=='ISQueueActionsAction'then return end -- Existing transfer/approach commands retain their own owner.
    e.seen[a]=true
    if not live(e)or not native(e,a)then e.invalid=true;return end
    local kind=a.Type
    if kind~='ISInventoryTransferAction'and kind~='ISEquipWeaponAction'and kind~='ISUnequipAction'and kind~=e.binding.body then
        e.invalid=true;return
    end
    local body=kind==e.binding.body
    if not body and not same(a.item,e.rod)and not same(a.item,e.item)
        and not (e.method=='removeLure'and kind=='ISUnequipAction'and a.item==e.actor:getSecondaryHandItem())then e.invalid=true;return end
    if kind=='ISInventoryTransferAction'then
        -- transferIfNeeded and equipWeapon request the same pickup before it runs.
        for _,loan in ipairs(e.loans)do
            if same(a.item,loan.item)and a.srcContainer==loan.source and a.destContainer==e.inventory
                and Toolkit.ActionQueuePolicy.isOrdinaryTransfer(a)then a.ignoreAction=true;return end
        end
    end
    e.current=a
    local settlement,policy=Toolkit.ActionQueueSettlement,Toolkit.ActionQueuePolicy
    if not Toolkit.Settings.actionQueue()and not settlement.beginIndependentRestoration(e,a)then e.invalid=true;return end
    local guard=function(row)return row==a and live(e)and native(e,row)end
    if kind=='ISInventoryTransferAction'then
        if a.destContainer~=e.inventory or not policy.isCarriedContainer(a.srcContainer,e.actor)
            or not policy.isOrdinaryTransfer(a)or a.item:getContainer()~=a.srcContainer then return end
        local source,item=a.srcContainer,ref(a.item)
        local handle=settlement.observePreparation(a,{guard=function(row)return guard(row)and row.srcContainer==source
            and row.destContainer==e.inventory and policy.isOrdinaryTransfer(row)end,
            capture=function()return {source=source}end,observed=function()return false end})
        if handle then e.loans[#e.loans+1]={handle=handle,item=item,source=source};e.handles[#e.handles+1]=handle end
    else
        if body then
            if e.body then e.invalid=true;return end
            e.body=a;a[bodyMarker]=e
        end
        settlement.rememberPreparation(a,Toolkit.ActionQueueDefinitions.inspect)
        local handle=settlement.observePreparation(a,{guard=guard,capture=function()
            if not checkpoint(e)then return end
            return {before=e.before}
        end,observed=function()
            if body then return e.completed==true end
            if kind=='ISUnequipAction'then return not e.actor:isEquipped(a.item)end
            return (hand(e.actor,a.primary))==a.item
        end})
        if handle then e.handles[#e.handles+1]=handle end
        if kind=='ISEquipWeaponAction'and a.item:getContainer()==e.inventory
            and hand(e.actor,a.primary)==a.item and (hand(e.actor,not a.primary)==a.item)==(a.twoHands==true)then
            -- Stock equipWeapon always queues an equip, even for the already
            -- held rod. Decide that no-op at its actual slot, as WorldScrap
            -- does, so an earlier body or explicit grip can still change it.
            local check=command(e,function()
                a.ignoreAction=false
                local item=root(e,ref(a.item))
                if not item or hand(e.actor,a.primary)~=item
                    or (hand(e.actor,not a.primary)==item)~=(a.twoHands==true)or not native(e,a)then
                    ISTimedActionQueue.add(a)
                end
            end)
            Toolkit.ActionQueueOperations.adopt(check,a.toolkitQueueOperation)
            if not Toolkit.Settings.actionQueue()then
                e.current=check
                if not settlement.beginIndependentRestoration(e,check)then e.invalid=true;return end
            end
            ISTimedActionQueue.add(check)
            a.ignoreAction=true
        end
    end
end
function FishingReturn.observe(a)
    if not active then return end
    local ok=pcall(observe,a)
    if not ok and active then active.invalid=true end
end
local function run(e,callback,...)
    if not Toolkit.Settings.actionQueue()then Toolkit.ActionQueue.updateOperationState(e.queue)end
    active=e
    local results={pcall(callback,...)}
    e.finalizing=true
    if results[1]and not e.invalid and e.body and #e.handles>0 then
        local cleanup
        cleanup=command(e,function()
            restore(e,cleanup)
            if waiting[e.online]==e then waiting[e.online]=nil end
            if using[e.actor]==e then using[e.actor]=nil end
        end,function()
            if not live(e)or not e.completed then
                if waiting[e.online]==e then waiting[e.online]=nil end
                return true
            end
            if paid(e)then
                local primary,secondary=expected(e)
                local endpoint=e.actor:getPrimaryHandItem()==primary and e.actor:getSecondaryHandItem()==secondary
                local requested=revisions(e,true)~=e.primaryRevision or revisions(e,false)~=e.secondaryRevision
                -- Native Host complete synchronizes metadata before its final
                -- hand assignment. Keep this same cleanup pending until that
                -- endpoint arrives; explicit player intent retains priority.
                if endpoint or requested then e.paidLatched=true;return true end
            end
            e.deadline=e.deadline or getTimestampMs()+30000
            local expired=getTimestampMs()>=e.deadline
            if expired and waiting[e.online]==e then waiting[e.online]=nil end
            return expired
        end)
        Toolkit.ActionQueueOperations.adopt(cleanup,e.body.toolkitQueueOperation)
        if Toolkit.ActionQueueSettlement.cleanupAfter(cleanup,e.handles)then
            e.cleanup=cleanup;ISTimedActionQueue.add(cleanup)
            if e.previous then e.previous.next=e end
        end
    end
    active=nil
    if not results[1]then error(results[2],0)end
    return unpack(results,2)
end
local function stopHands(episode)
    local secondary
    if episode.method ~= 'removeLure' then secondary = root(episode, episode.item) end
    return root(episode, episode.rod), secondary
end

-- Native Base.stop resets the queue, retiring its acknowledgment epoch. Pin
-- the live body and its transaction first. After reset only its own terminal
-- cancellation may authorize restoring the previous grip.
function FishingReturn.nativeReset(action, queue)
    local episode = action[bodyMarker]
    if not episode or episode.body ~= action or type(episode.before) ~= 'table'
        or not episode.snapshot or episode.completed or not action.action
        or queue.current ~= action or queue.queue[1] ~= action
        or queue.toolkitCancel or queue.toolkitGroupCancel or queue.toolkitResume
        or not Toolkit.Settings.forceReequip() or not live(episode) or not native(episode, action) then return end
    local actor = episode.actor
    local rod, secondary = stopHands(episode)
    if not rod or episode.method ~= 'removeLure' and not secondary
        or actor:getPrimaryHandItem() ~= rod or actor:getSecondaryHandItem() ~= secondary then return end

    local transaction, token, confirmed
    if isClient() then
        local acknowledgements = Toolkit.ActionQueueAcknowledgements
        local receipt = episode.receipt or acknowledgements.capture(action)
        local state = receipt and acknowledgements.observe(action, receipt)
        if state ~= 'started' and state ~= 'canceled' then return end
        transaction, token, confirmed = receipt.transaction, receipt.token, state == 'canceled'
    else
        confirmed = true
    end
    canceled[actor] = {
        episode = episode, primary = rod, secondary = secondary, list = queue.queue,
        generation = (queue.toolkitOperationGeneration or 0) + 1,
        transaction = transaction, token = token, confirmed = confirmed,
        deadline = getTimestampMs() + 30000,
    }
end

local function cancelReceipt(actor, stop, args)
    local episode = stop.episode
    if args.protocol ~= 1 or not live(episode) or not stop.transaction or args.player ~= episode.online
        or args.kind ~= episode.binding.body or args.transaction ~= stop.transaction or args.token ~= stop.token then return end
    if args.state == 'canceled' then stop.confirmed = true
    elseif args.state == 'completed' or args.state == 'rejected' then canceled[actor] = nil end
end

local function restoreStoppedHands(stop)
    local episode = stop.episode
    local actor = episode.actor
    local primaryAllowed = episode.primaryRevision ~= nil and revisions(episode, true) == episode.primaryRevision
    local secondaryAllowed = episode.secondaryRevision ~= nil and revisions(episode, false) == episode.secondaryRevision
    if episode.shared and not (primaryAllowed and secondaryAllowed) then return end
    if actor:getPrimaryHandItem() ~= stop.primary or actor:getSecondaryHandItem() ~= stop.secondary then return end
    local function restoreSlot(saved, current, primary)
        local previous = root(episode, saved)
        if saved and not previous or previous == current then return end
        local equip = previous and ISEquipWeaponAction:new(actor, previous, 50, primary, episode.shared)
            or ISUnequipAction:new(actor, current, 50)
        if native(episode, equip) then ISTimedActionQueue.add(equip) end
    end
    Toolkit.ActionQueueOperations.run(function()
        if primaryAllowed then restoreSlot(episode.before.primary, stop.primary, true) end
        if secondaryAllowed and not episode.shared then restoreSlot(episode.before.secondary, stop.secondary, false) end
    end)
end

local function pollCanceled()
    for actor, stop in pairs(canceled) do
        local episode = stop.episode
        local queue = episode.queue
        -- Native tick clears even an idle queue. It can advance the
        -- generation again while waiting for the canceled packet. Any new
        -- action start separately revokes the stopped episode.
        if not live(episode) or not Toolkit.Settings.forceReequip() or queue.queue ~= stop.list
            or (queue.toolkitOperationGeneration or 0) < stop.generation or queue.current or stop.list[1]
            or getTimestampMs() >= stop.deadline then
            canceled[actor] = nil
        elseif stop.confirmed and not actor:hasTimedActions() and not actor:isPlayerMoving()
            and not actor:pressedMovement(false) then
            canceled[actor] = nil
            restoreStoppedHands(stop)
        end
    end
end

function FishingReturn.install()
    if P4TidyUpMeister or getActivatedMods():contains('P4TidyUpMeister')then return false end
    local menu=ISInventoryPaneContextMenu
    if not menu or not Toolkit.ActionQueueRestoration.prepareOwnHandIntent()then return false end
    if not installed then
        Toolkit.ActionQueueDefinitions.registerBehavior('toolkit.fishing-restoration',{types={'ISQueueActionsAction'},
            matches=function(a)local seal=rawget(a,commandMarker);return type(seal)=='function'and seal(a)and Toolkit.ActionQueueOperations.isCommand(a)end,
            inspect=function(a)return {knownInputs=false,items={},targets={[a.character]=true},hands=a.character,equipment=a.character,deferred=true,cancelWaiting=true}end})
        Toolkit.ActionQueueLifecycle.registerObserver('fishing-restoration',{
            started=function(a)
                canceled[a.character] = nil
                local prior=waiting[a.character:getOnlineID()]
                if prior and a~=prior.body and a~=prior.cleanup then waiting[prior.online]=nil end
                local e=a[bodyMarker]
                if not e or not live(e)then return end
                using[e.actor]=e
                if isClient()then waiting[e.online]=e end
                local item=root(e,e.item)
                if e.method=='addLure'then
                    local dose=Fishing.lure.All[e.item.kind].amountOfFoodHunger
                    e.snapshot={input=item,dose=dose,hunger=dose~=-1 and item:getHungChange()or 0}
                elseif e.method=='removeLure'then e.snapshot={lure=root(e,e.rod):getModData().fishing_Lure}
                elseif e.method=='changeLine'then e.snapshot=lineSnapshot(item)
                else e.snapshot={input=item}end
                if isClient()then e.receipt=Toolkit.ActionQueueAcknowledgements.capture(a)end
            end,
            begin=function(a,phase)
                local e=a[bodyMarker]
                if e and phase=='perform'and e.snapshot and e.item then
                    -- Native start() resolves the canonical Host input after
                    -- pickup. Retain that used instance, never the old menu copy.
                    local input=a.lure or a.item
                    if same(input,e.item)then e.snapshot.input=input end
                end
                if e and isClient()and not e.receipt then e.receipt=Toolkit.ActionQueueAcknowledgements.capture(a)end
                return e~=nil
            end,
            finish=function(a,phase,ok)
                local e=a[bodyMarker]
                if e and phase==(isClient()and'perform'or'complete')then e.completed=ok==true end
                if e and (phase=='stop'or not ok)then
                    if waiting[e.online]==e then waiting[e.online]=nil end
                    if using[e.actor]==e then using[e.actor]=nil end
                end
            end})
        Events.OnServerCommand.Add(function(module,name,args)
            if type(args)~='table'or module~='fishing'and not (module=='PZSurvivorToolkitActions'and name=='State')then return end
            if module=='PZSurvivorToolkitActions'and args.state~='started' then
                -- Commonly there is no outstanding stopped transaction.
                for actor,stop in pairs(canceled)do
                    if stop.episode.online==args.player then cancelReceipt(actor,stop,args);break end
                end
            end
            local e=waiting[args.playerOnlineId or args.player or false]
            if not e then return end
            local actor=e.actor
            if not live(e)then waiting[e.online]=nil;return end
            if module=='PZSurvivorToolkitActions'and name=='State'
                and (args.state=='canceled'or args.state=='rejected')then
                local receipt=e.receipt or Toolkit.ActionQueueAcknowledgements.capture(e.body)
                if receipt and Toolkit.ActionQueueAcknowledgements.observe(e.body,receipt)==args.state then waiting[e.online]=nil end
                return
            end
            local expectedName=e.method=='addLure'and'attachLure'or e.method
            if module~='fishing'or name~=expectedName or not e.snapshot or e.command
                or args.playerOnlineId~=actor:getOnlineID()or args.rodId~=e.rod.id
                or name=='attachLure'and (args.lureId~=e.item.id or args.lureFullType~=e.item.kind)then return end
            local receipt=e.receipt or Toolkit.ActionQueueAcknowledgements.capture(e.body)
            if receipt and Toolkit.ActionQueueAcknowledgements.observe(e.body,receipt)=='started'then
                e.receipt=receipt;e.command={lureId=args.lureId}
            end
        end)
        Events.OnTick.Add(function()
            -- At most one actually started Host body per local actor. No queue
            -- or inventory walk; SP and empty waiting state have no work.
            for online,e in pairs(waiting)do
                if ISTimedActionQueue.queues[e.actor]~=e.queue or not live(e)then waiting[online]=nil end
            end
        end)
        Events.OnTick.Add(pollCanceled)
        Events.OnMainMenuEnter.Add(function()waiting={};using={};canceled={}end)
        installed=true
    end
    for method,spec in pairs(specs)do
        if not bindings[method]then
            local callback,class=Proof.own(menu,method),_G[spec.body]
            local methods={'new','isValid','update','start','stop','perform','complete','getDuration'}
            local valid=class~=nil and Proof.closure(callback,'ISInventoryPaneContextMenu.lua')
                and (Proof.matches('media/lua/client/ISUI/ISInventoryPaneContextMenu.lua',3980587789)
                    or Proof.matches('media/lua/client/ISUI/ISInventoryPaneContextMenu.lua',1708080922))
                and Proof.matches('media/lua/shared/TimedActions/Fishing/TimedActions/'..spec.body..'.lua',spec.hash,nil,true)
                and Proof.matches('media/lua/client/ServerCommands.lua',3463776550,nil,true)
            for _,key in ipairs(methods)do valid=valid and Proof.closure(class[key],spec.body..'.lua')end
            if valid then
                local binding={body=spec.body,class=class,methods=methods,callback=callback}
                local wrapper
                wrapper=function(player,rod,item,...)
                    local actor=getSpecificPlayer(player)
                    if active or not enabled(actor)or not binding.current()then return callback(player,rod,item,...)end
                    local e={actor=actor,online=actor:getOnlineID(),inventory=actor:getInventory(),queue=ISTimedActionQueue.getTimedActionQueue(actor),
                        method=method,binding=binding,rod=ref(rod),item=ref(item),loans={},handles={},seen={}}
                    e.primaryRevision,e.secondaryRevision=revisions(e,true),revisions(e,false)
                    local previous=using[actor]
                    if previous and previous.body==e.queue.current and e.queue.queue[2]==previous.cleanup
                        and previous.rod.id==e.rod.id and previous.rod.kind==e.rod.kind
                        and root(previous,previous.rod)==rod and live(previous)then
                        e.previous=previous
                    end
                    return Toolkit.ActionQueueOperations.run(run,e,callback,player,rod,item,...)
                end
                menu[method]=wrapper
                local watch=Proof.captureBindings({{owner=_G,keys={'ISInventoryPaneContextMenu',spec.body,'P4TidyUpMeister'}},
                    {owner=class,keys=methods},{owner=menu,keys={'equipWeapon','transferIfNeeded',method}}})
                binding.current=function()return watch and watch()and menu[method]==wrapper end
                binding.wrapper=wrapper;bindings[method]=binding
            end
        end
    end
    return installed
end
-- Preserve the original earned loan while a source-bound next operation uses
-- the same already-borrowed rod. Only our unstarted cleanup changes position;
-- bodies, native preparations and every foreign row retain their own order.
function FishingReturn.beforeAdvance(queue,current)
    local e=current and current[bodyMarker]
    local nextEpisode=e and e.next
    if not nextEpisode or current~=e.body or queue~=e.queue or queue.current~=current
        or queue.queue[1]~=current or queue.queue[2]~=e.cleanup or not live(e)or not live(nextEpisode)
        or nextEpisode.previous~=e or not nextEpisode.cleanup or not paid(e)then return end
    local index=queue:indexOf(nextEpisode.cleanup)
    if index<3 or queue:indexOf(nextEpisode.body)<3 then return end
    -- Older earned loans can still be waiting behind this cleanup. Move that
    -- complete private chain together, preserving every native/foreign row and
    -- the existing cleanup order. One queue pass avoids repeated index scans.
    local owned,seen,count={}, {},0
    local owner,child=e,nil
    while owner do
        if seen[owner]or owner.queue~=queue or not live(owner)or not owner.cleanup
            or owner.cleanup.action or owner.cleanup.started or child and owner.next~=child
            or owner~=e and not owner.paidLatched then return end
        seen[owner]=true;owned[owner.cleanup]=true;count=count+1
        if count>#queue.queue then return end
        child,owner=owner,owner.previous
    end
    local retained,moving={},{}
    for position,row in ipairs(queue.queue)do
        if owned[row]then
            if position<=1 or position>=index then return end
            moving[#moving+1]=row
        else retained[#retained+1]=row end
    end
    if #moving~=count then return end
    e.paidLatched=true
    local position=0
    for _,row in ipairs(retained)do
        position=position+1;queue.queue[position]=row
        if row==nextEpisode.cleanup then
            for _,cleanup in ipairs(moving)do position=position+1;queue.queue[position]=cleanup end
        end
    end
end
-- Source-bound access for menu verification; this grants no restoration rights.
function FishingReturn.original(method,wrapper)
    local binding=bindings[method]
    if binding and binding.wrapper==wrapper and binding.current()then return binding.callback end
end
Events.OnGameStart.Add(FishingReturn.install)
return FishingReturn
