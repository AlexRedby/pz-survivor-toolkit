local F = require 'QueueFridgeSweep'
local preflight = require 'QueuePreflight'
local stage, since, point, origin, observed, away
local index=1
local function set(nextStage)
    stage=nextStage
    since=getTimestampMs()
end
local function enter()
    getPlayer():teleportTo(point.x+1.5,point.y+.5,point.z)
    set('observe')
end
local function leave()
    getPlayer():teleportTo(origin.x,origin.y,origin.z)
end
local function receive(module,cmd,args)
    if module~=F.module then return end
    if cmd=='placed' then
        assert(stage=='placing')
        point=args
        set('observe')
    elseif cmd=='checked' then
        assert(stage=='checking' and args.step==F.steps[index] and args.token==point.token)
        index=index+1
        local nextStep=F.steps[index]
        if nextStep=='auto-off' then enter()
        elseif nextStep=='repair' then leave();set('away')
        elseif not nextStep then
            leave()
            sendClientCommand(F.module,'cleanup',{token=point.token})
            set('cleanup')
        else
            TurnOffFridges.requestToggle(getPlayer(),assert(F.object(point)),nextStep=='off')
            set('observe')
        end
    elseif cmd=='removed' then
        assert(stage=='cleanup' and args.token==point.token)
        set('removed')
    else error('Unknown fridge fixture response') end
end
local function tick()
    if not stage or stage=='done' then return end
    local p=getPlayer()
    if not p or not p:getSquare() then return end
    if getTimestampMs()-since>60000 then
        if observed then F.emit('LAST',observed) end
        error('Timed out at '..stage..' step '..tostring(F.steps[index]))
    end
    if stage=='start' then
        assert(isClient() and isCoopHost() and p:getUsername()=='client1','Expected menu Host')
        origin={x=p:getX(),y=p:getY(),z=p:getZ()}
        set('placing')
        sendClientCommand(F.module,'setup',{})
    elseif stage=='observe' then
        local obj=F.object(point)
        if not obj then return end
        observed=F.observe(obj,F.steps[index],point,p)
        if (index==1 and observed.distance<=15) or (index>1 and observed.distance>2) then return end
        if not F.expected(observed) then return end
        F.emit('STATE',observed)
        set('checking')
        sendClientCommand(F.module,'check',{token=point.token,step=observed.step})
    elseif stage=='away' and F.distance(p,point)>15 then
        -- Simulate overlay loss outside the polling window. The object stays
        -- unplugged, no apply command or manual tick is issued on re-entry.
        local obj=assert(F.object(point))
        assert(TurnOffFridges.isUnplugged(obj))
        obj:clearOnOverlay()
        assert(not obj:getOnOverlay())
        away=F.distance(p,point)
        set('return')
    elseif stage=='return' and getTimestampMs()-since>=1000 then
        assert(F.distance(p,point)>15 and not F.observe(assert(F.object(point)),'repair',point,p).suppressed)
        F.emit('AWAY',{token=point.token,distance=away,cleared=true})
        enter()
    elseif stage=='removed' and not F.object(point)
        and not F.object({token=point.token,x=point.x,y=point.y+1,z=point.z})
        and F.distance(p,point)>15 then
        F.emit('COMPLETE',{token=point.token})
        set('done')
    end
end
local function guarded(fn,...)
    local ok,err=pcall(fn,...)
    if not ok then set('done');F.emit('FAIL',{reason=tostring(err)}) end
end
Events.OnServerCommand.Add(function(...) guarded(receive,...) end)
preflight.onGameStart(Events,function() set('start') end)
preflight.onTick(Events,function() guarded(tick) end)
