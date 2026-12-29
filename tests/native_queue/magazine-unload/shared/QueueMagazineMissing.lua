local Missing = {}
local F = require 'QueueMagazineUnload'
local Placement = require 'QueueEnergyPlacement'
local JSON = require 'QueueHealthEvents'
local MODULE = 'MagazineMissingTest'
local names = {'front', 'target', 'tail'}

local function raw(event, value)
    print('[MAGAZINE_UNLOAD] '..event..' '..JSON.encode(value))
end

local function withdraw(state)
    local before = F.snapshot(state)
    local paid = state.input.magazines.front.loaded - before.magazines.front.loaded
    if paid < 1 or before.looseUnits ~= state.input.looseUnits + paid then return end
    assert(before.magazines.front.loaded > 0, 'A finished before authoritative withdrawal')
    local player, target = state.player, state.items.target
    local root = player:getInventory()
    local seed = state.ids.magazines.target
    assert(not state.withdrawn and root:getItemWithID(seed.id)==target and target:getContainer()==root
        and not player:isEquipped(target) and target:getCurrentAmmoCount()==seed.loaded, 'B is not the exact untouched input')
    root:Remove(target)
    assert(not root:containsID(seed.id), 'B survived native inventory removal')
    if isServer() then sendRemoveItemFromContainer(root,target) end
    state.withdrawn = {case='bulk', target=seed.id, loaded=seed.loaded, paid=paid, before=before}
    raw('WITHDRAWN',state.withdrawn)
    return state.withdrawn
end

local function final(state)
    local result = F.snapshot(state)
    local tail = state.ids.mode=='toolkit' and 0 or state.ids.magazines.tail.loaded
    if not result.magazines.target.present and result.magazines.front.loaded==0
        and result.magazines.tail.loaded==tail then return result end
end

function Missing.server(config)
    if not isServer() then return end
    local state, pending
    local function fail(player, message)
        pending = nil
        print('[QUEUE_TEST] FAIL magazine-unload '..tostring(message))
        sendServerCommand(player,MODULE,'Failed',{message=tostring(message)})
    end
    Events.OnClientCommand.Add(function(module,command,player,args)
        if module~=MODULE then return end
        local ok, message = pcall(function()
            assert(player:getUsername()=='client1' and args.case=='bulk' and not pending, 'unexpected magazine loss request')
            if command=='Prepare' then
                assert(not state and args.proof.mode=='local' and args.proof.centered and args.proof.centers==1)
                local target = Placement.target(args.placement)
                pending = {player=player,command=command,target=target,arrival=Placement.observeCentered(player,target)}
            else
                assert(state and state.player==player)
                assert(command=='Withdraw' and not state.withdrawn or command=='Verify' and state.withdrawn)
                pending = {player=player,command=command}
            end
            pending.since = getTimestampMs()
        end)
        if not ok then fail(player,message) end
    end)
    require('QueuePreflight').onTick(Events,function()
        if not pending then return end
        local player = pending.player
        local ok, message = pcall(function()
            assert(getTimestampMs()-pending.since < 20000, 'authority timed out in '..pending.command)
            local event, value
            if pending.command=='Prepare' then
                local proof = Placement.poll(pending.arrival)
                if not proof then return end
                state = F.prepare(player,'bulk',config.mode,pending.target,proof)
                event, value = 'PREPARED', state.ids
                raw(event,value)
            elseif pending.command=='Withdraw' then
                event, value = 'WITHDRAWN', withdraw(state)
            else
                event, value = 'VERIFIED', final(state)
                if value then raw(event,value) end
            end
            if not value then return end
            pending = nil
            sendServerCommand(player,MODULE,event,value)
        end)
        if not ok then fail(player,message) end
    end)
end

function Missing.client(config)
    require 'PZSurvivorToolkit/ActionQueuePanel'
    require 'PZSurvivorToolkit/BulkFirearms'
    require 'TimedActions/ISUnloadBulletsFromMagazine'
    local Toolkit = PZSurvivorToolkit
    local enabled = config.mode=='toolkit'
    local class = ISUnloadBulletsFromMagazine
    local callbacks = {}
    for _,name in ipairs({'new','isValid','start','update','stop','perform','complete','animEvent','serverStart','serverStop'}) do
        callbacks[name] = class[name]
    end
    local tracks, bindings, actions, rows = {}, {}, {}, {}
    assert(Toolkit.ActionQueueLifecycle.registerObserver('magazine-loss-observation',F.lifecycleObserver(function()return tracks end,
        {ISUnloadBulletsFromMagazine=callbacks},bindings)))
    local phase, started, done = 'prepare', false, false
    local startedAt, state, authority, ids, removed, verified, placement, arrival, proof, absence, quiet
    local function fail(message)
        if done then return end
        done = true
        print('[QUEUE_TEST] FAIL magazine-unload '..phase..' '..tostring(message))
    end
    local function emit(event, value)
        value.suite,value.event,value.actor,value.kind,value.mode = 'magazine-unload',event,'client1',config.kind,config.mode
        JSON.emit(value)
    end
    local function request(command,player)
        if isClient() then
            sendClientCommand(MODULE,command,{case='bulk',placement=placement,proof=proof})
        elseif command=='Prepare' then
            authority = F.prepare(player,'bulk',config.mode,placement,proof)
            ids = authority.ids
            raw('PREPARED',ids)
        elseif command=='Withdraw' then
            phase = 'withdrawing'
        else
            verified = final(authority)
            if verified then raw('VERIFIED',verified) end
        end
    end
    local function queueActions(player)
        local add = ISTimedActionQueue.add
        local bulk = Toolkit.BulkFirearms
        local selected = {}
        for _, name in ipairs(names) do selected[#selected+1] = state.items[name] end
        ISTimedActionQueue.add = function(action)
            local position = #rows+1
            local name, item = names[position], selected[position]
            assert(name and action.Type==class.Type and action.magazine==item and action.maxTime==-1)
            local guard = F.ownStartGuard(action)
            local owned, id = bulk.magazineUnloadBinding(action,guard)
            assert(owned and id==item:getID() and not action.action and action.ammoCountStart==nil)
            local row = {name=name,item=id,callbacksUntouched=true,lifecycle={}}
            actions[position], rows[position], tracks[action] = action, row, row
            bindings[action] = {isValidStart=guard}
            return add(action)
        end
        local ok,result = pcall(function()
            local entries = assert(bulk.unloadEntries(player,selected))
            assert(#entries==3)
            return bulk.queueUnload(player,entries)
        end)
        ISTimedActionQueue.add = add
        assert(ok and result==3 and #rows==3,tostring(result))
    end
    Events.OnServerCommand.Add(function(module,event,value)
        if done or module~=MODULE then return end
        if event=='Failed' then fail(value.message)
        elseif event=='PREPARED' then ids=value
        elseif event=='WITHDRAWN' then removed=value
        elseif event=='VERIFIED' then verified=value end
    end)
    local Preflight = require 'QueuePreflight'
    Preflight.onGameStart(Events,function()started=true;startedAt=getTimestampMs()end)
    Preflight.onTick(Events,function()
        if not started or done then return end
        local ok,message = pcall(function()
            local player = getPlayer()
            if not player or not player:getSquare() or not isIngameState() then return end
            if isClient()~=(config.kind=='mp') or isClient() and player:getOnlineID()<0 then return end
            local now = getTimestampMs()
            assert(now-startedAt<120000,'timeout')
            local queue = ISTimedActionQueue.getTimedActionQueue(player)
            local idle = #queue.queue==0 and not player:hasTimedActions()
            if phase=='prepare' then
                assert(idle and F.noP4() and not player:isTimedActionInstant())
                if not arrival then
                    local options=PZAPI.ModOptions:getOptions('PZSurvivorToolkit')
                    options:getOption('ActionQueue'):setValue(enabled)
                    options:getOption('BulkUnload'):setValue(true)
                    assert(Toolkit.Settings.actionQueue()==enabled and Toolkit.Settings.bulkUnload())
                    local installed=Toolkit.ActionQueueMagazine.install()
                    assert(not enabled or installed,'magazine binding unavailable')
                    getCore():setOptionPauseOnFocusloss(false)
                    getCore():setOptionAutoDrink(false)
                    player:setGodMod(true);player:setGhostMode(true);player:setAutoDrink(false)
                    if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false) end
                    emit('setup',{cases={'bulk'},queueEnabled=enabled,adapterInstalled=installed,unloadMissingPending=true})
                    placement=Placement.choose(player)
                    arrival=Placement.beginCentered(player,placement)
                end
                proof=Placement.poll(arrival)
                if proof then
                    phase='prepared'
                    raw('CLIENT_PLACEMENT',{case='bulk',proof=proof})
                    request('Prepare',player)
                end
            elseif phase=='prepared' and ids then
                state=F.resolve(player,ids)
                if not state then return end
                state.input=assert(F.baseline(state))
                queueActions(player)
                phase='queued'
            elseif phase=='queued' and actions[1].ammoCountStart then
                assert(queue.queue[1]==actions[1] and queue.queue[2]==actions[2] and queue.queue[3]==actions[3]
                    and #queue.queue==3 and not actions[2].action and not actions[3].action, 'missing initial A/B/C order')
                phase='withdrawing'
                request('Withdraw',player)
            elseif phase=='withdrawing' then
                if not isClient() and not removed then removed=withdraw(authority) end
                if not removed or player:getInventory():containsID(ids.magazines.target.id) then return end
                assert(queue.current==actions[1] and queue.queue[1]==actions[1] and queue.queue[2]==actions[2]
                    and queue.queue[3]==actions[3] and #queue.queue==3
                    and not actions[2].action and not actions[3].action and #rows[2].lifecycle==0 and #rows[3].lifecycle==0,
                    'B absence was not observed before admission')
                assert(removed.target==ids.magazines.target.id and removed.paid>=1)
                absence={front=rows[1].item,target=rows[2].item,tail=rows[3].item,targetPending=true,tailPending=true,
                    targetAbsent=not player:getInventory():getItemById(removed.target)}
                assert(absence.targetAbsent)
                raw('PENDING_ABSENCE',absence)
                phase='running'
            elseif phase=='running' and idle then
                assert(not actions[2].action and #rows[2].lifecycle==0,'B entered the native lifecycle')
                if not final(state) then quiet=nil;return end
                quiet=quiet or now
                if now-quiet>=1000 then phase='verified';request('Verify',player) end
            elseif phase=='verified' and verified then
                local client=assert(final(state))
                emit('case',{id='bulk',status='passed',ids=ids,clientPlacement=proof,input=state.input,withdrawn=removed,
                    absence=absence,client=client,server=verified,commands=rows,queueIdle=idle,settleMilliseconds=now-quiet})
                emit('complete',{cases={'bulk'},performed=1,failed=0,skipped=0})
                raw('COMPLETE',{cases={'bulk'}});done=true
            end
        end)
        if not ok then fail(message) end
    end)
end
return Missing
