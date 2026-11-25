-- Run the installed VRO staging, repair and server callbacks. Holding the
-- command between perform() and dispatch lets the inventory change as on Host.
if not (VROCoreSource and VRONearbySource and VRODoFixSource and VROCommandSource and VRORecipesSource) then
    if TestCoverage then TestCoverage('source-contract', 'skipped', 'Vehicle Repair Overhaul sources required') end
    return
end

local function list(items)
    return {size=function() return #items end, get=function(_, i) return items[i+1] end,
        isEmpty=function() return #items==0 end, add=function(_, it) items[#items+1]=it end}
end

local function container()
    local c = {items={}}
    function c:getItems() return list(self.items) end
    function c:AddItem(it) self.items[#self.items+1]=it; it.container=self end
    function c:Remove(it)
        for i, other in ipairs(self.items) do
            if other==it then table.remove(self.items, i); it.container=nil; return end
        end
    end
    function c:getAllTypeRecurse(kind, found)
        for _, it in ipairs(self.items) do
            if it.kind==kind then found:add(it) end
            if it.inventory then it.inventory:getAllTypeRecurse(kind, found) end
        end
    end
    return c
end

local function item(id, kind, location, uses)
    local it = {id=id, kind=kind, uses=uses, condition=25, repairs=0}
    function it:getID() return self.id end
    function it:getFullType() return self.kind end
    function it:getContainer() return self.container end
    function it:getInventory() return self.inventory end
    function it:getCurrentUses() return self.uses end
    function it:Use() assert(self.uses>0); self.uses=self.uses-1 end
    function it:getCondition() return self.condition end
    function it:setCondition(value) self.condition=value end
    function it:getHaveBeenRepaired() return self.repairs end
    function it:setHaveBeenRepaired(value) self.repairs=value end
    location:AddItem(it)
    return it
end

local function run(refuse)
    local root, shelf, pouch = container(), container(), container()
    local actor = {getInventory=function() return root end, getPrimaryHandItem=function() end,
        getSecondaryHandItem=function() end, getPerkLevel=function() return 3 end}
    item(1,'Base.Bag',root).inventory = pouch
    local chosen = item(3,'Base.DuctTape',shelf,6)
    local otherTank = item(4,'Base.BigGasTank1',root)
    local target = item(5,'Base.BigGasTank1',root)
    otherTank.condition=5
    local queued, request, dispatch = {}, nil, nil
    local base = {derive=function() return {} end,
        new=function(class) return setmetatable({}, {__index=class}) end,
        perform=function(action) action.finished=true end}
    local env = setmetatable({
        ISBaseTimedAction=base, ArrayList={new=function() return list({}) end},
        instanceof=function(it, name) return name=='DrainableComboItem' and it.uses~=nil end,
        ISTimedActionQueue={add=function(row) queued[#queued+1]=row end},
        ISInventoryTransferAction={new=function(_, who, it, src, dst)
            assert(who==actor)
            return {item=it,source=src,destination=dst}
        end},
        isClient=function() return false end, getDebug=function() return false end,
        Events={OnClientCommand={Add=function(handler) dispatch=handler end}},
        Perks={Mechanics='Mechanics'}, ZombRand=function() return 99 end, addXp=function() end,
        getText=function(key) return key end,
        sendClientCommand=function(who, module, command, args)
            assert(who==actor and not request)
            request={module,command,args}
        end,
    }, {__index=_G})
    env._G=env
    env.require=function(name) if name=='VRO/Core' then return assert(env.VRO) end end
    local function loadSource(source, name)
        local chunk=assert(loadstring(source,'@'..name))
        return setfenv(chunk,env)()
    end
    loadSource(VROCoreSource,'VRO/Core.lua')
    local nearby=loadSource(VRONearbySource,'VRO_NearbyInventory.lua')
    loadSource(VRODoFixSource,'TimedActions/VRO_DoFixAction.lua')
    loadSource(VROCommandSource,'VRO_VehicleCommands.lua')
    local fixing, fixer, index
    for _, recipe in ipairs(loadSource(VRORecipesSource,'VRO_Recipes.lua').recipes) do
        if recipe.name=='Fix Gas Tank' then
            fixing=recipe
            for i, entry in ipairs(recipe.fixers) do
                if entry.item==chosen.kind then fixer,index=entry,i end
            end
        end
    end
    assert(fixer and fixer.uses==4, 'review the installed gas-tank recipe')
    local square={}
    square.getX=function() return 0 end
    square.getY,square.getZ=square.getX,square.getX
    square.getObjects=function() return list({{getContainer=function() return shelf end}}) end
    actor.getSquare=function() return square end
    env.getCell=function() return {getGridSquare=function(_,x,y)
        if x==0 and y==0 then return square end
    end} end
    local candidates=list({})
    nearby.getEffectiveInventory(actor):getAllTypeRecurse(fixer.item,candidates)
    assert(candidates:isEmpty(), 'nearby selection must respect the disabled setting')
    env.VRO.UseNearbyContainers=function() return true end
    nearby.getEffectiveInventory(actor):getAllTypeRecurse(fixer.item,candidates)
    assert(candidates:size()==1 and candidates:get(0)==chosen)
    local bundle={{item=candidates:get(0),takeUses=fixer.uses}}
    assert(nearby.stageBundlesThen(actor, {bundle}, function()
        queued[#queued+1]=env.VRO.DoFixAction:new{character=actor, brokenItem=target,
            fixing=fixing,fixer=fixer,fixerIndex=index,fixerBundle=bundle,jobType='Repair'}
    end))
    assert(#queued==2 and queued[1].item==chosen and queued[1].source==shelf and queued[1].destination==root)
    shelf:Remove(chosen)
    root:AddItem(chosen)
    -- Another roll reaches the carried bag after selection. The server sees
    -- it before the staged roll during recursive traversal.
    local spare = item(2,'Base.DuctTape',pouch,3)
    queued[2]:perform()
    assert(queued[2].finished and request and request[1]=='VRO_vehicle' and request[2]=='doFixInventory')
    assert(request[3].itemId==target.id and request[3].consumeMap[chosen.kind]==4)
    assert(target.condition==25 and chosen.uses==6 and spare.uses==3, 'client perform paid for or applied the repair')
    if refuse then
        root:Remove(chosen)
        shelf:AddItem(chosen)
    end
    dispatch(request[1],request[2],actor,request[3])
    assert(otherTank.condition==5)
    if refuse then
        local ready=false
        assert(nearby.stageBundlesThen(actor, {{{item=spare,takeUses=1}}}, function() ready=true end))
        assert(ready and #queued==2, 'material in a carried bag unexpectedly required a pickup')
        assert(target.condition==25 and target.repairs==0 and chosen.uses==6 and spare.uses==3,
            'returning the staged material too early must make this underfunded repair fail')
    else
        assert(target.condition>25 and target.repairs==1 and spare.container==nil and chosen.uses==5,
            'the server must debit four uses across its recursive inventory, not necessarily from the selected roll')
    end
end

run(false)
run(true)
if TestCoverage then TestCoverage('source-contract','passed') end
print('PASS VRO gas tank: exact repair target, recursive material debit, server refusal after early return')
