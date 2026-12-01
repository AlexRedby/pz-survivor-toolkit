local C={}
local bodies={['upgrade-install']='ISUpgradeWeapon',['upgrade-remove']='ISRemoveWeaponUpgrade'}
local callbacks={['upgrade-install']='onUpgradeWeapon',['upgrade-remove']='onRemoveUpgradeWeapon'}
local function find(menu,callback,weapon,part,player)
 local found
 for _,option in ipairs(menu.options)do
  if option.onSelect==callback and option.target==weapon and option.param1==part and option.param2==player then
   assert(not found,'duplicate exact weapon upgrade option');found=option
  end
  if option.subOption then local nested=find(menu:getSubMenu(option.subOption),callback,weapon,part,player)
   if nested then assert(not found,'duplicate nested upgrade option');found=nested end
  end
 end
 return found
end
function C.produce(s,evidence)
 if require("QueueWeaponUpgradeRestoration").stopStage(s.ids.case)or require("QueueWeaponUpgradeRestoration").bulk(s.ids.case)then return require("QueueWeaponUpgradeLifecycleClient").produce(s,evidence)end
 local p,ids=s.player,s.ids;local inv=p:getInventory();local gun=assert(inv:getItemWithIDRecursiv(ids.gunId),'selected gun missing from carried bag')
 local part=ids.case=='upgrade-install'and inv:getItemById(ids.partId)or gun:getWeaponPart(ids.partType)
 assert(part and part:getID()==ids.partId,'upgrade exact selected part missing')
 local callback=assert(ISInventoryPaneContextMenu[callbacks[ids.case]])
 local menu=ISInventoryPaneContextMenu.createMenu(p:getPlayerNum(),true,{gun},0,0,getPlayerInventory(p:getPlayerNum()).inventoryPane)
 local option=assert(find(menu,callback,gun,part,p),'actual native weapon upgrade option missing')
 assert(not option.notAvailable,'weapon upgrade option unavailable')
 local source=assert(getFilenameOfClosure(callback))
 assert(source:match('ActionQueueWeaponUpgrades.lua$'),'own upgrade menu binding unavailable')
 option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4,option.param5,option.param6,option.param7,option.param8)
 menu:hideAndChildren()
 local body
 for _,action in ipairs(ISTimedActionQueue.getTimedActionQueue(p).queue)do
  if action.Type==bodies[ids.case]then assert(not body,'duplicate upgrade body');body=action end
 end
 assert(body and body.weapon==gun and (ids.case=='upgrade-install'and body.part==part or ids.case=='upgrade-remove'and body.partType==ids.partType),'native upgrade body exact selection differs')
 local bodySource=assert(getFilenameOfClosure(body.complete))
 assert(bodySource:match(bodies[ids.case]..'.lua$'),'native upgrade complete was replaced')
 return{producer='ISInventoryPaneContextMenu.createMenu/'..callbacks[ids.case],bodyType=bodies[ids.case],expectedBodyItemId=ids.gunId,
  selectedGunId=ids.gunId,selectedPartId=ids.partId,menuExact=true,menuSource=source,bodySource=bodySource,noP4=not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister')}
end
function C.tick(s,evidence,queue)
 if require('QueueWeaponUpgradeRestoration').stopStage(s.ids.case)or require('QueueWeaponUpgradeRestoration').bulk(s.ids.case)then require('QueueWeaponUpgradeLifecycleClient').tick(s,evidence,queue)end
end
function C.done(s,evidence)
 if require('QueueWeaponUpgradeRestoration').stopStage(s.ids.case)or require('QueueWeaponUpgradeRestoration').bulk(s.ids.case)then require('QueueWeaponUpgradeLifecycleClient').done(s,evidence)end
end
return C
