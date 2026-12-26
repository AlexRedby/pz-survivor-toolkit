local root = ProjectRoot or "."
local failures, checked = {}, 0
local function test(name, callback)
    checked = checked + 1
    local ok, err = pcall(callback)
    if not ok then failures[#failures + 1] = name .. ": " .. tostring(err) end
end

local function fixture(client,skipInstall,installSourceFactory,sourceAdapters)
    local h = {valid = true, nextID = 0, callbacks = {}, emitted = {}, now = 100}
    require = function() end
    isClient = function() return client == true end
    instanceof = function(value, kind) return kind == "InventoryItem" and type(value) == "table" and value.inventoryItem end
    getTimestampMs = function() return h.now end
    isItemTransactionDone = function() return h.txDone ~= false end
    isItemTransactionRejected = function() return h.txRejected == true end
    Events = {OnMainMenuEnter = {Add = function(callback) h.callbacks[#h.callbacks + 1] = callback end},
        OnServerCommand = {Add = function(callback) h.receive = callback end}}
    PZSurvivorToolkit = {Settings = {actionQueue = function() return h.queueEnabled == true end}, ActionQueueItemEditAdapters=sourceAdapters}
    local function class(name)
        local value = {Type = name}
        value.__index = value
        function value:new(player, item) return setmetatable({character = player, item = item}, self) end
        return value
    end
    ISInventoryTransferAction = class("ISInventoryTransferAction")
    function ISInventoryTransferAction:new(player, item, source, destination)
        return setmetatable({character = player, item = item, srcContainer = source, destContainer = destination, queueList = {{items={item},time=1,type=item:getFullType()}}}, self)
    end
    ISEquipWeaponAction = class("ISEquipWeaponAction")
    function ISEquipWeaponAction:new(player, item, time, primary, twoHands)
        return setmetatable({character = player, item = item, primary = primary, twoHands = twoHands}, self)
    end
    ISUnequipAction = class("ISUnequipAction")
    ISWearClothing = class("ISWearClothing")
    ISAttachItemHotbar = class("ISAttachItemHotbar")
    function ISAttachItemHotbar:new(player, item, slot)
        return setmetatable({character = player, item = item, slot = slot}, self)
    end
    ISQueueActionsAction = {start = function() end}
    local acceptedClasses = {[ISInventoryTransferAction] = true, [ISEquipWeaponAction] = true,
        [ISUnequipAction] = true, [ISWearClothing] = true, [ISAttachItemHotbar] = true}
    h.inventory = {items = {}}
    function h.inventory:getItemById(id) return self.items[id] end
    h.source = {items = {}}
    h.player = {primary = nil, secondary = nil, worn = {}, attached = {}}
    function h.player:getInventory() return h.inventory end
    function h.player:getPrimaryHandItem() return self.primary end
    function h.player:getSecondaryHandItem() return self.secondary end
    function h.player:getWornItem(location) return self.worn[location] end
    function h.player:getAttachedItems() return {getItem = function(_, slot) return h.player.attached[slot] end} end
    function h.player:hasTimedActions() return self.nativeBusy == true end
    function h.player:isDead() return self.dead == true end
    function h.player:getPlayerNum() return 0 end
    function h.player:getOnlineID() return 101 end
    function getSpecificPlayer(number) if number == 0 then return h.player end end
    h.queue = {queue = {}, character = h.player}
    function h.queue:indexOf(action)
        for index, value in ipairs(self.queue) do if value == action then return index end end
        return -1
    end
    ISTimedActionQueue = {queues = {[h.player] = h.queue}}
    function ISTimedActionQueue.getTimedActionQueue(player) return ISTimedActionQueue.queues[player] end
    function ISTimedActionQueue.addToQueue(queue, action)
        if action.rejected then return end
        queue.queue[#queue.queue + 1] = action
        if h.instant then h.complete(action) end
        return queue
    end
    function ISTimedActionQueue.add(action)
        return ISTimedActionQueue.addToQueue(ISTimedActionQueue.getTimedActionQueue(action.character), action)
    end
    function ISTimedActionQueue.addAfter(previous, action)
        local queue = ISTimedActionQueue.getTimedActionQueue(action.character)
        if action.rejected then return queue end
        local actual = action.replacement or action
        table.insert(queue.queue, queue:indexOf(previous) + 1, actual)
        return queue, actual
    end
    local function ui(kind, items)
        if h.onUI then return h.onUI(kind, items) end
        for _, item in ipairs(items) do
            local action
            if kind == "grab" then action = h.transfer(item, h.inventory)
            elseif kind == "equip" then action = h.equip(item, true, false)
            elseif kind == "secondary" then action = h.equip(item, false, false)
            elseif kind == "twoHands" then action = h.equip(item, true, true)
            elseif kind == "unequip" then action = ISUnequipAction:new(h.player, item)
            elseif kind == "wear" then action = ISWearClothing:new(h.player, item) end
            ISTimedActionQueue.add(action)
        end
        return "native result", nil, 23
    end
    ISInventoryPaneContextMenu = {
        equipWeapon = function() end,
        transferIfNeeded = function() end,
        OnPrimaryWeapon = function(items) return ui("equip", items) end,
        OnSecondWeapon = function(items) return ui("secondary", items) end,
        OnTwoHandsEquip = function(items) return ui("twoHands", items) end,
        onGrabItems = function(items) return ui("grab", items) end,
        onGrabOneItems = function(items) return ui("grab", items) end,
        onGrabHalfItems = function(items) return ui("grab", items) end,
        onWearItems = function(items) return ui("wear", items) end,
        onUnEquip = function(items) return ui("unequip", items) end,
    }
    ISInventoryPane = {getActualItems = function(items) return items end}
    ISInventoryTransferUtil = {newInventoryTransferAction = function(...) return ISInventoryTransferAction:new(...) end}
    ISHotbar = {attachItem = function(bar, item, slot, _, _, animated)
        if animated then return ISTimedActionQueue.add(ISAttachItemHotbar:new(bar.chr, item, slot)) end
        bar.chr.attached[slot] = item
    end}
    -- Load the real shared proof and ACK observer; only the native transport is modeled.
    local loaded = {}
    getFilenameOfClosure = NativeFilenameOfClosure or function(callback) return debug.getinfo(callback, 'S').source end
    require = function(name)
        if name == 'PZSurvivorToolkit/SourceProof' or name == 'PZSurvivorToolkit/ActionQueueTransferOutcome' then
            if not loaded[name] then
                loaded[name] = assert(loadfile(root .. '/PZSurvivorToolkit/42/media/lua/shared/' .. name .. '.lua'))()
            end
            return loaded[name]
        end
        if name == 'PZSurvivorToolkit/ActionQueueAcknowledgements' or name == 'PZSurvivorToolkit/ActionQueueSettlement'
            or name == 'PZSurvivorToolkit/ActionQueueTransferRequests' or name == 'PZSurvivorToolkit/ActionQueueTidyIntent' or name == 'PZSurvivorToolkit/ActionQueueLifecycle' or name == 'PZSurvivorToolkit/ActionQueueTransfers' then
            if not loaded[name] then
                loaded[name] = assert(loadfile(root .. '/PZSurvivorToolkit/42/media/lua/client/' .. name .. '.lua'))()
            end
            return loaded[name]
        end
    end
    h.acks = require('PZSurvivorToolkit/ActionQueueAcknowledgements')
    h.settlement = require('PZSurvivorToolkit/ActionQueueSettlement')
    h.transfers = require('PZSurvivorToolkit/ActionQueueTransfers')
    h.intent = require('PZSurvivorToolkit/ActionQueueTidyIntent')
    h.lifecycle = require('PZSurvivorToolkit/ActionQueueLifecycle')
    function h.receipt(action, state, token)
        h.receive('PZSurvivorToolkitActions', 'State', {protocol = 1, player = 101,
            transaction = action.toolkitNativeTransaction, kind = action.toolkitNativeKind,
            token = token or action.receiptToken, state = state})
    end
    function h.startReceipt(action, transaction, token)
        action.action = action.action or {}
        h.queue.current = action
        action.toolkitNativeTransaction, action.toolkitNativeKind = transaction or 7, 'fixture'
        action.receiptToken = token or '11111111-1111-4111-8111-111111111111'
        h.receipt(action, 'started')
    end
    if not skipInstall then h.intent.install(function(action)
        if h.onGuard then h.onGuard(action) end
        return h.valid and (not action or (not h.originalOnlyID or action.item:getID()==h.originalOnlyID) and acceptedClasses[getmetatable(action)] and not action.changed
            and not action.onStartFunc and not action.onCompleteFunc and not action.onCancelFunc
            and not action.retriggerLastAction and not action.onFailFunc and not action.additionalTest)
    end, function(menu,name)
        return h.approvedWrapper and menu==ISInventoryPaneContextMenu and menu['_ocStick_'..name]==menu[name]
    end,installSourceFactory,true)
    end
    function h.item(container, id, kind)
        h.nextID = h.nextID + 1
        local value = {inventoryItem = true, id = id or h.nextID, kind = kind or "Base.Hammer", container = container or h.inventory}
        function value:getWeight() return self.weight or 0.1 end
        function value:setJobDelta() end
        function value:getID() return self.id end
        function value:getFullType() return self.kind end
        function value:getContainer() return self.container end
        function value:getIsCraftingConsumed() return false end
        function value:IsClothing() return self.location ~= nil end
        function value:getBodyLocation() return self.location end
        function value:canBeEquipped() return self.location end
        function value:canBeActivated() return self.activatable == true end
        function value:isActivated() return self.activated == true end
        value.container.items[value.id] = value
        return value
    end
    function h.move(item, destination)
        item.container.items[item.id] = nil
        item.container = destination
        destination.items[item.id] = item
    end
    function h.transfer(item, destination) return ISInventoryTransferAction:new(h.player, item, item:getContainer(), destination) end
    function h.equip(item, primary, twoHands) return ISEquipWeaponAction:new(h.player, item, 1, primary, twoHands) end
    function h.applyEffect(action)
        if getmetatable(action) == ISInventoryTransferAction then
            h.move(action.item, action.destContainer)
            if action.destContainer ~= h.inventory then
                if h.player.primary == action.item then h.player.primary = nil end
                if h.player.secondary == action.item then h.player.secondary = nil end
                for slot, item in pairs(h.player.attached) do if item == action.item then h.player.attached[slot] = nil end end
                for location, item in pairs(h.player.worn) do if item == action.item then h.player.worn[location] = nil end end
            end
        elseif getmetatable(action) == ISEquipWeaponAction then
            local before = h.player.primary and h.player.primary == h.player.secondary
            if action.twoHands then h.player.primary, h.player.secondary = action.item, action.item
            elseif action.primary then
                if before or h.player.secondary == action.item then h.player.secondary = nil end
                h.player.primary = action.item
            else
                if before or h.player.primary == action.item then h.player.primary = nil end
                h.player.secondary = action.item
            end
            if action.item.activatable then action.item.activated = true end
        elseif getmetatable(action) == ISUnequipAction then
            if h.player.primary == action.item then h.player.primary = nil end
            if h.player.secondary == action.item then h.player.secondary = nil end
        elseif getmetatable(action) == ISWearClothing then h.player.worn[action.item.location] = action.item
        elseif getmetatable(action) == ISAttachItemHotbar then h.player.attached[action.slot] = action.item
        end
    end
    function h.complete(action, noEffect, succeeded)
        action.action = action.action or {}
        h.queue.current = action
        local phase = (client or getmetatable(action) == ISInventoryTransferAction) and "perform" or "complete"
        h.lifecycle.begin(action, phase)
        if not noEffect then h.applyEffect(action) end
        h.lifecycle.finish(action, phase, succeeded ~= false)
        local index = h.queue:indexOf(action)
        if index ~= -1 then table.remove(h.queue.queue, index) end
        if h.queue.current == action then h.queue.current = nil end
    end
    function h.drain()
        while #h.queue.queue > 0 do h.complete(h.queue.queue[1]) end
    end
    function h.tick() return h.intent.pollOwn(h.player) end
    function h.nativeMerge(onMerged,canObserve,events,sourceFactory)
        assert(NativeActionRoot, 'native source root required')
        local path=NativeActionRoot..'/client/TimedActions/ISInventoryTransferAction.lua'
        local source
        if NativeReadText then source=NativeReadText(path) else
            local file=assert(io.open(path));source=file:read('*a');file:close()
        end
        source=source:gsub('\r','')
        for _,name in ipairs({'canMergeAction','checkQueueList','perform','stop'}) do
            local body=assert(source:match('(function ISInventoryTransferAction:'..name..'%b().-\nend)'))
            assert(loadstring(body))()
        end
        table.wipe=function(value) for key in pairs(value) do value[key]=nil end end
        round=function(value) return value end
        ISInventoryPage={}
        ISBaseTimedAction={perform=function(action)
            local index=h.queue:indexOf(action)
            if index~=-1 then table.remove(h.queue.queue,index) end
        end}
        createItemTransaction=function() return 1 end
        removeItemTransaction=function(id,cancel)
            h.removed=h.removed or {};h.removed[#h.removed+1]={id=id,cancel=cancel}
        end
        ISBaseTimedAction.stop=function()
            h.queue.queue={};h.queue.current=nil
            h.queue.toolkitOperationGeneration=(h.queue.toolkitOperationGeneration or 0)+1
        end
        local noop=function() end
        for _,name in ipairs({'playTransferCompleteSound','resetJobDelta','startActionAnim','playSourceContainerCloseSound',
            'playDestContainerCloseSound','stopLoopingSound'}) do ISInventoryTransferAction[name]=noop end
        ISInventoryTransferAction.isAlreadyTransferred=function(action,item) return item:getContainer()==action.destContainer end
        ISInventoryTransferAction.isValid=function(action) return not action.blocked or not action.blocked[action.item:getID()] end
        ISInventoryTransferAction.transferItem=function(action,item) h.move(item,action.destContainer) end
        if h.beforeNativeObserve then h.beforeNativeObserve()end
        h.nativePrevious=ISInventoryTransferAction.checkQueueList
        h.transfers.observeTransfers(onMerged,canObserve,events,sourceFactory)
        function h.prepareNative(action)
            action.action={reset=noop,setTime=noop,stopTimedActionAnim=noop,setLoopedAction=noop,setWaitForFinished=noop}
        end
        function h.performNative(action,failed)
            h.prepareNative(action)
            if client then
                for _,item in ipairs(action.queueList[1].items) do
                    if not action.blocked or not action.blocked[item:getID()] then h.move(item,action.destContainer) end
                end
            end
            h.lifecycle.begin(action,'perform')
            action:perform()
            h.lifecycle.finish(action,'perform',not failed)
        end
    end
    return h
end

test('generic transfer source factories register without a private Intent merge subscriber',function()
    local registrations={}
    local adapters={registerSourceFactory=function(owner,key,factory)
        local entries=registrations[owner]or {};registrations[owner]=entries
        assert(entries[key]==nil or entries[key]==factory)
        entries[key]=factory;return true
    end}
    local h=fixture(false,true,nil,adapters)
    assert(registrations[h.transfers].queueObserverBinding==h.transfers.queueObserverBinding)
    assert(h.intent.transferListenerBinding==nil and registrations[h.intent]==nil)
    h=fixture(false,true)
    PZSurvivorToolkit.ActionQueueItemEditAdapters=adapters
    h.transfers.observeTransfers(function()end)
    assert(registrations[h.transfers].queueObserverBinding==h.transfers.queueObserverBinding)
    assert(h.intent.install(function()return true end)==true)
    assert(h.intent.install(function()error('installed guard was replaced')end)==nil)
end)

local function retainReturn(h,item,destination,owner)
    local action=h.transfer(item,destination)
    local handle={}
    local dto={character=h.player,queue=h.queue,generation=h.queue.toolkitOperationGeneration or 0,
        item=item,source=h.inventory,destination=destination,owner=owner}
    local published=true
    h.settlement.returnRetention=function(candidate,original)
        if not published or candidate~=handle or original~=action then return end
        published=false
        return dto
    end
    return action,handle,dto
end
test('replica publication requires Host exact requested identity and direct-root possession',function()
    for _,boundary in ipairs({'sp','requested','id','type','nested','missing','not-item'})do
        local h=fixture(boundary~='sp')
        local original=h.item()
        local action,handle,dto=retainReturn(h,original,h.source)
        local carried=h.item(h.inventory,original:getID(),original:getFullType())
        dto.item,dto.requestedItem=carried,original
        if boundary=='requested'then dto.requestedItem=h.item()
        elseif boundary=='id'then carried.id=carried.id+100
        elseif boundary=='type'then carried.kind='Base.Other'
        elseif boundary=='nested'then carried.container={items={[carried.id]=carried}}
        elseif boundary=='missing'then h.inventory.items[carried.id]=nil
        elseif boundary=='not-item'then carried.inventoryItem=false end
        assert(not h.intent.keepReturn(action,handle),boundary..': uncertain replica published Keep intent')
        assert(action.item==original and action.queueList[1].items[1]==original,
            boundary..': refused publication changed native bindings')
    end
end)
test('keepReturn rejects uncommitted copied and stale DTO publications',function()
    for _,mutation in ipairs({'forged','source','destination','item','generation','queue','actor','guard','local-actor','helper'})do
        local h=fixture()
        local kept=h.item()
        local action,handle,dto=retainReturn(h,kept,h.source)
        if mutation=='forged'then handle={}
        elseif mutation=='source'then dto.source={}
        elseif mutation=='destination'then dto.destination={}
        elseif mutation=='item'then dto.item=h.item()
        elseif mutation=='generation'then dto.generation=1
        elseif mutation=='queue'then dto.queue={}
        elseif mutation=='actor'then dto.character={}
        elseif mutation=='guard'then h.valid=false
        elseif mutation=='local-actor'then getSpecificPlayer=function()return{}end
        elseif mutation=='helper'then ISInventoryTransferUtil.newInventoryTransferAction=function()end end
        assert(not h.intent.keepReturn(action,handle),mutation..': invalid publication admitted keep intent')
    end
end)
test("confirmed equipment waits for pickup bookkeeping without consuming its effect twice", function()
    local h=fixture()
    local item=h.item()
    local original=h.settlement.confirmEffect
    local confirmations,retentions=0,0
    h.settlement.confirmEffect=function(...)
        confirmations=confirmations+1
        return original(...)
    end
    local pending=true
    h.settlement.retainExplicitEquipment=function(action,receipt)
        retentions=retentions+1
        local info=h.intent.confirmedEquipmentIntent(action,receipt)
        assert(info and info.id==item:getID() and info.fullType==item:getFullType())
        info.id=-1
        assert(h.intent.confirmedEquipmentIntent(action,receipt).id==item:getID(),"identity DTO leaked private state")
        assert(not h.intent.confirmedEquipmentIntent(action,{}),"copied receipt acquired intent")
        if pending then return nil end
        return true
    end
    ISInventoryPaneContextMenu.OnPrimaryWeapon({item},0)
    local action=h.queue.queue[1]
    assert(not h.intent.confirmedEquipmentIntent(action,{}),"unconfirmed action acquired intent")
    h.complete(action)
    h.tick()
    assert(confirmations==1 and retentions>=1,"native effect was consumed again while pickup was pending")
    pending=false
    h.tick()
    assert(confirmations==1,"confirmed native effect was consumed again on pickup receipt")
    assert(not h.intent.confirmedEquipmentIntent(action,{}),"retired watcher kept authority")
end)

test("confirmed equipment identity rejects a watcher cleared by its guard", function()
    local h=fixture()
    local item=h.item()
    h.settlement.retainExplicitEquipment=function(action,receipt)
        h.onGuard=function()
            h.onGuard=nil
            for _,callback in ipairs(h.callbacks) do callback() end
        end
        assert(not h.intent.confirmedEquipmentIntent(action,receipt),"cleared watcher survived reentrant guard")
        return true
    end
    ISInventoryPaneContextMenu.OnPrimaryWeapon({item},0)
    h.complete(h.queue.queue[1])
end)

test('uninstalled own adapter leaves committed retention to Settlement',function()
    local h=fixture(false,true)
    assert(h.intent.canKeepReturn(nil)and h.intent.keepReturn(nil,{}))
    assert(h.intent.status()==false and h.intent.handRequestRevision(h.player)==nil)
end)

test('committed own retention validates a one-use exact publication without filtering native work',function()
    local h=fixture()
    local item=h.item();local action,handle=retainReturn(h,item,h.source)
    assert(h.intent.canKeepReturn(action)and h.intent.keepReturn(action,handle))
    assert(not h.intent.keepReturn(action,handle),'consumed publication was reused')
    ISTimedActionQueue.add(action);h.drain()
    assert(item:getContainer()==h.source,'authorization adapter filtered native transfer work')
end)

test('instant own equipment preserves callback results and confirms once before callback return',function()
    local h=fixture();local item=h.item();h.instant=true
    local confirmed=0
    h.settlement.retainExplicitEquipment=function(action,proof)
        local dto=assert(h.intent.confirmedEquipmentIntent(action,proof))
        assert(dto.id==item:getID());confirmed=confirmed+1;return true
    end
    local a,b,c=ISInventoryPaneContextMenu.OnPrimaryWeapon({item},0)
    assert(a=='native result'and b==nil and c==23 and confirmed==1)
    assert(h.player.primary==item and h.intent.handRequestRevision(h.player)>0)
    assert(h.intent.pollOwn(h.player)==false,'finished instant work retained a pending observation')
end)

test('own primary secondary and both-hand revisions supersede only requested slots',function()
    local h=fixture();local first,second,third=h.item(),h.item(),h.item()
    assert(h.intent.primaryRequestRevision(h.player)==0 and h.intent.secondaryRequestRevision(h.player)==0)
    ISInventoryPaneContextMenu.OnPrimaryWeapon({first},0)
    local primary=h.intent.primaryRequestRevision(h.player)
    assert(primary>0 and h.intent.secondaryRequestRevision(h.player)==0)
    ISInventoryPaneContextMenu.OnSecondWeapon({second},0)
    local secondary=h.intent.secondaryRequestRevision(h.player)
    assert(secondary>primary and h.intent.primaryRequestRevision(h.player)==primary)
    ISInventoryPaneContextMenu.OnTwoHandsEquip({third},0)
    local both=h.intent.handRequestRevision(h.player,true)
    assert(h.intent.pendingGrip(h.player,third,false,true)and h.intent.pendingGrip(h.player,third,true,true))
    assert(not h.intent.pendingGrip(h.player,third,true,false)and not h.intent.pendingGrip(h.player,third,false,false))
    assert(both>secondary and both==h.intent.primaryRequestRevision(h.player)and both==h.intent.secondaryRequestRevision(h.player))
    h.drain();assert(h.player.primary==third and h.player.secondary==third)
end)

for _,boundary in ipairs({'rejected','error','foreign'})do
    test('own equipment rejects unaccepted '..boundary..' callbacks',function()
        local h=fixture();local item=h.item();local retained=0
        h.settlement.retainExplicitEquipment=function()retained=retained+1;return true end
        if boundary=='foreign'then ISTimedActionQueue.add(h.equip(item,true,false))
        else
            h.onUI=function()
                local action=h.equip(item,true,false);action.rejected=boundary=='rejected'
                ISTimedActionQueue.add(action)
                if boundary=='error'then error('native callback failed')end
            end
            assert(pcall(ISInventoryPaneContextMenu.OnPrimaryWeapon,{item},0)==(boundary~='error'))
        end
        h.drain();h.tick()
        assert(retained==0 and h.intent.handRequestRevision(h.player)==0,'unaccepted callback earned equipment authority')
    end)
end

for _,boundary in ipairs({'source','helper','callback','no-effect','failure'})do
    test('own equipment preserves source and effect boundary '..boundary,function()
        local h=fixture();local item=h.item();local retained=0
        h.settlement.retainExplicitEquipment=function()retained=retained+1;return true end
        if boundary=='source'then h.valid=false
        elseif boundary=='helper'then ISInventoryPaneContextMenu.equipWeapon=function()end
        elseif boundary=='callback'then
            h.onUI=function()local a=h.equip(item,true,false);a.onCompleteFunc=function()end;ISTimedActionQueue.add(a)end
        end
        ISInventoryPaneContextMenu.OnPrimaryWeapon({item},0)
        h.complete(h.queue.queue[1],boundary=='no-effect',boundary~='failure');h.tick()
        assert(retained==0,'uncertain source/effect earned own equipment retention')
    end)
end

test('a later change to the requested hand cannot confirm the original menu choice',function()
    local h=fixture(true)
    local item=h.item()
    local retained=0
    h.settlement.retainExplicitEquipment=function()retained=retained+1;return true end
    ISInventoryPaneContextMenu.OnPrimaryWeapon({item},0)
    local action=h.queue.queue[1]
    h.startReceipt(action)
    h.complete(action,true)
    action.primary=false
    h.player.secondary=item
    h.receipt(action,'completed')
    h.tick()
    assert(retained==0 and not h.intent.pendingGrip(h.player,item,false,false),
        'a rewritten request published the wrong equipment intent')
end)

test('Host primary intent waits for the selected hand even with a receipt',function()
    local h=fixture(true)
    local item=h.item()
    local retained=0
    h.settlement.retainExplicitEquipment=function()retained=retained+1;return true end
    ISInventoryPaneContextMenu.OnPrimaryWeapon({item},0)
    local action=h.queue.queue[1]
    h.startReceipt(action)
    h.player.secondary=item
    h.receipt(action,'completed')
    h.complete(action,true)
    h.tick()
    assert(retained==0,'secondary hand confirmed an empty primary hand')
    assert(h.intent.pendingGrip(h.player,item,true,false),'Host lost an accepted request awaiting replication')
    h.player.primary=item
    h.tick()
    assert(retained==0,'a two-hand grip confirmed a single-hand request')
    h.player.secondary=nil
    h.tick()
    assert(retained==1 and not h.intent.pendingGrip(h.player,item,true,false))
end)

for _,order in ipairs({'receipt-first','effect-first'})do
    test('own Host equipment waits for receipt and real hand effect '..order,function()
        local h=fixture(true);local item=h.item();local retained=0
        h.settlement.retainExplicitEquipment=function(action,proof)
            assert(h.intent.confirmedEquipmentIntent(action,proof).id==item:getID())
            retained=retained+1;return true
        end
        ISInventoryPaneContextMenu.OnPrimaryWeapon({item},0)
        local action=h.queue.queue[1];h.startReceipt(action)
        if order=='receipt-first'then h.receipt(action,'completed')end
        h.complete(action,order=='receipt-first')
        assert(retained==0,'one completion gate published own equipment intent')
        if order=='receipt-first'then h.applyEffect(action)else h.receipt(action,'completed')end
        h.tick();assert(retained==1,'combined completion gates did not retain exact equipment')
        h.receipt(action,'completed');h.tick();assert(retained==1,'duplicate completion republished equipment intent')
    end)
end

for _,boundary in ipairs({'canceled','rejected','helper','native','generation','menu','departed'})do
    test('own pending Host equipment retires after '..boundary,function()
        local h=fixture(true);local item=h.item();local retained=0
        h.settlement.retainExplicitEquipment=function()retained=retained+1;return true end
        ISInventoryPaneContextMenu.OnPrimaryWeapon({item},0)
        local action=h.queue.queue[1];h.startReceipt(action);h.complete(action)
        if boundary=='canceled'or boundary=='rejected'then h.receipt(action,boundary)
        elseif boundary=='helper'then ISInventoryPaneContextMenu.equipWeapon=function()end
        elseif boundary=='native'then action.action={}
        elseif boundary=='generation'then h.queue.toolkitOperationGeneration=1
        elseif boundary=='menu'then for _,callback in ipairs(h.callbacks)do callback()end
        else
            local outbound=h.transfer(item,h.source);ISTimedActionQueue.add(outbound);h.complete(outbound)
        end
        h.tick();h.receipt(action,'completed');h.tick()
        assert(retained==0,'late completion revived retired own equipment intent')
    end)
end

test('a fresh menu grip survives a reset before the first receipt poll',function()
    local h=fixture(true)
    local first,second=h.item(),h.item()
    ISInventoryPaneContextMenu.OnPrimaryWeapon({first},0)
    assert(h.intent.pendingGrip(h.player,first,true,false)and h.intent.pendingGrip(h.player,first))
    -- cancelQueue advances the generation but reuses the native queue object.
    h.queue.toolkitOperationGeneration=1
    h.queue.queue={}
    assert(not h.intent.pendingGrip(h.player,first,true,false)and not h.intent.pendingGrip(h.player,first))
    ISInventoryPaneContextMenu.OnPrimaryWeapon({second},0)
    assert(h.intent.pendingGrip(h.player,second,true,false),'new request inherited a cancelled generation')
    assert(h.intent.pollOwn(h.player)and h.intent.pendingGrip(h.player,second,true,false))
    assert(not h.intent.pendingGrip(h.player,second,false,false)and not h.intent.pendingGrip(h.player,second,true,true))
    h.queue.queue={}
    assert(not h.intent.pendingGrip(h.player,second,true,false)and not h.intent.pendingGrip(h.player,second),
        'a removed action still selected a tool')
end)

test('own idle pruning never inspects unfinished queue membership',function()
    local h=fixture();local item=h.item()
    ISInventoryPaneContextMenu.OnPrimaryWeapon({item},0)
    h.queue.indexOf=function()error('own poll scanned native queue membership')end
    assert(h.intent.pollOwn(h.player))
    h.queue.queue={};assert(h.intent.pollOwn(h.player))
    assert(h.intent.pollOwn(h.player)==false,'idle unfinished observation was retained forever')
end)

if NativeActionRoot then
    test('generic native transfer observer works without Intent installation or module in SP and Host',function()
        for _,client in ipairs({false,true})do for _,withoutIntent in ipairs({false,true})do
            local h=fixture(client,true)
            local began,finished,merging,merged=0,0,0,0
            local private={}
            h.nativeMerge(function(action,context)
                merged=merged+1
                assert(context==private,'transient merge context escaped its paired listener')
            end,function()return true end,{
                merging=function()merging=merging+1;return private end,
                begin=function()began=began+1;return true end,
                finish=function()finished=finished+1 end,
            })
            assert(h.intent.status()==false)
            if withoutIntent then PZSurvivorToolkit.ActionQueueTidyIntent=nil end
            local one,two=h.item(),h.item()
            local action=h.transfer(one,h.source)
            ISTimedActionQueue.add(action);ISTimedActionQueue.add(h.transfer(two,h.source))
            if client then action:checkQueueList()end
            h.performNative(action)
            assert(one:getContainer()==h.source and two:getContainer()==h.source and #h.queue.queue==0)
            assert(began==1 and finished==1 and merging==merged and merged==(client and 2 or 1),
                'generic transfer boundaries changed without the Intent installer or live module')
        end end
    end)
    test('accepted native observation skips unnecessary guards while preserving every merge listener',function()
        local h=fixture(false,true)
        local accepted,unneeded,merging,merged=0,0,0,0
        local private={}
        h.nativeMerge(function()end,function()accepted=accepted+1;return true end)
        h.transfers.observeTransfers(function(action,context)
            assert(context==private,'skipping an unnecessary guard skipped its paired merge context')
            merged=merged+1
        end,function()unneeded=unneeded+1;error('unnecessary guard must not run')end,{
            merging=function()merging=merging+1;return private end,
        })
        for _=1,2 do
            local one,two=h.item(),h.item();local action=h.transfer(one,h.source)
            ISTimedActionQueue.add(action);ISTimedActionQueue.add(h.transfer(two,h.source))
            h.performNative(action)
            assert(one:getContainer()==h.source and two:getContainer()==h.source and #h.queue.queue==0)
        end
        assert(accepted==2 and unneeded==0 and merging==2 and merged==2,
            'any-accepted observation evaluated an unnecessary guard or suppressed an independent merge listener')
    end)
    test('generic observer preserves exact native helper invocation and nil return slots',function()
        local h=fixture(false,true)
        local calls=0
        h.beforeNativeObserve=function()
            local native=ISInventoryTransferAction.checkQueueList
            ISInventoryTransferAction.checkQueueList=function(action,...)
                assert(select('#',...)==3 and select(2,...)=='sentinel')
                calls=calls+1;native(action)
                return nil,'native result',nil,37
            end
        end
        h.nativeMerge(function()end,function()return true end)
        local item=h.item();local action=h.transfer(item,h.source)
        ISTimedActionQueue.add(action)
        local function capture(...)return {n=select('#',...),...}end
        local result=capture(action:checkQueueList(nil,'sentinel',nil))
        assert(calls==1 and result.n==4 and result[1]==nil and result[2]=='native result' and result[3]==nil and result[4]==37)
    end)
    for _,phase in ipairs({'canObserve','merging','merged','begin','finish'})do
        test('generic '..phase..' listener failure is quarantined before Intent installation',function()
            local h=fixture(false,true)
            local broken,healthy=0,0
            local fail=function()broken=broken+1;error('injected generic listener failure')end
            local events={}
            if phase~='canObserve'and phase~='merged'then events[phase]=fail end
            h.nativeMerge(phase=='merged'and fail or function()end,
                phase=='canObserve'and fail or function()return true end,events)
            h.transfers.observeTransfers(function()healthy=healthy+1 end,function()return true end)
            for _=1,2 do
                local one,two=h.item(),h.item();local action=h.transfer(one,h.source)
                ISTimedActionQueue.add(action);ISTimedActionQueue.add(h.transfer(two,h.source))
                h.performNative(action)
                assert(one:getContainer()==h.source and two:getContainer()==h.source and #h.queue.queue==0)
            end
            assert(broken==1 and healthy==2,'generic observer failure aborted or replayed native effects')
        end)
    end
    test('observer binding authenticates every factory before invoking any owner',function()
        local h=fixture(false,true);h.nativeMerge()
        local calls=0
        local trusted=function()calls=calls+1;return function()return true end end
        local forged=function()error('forged owner invoked')end
        h.transfers.observeTransfers(function()end,nil,nil,trusted)
        h.transfers.observeTransfers(function()end,nil,nil,forged)
        local action=h.transfer(h.item(),h.source)
        local binding=h.transfers.queueObserverBinding(h.nativePrevious,ISInventoryTransferAction.checkQueueList,action,
            function(factory)return factory==trusted end)
        assert(binding==nil and calls==0,'an owner ran before a later factory was authenticated')
    end)
    test('observer binding rejects late events mutation and source factory reentry',function()
        for _,mutation in ipairs({'late','events','registration','lease'})do
            local h=fixture(false,true);h.nativeMerge()
            local events={finish=function()end}
            local factory=function()
                if mutation=='events'then events.finish=function()end
                elseif mutation=='registration'then h.transfers.observeTransfers(function()end)end
                return function()
                    if mutation=='lease'then events.finish=function()end end
                    return true
                end
            end
            h.transfers.observeTransfers(function()end,nil,events,factory)
            local action=h.transfer(h.item(),h.source)
            local binding=h.transfers.queueObserverBinding(h.nativePrevious,ISInventoryTransferAction.checkQueueList,action,
                function(candidate)return candidate==factory end)
            if mutation=='late'then
                assert(type(binding)=='function'and binding({}))
                events.finish=function()end
                assert(not binding({}),'a late event replacement retained its source proof')
            elseif mutation=='lease'then
                assert(type(binding)=='function'and not binding({}),'prepared lease reentry retained stale observer bindings')
            else assert(binding==nil,'source reentry changed an already-captured observer registry')end
        end
    end)
    test('native return sequence preserves per-attempt effects across reset, stop and byte reuse',function()
        for _,client in ipairs({false,true}) do
            for _,stopNext in ipairs({false,true}) do
                local h=fixture(client);h.queueEnabled=true
                h.source.isExistYet=function()return true end
                h.source.getItemById=function(self,id)return self.items[id]end
                local obligation,merges=nil,0
                h.nativeMerge(function(action)
                    merges=merges+1;h.settlement.refreshReturn(action,obligation)
                end,function(action)return h.settlement.returnMatches(action,obligation)end)
                local lightOne,lightTwo=h.item(nil,71,'Base.Nails'),h.item(nil,72,'Base.Nails')
                local heavyOne,heavyTwo=h.item(nil,73),h.item(nil,74)
                heavyOne.weight,heavyTwo.weight=1,1
                local executor=h.transfer(lightOne,h.source)
                ISTimedActionQueue.add(executor)
                for _,item in ipairs({lightTwo,heavyOne,heavyTwo})do ISTimedActionQueue.add(h.transfer(item,h.source))end
                h.prepareNative(executor);h.queue.current=executor;executor.transactionId=1
                local native=executor.action
                h.originalOnlyID=lightOne:getID()
                if client then executor:checkQueueList()end
                local scope=h.settlement.deferred(h.player,{})
                obligation=h.settlement.obligation(h.settlement.context(scope))
                local function guard(action,member)
                    return h.valid and action==executor and action.item:getID()==(member and member.id or lightOne:getID())
                end
                for ordinal=1,3 do
                    assert(h.settlement.beginReturn(executor,obligation,guard),'native continuation must bind its own attempt')
                    if client then
                        for _,item in ipairs(executor.queueList[1].items)do h.move(item,h.source)end
                    end
                    h.lifecycle.begin(executor,'perform');executor:perform();h.lifecycle.finish(executor,'perform',true)
                    assert(executor.action==native and h.settlement.finishReturn(obligation,true))
                    local history=h.settlement.returnAttempts(obligation)
                    assert(#history==ordinal and history[ordinal].ordinal==ordinal and history[ordinal].state=='completed')
                    for _,item in ipairs(history[ordinal].items)do assert(item.state=='completed')end
                    if ordinal==1 and stopNext then
                        if client then h.txDone,h.txRejected=false,true end
                        assert(h.settlement.stopReturn(executor,obligation,guard))
                        executor:stop()
                        history=h.settlement.returnAttempts(obligation)
                        assert(#history==2 and history[1].state=='completed' and history[1].items[1].state=='completed'
                            and history[2].phase=='stop' and history[2].state==(client and 'rejected' or 'unavailable'))
                        assert(h.settlement.returnState(obligation)=='unavailable','native reset retires live capabilities')
                        assert(h.removed[#h.removed].cancel==true,'native stop must retain its transaction cancellation')
                        break
                    elseif ordinal<3 then
                        assert(h.settlement.returnState(obligation)=='waiting' and h.settlement.returnMatches(executor,obligation))
                    end
                end
                if not stopNext then
                    assert(h.settlement.returnState(obligation)=='completed' and #h.queue.queue==0)
                    local history=h.settlement.returnAttempts(obligation)
                    assert(#history==3 and history[2].transaction==history[3].transaction,
                        'reused native transaction byte must retain separate ordinals')
                    -- The Host pre-enrollment merge has no Intent listener now; only
                    -- the enrolled return attempts qualify this independent observer.
                    assert(merges>=3,'observation-only continuation must reach each enrolled native merge')
                end
            end
        end
    end)
    test('native merge observation can attach after installation without replacing its helper',function()
        local h=fixture();h.nativeMerge(function()end,function()return true end)
        local helper=ISInventoryTransferAction.checkQueueList
        local calls=0
        local observer=function(action)
            calls=calls+1
            assert(#action.queueList==1 and #action.queueList[1].items==2)
        end
        h.transfers.observeTransfers(observer);h.transfers.observeTransfers(observer)
        assert(ISInventoryTransferAction.checkQueueList==helper,'late observation must not replace pinned native helper')
        local one,two=h.item(),h.item()
        local executor=h.transfer(one,h.source)
        ISTimedActionQueue.add(executor);ISTimedActionQueue.add(h.transfer(two,h.source))
        h.performNative(executor)
        assert(calls==1,'duplicate subscription cannot duplicate observed outcomes')
    end)
    test('failed read-only merge observer cannot abort or replay native effects',function()
        local h=fixture();h.nativeMerge(function()end,function()return true end)
        local failed,healthy=0,0
        h.transfers.observeTransfers(function()failed=failed+1;error('observer failure')end)
        h.transfers.observeTransfers(function()healthy=healthy+1 end)
        for _=1,2 do
            local one,two=h.item(),h.item()
            local executor=h.transfer(one,h.source)
            ISTimedActionQueue.add(executor);ISTimedActionQueue.add(h.transfer(two,h.source))
            h.performNative(executor)
            assert(one:getContainer()==h.source and two:getContainer()==h.source and #h.queue.queue==0,
                'observer failure must preserve exact native transfers and advancement')
        end
        assert(failed==1 and healthy==2,'failed observer must stay quarantined without suppressing independent listeners')
    end)
end

test('transfer lifecycle observers run for automatic pickups without explicit UI intent',function()
    local h=fixture()
    local begins,finishes=0,0
    h.transfers.observeTransfers(function() end,nil,{
        begin=function(action) begins=begins+1;assert(action.item:getContainer()==h.source);return true end,
        finish=function(action,succeeded) finishes=finishes+1;assert(succeeded and action.item:getContainer()==h.inventory) end,
    })
    local item=h.item(h.source)
    ISTimedActionQueue.add(h.transfer(item,h.inventory));h.drain()
    assert(begins==1 and finishes==1,'automatic pickup lost the before/after native observation boundary')
end)

for _,phase in ipairs({'begin','finish'}) do
    test('failed '..phase..' transfer observer cannot stop native effects or later observers',function()
        local h=fixture()
        local broken,healthy=0,0
        h.transfers.observeTransfers(function() end,nil,{[phase]=function() broken=broken+1;error('injected read-only failure') end})
        h.transfers.observeTransfers(function() end,nil,{finish=function() healthy=healthy+1 end})
        for _=1,2 do
            local item=h.item(h.source)
            ISTimedActionQueue.add(h.transfer(item,h.inventory));h.drain()
            assert(item:getContainer()==h.inventory and #h.queue.queue==0,'observer aborted or replayed native transfer')
        end
        assert(broken==1 and healthy==2,'failed observer was not quarantined independently')
    end)
end

for _, failure in ipairs(failures) do print("FAIL tidy intent: " .. failure) end
assert(#failures == 0, tostring(#failures) .. " of " .. checked .. " tidy intent checks failed")
print("Tidy explicit intent checks passed (" .. checked .. ").")
