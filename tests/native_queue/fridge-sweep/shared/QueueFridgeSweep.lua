-- Read native state on both sides. Never call the sweep or a light helper.
local F = {module='QueueFridgeSweep', steps={'armed','auto-off','on','off','repair','restored'}}
local JSON = require 'QueueHealthEvents'
function F.emit(event, fields)
    fields.role = isServer() and 'server' or 'client'
    print('[FRIDGE_SWEEP] '..event..' '..JSON.encode(fields))
end

function F.object(point)
    local sq = getSquare(point.x,point.y,point.z)
    if not sq then return end
    for i=0,sq:getObjects():size()-1 do
        local obj = sq:getObjects():get(i)
        if obj:hasModData() and obj:getModData().SweepOwner==point.token then return obj end
    end
end

function F.distance(player, point)
    return math.max(math.abs(math.floor(player:getX())-point.x), math.abs(math.floor(player:getY())-point.y))
end

function F.observe(obj, step, point, player)
    local c = obj:getContainerByType('fridge') or obj:getContainerByType('fridgeoff')
    local freezer=obj:getContainerByType('freezer') or obj:getContainerByType('freezeroff')
    assert(c and freezer and c:getCustomTemperature()<=0, 'Expected both native compartments')
    local empty=TurnOffFridges.isUnitEmpty(obj)
    if not empty or not c:isEmpty() or not freezer:isEmpty() then
        F.emit('CONTENTS',{step=step,empty=empty,fridge=c:getItems():size(),freezer=freezer:getItems():size()})
        error('Both compartments must be empty')
    end
    local r = {step=step,token=point.token,index=obj:getObjectIndex(),sprite=obj:getSprite():getName(),
        distance=F.distance(player,point),kind=c:getType(),freezer=freezer:getType(),empty=empty,temperature=c:getTemperature(),
        auto=TurnOffFridges.isAuto(obj),powered=c:isPowered()}
    if not isServer() then
        local overlay = obj:getOnOverlay()
        local lamp = obj:getLightSource() or getCell():getLightSourceAt(point.x,point.y,point.z)
        r.suppressed = overlay~=nil and overlay:getScaleX()==0
        r.radius = lamp and lamp:getRadius() or 0
        r.active = lamp~=nil and lamp:isActive()
    end
    return r
end

function F.expected(r)
    if r.auto~=(r.step=='armed' or r.step=='auto-off') then return false end
    local off = r.step=='off' or r.step=='auto-off' or r.step=='repair'
    if r.freezer~=(off and 'freezeroff' or 'freezer') then return false end
    if off then
        return r.kind=='fridgeoff' and r.temperature==1
            and (isServer() or (r.suppressed and r.radius==0))
    end
    return r.kind=='fridge' and r.powered and r.temperature>0 and r.temperature<1
        and (isServer() or (not r.suppressed and (r.step=='armed' or (r.radius>0 and r.active))))
end
return F
