require 'TimedActions/Animals/ISMilkAnimal'
local Proof=require 'PZSurvivorToolkit/SourceProof'
local C={}

local function find(menu,s,callback)
    local found
    for _,option in ipairs(menu.options)do
        if option.target==s.animal and option.onSelect==callback and option.param1==s.player
                and option.param2==s.bucket and option.param3==false then
            assert(not found,'duplicate milking menu entry')
            found=option
        end
        if option.subOption then
            local nested=find(menu:getSubMenu(option.subOption),s,callback)
            if nested then assert(not found,'duplicate milking submenu');found=nested end
        end
    end
    return found
end

function C.open(s)
    local p,a=s.player,s.animal
    local callback=AnimalContextMenu.onMilkAnimal
    assert(Proof.matches('media/lua/client/ISUI/Animal/ISAnimalContextMenu.lua',767223807,nil,true)
        and Proof.matches('media/lua/shared/TimedActions/Animals/ISMilkAnimal.lua',3546415858,nil,true)
        and Proof.closure(callback,'ISAnimalContextMenu.lua'),'unexpected native milking source')
    local menu=ISContextMenu.get(p:getPlayerNum(),0,0)
    AnimalContextMenu.doMenu(p:getPlayerNum(),menu,a,false)
    local option=assert(find(menu,s,callback),'no exact native milking menu entry')
    assert(not option.notAvailable and not p:hasFullInventory(),'milking disabled')
    assert(not s.menu and not s.bucket:getFluidContainer():isFull(),'milking offer lacks free capacity')
    s.menu=menu
    s.option=option
end

function C.enqueue(s)
    if s.ids.case~='milk-no-room' then C.open(s)end
    local p,a=s.player,s.animal
    local menu,option=s.menu,s.option
    assert(option and option==find(menu,s,AnimalContextMenu.onMilkAnimal),'milking option changed')
    if not isClient()then a:getBehavior():setBlockMovement(false)end
    s.actions={}
    option.onSelect(option.target,option.param1,option.param2,option.param3)
    menu:hideAndChildren()
    s.menu,s.option=nil,nil
    local actions=ISTimedActionQueue.getTimedActionQueue(p).queue
    assert(#actions==2 and getmetatable(actions[1])==ISWalkToTimedActionF,'unexpected milking approach')
    s.approach=actions[1]
    local body=actions[2]
    assert(body and getmetatable(body)==ISMilkAnimal and body.animal==a and body.character==p
        and body.bucket==s.bucket and body.all==false and body.maxTime==-1 and body.timePerLiter==40,
        'native milking inputs changed')
    return body
end

-- Observe even foreign or repeated starts. A full vessel can mask a second
-- attempt if the only evidence is the final amount of milk.
function C.started(s,action)
    if action.character==s.player then s.actions[#s.actions+1]=action end
end

function C.verifyStarts(s,body,reader)
    local actions=s.actions
    assert(#actions==3 and actions[1]==s.approach and actions[2]==body and actions[3]==reader,
        'unexpected action or repeated start in the milking queue')
    return {case=s.ids.case,walk=actions[1].Type,body=actions[2].Type,reader=actions[3].Type}
end

return C
