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

local function sample(s)
    local root=s.player:getInventory():getItemById(s.ids.vessel.id)
    local world=not root and floorItem(s) or nil
    local item=root or world and world:getItem() or s.bucket
    assert(item:getID()==s.ids.vessel.id and item:getFullType()==s.ids.vessel.type,'milk vessel changed')
    assert(isClient() or item==s.bucket,'authority vessel was replaced')
    -- IsoWorldInventoryObject takes ownership of the fluid component on drop.
    local f=assert((world or item):getFluidContainer(),'missing fluid component for milking vessel')
    local fluid=f:getPrimaryFluid()
    return {bucket=item:getID(),animal=s.animal:getAnimalID(),milk=s.animal:getData():getMilkQuantity(),
        amount=f:getAmount(),capacity=f:getCapacity(),fluid=fluid and fluid:getFluidTypeString()or false,
        primary=f:getPrimaryFluidAmount(),full=f:isFull(),
        root=root~=nil,world=world~=nil,
        stress=s.animal:getStress()}
end

-- Read physical changes on the authority, without wrapping native callbacks.
local function watch()
    local s=observed
    if not s then return end
    local old=s.last
    local row=sample(s)
    if old and row.amount==old.amount and row.milk==old.milk and row.root==old.root and row.world==old.world then return end
    s.last=row
    if not old then return end
    local change={case=s.ids.case,sequence=#s.changes+1,at=getTimestampMs(),before=old,after=row}
    s.changes[#s.changes+1]=change
    print('[ANIMAL_TERMINAL] MILK '..JSON.encode(change))
end
Events.OnTick.Add(function()
    if not observed then return end
    local ok,problem=pcall(watch)
    if not ok then
        observed=nil
        print('[QUEUE_TEST] FAIL animal-terminal milk observation '..tostring(problem))
    end
end)

function M.seed(s)
    local p,a,ids=s.player,s.animal,s.ids
    local case=ids.case
    local kind=(case=='milk-full' or case=='milk-no-room')and'Base.WaterBottle'or'Base.Bucket'
    local item=assert(p:getInventory():AddItem(kind))
    local breed=a:getData():getBreed():getMilkType()
    local f=item:getFluidContainer()
    f:Empty()
    if kind=='Base.WaterBottle'then f:addFluid(breed,f:getCapacity()-.05)
    elseif case=='milk-stress'then f:addFluid(breed,.2)end
    s.bucket=item
    ids.vessel={id=item:getID(),type=kind,fluid=breed}
    a:getData():setAge(1000)
    a:getData():setMaxMilkActual(3)
    a:getData():setMilkQuantity(case=='milk-stop'and 2.05 or .25)
    a:changeStress(-100)
    if case=='milk-stress'then a:changeStress(100)end
    assert(a:canBeMilked()and a:getData():getMilkQuantity()>.1 and p:getPerkLevel(Perks.Husbandry)<8,
        'milk seed missing or player cannot exercise the stress branch')
    if isServer()then sendAddItemToContainer(p:getInventory(),item)end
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

function M.resolve(s)
    local ids=s.ids
    local item=s.player:getInventory():getItemById(ids.vessel.id)
    if not item or item:getFullType()~=ids.vessel.type then return false end
    s.bucket=item
    local actual=sample(s)
    return math.abs(actual.amount-ids.baseline.vessel.amount)<.0001 and actual.milk>.1
end

function M.snapshot(s)
    local p,b,a=s.player,s.book,s.animal
    if s==observed then watch()end
    local changes={}
    for i,entry in ipairs(s.changes or{})do changes[i]=entry end
    local blocked=a:getData():getDebugBehaviorString():find('Animal is currently blocked from moving.',1,true)~=nil
    return {case=s.ids.case,animal=a:getAnimalID(),online=a:getOnlineID(),animalType=a:getAnimalType(),
        blocked=blocked,vessel=sample(s),changes=changes,husbandryXP=p:getXp():getXP(Perks.Husbandry),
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
    if #value.changes==0 then return false end
    if s.ids.case=='milk-stress' then
        return actual.world and not actual.root and actual.amount==0 and actual.milk==initial.milk
    end
    local gain=actual.amount-initial.amount
    return actual.root and not actual.world and gain>0 and actual.fluid==s.ids.vessel.fluid
        and math.abs(initial.milk-actual.milk-gain)<.00001
end

function M.dispose(s)
    assert(observed==s,'foreign milking fixture')
    observed=nil
    local root=s.player:getInventory()
    for _,item in ipairs({s.bucket,s.book})do
        assert(item:getContainer()==root and root:getItemById(item:getID())==item,'milking gear escaped fixture')
        root:Remove(item)
        if isServer()then sendRemoveItemFromContainer(root,item)end
    end
    s.animal:remove()
end

return M
