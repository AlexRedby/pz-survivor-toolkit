-- Use the game's pickup so Host registers the embedded animal before feeding.
local Animals=require 'QueueAnimalRestoration'
local preflight=require 'QueuePreflight'
local F={seed='animal-feed-carried-seed',reload='animal-feed-carried-reload'}

function F.holder(player,ids)
    local holder=player:getPrimaryHandItem()
    if not holder or holder~=player:getSecondaryHandItem() or not instanceof(holder,'AnimalInventoryItem')
        or holder:getContainer()~=player:getInventory() then return end
    local animal=holder:getAnimal()
    if animal and animal:getAnimalID()==ids.targetId and not animal:isDead()
        and not animal:isExistInTheWorld() and not animal:getVehicle() then return holder,animal end
end

function F.snapshot(state)
    local p,ids=state.player,state.ids
    local holder,animal=F.holder(p,ids)
    local food=p:getInventory():getItemById(ids.toolId)
    local fedThreshold=ids.initialHunger and .01 or .99
    local row={case=ids.case,carrier=holder and holder:getID() or false,
        animal=animal and animal:getAnimalID() or false,
        fed=animal and animal:getStats():get(CharacterStat.HUNGER)<fedThreshold or false,
        tool=food and food:getID() or false,food=food and food:getHungerChange() or false}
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
    local food=assert(p:getInventory():AddItem('Base.Carrots'))
    if isServer() then sendAddItemToContainer(p:getInventory(),food) end
    local ids={case=case,host=isServer(),placement=at,placementProof=proof,toolId=food:getID()}
    if case=='animal-feed-carried-repeat' then
        -- A fresh carrot provides .08 and the hen's hunger boost is 9.
        -- Seed only before pickup. Never refill hunger between the two feeds.
        ids.initialHunger=.36
    end
    Animals.seedTarget(p,ids)
    local state={player=p,ids=ids}
    ids.baseline=F.snapshot(state)
    if ids.initialHunger then
        -- Observe the first debit independently on SP / Host authority.
        -- The owner also snapshots it while the second action is pending.
        state.observeDebit=function()
            local current=F.snapshot(state)
            if current.carrier and current.food and current.food>ids.baseline.food then
                state.first=current
                preflight.removeTick(Events,state.observeDebit)
                state.observeDebit=nil
            end
        end
        preflight.onTick(Events,state.observeDebit)
    end
    return state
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
    if animal and animal:isExistInTheWorld() and animal:getSquare() and animal:getAttachmentWorldPos('head')
        and p:getInventory():getItemById(ids.toolId) then
        return {player=p,ids=ids}
    end
end

function F.verify(state)
    local row=F.snapshot(state)
    if state.observeDebit then preflight.removeTick(Events,state.observeDebit);state.observeDebit=nil end
    row.first=state.first
    row.authority=not isClient()
    return row
end
return F
