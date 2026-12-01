-- Exercise stock insert, reload and their generated rack through the real queue.
-- Host's authoritative ammo mutation and reply arrival are separate inputs.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Game Lua is required.') end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local methods={'onEjectMagazine','onInsertMagazine','onRackGun','onLoadBulletsIntoFirearm','onUnloadBulletsFromFirearm'}
local function fixture(client,reviewed,queueEnabled)
    local f=create(client,{p4=false,carried=true,queue=queueEnabled,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,
        beforeQueueLoad=function(e,native,nativeFunction)
            e.triggerEvent=function()end;e.sendEquip=function()end
            e.ISMoveableSpriteProps={}
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
            if not CleanUIInventoryContextMenuSource then
                local path='client/ISUI/ISInventoryPaneContextMenu.lua'
                nativeFunction(path,'ISInventoryPaneContextMenu.wearItem = function(')
                nativeFunction(path,'ISInventoryPaneContextMenu.transferBullets = function(')
                for _,method in ipairs(methods) do nativeFunction(path,'ISInventoryPaneContextMenu.'..method..' = function(') end
            end
        end})
    local e,p,inventory=f.env,f.player,f.inventory
    local gun=f.tool(3701,'Base.Pistol',f.source);gun.class='HandWeapon'
    local _,bag=f.createCarriedBag(3799)
    local clip=f.tool(3702,'Base.9mmClip',bag)
    local primary=f.tool(3703,'Base.Book',inventory);primary.class='Literature'
    local secondary=f.tool(3704,'Base.Pencil',inventory)
    local tail=f.book(3705,inventory)
    p.primary,p.secondary=primary,secondary
    p.isEquipped=function(self,item)return self.primary==item or self.secondary==item end
    p.removeFromHands=function(self,item)
        if self.primary==item then self.primary=nil end
        if self.secondary==item then self.secondary=nil end
    end
    p.hasEquippedTag=function()return false end
    p.hasWornTag=p.hasEquippedTag
    p.getWornItem=function()end
    p.setVariable=function()end
    p.getMoodles=function()return {getMoodleLevel=function()return 0 end}end
    inventory.Remove=inventory.DoRemoveItem
    inventory.getItemWithIDRecursiv=function(self,id)return self:getItemById(id) or f.source:getItemById(id) or bag:getItemById(id)end
    gun.getAmmoType=function()return {getItemKey=function()return 'Base.Bullets9mm'end}end
    gun.getSwingAnim=function()return 'Handgun'end
    gun.getMagazineType=function()return 'Base.9mmClip'end
    gun.getCurrentAmmoCount=function(self)return self.ammo or 0 end
    gun.setCurrentAmmoCount=function(self,count)self.ammo=count end
    gun.isContainsClip=function(self)return self.clip==true end
    gun.setContainsClip=function(self,value)self.clip=value end
    gun.isRoundChambered=function(self)return self.chamber==true end
    gun.setRoundChambered=function(self,value)self.chamber=value end
    gun.haveChamber=function()return true end
    gun.getWeaponReloadType=function()return 'handgun'end
    gun.isJammed=function()return false end
    gun.isSpentRoundChambered=function()return false end
    gun.getSpentRoundCount=function()return 0 end
    gun.setJammed=function()end
    gun.getAmmoPerShoot=function()return 1 end
    gun.getJamGunChance=function()return 0 end
    gun.getInsertAmmoStopSound=function()end
    clip.getCurrentAmmoCount=function()return 4 end
    e.Perks={Reloading='Reloading'}
    e.CharacterActionAnims.Reload='Reload'
    e.ZombRand=function()return 0 end
    e.addXp=function()end
    e.sendRemoveItemFromContainer=function(box,item)assert(box==inventory and item==clip)end
    e.syncHandWeaponFields=function(actor,item)assert(actor==p and item==gun)end
    e.PZSurvivorToolkit.Settings.forceReequip=function()return false end
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local adapter=e.require('PZSurvivorToolkit/ActionQueueFirearmRestoration')
    local menu=e.ISInventoryPaneContextMenu
    local original={}
    for _,method in ipairs(methods) do original[method]=menu[method] end
    if not reviewed then e.ISInsertMagazine.animEvent=function()error('unknown animation should not be bound')end end
    adapter.install()
    for _,method in ipairs(methods) do
        assert((menu[method]~=original[method])==(reviewed or method~='onInsertMagazine'),
            'context firearm binding mismatch: '..method)
    end
    return f,gun,clip,primary,secondary,tail
end

local function check(client,queueEnabled,integral,hostGrip)
    local f,gun,clip,primary,secondary,tail=fixture(client,true,queueEnabled)
    local e,p,queue=f.env,f.player,f.queue
    local body,rack,read,late
    local bodyType=integral and 'ISReloadWeaponAction' or 'ISInsertMagazine'
    local input=clip
    if integral then
        local _,ammoBag=f.createCarriedBag(3797)
        input=f.tool(3706,'Base.Bullets9mm',ammoBag)
        gun.getMagazineType=function()end
        gun.getMaxAmmo=function()return 6 end
        gun.needToBeClosedOnceReload=function()return false end
        local function ammunition(where)
            local items=f.list(input.container and (not where or input.container==where) and {input} or {})
            items.remove=function(self,one)
                assert(one==input and self.values[1]==input)
                table.remove(self.values,1)
            end
            return items
        end
        f.inventory.getItemCountRecurse=function()return ammunition():size() end
        f.inventory.getSomeTypeRecurse=function()return ammunition() end
        f.inventory.getSomeType=function(self)return ammunition(self) end
        e.sendRemoveItemFromContainer=function(box,item)assert(box==f.inventory and item==input)end
        e.ISInventoryPaneContextMenu.onLoadBulletsIntoFirearm(p,gun)
    else
        e.ISInventoryPaneContextMenu.onInsertMagazine(p,gun,clip)
    end
    e.ISInventoryPaneContextMenu.readItem(tail,0)
    for _=1,30 do
        local row=queue.current
        if not row then break end
        if row.Type=='ISQueueActionsAction' and row:waitToStart() then
            if late then
                assert(row:waitToStart() and gun.container==f.inventory,
                    'cleanup ran before the exact rack terminal acknowledgement')
                f.acknowledge(late,'completed');late=nil
            end
            assert(not row:waitToStart(),'expected cleanup to be ready')
        end
        f.start(row)
        if client and row.Type=='ISInventoryTransferAction' then f.deliver(row) end
        if client and row.Type=='ISEquipWeaponAction' then
            assert(row:complete())
            f.acknowledge(row,'completed')
        end
        if row.Type==bodyType or row.Type=='ISRackFirearm' then
            assert(p.primary==gun and gun.container==f.inventory,'gun returned before native chain')
            e.PZSurvivorToolkit.ActionQueueLifecycle.started(row)
            if client then
                row.toolkitNativeTransaction= row.Type==bodyType and 71 or 72
                row.toolkitNativeKind=row.Type
                f.acknowledge(row,'started')
            end
            if row.Type==bodyType then
                assert(not body and input.container==f.inventory)
                body=row
                if client then
                    f.inventory:Remove(input)
                    gun:setContainsClip(not integral);gun:setCurrentAmmoCount(integral and 1 or clip:getCurrentAmmoCount())
                    f.acknowledge(row,'completed')
                else
                    row:animEvent('loadFinished',nil)
                end
            else
                assert(body and not rack and row.gun==gun and gun:isContainsClip()==not integral,'exact native rack missing')
                rack=row
                if client then
                    gun:setCurrentAmmoCount(integral and 0 or 3);gun:setRoundChambered(true)
                    if hostGrip=='proxy' then
                        local proxy={}
                        for key,value in pairs(gun) do proxy[key]=value end
                        p.primary=proxy
                    elseif hostGrip=='clear' then p.primary,p.secondary=nil,nil end
                    late=row
                else
                    row:animEvent('rackBullet',nil)
                    row:animEvent('rackingFinished',nil)
                end
            end
        end
        if row.Type=='ISQueueActionsAction' then row:update() end
        if row.Type=='ISReadABook' then read=true end
        f.dispatch(row,'perform')
    end
    assert(body and rack and read and not late and not queue.current,'native chain or independent tail did not finish')
    assert(gun.container==f.source and p.primary==primary and p.secondary==secondary,
        'the borrowed gun or original hands did not return')
    assert(not input.container and gun:isContainsClip()==not integral and gun:isRoundChambered()
        and gun:getCurrentAmmoCount()==(integral and 0 or 3),'ammunition must be paid exactly once')
end

local function deferredHeldReload(queueEnabled)
    local f,gun=fixture(false,true,queueEnabled)
    local e,p,inventory,queue=f.env,f.player,f.inventory,f.queue
    f.source:DoRemoveItem(gun);inventory:AddItem(gun)
    p:setPrimaryHandItem(gun)
    gun:setContainsClip(true);gun:setCurrentAmmoCount(2)
    gun.getMaxAmmo=function()return 15 end
    gun.getEjectAmmoStopSound=function()end
    inventory.getItemCountRecurse=function()return 0 end
    local ejected,choices
    gun.getBestMagazine=function()
        choices=(choices or 0)+1
        return ejected
    end
    e.instanceItem=function(kind)
        assert(kind=='Base.9mmClip')
        ejected=f.tool(3798,kind);ejected.container=nil
        ejected.setCurrentAmmoCount=function(self,count)self.count=count end
        ejected.getCurrentAmmoCount=function(self)return self.count end
        ejected.getMaxAmmo=gun.getMaxAmmo
        ejected.getAmmoType=gun.getAmmoType
        return ejected
    end
    e.sendAddItemToContainer=function(box,item)
        assert(box==inventory and item==ejected and item.container==inventory)
    end
    e.require('TimedActions/ISLoadBulletsInMagazine')
    e.ISReloadWeaponAction.BeginAutomaticReload(p,gun)
    local eject,deferred=queue.queue[1],queue.queue[2]
    assert(eject.Type=='ISEjectMagazine' and deferred.Type=='ISQueueActionsAction'
        and deferred.addActionsFunction==e.ISReloadWeaponAction.ReloadBestMagazine and choices==1 and not ejected)
    f.start(eject);eject:animEvent('unloadFinished',nil);f.dispatch(eject,'perform')
    assert(queue.current==deferred and ejected and choices==1 and not gun:isContainsClip())
    f.start(deferred)
    local load,insert=queue.queue[2],queue.queue[3]
    assert(choices==2 and #queue.queue==3 and load.Type=='ISLoadBulletsInMagazine'
        and insert.Type=='ISInsertMagazine' and insert.magazine==ejected and insert.gun==gun,
        'deferred native reload must use the exact magazine issued by eject')
    assert(p:getPrimaryHandItem()==gun and gun.container==inventory,'held auto reload acquired a gun loan')
end

fixture(false,false,true)
for _,enabled in ipairs({false,true}) do
    check(false,enabled)
    check(true,enabled)
    check(false,enabled,true)
    check(true,enabled,true)
    check(true,enabled,false,'proxy')
    check(true,enabled,false,'clear')
    deferredHeldReload(enabled)
end
if TestCoverage then TestCoverage('source-contract','passed','Stock insert and reload, held deferred selection, exact rack receipts and Host grip restoration.') end
