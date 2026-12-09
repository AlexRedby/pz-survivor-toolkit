-- Exercise the real refresh owner while keeping unrelated presenters and detail
-- sorting outside focused refresh lifecycle fixtures.
return function(env)
    local originalRequire = env.require
    local noOp = function() end
    env.require = function(name)
        if name == 'PZSurvivorToolkit/InventoryDetailSort' then return {refresh=noOp} end
        if name == 'PZSurvivorToolkit/InventoryCapacity' or name == 'PZSurvivorToolkit/InventoryDetails'
            or name == 'PZSurvivorToolkit/InventoryIndicators' or name == 'PZSurvivorToolkit/InventoryRetention'
            or name == 'PZSurvivorWishlist/Inventory' or name == 'PZSurvivorToolkit/InventoryFreshness'
            or name == 'PZSurvivorToolkit/InventoryPlantingTooltip' or name == 'PZSurvivorToolkit/InventoryMediaTooltip'
            or name == 'PZSurvivorToolkit/InventoryClothingTooltip' then
            return {install=noOp,draw=noOp,invalidate=noOp}
        end
        if name == 'PZSurvivorToolkit/InventoryRows' then
            local rows = originalRequire(name)
            rows.captureAnchor = rows.captureAnchor or noOp
            rows.restoreAnchor = rows.restoreAnchor or noOp
            return rows
        end
        return originalRequire(name)
    end
    env.ISInventoryItem = {renderItemIcon=noOp}
    local chunk = assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/InventoryPresentation.lua'))
    setfenv(chunk,env)
    local presentation = chunk()
    env.require = originalRequire
    return presentation
end
