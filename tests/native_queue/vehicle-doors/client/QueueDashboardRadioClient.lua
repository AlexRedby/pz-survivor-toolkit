local F = require 'QueueDashboardRadio'
local Proof = require 'PZSurvivorToolkit/SourceProof'
local C = {}
local stage, ids, acknowledged, body, progress, stopped, tailProgress, stopAt
local vehicle, panel
local deadline, failed
local bodyType='PZSTVehicleRadioMediaAction'

local function checkpoint(player, name, row)
    F.log('OWNER',{phase=name,state=row})
    if isClient() then sendClientCommand(F.module,name,{})
    else F.log('AUTHORITY',{phase=name,state=row}); acknowledged=name end
end

local function menu(player, id, removes)
    assert(Proof.closure(panel.onClickRadioLoadDisk,'Z_PatchVehicleDashboard_RadioPremium.lua'),
        'native Realistic Dash menu unavailable')
    panel:onClickRadioLoadDisk()
    local context=getPlayerContextMenu(player:getPlayerNum())
    local selected
    for _,option in ipairs(context.options) do
        local item=option.param1
        if option.target==panel then
            if option.onSelect==ISVehicleDashboard._radioAddMediaAux then
                assert(item:getID()~=ids.spareId,'the native menu unexpectedly offered the bag disc')
                if not removes and item:getID()==id then selected=option end
            elseif removes and option.onSelect==ISVehicleDashboard._radioRemoveMedia then selected=option end
        end
    end
    assert(selected,'native radio option missing')
    context:hideAndChildren()
    selected.onSelect(selected.target,selected.param1)
    local queue=ISTimedActionQueue.getTimedActionQueue(player)
    body=assert(queue.queue[1],'radio menu queued no action')
    assert(#queue.queue==1 and body.Type==bodyType and body.isRemove==removes
        and body.part==vehicle:getPartById('Radio') and body.radioId==ids.radioId
        and body.discId==id and body.mediaIndex==ids.index,'wrong native radio queue action')
    F.log('ACTION',{phase=stage,type=body.Type,radioId=body.radioId,discId=body.discId,
        index=body.mediaIndex,remove=body.isRemove,duration=body.maxTime})
    progress=false
end

local function tick()
    local player=getPlayer()
    if not player or not player:getSquare() or isClient() and player:getOnlineID()<0 then return end
    local now=getTimestampMs()
    deadline=deadline or now+65000
    assert(now<deadline,'radio timeout at '..tostring(stage))
    if not stage then
        assert(not getActivatedMods():contains('P4TidyUpMeister') and not player:isTimedActionInstant())
        player:setAutoDrink(false);getCore():setOptionAutoDrink(false)
        if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:onClose() end
        stage='seed'
        if isClient() then sendClientCommand(F.module,'prepare',{})
        else ids=F.seed(player); F.log('SEED',ids) end
        return
    end
    if not ids then return end
    local row=F.snapshot(player,ids)
    if not row then return end
    local queue=ISTimedActionQueue.getTimedActionQueue(player)
    local idle=#queue.queue==0 and not player:hasTimedActions()
    if stage=='seed' then
        vehicle=assert(F.vehicle(ids))
        vehicle:enter(0,player)
        vehicle:setCharacterPosition(player,0,'inside')
        vehicle:transmitCharacterPosition(0,'inside')
        triggerEvent('OnEnterVehicle',player)
        panel=assert(getPlayerVehicleDashboard(player:getPlayerNum()))
        panel:setVehicle(vehicle)
        stage='seat'
    elseif stage=='seat' and row.occupied and row.originalPresent and row.bagWorn then
        checkpoint(player,'ready',row)
        stage='ready'
    elseif stage=='ready' and acknowledged=='ready' then
        stage='insert'
        menu(player,ids.discId,false)
        player:getStats():set(CharacterStat.THIRST,.8)
        player:getMoodles():Update()
        if isClient() then syncPlayerStats(player,SyncPlayerStatsPacket.getBitMaskForStat(CharacterStat.THIRST)) end
        ISInventoryPaneContextMenu.onDrinkFluid(assert(player:getInventory():getItemWithID(ids.tailId)),1,player)
    elseif stage=='insert' or stage=='eject' or stage=='stop' then
        if queue.current==body and body.action and body:isStarted() and body:getJobDelta()>0 then
            progress=true
            if stage=='stop' and not stopped and body:getJobDelta()>.12 then
                stopped=now
                stopAt=body:getJobDelta()
                body:forceStop()
            end
        end
        local current=queue.current
        if stage=='insert' and current and current.Type=='ISDrinkFluidAction' and current.action
            and current:isStarted() and current:getJobDelta()>0 then tailProgress=true end
        if not idle then return end
        if stage=='insert' and row.hasMedia and not row.originalPresent and row.water==0 then
            assert(progress and tailProgress,'insert or independent tail did not progress')
            checkpoint(player,stage,row); stage='inserted'
        elseif stage=='eject' and not row.hasMedia and #row.discs==1 then
            assert(progress,'ejection did not progress')
            checkpoint(player,stage,row); stage='ejected'
        elseif stage=='stop' and stopped and now-stopped>1200 then
            F.log('STOP',{progress=stopAt})
            checkpoint(player,stage,row); stage='stopped'
        end
    elseif stage=='inserted' and acknowledged=='insert' then
        stage='eject'; menu(player,0,true)
    elseif stage=='ejected' and acknowledged=='eject' then
        stage='stop'; menu(player,row.discs[1].id,false)
    elseif stage=='stopped' and acknowledged=='stop' then
        F.log('COMPLETE',{case='dashboard-radio-media'}); stage='done'
    end
end

function C.start()
    Events.OnServerCommand.Add(function(module, name, args)
        if module~=F.module then return end
        if name=='seed' then ids=args; F.log('SEED',args)
        elseif name=='verified' then acknowledged=args.phase
        elseif name=='failed' then failed=true; F.log('FAIL',args) end
    end)
    require('QueuePreflight').onTick(Events,function()
        if failed or stage=='done' or not isIngameState() then return end
        local ok,reason=pcall(tick)
        if not ok then failed=true; F.log('FAIL',{stage=stage,error=tostring(reason)}) end
    end)
end

return C
