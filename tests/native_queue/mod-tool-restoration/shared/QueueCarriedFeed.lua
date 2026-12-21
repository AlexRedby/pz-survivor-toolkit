-- Use the game's pickup so Host registers the embedded animal before feeding.
local Animals=require 'QueueAnimalRestoration'
local Supplies=require 'QueueCarriedFeedSupplies'
local preflight=require 'QueuePreflight'
local F={seed='animal-feed-carried-seed',reload='animal-feed-carried-reload'}
F.lost='animal-feed-carried-bag-lost'
F.adjacent='animal-feed-carried-bag-adjacent'
local bagFeed,repeatBag='animal-feed-carried-bag','animal-feed-carried-bag-repeat'
local function repeatBagCase(case) return case==repeatBag or case==F.adjacent end

function F.holder(player,ids)
    local holder=player:getPrimaryHandItem()
    if not holder or holder~=player:getSecondaryHandItem() or not instanceof(holder,'AnimalInventoryItem')
        or holder:getContainer()~=player:getInventory() then return end
    local animal=holder:getAnimal()
    if animal and animal:getAnimalID()==ids.targetId and not animal:isDead()
        and not animal:isExistInTheWorld() and not animal:getVehicle() then return holder,animal end
end

function F.snapshot(state,exactStats)
    local p,ids=state.player,state.ids
    local holder,animal=F.holder(p,ids)
    if Supplies.isCase(ids.case) then return Supplies.snapshot(p:getInventory(),ids,holder,animal,exactStats) end
    local food=p:getInventory():getItemById(ids.toolId)
    local fedThreshold=ids.initialHunger and .01 or .99
    local row={case=ids.case,carrier=holder and holder:getID() or false,
        animal=animal and animal:getAnimalID() or false,
        fed=animal and animal:getStats():get(CharacterStat.HUNGER)<fedThreshold or false,
        tool=food and food:getID() or false,food=food and food:getHungerChange() or false}
    if ids.bagId then
        local root=p:getInventory()
        local bag=assert(root:getItemById(ids.bagId))
        assert(bag:getContainer()==root and bag:getFullType()=='Base.Bag_Schoolbag')
        local source=bag:getItemContainer()
        row.bag=bag:getID()
        row.worn=p:isEquipped(bag)
        row.contents=source:getItems():size()
        row.inBag=food and food:getContainer()==source and food:getFullType()=='Base.Carrots'
            and source:getItemById(ids.toolId)==food or false
        if ids.case==F.lost or repeatBagCase(ids.case) then row.husbandry=p:getXp():getXP(Perks.Husbandry) end
        if ids.case==F.lost then
            row.inRoot=food and food:getContainer()==root and root:getItemWithID(ids.toolId)==food
                and food:getFullType()=='Base.Carrots' or false
            row.hunger=animal and animal:getStats():get(CharacterStat.HUNGER) or false
        end
        if animal and not ids.initialHunger then
            -- The entire .08 carrot paid at hunger 1 with hen boost 9.
            row.fed=math.abs(animal:getStats():get(CharacterStat.HUNGER)-.28)<.01
        end
    end
    if ids.case==F.seed or ids.case==F.reload then
        row.online=animal and animal:getOnlineID() or false
        row.registered=animal and getAnimal(row.online)==animal or false
        row.carrot=food and food:getContainer()==p:getInventory() and food:getFullType()=='Base.Carrots' or false
    end
    return row
end

function F.prepare(p,case,at,proof)
    if case==F.reload then
        -- Only identifiers cross the save boundary. Never recreate the
        -- loadout, repeat pickup, change hunger or repair the registry.
        local seed=require 'QueueCarriedSeed'
        local ids={case=case,host=true,placement=at,placementProof=proof,
            targetId=seed.animal,toolId=seed.tool,carrierId=seed.carrier}
        local state={player=p,ids=ids}
        ids.baseline=F.snapshot(state)
        return state
    end
    assert(not p:getPrimaryHandItem() and not p:getSecondaryHandItem())
    local root=p:getInventory()
    local ids={case=case,host=isServer(),placement=at,placementProof=proof}
    if Supplies.isCase(case) then
        Supplies.seed(p,ids)
    else
        local bag
        if case==bagFeed or repeatBagCase(case) or case==F.lost then bag=assert(root:AddItem('Base.Bag_Schoolbag')) end
        local source=bag and bag:getItemContainer() or root
        local food=assert(source:AddItem('Base.Carrots'))
        if isServer() then sendAddItemToContainer(root,bag or food) end
        ids.toolId=food:getID()
        if bag then ids.bagId=bag:getID() end
        if case=='animal-feed-carried-repeat' or repeatBagCase(case) then
            -- At .54 hunger the hen eats .06 of a fresh .08 carrot.
            -- Replaying just the .02 remainder would leave her hungry.
            -- Seed only before pickup. Never refill hunger between the two feeds.
            ids.initialHunger=repeatBagCase(case) and .54 or .36
        end
    end
    Animals.seedTarget(p,ids)
    local state={player=p,ids=ids}
    ids.baseline=F.snapshot(state)
    if ids.initialHunger then
        -- Observe the first debit independently on SP / Host authority.
        -- The owner takes a separate snapshot in its own completion flow.
        state.observeDebit=function()
            local current=F.snapshot(state)
            if F.firstPaid(ids,current) then
                state.first=current
                preflight.removeTick(Events,state.observeDebit)
                state.observeDebit=nil
            end
        end
        preflight.onTick(Events,state.observeDebit)
    end
    return state
end

function F.firstPaid(ids,row)
    if Supplies.isCase(ids.case) then return Supplies.firstPaid(ids,row) end
    return row.carrier and row.food and row.food>ids.baseline.food and row.fed
        and (not repeatBagCase(ids.case) or row.husbandry>ids.baseline.husbandry)
end

function F.resolve(p,ids)
    if ids.case==F.reload then
        -- The owner's server reply may arrive after the preparation echo.
        -- Do not dispatch a feed or mutate the saved loadout while waiting.
        local state={player=p,ids=ids}
        local row=F.snapshot(state)
        if row.carrier and not row.registered then
            ids.waitingSince=ids.waitingSince or getTimestampMs()
            if getTimestampMs()-ids.waitingSince<15000 then return end
        end
        return state
    end
    local animal=Animals.target(ids)
    local root=p:getInventory()
    if ids.bagId and not root:getItemById(ids.bagId) then return end
    if ids.nextId and not Supplies.ready(root,ids) then return end
    if animal and animal:isExistInTheWorld() and animal:getSquare() and animal:getAttachmentWorldPos('head')
        and root:getItemById(ids.toolId) then
        return {player=p,ids=ids}
    end
end

-- Move only on authority after a real start. The client never edits its
-- own copy on Host. An unchecked completion would consume the moved carrot.
function F.moveMeal(state)
    assert(not isClient() and state.ids.case==F.lost and not state.moved)
    local p,ids=state.player,state.ids
    local before=F.snapshot(state)
    assert(before.carrier and before.hunger==1 and before.inBag and before.worn
        and before.food==ids.baseline.food and before.tool==ids.toolId)
    local root=p:getInventory()
    local source=assert(root:getItemWithID(ids.bagId)):getInventory()
    local food=assert(source:getItemWithID(ids.toolId))
    source:DoRemoveItem(food)
    if isServer() then sendRemoveItemFromContainer(source,food) end
    assert(root:AddItem(food)==food and root:getItemWithID(ids.toolId)==food)
    if isServer() then sendAddItemToContainer(root,food) end
    state.moved=true
    print('[MOD_TOOL_RESTORATION] MEAL_MOVED '..require('QueueHealthEvents').encode(before))
end

function F.verify(state)
    local row=F.snapshot(state,true)
    if state.observeDebit then preflight.removeTick(Events,state.observeDebit);state.observeDebit=nil end
    row.first=state.first
    row.authority=not isClient()
    return row
end
return F
