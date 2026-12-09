local F = require 'QueueDashboardRadio'
local Proof = require 'PZSurvivorToolkit/SourceProof'
local C = {}
local stage, ids, acknowledged, body, progress, stopped, stopAt, tailProgress
local vehicle, panel, baseline, submitted, manual
local deadline, failed, settledAt
local peerSources = {}
local bodyType='PZSTVehicleRadioMediaAction'
local cases = {'insert','stop-eject','eject','stop-insert','manual-insert'}
local ordinal = 1

local function ui()
    local device=vehicle:getPartById('Radio'):getDeviceData()
    return {source=panel.__radioSource or false,shared=panel:_ydGetSharedRadioSource() or false,
        cache=panel.__radioMediaNameCache or false,left=panel.__radioTextLeft or '',
        middle=panel.__radioTextMid or '',right=panel.__radioTextRight or '',
        loaded=panel:_radioGetLoadedMediaName(device) or false,
        powered=panel:_radioCanOperate(device)==true,peerCount=#peerSources}
end

local function sameBefore(row)
    for _,key in ipairs({'source','shared','cache','middle','right','peerCount'}) do
        assert(row[key]==baseline[key],'premature radio '..key..' at '..tostring(stage))
    end
end

local function checkpoint(player, name, row)
    F.log('UI',{phase=name,state=ui()})
    F.log('OWNER',{phase=name,state=row})
    if isClient() then sendClientCommand(F.module,name,{})
    else F.log('AUTHORITY',{phase=name,state=row}); acknowledged=name end
end

local function menu(player, id, removes)
    assert(Proof.closure(panel.onClickRadioLoadDisk,'Z_PatchVehicleDashboard_RadioPremium.lua'),
        'native Realistic Dash menu unavailable')
    baseline=ui()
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
    sameBefore(ui())
    F.log('SUBMIT',{phase=stage,state=ui()})
    F.log('ACTION',{phase=stage,type=body.Type,radioId=body.radioId,discId=body.discId,
        index=body.mediaIndex,remove=body.isRemove,duration=body.maxTime})
    progress,stopped,stopAt,submitted,manual,settledAt=false,nil,nil,true,false,nil
end

local function expectedSource()
    if stage=='insert' or stage=='stop-eject' then return 'cd' end
    return 'radio'
end

local function tick()
    local player=getPlayer()
    if not player or not player:getSquare() or isClient() and player:getOnlineID()<0 then return end
    local now=getTimestampMs()
    deadline=deadline or now+110000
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
    elseif stage=='seat' and row.occupied and row.originalPresent and row.bagWorn and idle then
        local device=vehicle:getPartById('Radio'):getDeviceData()
        assert(panel:_radioHasPower(device),'native vehicle radio has no power')
        if not device:getIsTurnedOn() then panel:onClickRadioPowerBasic();return end
        panel:_ydBroadcastRadioSource('radio')
        stage='power'
    elseif stage=='power' and idle and ui().powered and ui().source=='radio'
        and ui().shared=='radio' and ui().right~='' and (not isClient() or #peerSources==1) then
        checkpoint(player,'ready',row);stage='waiting'
    elseif stage=='waiting' and acknowledged==(ordinal==1 and 'ready' or cases[ordinal-1]) then
        if ordinal>#cases then F.log('COMPLETE',{case='dashboard-radio-media'});stage='done';return end
        stage=cases[ordinal]
        menu(player,(stage=='eject' or stage=='stop-eject') and 0 or row.discs[1].id,
            stage=='eject' or stage=='stop-eject')
        if stage=='insert' then
            player:getStats():set(CharacterStat.THIRST,.8);player:getMoodles():Update()
            if isClient() then syncPlayerStats(player,SyncPlayerStatsPacket.getBitMaskForStat(CharacterStat.THIRST)) end
            ISInventoryPaneContextMenu.onDrinkFluid(assert(player:getInventory():getItemWithID(ids.tailId)),1,player)
        end
    elseif submitted then
        if queue.current==body and body.action and body:isStarted() and body:getJobDelta()>.12 and not progress then
            sameBefore(ui());progress=true
            F.log('ACTIVE',{phase=stage,progress=body:getJobDelta(),state=ui()})
            if stage=='stop-insert' or stage=='stop-eject' then
                stopped=now;stopAt=body:getJobDelta();body:forceStop()
            elseif stage=='manual-insert' then
                assert(Proof.closure(panel.onClickRadioSrc,'Z_PatchVehicleDashboard_RadioPremium.lua'),
                    'native manual radio source callback unavailable')
                panel:onClickRadioSrc();panel:onClickRadioSrc();manual=true
                assert(panel.__radioSource=='radio' and panel:_ydGetSharedRadioSource()=='radio',
                    'native manual source callback did not return to radio')
                F.log('MANUAL',{phase=stage,state=ui()})
            end
        end
        local current=queue.current
        if stage=='insert' and current and current.Type=='ISDrinkFluidAction' and current.action
            and current:isStarted() and current:getJobDelta()>0 then tailProgress=true end
        if not idle or not progress then return end
        if stopped then
            if now-stopped<1200 then return end
            sameBefore(ui())
            F.log('STOP',{phase=stage,progress=stopAt})
        else
            if (stage=='eject' and row.hasMedia) or (stage~='eject' and not row.hasMedia) then return end
            local display=ui()
            local expected=expectedSource()
            if display.source~=expected or display.shared~=expected or not display.powered then return end
            if expected=='cd' and (display.right~='CD' or display.cache~=ids.name or not display.loaded) then return end
            if expected=='radio' and (display.right=='' or display.right=='CD') then return end
            if display.cache~=(stage~='eject' and ids.name or false) then return end
            if isClient() and #peerSources~=baseline.peerCount+(manual and 2 or 1) then return end
            settledAt=settledAt or now
            if now-settledAt<1200 then return end
            if stage=='insert' then assert(tailProgress and row.water==0,'independent tail did not progress') end
        end
        checkpoint(player,stage,row)
        ordinal=ordinal+1;submitted=false;stage='waiting'
    end
end

function C.start()
    Events.OnServerCommand.Add(function(module, name, args)
        if module=='RealisticDash' and name=='SetRadioSource' and ids and tonumber(args.vid)==ids.vehicleId then
            peerSources[#peerSources+1]=args.src
            F.log('PEER',{vehicleId=tonumber(args.vid),source=args.src})
        end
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
