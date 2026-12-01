-- Actual native attachment producers and bodies, with one earned bulk cleanup.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Bulk attachment checks require game Lua.') end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function check(client,queueEnabled,stale,held,laterChoice)
    local f=create(client,{p4=false,carried=true,queue=queueEnabled,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,
        beforeQueueLoad=function(e,native,nativeFunction)
            e.triggerEvent=function()end;e.sendEquip=function()end;e.ISMoveableSpriteProps={}
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
            if not CleanUIInventoryContextMenuSource then
                local path='client/ISUI/ISInventoryPaneContextMenu.lua'
                nativeFunction(path,'ISInventoryPaneContextMenu.wearItem = function(')
                nativeFunction(path,'ISInventoryPaneContextMenu.onUpgradeWeapon = function(')
                nativeFunction(path,'ISInventoryPaneContextMenu.onRemoveUpgradeWeapon = function(')
                e.predicateNotBroken=function(item)return not item:isBroken()end
            end
        end})
    local e,p,inventory=f.env,f.player,f.inventory
    local primary=f.tool(3401,'Base.Book',inventory);primary.class='Literature'
    local secondary=f.tool(3402,'Base.Pencil',inventory)
    local screw=f.tool(3403,'Base.Screwdriver',held and inventory or f.source)
    screw.hasTag=function(_,tag)return tag==e.ItemTag.SCREWDRIVER end
    p.primary,p.secondary=held and screw or primary,secondary
    p.isEquipped=function(self,item)return self.primary==item or self.secondary==item end
    p.isTimedActionInstant=function()return false end
    local worn=p:getWornItems();worn.contains=function()return false end
    p.getWornItems=function()return worn end;p.removeWornItem=function()end
    inventory.getFirstTagEvalRecurse=function(_,tag,predicate)
        if screw:hasTag(tag) and predicate(screw) then return screw end
    end
    inventory.getItemWithIDRecursiv=function(self,id)return self:getItemById(id) or f.source:getItemById(id)end
    local paid,parts=0,{}
    local function gun(id,slots)
        local weapon=f.tool(id,'Base.HuntingRifle',f.source);weapon.class='HandWeapon'
        weapon.parts={};weapon.getSwingAnim=function()return 'Rifle'end
        weapon.getWeaponPart=function(self,slot)return self.parts[slot]end
        for index,slot in ipairs(slots)do
            local part=f.tool(id+index,'Base.'..slot,nil);part.class='WeaponPart';part.container=nil
            part.getPartType=function()return slot end
            part.canDetach=function(_,actor,item)return actor==p and item==weapon end
            weapon.parts[slot]=part;parts[#parts+1]=part
        end
        weapon.detachWeaponPart=function(self,actor,part)
            assert(actor==p and self.parts[part:getPartType()]==part)
            self.parts[part:getPartType()]=nil;paid=paid+1
        end
        return weapon
    end
    local first=gun(3410,{'Scope','Sling'})
    local second=gun(3420,{'Scope'})
    e.syncHandWeaponFields=function(actor,item)assert(actor==p and (item==first or item==second))end
    e.sendAddItemToContainer=function(box,item)assert(box==inventory and item.container==inventory)end
    local settings=e.PZSurvivorToolkit.Settings
    settings.forceReequip=function()return false end
    settings.bulkRemoveAttachments=function()return true end
    settings.bulkUnload=function()return false end
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local adapter=e.require('PZSurvivorToolkit/ActionQueueWeaponUpgrades')
    adapter.install()
    e.require('PZSurvivorToolkit/BulkFirearms')
    local bulk=e.PZSurvivorToolkit.BulkFirearms
    local selection={{item=first,parts={parts[1],parts[2]}},{item=second,parts={parts[3]}}}
    local pending=#f.queue.queue
    e.P4TidyUpMeister={}
    assert(adapter.queueAttachments(p,selection)==false and #f.queue.queue==pending,
        'the P4 owner must retain the legacy bulk path before anything is queued')
    e.P4TidyUpMeister=nil
    local original=e.ISInventoryPaneContextMenu.onRemoveUpgradeWeapon
    e.ISInventoryPaneContextMenu.onRemoveUpgradeWeapon=function()error('foreign producer must not run')end
    assert(adapter.queueAttachments(p,selection)==false and #f.queue.queue==pending,
        'an unowned producer must retain the legacy path before anything is queued')
    e.ISInventoryPaneContextMenu.onRemoveUpgradeWeapon=original
    -- Deliberate duplicate selection must not produce another removal.
    assert(bulk.queueAttachments(p,{{item=first,parts={parts[1],parts[2],parts[1]}},
        {item=second,parts={parts[3]}}})==3)
    local later=laterChoice and f.tool(3431,'Base.Magazine',inventory)
    if later then e.ISInventoryPaneContextMenu.OnPrimaryWeapon({later},0)end
    local tail=f.book(3430,inventory);e.ISInventoryPaneContextMenu.readItem(tail,0)
    local removed,equips,pickups,returns,read=0,0,{}, {},false
    local trace={}
    local function countTransfer(row)
        local counts=row.destContainer==inventory and pickups or returns
        counts[row.item.id]=(counts[row.item.id]or 0)+1
    end
    for _=1,80 do
        local row=f.queue.current
        if not row then break end
        trace[#trace+1]=row.Type..':'..tostring(row.item and row.item.id)
        if row.Type=='ISQueueActionsAction' and row:waitToStart()then
            assert(not row:waitToStart(),'settlement must finish after exact native outcomes')
        end
        f.start(row)
        local equip=row.Type=='ISEquipWeaponAction' or row.Type=='ISUnequipAction'
        if row.Type=='ISInventoryTransferAction'then
            countTransfer(row)
            if client then f.deliver(row)end
        end
        if equip then
            if row.Type=='ISEquipWeaponAction' and row.item==screw then equips=equips+1 end
            if client then
                if row.Type=='ISUnequipAction'then row.toolkitNativeTransaction,row.toolkitNativeKind=97,row.Type;f.acknowledge(row,'started')end
                assert(row:complete());f.acknowledge(row,'completed')
            end
        end
        if row.Type=='ISRemoveWeaponUpgrade'then
            removed=removed+1
            assert(p.primary==screw and row.isValid==e.ISRemoveWeaponUpgrade.isValid
                and row.start==e.ISRemoveWeaponUpgrade.start and row.complete==e.ISRemoveWeaponUpgrade.complete,
                'bulk must execute the untouched native attachment body')
            e.PZSurvivorToolkit.ActionQueueLifecycle.started(row)
            if client then
                row.toolkitNativeTransaction,row.toolkitNativeKind=100+removed,row.Type
                f.acknowledge(row,'started');assert(row:complete());f.acknowledge(row,'completed')
            end
        end
        if row.Type=='ISQueueActionsAction'then row:update()end
        if row.Type=='ISReadABook'then
            read=true
            assert(first.container==f.source and second.container==f.source
                and screw.container==(held and inventory or f.source),'returns must finish before the independent tail')
            assert(p.primary==(later or held and screw or primary)and p.secondary==secondary)
        end
        if row.Type=='ISInventoryTransferAction'then
            f.phase(row,'perform')
            for _=1,5 do
                if #row.queueList==0 then break end
                countTransfer(row)
                if client then f.deliver(row)end
                f.phase(row,'perform')
            end
            assert(#row.queueList==0)
            if not client then f.phase(row,'complete')end
            f.remove(row);f.queue:tick()
        else f.dispatch(row,'perform')end
        if stale and removed==1 and first.parts.Sling==parts[2]then
            local replacement=f.tool(3440,'Base.Sling',nil);replacement.container=nil
            replacement.getPartType=function()return 'Sling'end
            replacement.canDetach=function()return true end
            first.parts.Sling=replacement
        end
    end
    assert(read and not f.queue.current and paid==(stale and 2 or 3) and removed==paid,
        'the selected parts and independent tail must finish exactly once: '..tostring(client)..' '..tostring(queueEnabled)..' stale='..tostring(stale)..' held='..tostring(held)..' paid='..paid..' removed='..removed..' read='..tostring(read)..' current='..tostring(f.queue.current and f.queue.current.Type)..' trace='..table.concat(trace,' '))
    assert(equips==(held and 0 or 1),'the batch must share one native screwdriver equip')
    assert(pickups[first.id]==1 and pickups[second.id]==1 and returns[first.id]==1 and returns[second.id]==1,
        'each exact gun must have one preparation and one final return')
    assert(held or pickups[screw.id]==1 and returns[screw.id]==1,'shared screwdriver must return once')
    for index,part in ipairs(parts)do
        if not stale or index~=2 then assert(part.container==inventory)end
    end
end
for _,client in ipairs({false,true})do
    for _,queue in ipairs({false,true})do
        check(client,queue)
        check(client,queue,true)
        check(client,queue,false,true)
        check(client,queue,false,false,true)
    end
end
if TestCoverage then TestCoverage('source-contract','passed','Bulk attachment exact parts, shared native preparations, stale slot admission and final returns before the independent tail.')end
