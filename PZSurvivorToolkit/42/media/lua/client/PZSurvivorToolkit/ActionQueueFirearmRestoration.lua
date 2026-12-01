-- Context commands may temporarily equip a gun taken from a carried bag.
-- Vanilla still owns all rounds, magazine outputs, and reload animations.
require 'TimedActions/ISEjectMagazine'
require 'TimedActions/ISInsertMagazine'
require 'TimedActions/ISRackFirearm'
require 'TimedActions/ISReloadWeaponAction'
require 'TimedActions/ISUnloadBulletsFromFirearm'

local Toolkit = PZSurvivorToolkit
local Proof = require 'PZSurvivorToolkit/SourceProof'
local FirearmReturn = {}
local menuFile = 'ISInventoryPaneContextMenu.lua'
local actionsPath = 'media/lua/shared/TimedActions/'
local profiles = {
    {'onEjectMagazine', 'ISEjectMagazine', 3525914294, 1933, 2306},
    {'onInsertMagazine', 'ISInsertMagazine', 1801592168, 1948, 2321},
    {'onRackGun', 'ISRackFirearm', 3852187013, 1954, 2327},
    {'onLoadBulletsIntoFirearm', 'ISReloadWeaponAction', 2545572102, 1959, 2332},
    {'onUnloadBulletsFromFirearm', 'ISUnloadBulletsFromFirearm', 909678158, 1966, 2339},
}
local registrations = {}
local sources = {}

local function ref(item)
    return {item=item, id=item:getID(), kind=item:getFullType()}
end

local function same(item, saved)
    return item and saved and item:getID()==saved.id and item:getFullType()==saved.kind
        and (item==saved.item or isClient())
end

local function rootItem(target, saved)
    if not saved then return end
    local item=target.inventory:getItemById(saved.id)
    if same(item,saved) and item:getContainer()==target.inventory then return item end
end

local function preparation(action, target)
    local kind=action.Type
    if kind=='ISQueueActionsAction' and Toolkit.ActionQueueOperations.isCommand(action) then return 'ignore' end
    local item=action.item
    if not item or not instanceof(item,'InventoryItem') then return end
    if kind=='ISInventoryTransferAction' then
        local policy=Toolkit.ActionQueuePolicy
        if not policy.isOrdinaryTransfer(action) or action.destContainer~=target.inventory
            or not policy.isCarriedContainer(action.srcContainer,target.actor) then return end
        if same(item,target.weapon) or same(item,target.magazine) or item:getFullType()==target.looseAmmo then return 'gear' end
    elseif kind=='ISEquipWeaponAction' and action.primary and not action.twoHands and not action.fromHotbar
        and not action.alwaysTurnOn and same(item,target.weapon) then return 'gear' end
end

local function matchesBody(action, target)
    return same(action.gun,target.weapon)
        and (target.body~='ISInsertMagazine' or same(action.magazine,target.magazine))
end

local function observeStarted(_, target)
    local gun=rootItem(target,target.weapon)
    if not gun or target.actor:getPrimaryHandItem()~=gun then return end
    local count=gun:getCurrentAmmoCount()
    local snapshot={rounds=count+(gun:isRoundChambered() and 1 or 0)}
    if target.body=='ISInsertMagazine' then
        local magazine=rootItem(target,target.magazine)
        if not magazine or gun:isContainsClip() then return end
        snapshot.magazineRounds=magazine:getCurrentAmmoCount()
        snapshot.chambered=gun:isRoundChambered()
    end
    return snapshot
end

local function paid(_, target, snapshot)
    local gun=rootItem(target,target.weapon)
    if not gun then return false end
    local count=gun:getCurrentAmmoCount()
    if target.body=='ISInsertMagazine' then
        return gun:isContainsClip() and not target.inventory:getItemWithIDRecursiv(target.magazine.id)
            and count+(gun:isRoundChambered() and 1 or 0)==snapshot.magazineRounds+(snapshot.chambered and 1 or 0)
    elseif target.body=='ISEjectMagazine' then
        return not gun:isContainsClip() and count==0
    elseif target.body=='ISUnloadBulletsFromFirearm' then
        return count==0
    elseif target.body=='ISReloadWeaponAction' then
        return count>=0 and count<=gun:getMaxAmmo() and count+(gun:isRoundChambered() and 1 or 0)>=snapshot.rounds
    end
    -- A rack may simply close the bolt or fail its native unjam roll.
    return target.body=='ISRackFirearm'
end

local function acceptsChild(target, action)
    if (target.body~='ISInsertMagazine' and target.body~='ISReloadWeaponAction')
        or action.Type~='ISRackFirearm' or not same(action.gun,target.weapon) then return false end
    return Toolkit.ActionQueuePolicy.matchesNative(action)
end

local function carried(actor, item, inventory)
    if item:getWorldItem() then return false end
    local source=item:getContainer()
    return source==inventory or source and Toolkit.ActionQueuePolicy.isCarriedContainer(source,actor)
end

local function pinnedMod(filename, mod, hash)
    if sources[filename]==nil then
        sources[filename]=Proof.matches('media/lua/shared/'..filename,hash,mod,true)
    end
    return sources[filename]
end

local function reviewedCallback(class, body, key)
    local callback=class[key]
    if Proof.closure(callback,body..'.lua') then return true end
    local bow=WPANC and WPANC.BowReload
    if (body=='ISReloadWeaponAction' or body=='ISUnloadBulletsFromFirearm') and bow then
        local prefix=body=='ISUnloadBulletsFromFirearm' and 'unload' or ''
        local name=prefix=='' and key or prefix..key:sub(1,1):upper()..key:sub(2)
        local original='_original'..name:sub(1,1):upper()..name:sub(2)
        if callback==bow['_'..name..'Hook'] and Proof.closure(bow[original],body..'.lua')
            and Proof.closure(callback,'WPANC_BowReload.lua')
            and pinnedMod('WPANC_BowReload.lua','WildernessProgressionArcheryNexusCompanion',3277238911) then return true end
    end
    return key=='animEvent' and (body=='ISInsertMagazine' or body=='ISReloadWeaponAction')
        and Proof.closure(callback,'ST_Reloading_Override.lua')
        and pinnedMod('ST_Reloading_Override.lua','STEXPERIENCE_B42',2016962915)
end

local function bind(menu, profile, role)
    local name,body=profile[1],profile[2]
    local class,callback=_G[body],menu[name]
    if registrations[name] or not class or not Proof.closure(callback,menuFile)
        or getFirstLineOfClosure(callback)~=profile[role]
        or not Proof.matches(actionsPath..body..'.lua',profile[3],nil,true) then return end
    local methods={'new','isValid','start','stop','perform','complete','animEvent'}
    for _,key in ipairs(methods) do
        if not reviewedCallback(class,body,key) then return end
    end
    local watch=Proof.captureBindings({
        {owner=_G,keys={'ISInventoryPaneContextMenu',body,'getSpecificPlayer','WPANC'}},
        {owner=menu,keys={'transferIfNeeded','equipWeapon','transferBullets'}},
        {owner=class,keys=methods},
    })
    if not watch then return end
    local binding={class=class,body=body,callback=callback,methods=methods,
        preparation=preparation,matchesBody=matchesBody,observeStarted=observeStarted,paid=paid,
        acceptsChild=acceptsChild}
    local function wrapper(actor, gun, magazine)
        local scrap=Toolkit.ActionQueueWorldScrap
        local inventory=actor and actor:getInventory()
        if not scrap or not inventory or not Toolkit.Settings.automaticRestoration(actor) or not binding.current()
            or not instanceof(gun,'HandWeapon') or gun:getFullType()=='Base.Primitive_Bow' or not gun:getAmmoType()
            or not carried(actor,gun,inventory)
            or (body=='ISInsertMagazine' and (not magazine or not carried(actor,magazine,inventory)))
            or Proof.closure(ISTimedActionQueue.add,'BulkFirearms.lua') then return callback(actor,gun,magazine) end
        local target={object=gun,weapon=ref(gun),inventory=inventory,actor=actor,body=body}
        if magazine then target.magazine=ref(magazine) end
        if body=='ISReloadWeaponAction' then target.looseAmmo=gun:getAmmoType():getItemKey() end
        return scrap.firearm(callback,actor,target,binding,actor,gun,magazine)
    end
    binding.resume=function(target)
        if not binding.current() then return end
        local actor,inventory=target.actor,target.inventory
        local gun=inventory:getItemWithIDRecursiv(target.weapon.id)
        if not same(gun,target.weapon) or not carried(actor,gun,inventory) then return end
        local magazine
        if target.magazine then
            magazine=inventory:getItemWithIDRecursiv(target.magazine.id)
            if not same(magazine,target.magazine) or not carried(actor,magazine,inventory) then return end
        end
        return wrapper(actor,gun,magazine)
    end
    binding.current=function() return menu[name]==wrapper and watch() end
    registrations[name]=wrapper
    menu[name]=wrapper
end

function FirearmReturn.install()
    if P4TidyUpMeister or getActivatedMods():contains('P4TidyUpMeister')
        or not Toolkit.ActionQueueRestoration.prepareOwnHandIntent() then return end
    local menu=ISInventoryPaneContextMenu
    local menuPath='media/lua/client/ISUI/'..menuFile
    local role
    if Proof.matches(menuPath,3980587789) then role=4
    elseif Proof.matches(menuPath,1708080922) then role=5 end
    if not role or not Proof.closure(menu.equipWeapon,menuFile) or not Proof.closure(menu.transferIfNeeded,menuFile)
        or not Proof.closure(menu.transferBullets,menuFile) then return end
    for _,profile in ipairs(profiles) do bind(menu,profile,role) end
end

Events.OnGameStart.Add(FirearmReturn.install)
return FirearmReturn
