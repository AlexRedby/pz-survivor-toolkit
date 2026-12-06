require 'ISUI/ISInventoryPaneContextMenu'
local F=require 'QueueMedicalMusicRestoration'
local C={}
local function optionIn(context,handler,input,thread)
 for _,option in ipairs(context.options)do
  if option.target and option.target.Type==handler and option.param1==input and(not thread or option.param2==thread)then return option end
  if option.subOption then local option2=optionIn(context:getSubMenu(option.subOption),handler,input,thread);if option2 then return option2 end end
 end
end
function C.produce(s,evidence)
 local player,ids=s.player,s.ids
 if ids.case=='music-explicit-equip'then
  local device=assert(F.find(player,ids.deviceId))
  ISInventoryPaneContextMenu.OnPrimaryWeapon({device},player:getPlayerNum())
  return{producer='ISInventoryPaneContextMenu.OnPrimaryWeapon',bodyType='ISEquipWeaponAction',expectedBodyItemId=ids.deviceId,explicitDeviceId=ids.deviceId}
 elseif ids.case=='music-manual-transfer'then
  local device=assert(F.find(player,ids.deviceId));local destination=assert(F.find(player,ids.otherBagId)):getItemContainer()
  local action=ISInventoryTransferUtil.newInventoryTransferAction(player,device,device:getContainer(),destination)
  ISTimedActionQueue.add(action)
  return{producer='ISInventoryTransferUtil.newInventoryTransferAction',bodyType='ISInventoryTransferAction',expectedBodyItemId=ids.deviceId,explicitDeviceId=ids.deviceId}
 elseif ids.case=='music-disassemble'then
  local input=assert(F.find(player,ids.inputId));assert(NMDeviceDisassembly.resolveScrewdriver(player)==input,'New Music selected a same-type decoy')
  NMContextMenusEnv.queueDeviceDisassembleAction(player,assert(F.find(player,ids.deviceId)))
  return{producer='NMContextMenusEnv.queueDeviceDisassembleAction',bodyType='NMDisassembleDeviceAction',expectedBodyItemId=ids.deviceId}
 end
 local containers=ISInventoryPaneContextMenu.getContainers(player);local first,second=false,false
 for i=0,containers:size()-1 do local container=containers:get(i);first=first or container==s.bag:getItemContainer();second=second or container==s.other:getItemContainer()end
 if not first or not second then return false end
 local mhp=assert(TwisTonFire_MHP);assert(mhp.handle and mhp.handle.player==player and mhp.handle.playerIndex==player:getPlayerNum(),'Mini Health actual local actor differs')
 local body=player:getBodyDamage():getBodyPart(BodyPartType.ForeArm_L)
 local menu=ISContextMenu.get(player:getPlayerNum(),0,0)
 mhp.MiniHealthTreatment:doBodyPartContextMenu(body,menu)
 local input=assert(F.find(player,ids.inputId));local thread=ids.threadId and assert(F.find(player,ids.threadId))
 local handler=ids.case=='medical-disinfect'and'HDisinfect'or'HStitch'
 local option=assert(optionIn(menu,handler,input:getFullType(),thread and thread:getFullType()),'Mini Health treatment menu missing exact option')
 local closure=assert(getFilenameOfClosure(option.target.perform));assert(closure:match('MiniHealthTreatments.lua$'),'Mini Health handler replaced')
 option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4,option.param5,option.param6,option.param7,option.param8)
 menu:hideAndChildren()
 return{producer='MiniHealthTreatment.doBodyPartContextMenu/'..handler,bodyType=thread and'ISStitch'or'ISDisinfect',expectedBodyItemId=thread and ids.threadId or ids.inputId,handlerSource=closure}
end
return C
