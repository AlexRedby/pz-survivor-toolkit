-- Shared native source reader and action driver for world and vehicle tool returns.
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function nativeText(path)
    if NativeReadText then return NativeReadText(path)end
    local file=assert(io.open(path));local text=file:read('*a');file:close();return text
end

local function drive(f,untilAction,allowRefused)
    local q=f.queue
    for n=1,40 do
        local a=q.current
        if not a or a==untilAction then return end
        if a.Type=='ISInventoryTransferAction' and not a:isValid() then
            assert(allowRefused,'unexpected native transfer refusal')
            f.remove(a);q:tick()
        else
        if a.Type=='ISPathFindAction'or a.Type=='ISWalkToTimedAction'then
            a.action.setPathfinding=function()end;a.action.setAllowedWhileDraggingCorpses=function()end
        end
        f.start(a)
        if f.client and (a.Type=='ISWearClothing'or a.Type=='ISUnequipAction')then
            f.specialTransaction=(f.specialTransaction or 10)+1
            a.toolkitNativeTransaction,a.toolkitNativeKind=f.specialTransaction,a.Type
            f.acknowledge(a,'started')
        end
        if a.Type=='ISQueueActionsAction'then
            a:update()
            if a.action and a.action.forced then f.dispatch(a,'perform')end
        else
            if f.client and a.Type=='ISInventoryTransferAction'then f.deliver(a)end
            if f.client and (a.Type=='ISEquipWeaponAction'or a.Type=='ISWearClothing'or a.Type=='ISUnequipAction')then local ok=a:complete();f.acknowledge(a,ok and 'completed'or'rejected')end
            if a.Type=='ISChopTreeAction'and not f.client then
                for swing=1,3 do
                    if a.action.forced then break end
                    a:animEvent('ChopTree',nil)
                end
                assert(a.action.forced,'native chopping did not reach its terminal swing')
            end
            f.dispatch(a,'perform')
        end
        end
    end
    error('world restore did not settle')
end
return create,nativeText,drive
