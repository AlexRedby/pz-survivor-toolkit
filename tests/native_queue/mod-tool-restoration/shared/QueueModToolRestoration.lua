local Medical=require 'QueueMedicalRestoration'
local Inventory=require 'QueueRestorationInventory'
local Field=require 'QueueFieldRestoration'
local Fishing=require 'QueueFishingRestoration'
local Farming=require 'QueueFarmingRestoration'
local Upgrades=require 'QueueWeaponUpgradeRestoration'
local Firearms=require 'QueueFirearmRestoration'
local F={find=Inventory.find,same=Inventory.same}
function F.module(case)
    if case:match('^animal%-feed%-carried') then return require 'QueueCarriedFeed' end
    if case=='compost'then return require 'QueueConsumableRestoration' end
    if case:match('^cut%-') then return require 'QueueVegetationStop' end
    if case:match('^archery%-') then return require 'QueueArcheryRestoration' end
    if case:match('^cart%-') then return require 'QueueCartRestoration' end
    if case:match('^repair%-') then return require 'QueueInventoryRepairFixture' end
    if case:match('^animal%-hook%-') then return require 'QueueHookRestoration' end
    if case:match('^animal%-trough') then return require 'QueueTroughRestoration' end
    if case:match('^animal%-lure') then return require 'QueueLureRestoration' end
    if case:match('^animal%-slaughter') then return require 'QueueSlaughterRestoration' end
    if case:match('^animal%-hutch') then return require 'QueueHutchRestoration' end
    if case:match('^animal%-rake') then return require 'QueueRakeRestoration' end
    if string.sub(case,1,7)=='animal-'then return require 'QueueAnimalRestoration' end;if string.sub(case,1,9)=="worksite-" then return require "QueueWorksiteRestoration" end;if string.sub(case,1,8)=='firearm-'then return Firearms end;if string.sub(case,1,8)=='upgrade-'then return Upgrades end;if string.sub(case,1,8)=='farming-'then return Farming end;if string.sub(case,1,8)=='fishing-'then return Fishing end;if string.sub(case,1,6)=='towel-'or case=='ground-fill'then return Field end
    if case=='medical-disinfect' or case=='medical-stitch'then return Medical end
    error('unknown mod tool restoration case '..case)
end
-- Wait for both the empty hands and the old gear removals before another
-- Host seed. Sending the clear and the new equip together can erase the
-- next grip after the client has already seen the correct baseline.
function F.releaseGear(ids)
 if ids.case=='fishing-line-hotbar' then return {ids.rodId,ids.bagId,ids.otherBagId,ids.tailId,ids.primaryId,ids.secondaryId} end
 if ids.case:match('^cut%-') then return {ids.toolId,ids.bagId,ids.tailId,ids.oldPrimaryId,ids.oldSecondaryId} end
 if ids.case:match('^firearm%-') then return {ids.gunId,ids.bagId,ids.otherBagId,ids.tailId,ids.primaryId,ids.secondaryId} end
end
function F.prepare(player,case,target,proof,previous)
 if previous then F.module(previous.ids.case).dispose(previous)end
 return F.module(case).prepare(player,case,target,proof)
end
function F.resolve(player,ids)return F.module(ids.case).resolve(player,ids)end
function F.snapshot(s)return F.module(s.ids.case).snapshot(s)end
function F.verify(s)return F.module(s.ids.case).verify(s)end
return F
