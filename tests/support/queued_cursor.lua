-- The world menu queues get-up before opening the cursor. While it waits
-- behind reading, the inventory menu can queue a grip without closing a cursor.
local Placement={}
function Placement.load(e,native,nativeFunction)
    e.ISDisassembleMenu={}
    native('shared/Moveables/ISMoveablesAction.lua')
    nativeFunction('client/ISUI/ISDisassembleMenu.lua','function ISDisassembleMenu.disassemble(')
end

function Placement.click(f,drive,tool,grip,square,callback,...)
    local e=f.env
    local cell=e.getCell()
    local drag
    cell.setDrag=function(_,cursor)drag=cursor end
    e.getCell=function()return cell end
    e.getWorld=function()return {getCell=e.getCell}end
    e.DebugType.Lua={debugln=function()end}
    e.ISBuildMenu={cheat=false}
    e.ISMoveableCursor,e.ISBBQMenu={},{}
    local worldPath=ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueWorld.lua'
    local chunk=assert(loadfile(worldPath));setfenv(chunk,e);chunk()
    for _,start in ipairs(f.events.OnGameStart or {})do start()end
    assert(e.ISMoveableCursor.toolkitQueueInstalled,'world cursor startup did not bind')

    local before=f.book(997,f.inventory)
    e.ISInventoryPaneContextMenu.readItem(before,0)
    local getUp=f.queueGetUpOption(callback,...)
    local pickup,equip=f.queueManualEquip(tool,grip)
    assert(not drag and f.queue:indexOf(getUp)>1 and f.queue:indexOf(getUp)<f.queue:indexOf(pickup))
    if f.client then assert(f.queue.current:complete())end
    drive(f,pickup)
    assert(f.player.readItem==before and f.player.readCount==1,'get-up skipped or replayed the initial reader')
    assert(drag and f.queue.current==pickup and tool.container==f.source,
        'get-up must open the cursor before the manual pickup finishes')
    drag:tryBuild(square:getX(),square:getY(),square:getZ())
    return pickup,equip
end

function Placement.withGrip(f,drive,tool,...)
    local pickup,equip=Placement.click(f,drive,tool,...)
    assert(f.queue.current==pickup and f.queue:indexOf(equip)>0,
        'cursor placement displaced the queued manual grip')
    local start=f.start
    f.start=function(action,...)
        if action.item==tool then
            if action.Type=='ISInventoryTransferAction' then
                assert(action==pickup,'stock cursor allocated a second transfer after manual equipment')
            elseif action.Type=='ISEquipWeaponAction' then
                assert(action==equip,'stock cursor allocated a second equip after manual equipment')
            end
        end
        return start(action,...)
    end
end

return Placement
