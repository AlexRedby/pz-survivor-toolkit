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

-- Keep the scope and receipt marker private to the queue that installed the
-- wrapper. Other consumers of this module cannot issue receipts for it.
function WearMenu.new()
    local Toolkit = PZSurvivorToolkit
    local firstLine = getFirstLineOfClosure
    local marker, wear = {}, {}
    local owner, wrapper, clean, watch

    function wear.current()
        return watch~=nil and watch() and owner.wearItem==wrapper
    end

    function wear.qualify(action)
        local scope=wear.scope
        if action.Type~='ISWearClothing' or not scope or not clean or not wear.current()
            or action.character~=scope.actor or action.item~=scope.item
            or not Proof.closure(action.isValid,'ISInventoryPaneContextMenu.lua','transient') or firstLine(action.isValid)~=3338
            or not Toolkit.ActionQueueClothing.matchesWearBinding(action,action.isValid) or not watch() then return end
        -- This receipt grants only observation, never generic Wear editing.
        action[marker]={action=action,actor=action.character,validator=action.isValid,
            itemId=action.item:getID(),fullType=action.item:getFullType()}
    end

    function wear.validation(action)
        local receipt=action[marker]
        local item=action.item
        if type(receipt)~='table' or receipt.action~=action or receipt.actor~=action.character or receipt.validator~=action.isValid
            or not instanceof(item,'InventoryItem') or item:getID()~=receipt.itemId or item:getFullType()~=receipt.fullType then return end
        return receipt.validator
    end

    function wear.install()
        local menu=ISInventoryPaneContextMenu
        local callback=menu and menu.wearItem
        if not Proof.closure(callback,'ISInventoryPaneContextMenu.lua') or type(firstLine)~='function' then return false end
        local line=firstLine(callback)
        local cleanUI=line==3316 and matches(checksums.cleanUI)
        local vanilla=line==2882 and matches(checksums.vanilla)
        if not cleanUI and not vanilla then return false end
        owner,clean=menu,cleanUI
        wrapper=function(item,player,...)
            local previous=wear.scope
            wear.scope={actor=getSpecificPlayer(player),item=item}
            local results=pack(pcall(callback,item,player,...))
            wear.scope=previous
            if not results[1] then error(results[2],0) end
            return unpack(results,2,results.n)
        end
        menu.wearItem=wrapper
        watch=Proof.captureBindings({{owner=menu,keys={'wearItem'}},{owner=Toolkit,keys={'ActionQueueClothing'}},
            {owner=Toolkit.ActionQueueClothing,keys={'matchesWearBinding'}},
            {owner=_G,keys={'ISInventoryPaneContextMenu','getFirstLineOfClosure'}}})
        return watch~=nil and watch()
    end
    return wear
end

return WearMenu
