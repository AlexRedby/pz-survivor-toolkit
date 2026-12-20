-- Context commands may temporarily equip a gun taken from a carried bag.
-- Vanilla still owns all rounds, magazine outputs, and reload animations.
require 'TimedActions/ISEjectMagazine'
require 'TimedActions/ISInsertMagazine'
require 'TimedActions/ISRackFirearm'
require 'TimedActions/ISReloadWeaponAction'
require 'TimedActions/ISChamberRound'
require 'TimedActions/ISUnloadBulletsFromFirearm'

local Toolkit = PZSurvivorToolkit
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Preparation = require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local ref, same, inRoot = Preparation.reference, Preparation.matches, Preparation.inRoot
local carried, carriedPickup = Preparation.isCarried, Preparation.isCarriedPickup
local FirearmReturn = {}
local menuFile = 'ISInventoryPaneContextMenu.lua'
local actionsPath = 'media/lua/shared/TimedActions/'
local profiles = {
    {'onEjectMagazine', 'ISEjectMagazine', 3525914294, 1937, 2311},
    {'onInsertMagazine', 'ISInsertMagazine', 1801592168, 1952, 2326},
    {'onRackGun', 'ISRackFirearm', 3852187013, 1958, 2332},
    {'onLoadBulletsIntoFirearm', 'ISReloadWeaponAction', 1423851546, 1963, 2337},
    {'onUnloadBulletsFromFirearm', 'ISUnloadBulletsFromFirearm', 909678158, 1970, 2344},
}
local registrations = {}
local sources = {}

local function preparation(action, target)
    local kind=action.Type
    if kind=='ISQueueActionsAction' and Toolkit.ActionQueueOperations.isCommand(action) then return 'ignore' end
    local item=action.item
    if not item or not instanceof(item,'InventoryItem') then return end
    if kind=='ISInventoryTransferAction' then
        if not carriedPickup(action,target) then return end
        if same(item,target.weapon) or same(item,target.magazine) or item:getFullType()==target.looseAmmo then return 'gear' end
    elseif kind=='ISEquipWeaponAction' and action.primary and not action.fromHotbar and not action.alwaysTurnOn
        and same(item,target.weapon) and (action.twoHands==true)==(target.twoHands==true) then return 'gear' end
end

local function matchesBody(action, target)
    return same(action.gun,target.weapon)
        and (target.body~='ISInsertMagazine' or same(action.magazine,target.magazine))
end

local function observeStarted(_, target)
    local gun=inRoot(target.inventory,target.weapon)
    if not gun or target.actor:getPrimaryHandItem()~=gun then return end
    local count=gun:getCurrentAmmoCount()
    local snapshot={rounds=count+(gun:isRoundChambered() and 1 or 0)}
    if target.body=='ISInsertMagazine' then
        local magazine=inRoot(target.inventory,target.magazine)
        if not magazine or gun:isContainsClip() then return end
        snapshot.magazineRounds=magazine:getCurrentAmmoCount()
        snapshot.chambered=gun:isRoundChambered()
    elseif target.body=='ISReloadWeaponAction' and not gun:isRoundChambered() then
        snapshot.loose=target.inventory:getItemCountRecurse(target.looseAmmo)
    end
    return snapshot
end

local function paid(_, target, snapshot)
    local gun=inRoot(target.inventory,target.weapon)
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
        if target.childType=='ISChamberRound' then
            -- The parent fills the gun and the child takes a separate loose
            -- round. Host can deliver either inventory change after Done.
            local chambered=gun:isRoundChambered()
            local paid=chambered and snapshot.loose and snapshot.loose>0
                and count>=snapshot.rounds and count<=gun:getMaxAmmo()
                and target.inventory:getItemCountRecurse(target.looseAmmo)+count+1==snapshot.loose+snapshot.rounds
            return paid,not isClient()
        end
        return count>=0 and count<=gun:getMaxAmmo() and count+(gun:isRoundChambered() and 1 or 0)>=snapshot.rounds
    end
    -- A rack may simply close the bolt or fail its native unjam roll.
    return target.body=='ISRackFirearm'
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

-- Only a native reload can insert this child. The keyboard command uses
-- the same class and is deliberately outside this restoration contract.
local chamberMethods={'new','isValid','start','update','stop','perform','complete','serverStart','getDuration','chamberRound'}
local inherited={'isValidStart','waitToStart','begin','serverStop','animEvent','forceComplete','forceStop','forceCancel'}
local function chamberCheck()
    local class,reload,base=ISChamberRound,ISReloadWeaponAction,ISBaseTimedAction
    if not class or class.Type~='ISChamberRound' or not Proof.matches(actionsPath..'ISChamberRound.lua',2924007756,nil,true)
        or not reviewedCallback(reload,'ISReloadWeaponAction','loadAmmo')
        or not Proof.closure(reload.setReloadSpeed,'ISReloadWeaponAction.lua') then return end
    for _,key in ipairs(chamberMethods) do
        if not Proof.closure(class[key],'ISChamberRound.lua') then return end
    end
    local watch=Proof.captureBindings({
        {owner=_G,keys={'ISChamberRound','ISReloadWeaponAction','ISBaseTimedAction'}},
        {owner=base,keys=inherited},
        {owner=class,keys=chamberMethods},
        {owner=reload,keys={'loadAmmo','setReloadSpeed'}},
    })
    if not watch then return end
    return function(target,action)
        if not watch() or class.Type~='ISChamberRound' or getmetatable(action)~=class
            or action.character~=target.actor or not target.looseAmmo or action.ammoKey~=target.looseAmmo
            or action.onStartFunc or action.onCompleteFunc or action.onCancelFunc or action.onFailFunc
            or action.additionalTest or action.retriggerLastAction then return false end
        for _,key in ipairs(chamberMethods) do
            if action[key]~=class[key] then return false end
        end
        for _,key in ipairs(inherited) do
            if action[key]~=base[key] then return false end
        end
        return true
    end
end

local function childMatcher(body)
    local chamber=body=='ISReloadWeaponAction' and chamberCheck()
    return function(target, action)
        if not same(action.gun,target.weapon) or target.childType and target.childType~=action.Type then return false end
        if action.Type=='ISChamberRound' then return chamber and chamber(target,action) end
        return (body=='ISInsertMagazine' or body=='ISReloadWeaponAction') and action.Type=='ISRackFirearm'
            and Toolkit.ActionQueuePolicy.matchesNative(action)
    end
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
        acceptsChild=childMatcher(body)}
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
        if body=='ISReloadWeaponAction' then
            target.looseAmmo=gun:getAmmoType():getItemKey()
            -- The menu asks for primary only. The native constructor forces
            -- both hands for integral weapons such as the JS-2000.
            target.twoHands=gun:isRequiresEquippedBothHands() and not gun:getMagazineType()
                and gun:haveChamber() and gun:isRackAfterShoot()
        end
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
    if not Toolkit.ActionQueueRestoration.prepareOwnHandIntent() then return end
    local menu=ISInventoryPaneContextMenu
    local menuPath='media/lua/client/ISUI/'..menuFile
    local role
    if Proof.matches(menuPath,2508918337) then role=4
    elseif Proof.matches(menuPath,3617806727) then role=5 end
    if not role or not Proof.closure(menu.equipWeapon,menuFile) or not Proof.closure(menu.transferIfNeeded,menuFile)
        or not Proof.closure(menu.transferBullets,menuFile) then return end
    for _,profile in ipairs(profiles) do bind(menu,profile,role) end
end

Events.OnGameStart.Add(FirearmReturn.install)
return FirearmReturn
