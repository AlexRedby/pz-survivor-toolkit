-- Exercise the installed milk/update/stop callbacks and the real queue.
-- These doubles use exact representable volumes. The native fixture checks
-- Java's float32 rounding, the real inventory and the Host wire separately.
return function(setup)
local function list(t)
    return {size=function() return #t end, get=function(_,i) return t[i+1] end}
end
local function run(options)
    options = options or {}
    local vessels, data, hits = {}, {milk=options.all and .15625 or .125}, 0
    local function prepare(f,player,animal)
        Color={new=function()return {set=function(c,r)c.r=r end,getR=function(c)return c.r end}end}
        Fluid={Get=function(kind)assert(kind=='CowMilk');return kind end}
        getGameTime=function()return {getMultiplier=function()return 40 end}end
        local root=player:getInventory()
        player.hasFullInventory=function()return player.full==true end
        player.playSound=function()return 1 end
        player.getEmitter=function()return {isPlaying=function()return false end}end
        animal.getMilkAnimPreset=function()return 'cow'end
        animal.getStress=function()return 0 end
        data.getBreed=function()return {getMilkType=function()return 'CowMilk'end}end
        data.getMilkQuantity=function()return data.milk end
        data.getMaxSize=function()return 1 end
        data.getMinSize=function()return 0 end
        data.getSize=function()return .5 end
        animal.getData=function()return data end
        animal.milkAnimal=function(_,actor,item)
            assert(actor==player)
            hits=hits+1
            local fluid=item:getFluidContainer()
            local gain=math.min(.0625,fluid.capacity-fluid.amount)
            fluid.amount=fluid.amount+gain
            fluid.milk=fluid.milk+gain
            data.milk=data.milk-gain
        end
        local function add(kind,amount)
            local item=f.item(kind)
            local fluid={capacity=1,amount=amount,milk=amount}
            function fluid:isFull()return self.amount==self.capacity end
            function fluid:getAmount()return self.amount end
            function fluid:getCapacity()return self.capacity end
            function fluid:getSpecificFluidAmount(kind)assert(kind=='CowMilk');return self.milk end
            item.setJobDelta=function()end
            item.setJobType=function()end
            item.sendSyncEntity=function()end
            item.getFluidContainer=function()return fluid end
            vessels[#vessels+1]=item
            return item
        end
        root.getAvailableFluidContainer=function()
            local eligible={}
            for _,item in ipairs(vessels)do if not item.water then eligible[#eligible+1]=item end end
            return list(eligible)
        end
        root.getFirstAvailableFluidContainer=function()return vessels[1]end
        root.getItemsFromFullType=function(_,kind)
            local selected={}
            for _,item in ipairs(vessels)do if item:getFullType()==kind then selected[#selected+1]=item end end
            return list(selected)
        end
        local selected=add('Base.WaterBottle',options.amount or 0)
        if options.second then add(options.second,options.reserve or 0)end
        if options.all then selected=nil end
        return ISMilkAnimal:new(player,animal,selected,false,options.all)
    end
    options.milk=prepare
    local s=setup(false,options)
    s.vessels,s.data,s.hits=vessels,data,function()return hits end
    s.dose=function()s.body:update()end
    return s
end

local function settle(s,keep)
    local hits=s.hits()
    assert(s.body.action.forceStops==1,'missing or repeated native stop')
    s.engineStop()
    assert(not s.animal.blocked and s.player.variables.milkanimalout,'native milk cleanup skipped')
    assert(select(4,s.counts())==0,'tail preceded native removal')
    s.remove();s.tick();s.tick()
    assert(s.hits()==hits,'native dose repeated during settlement')
    if keep then
        assert(s.queue.current==s.tail and #s.queue.queue==1 and select(4,s.counts())==1,
            'independent next command was lost or repeated')
    else
        assert(#s.queue.queue==0 and select(4,s.counts())==0,'unproven milking stopped with a live tail')
    end
end

do
    local s=run({omitModule=true})
    s.dose();s.dose();settle(s,false)
end
for _,options in ipairs({
    {},{amount=.96875},{all=true,amount=.96875,second='Base.WaterBottle'},
    {all=true,amount=.984375,second='Base.WaterBottle',reserve=.984375},
})do
    local s=run(options)
    assert(not s.policy.inspect(s.body) and not s.api.cancel(s.queue,s.body)
        and not s.api.cancelOperation(s.queue,s.body),'terminal admission granted edit permissions')
    s.dose()
    if options.all then s.dose();assert(s.body.bucket==s.vessels[2] and s.hits()==2)end
    s.dose()
    settle(s,true)
end

-- Native fallback selects the next nonfull item of the same type before
-- checking the cow. It never credits this water bottle on exhaustion.
do
    local s=run({amount=.96875,second='Base.WaterBottle',reserve=.25})
    local bottle=s.vessels[2]
    bottle.water=true
    bottle:getFluidContainer().milk=0
    s.dose();s.dose()
    assert(s.hits()==1 and s.body.bucket==bottle and bottle:getFluidContainer().amount==.25)
    settle(s,true)
end

-- A full first type can mask a different type in stock All. Removing an
-- unfilled alternative between doses must not make it look like a full set.
for _,remove in ipairs({true,false})do
    local s=run({all=true,amount=.96875,second='Base.Bucket'})
    s.dose()
    if remove then s.vessels[2]=nil end
    s.dose()
    settle(s,false)
end

-- Two more paid doses after a gap must not silently start a new proof on
-- the same native action. The cow still loses exactly the measured amount.
for _,gap in ipairs({
    function(s)s.vessels[2]=nil end,
    function(s)s.enabled(false)end,
    function(s)s.enabled(false);s.tick();s.enabled(true);s.tick()end,
    function(s)s.queue.toolkitOperationGeneration=(s.queue.toolkitOperationGeneration or 0)+1 end,
    function(s)s.queue.queue={s.body,s.tail}end,
    function(s)s.vessels[2].id=110 end,
    function(s)s.vessels[2]:getFluidContainer().amount=.25 end,
})do
    local s=run({all=true,second='Base.WaterBottle'})
    s.data.milk=.25
    s.dose();gap(s);s.dose();s.enabled(true);s.dose();s.dose()
    assert(s.hits()==3 and s.data.milk==.0625)
    settle(s,false)
end

for _,change in ipairs({
    function(s)s.enabled(false)end,
    function(s)s.data.milk=0 end,
    function(s)s.vessels[1].id=999 end,
    function(s)s.vessels[1]:getFluidContainer().amount=1 end,
    function(s)s.vessels[1]:getFluidContainer().milk=0 end,
    function(s)s.body.action.forcedComplete=true end,
    function(s)s.body.toolkitQueueOperation={} end,
    function(s)s.tail.toolkitQueueOperation=s.body.toolkitQueueOperation end,
    function(s)s.body.onCompleteFunc=function()end end,
    function(s)s.player.cancelPressed=true end,
    function(s)s.player.full=true end,
    function(s)s.player.moving=true end,
    function(s)s.player.distance=4 end,
    function(s)s.animal.health=0 end,
    function(s)ISMilkAnimal.perform=function()end end,
})do
    local s=run();s.dose();change(s);s.dose();settle(s,false)
end
do
    local s=run();s.dose();s.body:forceStop();settle(s,false)
    s=run({amount=1});s.dose();assert(s.hits()==0);settle(s,false)
    s=run();s.enabled(false);s.dose();s.enabled(true);s.dose();settle(s,false)
    s=run({preinstalled=function() ISMilkAnimal.serverStop=ISMilkAnimal.complete end})
    s.dose();s.dose();settle(s,false)
    s=run({source='media/lua/shared/TimedActions/Animals/ISMilkAnimal.lua'})
    s.dose();s.dose();settle(s,false)
end
-- The stock callback may complete without paying for a valid dose.
-- A quantity change on only one side or of a different liquid is not a credit.
for _,side in ipairs({'cow','bottle','fluid','too-much'})do
    local s=run({amount=.96875})
    s.animal.milkAnimal=function(_,_,item)
        local fluid=item:getFluidContainer()
        if side~='cow'then fluid.amount=1 end
        if side~='bottle'then s.data.milk=.09375 end
        if side~='fluid'then fluid.milk=1 end
        if side=='too-much'then s.data.milk=.0625 end
    end
    s.dose();s.dose();settle(s,false)
end

-- A stressed animal can spill a previously paid dose on the terminal
-- tick, even though no milk remains. Preserve the stock spill and reset.
do
    local s=run()
    s.dose()
    local item=s.vessels[1]
    local root=s.player:getInventory()
    local fluid=item:getFluidContainer()
    local events={}
    Perks={Husbandry=1};ZombRand=function(a,b)return b and a or 0 end
    s.animal.getStress=function()return 100 end
    s.animal.getAcceptanceLevel=function()return 0 end
    s.animal.changeStress=function()end
    s.animal.getDZone=function()return true end
    s.animal.getRandomSquareInZone=function()return s.animal.square end
    s.animal.fleeTo=function(_,square)assert(square==s.animal.square);events[#events+1]='flee'end
    s.animal.playStressedSound=function()events[#events+1]='sound'end
    s.player.getPerkLevel=function()return 0 end
    fluid.removeFluid=function()fluid.amount,fluid.milk=0,0;events[#events+1]='spill'end
    root.Remove=function(_,which)assert(which==item);s.vessels[1]=nil end
    root.setDrawDirty=function()end
    sendRemoveItemFromContainer=function()end
    s.animal.square.AddWorldInventoryItem=function(_,dropped)assert(dropped==item);events[#events+1]='drop'end
    s.dose();settle(s,false)
    assert(table.concat(events,',')=='flee,spill,drop,sound' and s.hits()==1 and s.data.milk==.0625)
end

for _,change in ipairs({
    function(s)s.vessels[1]:getFluidContainer().milk=0 end,
    function(s)s.data.milk=0 end,
    function(s)s.queue.queue[2]=s.f.action(ISReadABook,{item=s.f.item('Base.BookFirstAid1')})end,
    function(s)s.tail.toolkitQueueOperation={} end,
    function(s)s.player.moving=true end,
})do
    local s=run();s.dose();s.dose()
    assert(s.queue.toolkitCancel==s.body)
    change(s)
    settle(s,false)
end
print('PASS milk exhaustion, full selection, All changeover, manual and stale stop, protected editing and native queue removal')
end
