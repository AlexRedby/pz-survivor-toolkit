-- Stock and CleanUI inventory menus can both equip work gear. Only the
-- reviewed CleanUI wearItem installs a validator on an individual action.
local Proof = require 'PZSurvivorToolkit/SourceProof'
local WearMenu = {}
local checksums = {vanilla=2508918337, cleanUI=3617806727}
local function matches(checksum)
    return Proof.matches('media/lua/client/ISUI/ISInventoryPaneContextMenu.lua',checksum)
end

function WearMenu.matchesSource()
    return matches(checksums.cleanUI) or matches(checksums.vanilla)
end

local function pack(...) return {n=select('#',...),...} end

-- The queue and work-gear restoration share one producer. Only a native
-- enqueue inside the exact menu call may claim its single Wear action.
function WearMenu.new()
    local Toolkit = PZSurvivorToolkit
    local firstLine, filename = getFirstLineOfClosure, getFilenameOfClosure
    local equal = rawequal
    local own, origin, assign = Proof.own, Proof.closure, rawset
    local marker, challenge = {}, {}
    local owner, wrapper, clean, watch, scope

    local function current()
        return watch~=nil and watch() and owner.wearItem==wrapper
    end

    -- The receipt stays on the action. Copying a field cannot retarget it and
    -- reading it never runs the menu's isValid or keeps an old queue alive.
    local function receiptFor(action,actor,validator,id,fullType)
        return function(key)
            if equal(key,challenge) then return action,actor,validator,id,fullType end
        end
    end
    local sample=receiptFor()
    local function validation(action)
        local receipt=own(action,marker)
        if receipt==nil then return end
        if not current() or getFilenameOfClosure~=filename
            or not origin(receipt,'ActionQueueWearMenu.lua','transient')
            or firstLine(receipt)~=firstLine(sample) then return false end
        local source,actor,validator,id,fullType=receipt(challenge)
        local item=action.item
        if not equal(source,action) or not equal(actor,action.character) or not equal(validator,action.isValid)
            or not instanceof(item,'InventoryItem') or item:getID()~=id or item:getFullType()~=fullType then return false end
        return validator
    end

    local function observe(action)
        local selection=scope
        if not selection or selection.claimed or not clean or not current() or action.Type~='ISWearClothing'
            or not equal(action.character,selection.actor) or not equal(action.item,selection.item) then return end
        selection.claimed=true
        local validator=own(action,'isValid')
        if not origin(validator,'ISInventoryPaneContextMenu.lua','transient') or firstLine(validator)~=3338
            or not Toolkit.ActionQueueClothing.matchesWearBinding(action,validator) or not current() then return end
        assign(action,marker,receiptFor(action,selection.actor,validator,selection.item:getID(),selection.item:getFullType()))
    end

    local function cleanHelpers(menu)
        for name,line in pairs({transferIfNeeded=2268,cleanUIResetStaleTimedActionRetrigger=4059,cleanUILogTimedActionFix=4053}) do
            local callback=own(menu,name)
            if not origin(callback,'ISInventoryPaneContextMenu.lua') or firstLine(callback)~=line then return false end
        end
        return true
    end

    local function install(cleanOnly)
        if wrapper then return current() end
        local menu=ISInventoryPaneContextMenu
        local callback=own(menu,'wearItem')
        local clothing=Toolkit.ActionQueueClothing
        if not clothing or not origin(clothing.matchesWearBinding,'ActionQueueClothing.lua')
            or not origin(callback,'ISInventoryPaneContextMenu.lua') or type(firstLine)~='function' then return false end
        local line=firstLine(callback)
        local cleanUI=line==3316 and matches(checksums.cleanUI)
        local vanilla=not cleanOnly and line==2882 and matches(checksums.vanilla)
        if not (cleanUI or vanilla) or cleanUI and not cleanHelpers(menu) then return false end
        owner,clean=menu,cleanUI
        wrapper=function(item,player,...)
            if not clean or not current() then return callback(item,player,...) end
            local previous=scope
            scope={actor=getSpecificPlayer(player),item=item}
            local results=pack(pcall(callback,item,player,...))
            scope=previous
            if not results[1] then error(results[2],0) end
            return unpack(results,2,results.n)
        end
        menu.wearItem=wrapper
        watch=Proof.captureBindings({
            {owner=menu,keys={'wearItem','transferIfNeeded','cleanUIResetStaleTimedActionRetrigger','cleanUILogTimedActionFix'}},
            {owner=Toolkit,keys={'ActionQueueClothing'}},
            {owner=clothing,keys={'matchesWearBinding'}},
            {owner=Proof,keys={'own','closure'}},
            {owner=_G,keys={'ISInventoryPaneContextMenu','getSpecificPlayer','getFilenameOfClosure','getFirstLineOfClosure'}}})
        if current() then return true end
        if own(menu,'wearItem')==wrapper then menu.wearItem=callback end
        owner,wrapper,watch=nil,nil,nil
        return false
    end

    return {install=install,current=current,validation=validation},observe
end

return WearMenu
