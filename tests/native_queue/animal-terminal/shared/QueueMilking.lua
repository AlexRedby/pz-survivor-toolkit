local JSON=require 'QueueHealthEvents'
local M={}
local observed

local function floorItem(s)
    local world=s.bucket:getWorldItem()
    if world and world:getItem()==s.bucket then return world end
    if not isClient() or s.ids.case~='milk-stress' then return end
    -- On Host the floor can arrive as a different object carrying the same ID.
    local pos=s.ids.origin
    local found
    for x=pos.x-3,pos.x+3 do
        for y=pos.y-3,pos.y+3 do
            local sq=getSquare(x,y,pos.z)
            local items=sq and sq:getWorldObjects()
            if items then
                for i=0,items:size()-1 do
                    local object=items:get(i)
                    local item=object:getItem()
                    if item and item:getID()==s.ids.vessel.id then
                        assert(not found and item:getFullType()==s.ids.vessel.type,'ambiguous spilled vessel')
                        found=object
                    end
                end
            end
        end
    end
    return found
end

local function contents(s,expected,held)
    local inventory=s.player:getInventory()
    local root=inventory:getItemById(expected.id)
    if root then assert(root:getContainer()==inventory,'nested milk vessel')end
    local world=not root and held==s.bucket and floorItem(s) or nil
    local item=root or world and world:getItem() or held
    assert(item:getID()==expected.id and item:getFullType()==expected.type,'milk vessel changed')
    assert(isClient() or item==held,'authority vessel was replaced')
    -- IsoWorldInventoryObject takes ownership of the fluid component on drop.
    local f=assert((world or item):getFluidContainer(),'missing fluid component for milking vessel')
    local fluid=f:getPrimaryFluid()
    return {bucket=item:getID(),amount=f:getAmount(),capacity=f:getCapacity(),
        fluid=fluid and fluid:getFluidTypeString()or false,primary=f:getPrimaryFluidAmount(),
        full=f:isFull(),root=root~=nil,world=world~=nil}
end

local function sample(s)
    local row=contents(s,s.ids.vessel,s.bucket)
    row.animal=s.animal:getAnimalID()
    row.milk=s.animal:getData():getMilkQuantity()
    row.stress=s.animal:getStress()
    if s.reserve then row.reserve=contents(s,s.ids.reserve,s.reserve)end
    return row
end

local function same(a,b)
    return a==b or a and b and a.amount==b.amount and a.primary==b.primary and a.fluid==b.fluid
        and a.capacity==b.capacity and a.full==b.full and a.root==b.root and a.world==b.world
end

-- Read physical changes on the authority, without wrapping native callbacks.
local function watch()
    local s=observed
    if not s then return end
    local old=s.last
    local row=sample(s)
    if s.animal:getVariableBoolean('animalRunning')then s.sawRunning=true end
    if old and row.milk==old.milk and same(row,old) and same(row.reserve,old.reserve)then return end
    s.last=row
    if not old then return end
    local change={case=s.ids.case,sequence=#s.changes+1,at=getTimestampMs(),before=old,after=row}
    s.changes[#s.changes+1]=change
    print('[ANIMAL_TERMINAL] MILK '..JSON.encode(change))
end
require('QueuePreflight').onTick(Events,function()
    if not observed then return end
    local ok,problem=pcall(watch)
    if not ok then
        observed=nil
        print('[QUEUE_TEST] FAIL animal-terminal milk observation '..tostring(problem))
    end
end)

local function vessel(p,kind,breed,remaining,initial)
    local item=assert(p:getInventory():AddItem(kind))
    local f=item:getFluidContainer()
    f:Empty()
    if remaining then f:addFluid(breed,f:getCapacity()-remaining)
    elseif initial then f:addFluid(breed,initial)end
    if isServer()then sendAddItemToContainer(p:getInventory(),item)end
    return item,{id=item:getID(),type=kind,fluid=breed}
end

function M.seed(s)
    local p,a,ids=s.player,s.animal,s.ids
    local case=ids.case
    local all=case:match('^milk%-all%-')
    local breed=a:getData():getBreed():getMilkType()
    if all or case=='milk-full' or case=='milk-no-room'then
        s.bucket,ids.vessel=vessel(p,'Base.WaterBottle',breed,.05)
    else
        s.bucket,ids.vessel=vessel(p,'Base.Bucket',breed,nil,case=='milk-stress' and .2 or nil)
    end
    if all then
        -- Different amounts keep both menu entries. Stock fallback after the
        -- first fills searches its full type, even in All mode.
        local kind=case=='milk-all-masked' and 'Base.EmptyJar' or 'Base.WaterBottle'
        s.reserve,ids.reserve=vessel(p,kind,breed,case=='milk-all-full' and .075 or nil)
        assert(p:getInventory():getFirstAvailableFluidContainer(breed)==s.bucket,'foreign first milk candidate')
    end
    a:getData():setAge(1000)
    a:getData():setMaxMilkActual(3)
    -- A game-hour boundary can otherwise add or drain milk between samples.
    -- Only this fixture cow's background rate changes. Native doses still debit its stock.
    local rate=assert(a:getUsedGene('milkInc'),'missing milk rate allele')
    rate:setCurrentValue(0)
    assert(a:getData():getMilkInc()==0,'background milk rate not isolated')
    local amounts={['milk-stop']=2.05,['milk-all-stop']=2.05,['milk-all-switch']=.3,['milk-all-full']=.35}
    a:getData():setMilkQuantity(amounts[case]or .25)
    a:changeStress(-100)
    if case=='milk-stress'or case=='milk-all-stress'then a:changeStress(100)end
    assert(a:canBeMilked()and a:getData():getMilkQuantity()>.1 and p:getPerkLevel(Perks.Husbandry)<8,
        'milk seed missing or player cannot exercise the stress branch')
    s.changes={}
    observed=s
    watch()
end

-- The client has opened the menu with free capacity. Fill the same bottle
-- before it invokes the saved option. Keep this fixture change outside the
-- native ledger and require both its original and final state in the report.
function M.fillBeforeSelection(s)
    assert(s==observed and not isClient() and s.ids.case=='milk-no-room' and not s.filled)
    watch()
    local before=s.last
    assert(#s.changes==0 and before.root and not before.full and before.amount>0)
    local f=s.bucket:getFluidContainer()
    f:addFluid(s.ids.vessel.fluid,f:getCapacity()-f:getAmount())
    local after=sample(s)
    assert(after.full and after.root and after.milk==before.milk,'failed to fill the selected vessel')
    s.filled=true
    s.last=after
    print('[ANIMAL_TERMINAL] FILLED '..JSON.encode({case=s.ids.case,before=before,after=after}))
    if isServer()then s.bucket:sendSyncEntity(nil)end
end

function M.withdrawBeforeSelection(s)
    assert(s==observed and not isClient() and s.ids.case=='milk-all-missing' and not s.withdrawn)
    watch()
    local before=s.last
    assert(#s.changes==0 and before.root and before.reserve.root)
    local root=s.player:getInventory()
    root:Remove(s.bucket)
    if isServer()then sendRemoveItemFromContainer(root,s.bucket)end
    local after=sample(s)
    assert(not after.root and not after.world and same(after.reserve,before.reserve))
    s.withdrawn=true
    s.last=after
    print('[ANIMAL_TERMINAL] WITHDRAWN '..JSON.encode({case=s.ids.case,before=before,after=after}))
end

function M.resolve(s)
    local ids=s.ids
    local function resolve(expected)
        local item=s.player:getInventory():getItemById(expected.id)
        if item and item:getFullType()==expected.type then return item end
    end
    s.bucket=resolve(ids.vessel)
    if ids.reserve then s.reserve=resolve(ids.reserve)end
    if not s.bucket or ids.reserve and not s.reserve then return false end
    local actual=sample(s)
    local initial=ids.baseline.vessel
    return math.abs(actual.amount-initial.amount)<.0001 and actual.milk>.1
        and (not ids.reserve or math.abs(actual.reserve.amount-initial.reserve.amount)<.0001)
end

function M.snapshot(s)
    local p,b,a=s.player,s.book,s.animal
    if s==observed then watch()end
    local changes={}
    for i,entry in ipairs(s.changes or{})do changes[i]=entry end
    local blocked=a:getData():getDebugBehaviorString():find('Animal is currently blocked from moving.',1,true)~=nil
    return {case=s.ids.case,animal=a:getAnimalID(),online=a:getOnlineID(),animalType=a:getAnimalType(),
        blocked=blocked,running=a:getVariableBoolean('animalRunning'),sawRunning=s.sawRunning==true,
        x=a:getX(),y=a:getY(),z=a:getZ(),vessel=sample(s),changes=changes,husbandryXP=p:getXp():getXP(Perks.Husbandry),
        book={id=b:getID(),type=b:getFullType(),root=p:getInventory():getItemById(b:getID())==b,
              pages=p:getAlreadyReadPages(b:getFullType()),itemPages=b:getAlreadyReadPages(),total=b:getNumberOfPages()}}
end

function M.effect(s,value)
    local initial=s.ids.baseline.vessel
    local actual=value.vessel
    if not actual or actual.bucket~=initial.bucket or value.animal~=initial.animal then return false end
    if s.ids.case=='milk-no-room' then
        return #value.changes==0 and actual.root and actual.full and actual.milk==initial.milk
            and actual.amount==initial.capacity and actual.fluid==s.ids.vessel.fluid
    end
    if s.ids.case=='milk-all-stress' then
        return #value.changes==0 and actual.milk==initial.milk and same(initial,actual)
            and same(initial.reserve,actual.reserve) and initial.stress>40
    end
    if #value.changes==0 then return false end
    if s.ids.case=='milk-stress' then
        return actual.world and not actual.root and actual.amount==0 and actual.milk==initial.milk
    end
    local gain=actual.amount-initial.amount
    if initial.reserve then
        local reserve=actual.reserve
        if not reserve or reserve.bucket~=initial.reserve.bucket or not reserve.root or reserve.world then return false end
        gain=gain+reserve.amount-initial.reserve.amount
        if s.ids.case=='milk-all-masked' then
            if not actual.full or actual.milk<.1 or not same(initial.reserve,reserve)then return false end
        elseif reserve.amount<=initial.reserve.amount or reserve.fluid~=s.ids.reserve.fluid then return false end
    end
    return actual.root==(s.ids.case~='milk-all-missing') and not actual.world and gain>0 and actual.fluid==s.ids.vessel.fluid
        and math.abs(initial.milk-actual.milk-gain)<.00001
end

function M.dispose(s)
    assert(observed==s,'foreign milking fixture')
    observed=nil
    local root=s.player:getInventory()
    local items={s.book}
    if s.withdrawn then
        assert(not root:getItemById(s.bucket:getID()) and not s.bucket:getWorldItem(),'withdrawn milk vessel returned')
    else items[#items+1]=s.bucket end
    if s.reserve then items[#items+1]=s.reserve end
    for _,item in ipairs(items)do
        assert(item:getContainer()==root and root:getItemById(item:getID())==item,'milking gear escaped fixture')
        root:Remove(item)
        if isServer()then sendRemoveItemFromContainer(root,item)end
    end
    s.animal:remove()
end

return M
