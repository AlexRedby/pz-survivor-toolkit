-- Run both selected controls files in the game's Kahlua VM. The event is
-- registered once. Every event still reads current permissions and translations.
local function exercise(source, expectedSetup, expectedCalls)
    local trace = {}
    local function record(s) trace[#trace + 1] = s end
    local reads, translations, lookups, installs = 0, 0, 0, 0
    SandboxVars = {BetterContainers={}}
    getTextOrNull = function(key) translations = translations + 1; return key end
    local options = {enableProximity=true}
    local function getter()
        reads = reads + 1
        local policy = Permissions.compute(options)
        record("read/" .. tostring(policy.proximityActive))
        return policy
    end
    options.getEffectivePermissions = getter
    local proximity = {
        OnBeginRefresh = function(page) record("begin/" .. page.id); return page.id end,
        OnButtonsAdded = function(page) record("buttons/" .. page.id) end,
        HideIndividualCorpseButtons = function(page) record("hide/" .. page.id) end,
    }
    require = function(name)
        if name == "BetterContainers/_Options" then lookups = lookups + 1; return options end
        if name == "BetterContainers/Proximity" then return proximity end
        if name == "BetterContainers/Helpers" then
            return {isCleanUIActive=function() return true end, dlog=function() end}
        end
        if name == "BetterContainers/Proximity/BlacklistCompat" then return {} end
        error(name)
    end
    local refresh
    Events = {OnRefreshInventoryWindowContainers={Add=function(fn)
        installs = installs + 1
        refresh = fn
    end}}
    ISCraftingUI, ISInventoryPaneContextMenu = {}, {}
    local module = assert(loadstring(source))()
    module.install()
    module.install()
    assert(installs == 1 and lookups == expectedSetup)
    local loot = {onCharacter=false, id="loot"}
    local bag = {onCharacter=true, id="bag"}
    for i=1,4 do
        options.enableProximity = i == 1 or i == 4
        SandboxVars.BetterContainers.AllowToggleProximity = i ~= 3
        SandboxVars.BetterContainers.ProximityEnabled = i ~= 4
        if i == 2 then
            options.getEffectivePermissions = function() record("new getter"); return getter() end
        end
        for _,page in ipairs({loot,bag}) do
            for _,phase in ipairs({"begin","beforeFloor","buttonsAdded","end"}) do
                local result = refresh(page,phase)
                if page == loot and phase == "begin" and (i == 1 or i == 3) then
                    assert(result == "loot")
                else
                    assert(result == nil)
                end
            end
        end
    end
    assert(reads == 32 and translations == 96 and lookups == expectedSetup + expectedCalls)
    return table.concat(trace, "|")
end
assert(exercise(StockControls, 0, 32) == exercise(CandidateControls, 1, 0))
