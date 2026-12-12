if not isServer() then return end
local F = require 'QueueFridgeSweep'
local player, point, cooler, generator
local index, requests = 1, 0

local function free(x,y,z)
    local s=getSquare(x,y,z)
    if s and s:isOutside() and s:isFree(false) and s:canStand()
        and s:getObjects():size()<=1 and s:getSpecialObjects():isEmpty() then return s end
end

-- Place before first approach, beyond the mod's negative-cache window.
local function place(p)
    local origin=assert(p:getSquare())
    for _,dx in ipairs({21,-21,25,-25}) do
        for dy=-12,12 do
            local x,y,z=origin:getX()+dx,origin:getY()+dy,origin:getZ()
            local s,g,near=free(x,y,z),free(x,y+1,z),free(x+1,y,z)
            if s and g and near then
                local token='sweep-'..getTimestampMs()
                local a=IsoObject.new(getCell(),s,assert(getSprite('appliances_refrigeration_01_40')))
                a:createContainersFromSpriteProperties()
                assert(a:getProperties():has('lightR'),'Expected a lit industrial refrigerator')
                -- Mark both compartments before admitting the fixture to the
                -- world. An unexplored freezer can receive loot on approach.
                for _,name in ipairs({'fridge','freezer'}) do
                    local c=assert(a:getContainerByType(name),'Missing native '..name)
                    c:setExplored(true)
                    assert(c:isEmpty(),'Expected empty new '..name)
                end
                a:getModData().SweepOwner=token
                s:AddTileObject(a)
                local gen=IsoGenerator.new(assert(instanceItem('Base.Generator')),getCell(),g)
                gen:getModData().SweepOwner=token
                gen:setCondition(100)
                gen:setFuel(15)
                gen:setActivated(true)
                -- Seed an empty auto-enabled unit without calling evaluateAuto.
                -- Only the ordinary client sweep can request this transition.
                a:transmitCompleteItemToClients()
                TurnOffFridges.setAutoUnit(a,true)
                gen:transmitModData()
                return {token=token,x=x,y=y,z=z},a,gen
            end
        end
    end
    error('No free outdoor cooler site beyond the initial window')
end

local function receive(module,cmd,p,args)
    if point and module==TurnOffFridges.MODULE and cmd=='autoeval' and p==player
        and args.x==point.x and args.y==point.y and args.z==point.z and args.index==cooler:getObjectIndex() then
        requests=requests+1
        F.emit('RECEIVED',{token=point.token,requests=requests,empty=TurnOffFridges.isUnitEmpty(cooler)})
        return
    end
    if module~=F.module then return end
    assert(p:getUsername()=='client1','Unexpected actor')
    if cmd=='setup' then
        assert(not player,'Duplicate setup')
        player=p
        point,cooler,generator=place(p)
        sendServerCommand(p,F.module,'placed',point)
        return
    end
    assert(p==player and args.token==point.token and F.object(point)==cooler,'Foreign cooler or player')
    if cmd=='check' then
        assert(args.step==F.steps[index],'Wrong transition')
        local r=F.observe(cooler,args.step,point,p)
        assert(F.expected(r),'Authoritative cooler state differs at '..args.step)
        if index>1 then assert(requests>0,'Missing native autoeval request') end
        r.requests=requests
        F.emit('STATE',r)
        index=index+1
        sendServerCommand(p,F.module,'checked',args)
    elseif cmd=='cleanup' then
        assert(index==#F.steps+1 and generator:getModData().SweepOwner==point.token,'Incomplete sequence')
        generator:setActivated(false)
        for _,obj in ipairs({cooler,generator}) do
            assert(obj:getModData().SweepOwner==point.token and obj:getObjectIndex()>=0,'Unexpected cleanup owner')
            obj:getSquare():transmitRemoveItemFromSquare(obj)
            if obj:getObjectIndex()>=0 then obj:removeFromWorld();obj:removeFromSquare() end
            assert(obj:getObjectIndex()<0,'Fixture object retained')
        end
        F.emit('COMPLETE',{token=point.token})
        sendServerCommand(p,F.module,'removed',point)
        point=nil
    else error('Unknown fridge fixture command') end
end
Events.OnClientCommand.Add(function(...)
    local ok,err=pcall(receive,...)
    if not ok then F.emit('FAIL',{reason=tostring(err)}) end
end)
