-- Complete selected VRO menus/actions and native transfer/equip, with modeled
-- navigation and Java inventory delivery. This does not establish live Host.
if not NativeActionRoot or not VROHeaterMenuSource and not VROPaidSetupOnly then
 if TestCoverage then
  TestCoverage('source-contract','skipped','Requires --game and --vro-source.')
 end
 return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function execute(env,source,path)
 local chunk=assert(loadstring(source,'@media/lua/'..path));setfenv(chunk,env);return chunk()
end
local function setup(manual,editor,closedHood,paidMode,client)
 local cleanUI=manual and CleanUIInventoryContextMenuSource
 local sources={
  ['Vehicles/ISUI/EHR_ISVehicleMechanics_AddContextMenu']={source=VROHeaterMenuSource,
   path='media/lua/client/Vehicles/ISUI/EHR_ISVehicleMechanics_AddContextMenu.lua',mod='VehicleRepairOverhaul'},
  ['TimedActions/EHRRepairHeater']={source=VROHeaterActionSource,
   path='media/lua/shared/TimedActions/EHRRepairHeater.lua',mod='VehicleRepairOverhaul'},
  ['EHR_VehicleCommands']={source=VROHeaterCommandSource,
   path='media/lua/server/EHR_VehicleCommands.lua',mod='VehicleRepairOverhaul'},
  ['Vehicles/ISUI/VRO Vehicle Salvage']={source=VSOVehicleMenuSource,
   path='media/lua/client/Vehicles/ISUI/VRO Vehicle Salvage.lua',mod='VehicleSalvageOverhaulB42'},
  ['TimedActions/ISVehicleSalvage']={source=VSOVehicleActionSource,
   path='media/lua/shared/TimedActions/ISVehicleSalvage.lua',mod='VehicleSalvageOverhaulB42'},
  ['VRO_SalvageCommands']={source=VSOVehicleCommandSource,
   path='media/lua/server/VRO_SalvageCommands.lua',mod='VehicleSalvageOverhaulB42'},
  ['Vehicles/ISUI/ELR_ISVehicleMechanics_AddContextMenu']={source=VROLightbarMenuSource,
   path='media/lua/client/Vehicles/ISUI/ELR_ISVehicleMechanics_AddContextMenu.lua',mod='VehicleRepairOverhaul'},
  ['ELR_VehicleCommands']={source=VROLightbarCommandSource,
   path='media/lua/server/ELR_VehicleCommands.lua',mod='VehicleRepairOverhaul'},
  ['TimedActions/ELRRepairLightbar']={source=VROLightbarActionSource,
   path='media/lua/shared/TimedActions/ELRRepairLightbar.lua',mod='VehicleRepairOverhaul'},
  ['Vehicles/ISUI/EER_ISVehicleMechanics_AddContextMenu']={source=VROEngineMenuSource,
   path='media/lua/client/Vehicles/ISUI/EER_ISVehicleMechanics_AddContextMenu.lua',mod='VehicleRepairOverhaul'},
  ['EER_VehicleCommands']={source=VROEngineCommandSource,
   path='media/lua/server/EER_VehicleCommands.lua',mod='VehicleRepairOverhaul'},
  ['TimedActions/ISRebuildEngine']={source=VROEngineActionSource,
   path='media/lua/shared/TimedActions/ISRebuildEngine.lua',mod='VehicleRepairOverhaul'},
 }
 local f=create(client==true,{queue=editor==true,carried=true,externalSources=sources,
  cleanUISelectorSource=cleanUI and CleanUIInventoryPaneSource,
  cleanUISelectorCompiledSource=cleanUI and CleanUIInventoryPaneCompiledSource,
  cleanUIContextSource=cleanUI and CleanUIInventoryContextMenuSource,
  activeMods={VehicleRepairOverhaul=true,VehicleSalvageOverhaulB42=paidMode=='salvage'},beforeQueueLoad=function(e,native,nativeFunction)
  e.triggerEvent=function()end;e.sendEquip=function(actor)assert(actor.class=='IsoPlayer')end
  e.ISVehicleMechanics={doPartContextMenu=function()end}
  e.ISVehiclePartMenu={}
  e.ISVehicleMenu={}
  e.ISMoveableSpriteProps={}
  if closedHood then
   native('shared/Vehicles/TimedActions/ISOpenVehicleDoor.lua')
   native('shared/Vehicles/TimedActions/ISCloseVehicleDoor.lua')
  end
  nativeFunction('client/Vehicles/ISUI/ISVehiclePartMenu.lua','function ISVehiclePartMenu.toPlayerInventory(')
  if not cleanUI then nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')end
  -- World navigation is an engine boundary; keep its queue/preparation role.
  e.ISPathFindAction=e.ISBaseTimedAction:derive('ISPathFindAction')
  e.ISPathFindAction.__index=e.ISPathFindAction
  e.ISPathFindAction.pathToVehicleArea=function(self,actor,vehicle,area)
   local action=setmetatable({character=actor,vehicle=vehicle,area=area,maxTime=1},self)
   return action
  end
  e.VRO={IsEngineRebuildEnabled=function()return true end}
  local requireModule=e.require
  e.require=function(module)
   if module=='VRO/VRO_Sandbox'or module=='VRO/Core'then return e.VRO end
   return requireModule(module)
  end
  if paidMode=='salvage' then
   nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
   nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
   e.luautils.walkAdj=function()return true end
   e.luautils.haveToBeTransfered=function(actor,item)return item:getContainer()~=actor:getInventory()end
   execute(e,assert(VSOVehicleActionSource),'shared/TimedActions/ISVehicleSalvage.lua')
   execute(e,assert(VSOVehicleMenuSource),'client/Vehicles/ISUI/VRO Vehicle Salvage.lua')
  else
  for _,entry in ipairs({
   {VROHeaterActionSource,'shared/TimedActions/EHRRepairHeater.lua'},
   {VROLightbarActionSource,'shared/TimedActions/ELRRepairLightbar.lua'},
   {VROEngineActionSource,'shared/TimedActions/ISRebuildEngine.lua'},
   {VROHeaterMenuSource,'client/Vehicles/ISUI/EHR_ISVehicleMechanics_AddContextMenu.lua'},
   {VROLightbarMenuSource,'client/Vehicles/ISUI/ELR_ISVehicleMechanics_AddContextMenu.lua'},
   {VROEngineMenuSource,'client/Vehicles/ISUI/EER_ISVehicleMechanics_AddContextMenu.lua'},
  })do execute(e,assert(entry[1]),entry[2])end
  end
 end})
 local e=f.env
 if closedHood then
  local nativeStart=f.start
  f.start=function(action,...)
   if action.Type=='ISOpenVehicleDoor'or action.Type=='ISCloseVehicleDoor'then
    -- Java animation flags are outside the Lua inventory/door completion.
    action.action.setOverrideAnimation=function()end
    action.action.setAllowedWhileDraggingCorpses=function()end
   end
   return nativeStart(action,...)
  end
 end
 e.PZSurvivorToolkit.Settings.forceReequip=function()return false end
 e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
 local scrap=e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
 if paidMode then
  -- This fixture loads the vehicle producers without the other OnGameStart
  -- clients that normally install hand intent before either menu can open.
  assert(e.PZSurvivorToolkit.ActionQueueRestoration.prepareOwnHandIntent())
  if manual then
   for _,callback in ipairs(f.events.OnGameStart or {})do callback()end
  end
  if paidMode=='salvage' then
   local before=e.ISVehicleMenu.onVehicleSalvage;scrap.installVROVehicleSalvage()
   assert(e.ISVehicleMenu.onVehicleSalvage~=before,'selected VSO producer was not qualified')
  else
   local before=e.ISVehicleMechanics.EHR_onRepairHeater
   scrap.installVROHeaterRepair()
   assert(e.ISVehicleMechanics.EHR_onRepairHeater~=before,'selected VRO heater producer was not qualified')
  end
 end
 if paidMode~='salvage' then
  local before=e.ISVehicleMechanics.EER_onRebuildEngine
  scrap.installVROEngineRebuild()
  assert(e.ISVehicleMechanics.EER_onRebuildEngine~=before,'selected VRO engine producer was not qualified')
  before=e.ISVehicleMechanics.ELR_onRepairLightbar
  scrap.installVROLightbarRepair()
  assert(e.ISVehicleMechanics.ELR_onRepairLightbar~=before,'selected VRO lightbar producer was not qualified')
 end
 f.inventory.containsRecursive=function(_,value)
  return value:getContainer()and value:getContainer():isInCharacterInventory(f.player)or false
 end
 e.Perks={Mechanics='Mechanics',MetalWelding='MetalWelding',Electricity='Electricity'}
 e.ItemTag.SCREWDRIVER='Screwdriver'
 e.ItemTag.get=nil -- The selected menus also support the plain tag fallback.
 f.player.getPerkLevel=function()return 10 end
 f.player.isEquipped=function(self,value)return self.primary==value or self.secondary==value end
 f.player.removeFromHands=function(self,value)
  if self.primary==value then self.primary=nil end
  if self.secondary==value then self.secondary=nil end
 end
 f.player.getWornItems=function()return {size=function()return 0 end,contains=function()return false end,getItem=function()end}end
 f.player.faceThisObject=function()end
 f.player.getWeldingSoundMod=function()return 1 end;e.addSound=function()end
 local commands={}
 e.sendClientCommand=function(actor,module,command,args)
  commands[#commands+1]={actor=actor,module=module,command=command,args=args}
 end
 local items={}
 local function item(id,fullType,tag,location)
  local value=f.tool(id,fullType,location or f.source)
  value.hasTag=function(_,candidate)return candidate==tag end
  value.uses=20;value.getCurrentUses=function(self)return self.uses end
  value.getDrainableUsesInt=value.getCurrentUses
  value.Use=function(self)self.uses=self.uses-1 end
  items[#items+1]=value;return value
 end
 local function find(predicate)
  for _,value in ipairs(items)do if value.container and predicate(value)then return value end end
 end
 f.inventory.getFirstTagRecurse=function(_,tag)return find(function(value)return value:hasTag(tag)end)end
 f.inventory.getFirstTypeRecurse=function(_,fullType)return find(function(value)return value:getFullType()==fullType end)end
 f.inventory.getFirstEvalRecurse=function(_,predicate)return find(predicate)end
 f.inventory.getBestEvalRecurse=f.inventory.getFirstEvalRecurse
 f.inventory.getNumberOfItem=function(_,fullType)
  local count=0
  for _,value in ipairs(items)do
   if value.container and (value:getFullType()==fullType or value:getType()==fullType)then count=count+1 end
  end
  return count
 end
 f.materialScans={}
 f.inventory.getAllTypeRecurse=function(_,fullType,out)
  f.materialScans[fullType]=(f.materialScans[fullType]or 0)+1
  for _,value in ipairs(items)do if value.container and value:getFullType()==fullType then out:add(value)end end
 end
 e.ArrayList.new=function()
  local values={};local list=f.list(values);list.add=function(_,value)values[#values+1]=value end;return list
 end
 f.inventory.Remove=function(_,value)value.container=nil end
 f.source.Remove=f.inventory.Remove
 local vehicle={getId=function()return 201 end,getScript=function()return {getEngineRepairLevel=function()return 2 end}end,
  getPartById=function()end,getLightbarLightsMode=function()return 0 end,getLightbarSirenMode=function()return 0 end}
 local function part(id)
  local condition=50
  return {getVehicle=function()return vehicle end,getId=function()return id end,
   getArea=function()return 'Engine'end,getInventoryItem=function()end,
   getCondition=function()return condition end,setCondition=function(_,value)condition=value end}
 end
 if paidMode then
  local clothes={}
  f.player.getWornItems=function()
   local values={};for location,value in pairs(clothes)do
    values[#values+1]={getLocation=function()return location end,getItem=function()return value end}
   end
   local list=f.list(values)
   list.getItem=function(_,slot)return clothes[slot]end
   list.contains=function(_,value)for _,item in pairs(clothes)do if item==value then return true end end return false end
   return list
  end
  f.player.getWornItem=function(_,location)return clothes[location]end
  f.player.setWornItem=function(_,location,value)clothes[location]=value end
  f.player.removeWornItem=function(_,value)for location,entry in pairs(clothes)do if entry==value then clothes[location]=nil end end end
  f.player.isEquippedClothing=function(_,value)return f.player:getWornItems():contains(value)end
  local isEquipped=f.player.isEquipped
  f.player.isEquipped=function(actor,value)return isEquipped(actor,value)or actor:isEquippedClothing(value)end
  f.player.getHumanVisual=function()return {getHairModel=function()return {contains=function()return false end}end}end
  f.player.reportEvent=function()end
  f.player.hasEquipped=function(_,kind)return f.player.primary and f.player.primary:getType()==kind end
  f.mask=function(id,location,alreadyWorn,kind)
   local value=item(id,kind or 'Base.WeldingMask','WeldingMask',location)
   value.class='Clothing';value.IsClothing=function()return true end
   value.getCategory=function()return 'Clothing'end
   value.getBodyLocation=function()return 'MaskEyes'end
   value.getClothingItem=function()return {}end
   value.isEquipped=function()return f.player:isEquippedClothing(value)end
   if alreadyWorn then clothes.MaskEyes=value end
   return value
  end
 end
 local function drain(untilAction)
  local steps=0
  while #f.queue.queue>0 and f.queue.current~=untilAction do
   steps=steps+1;assert(steps<25,'unexpected special repair queue loop')
   local action=f.queue.current
   if action.toolkitQueueCommand then
    action:waitToStart()
    if action:waitToStart() then return end
   end
   f.start(action)
   if action.Type=='ISInventoryTransferAction'then f.deliver(action)end
   f.dispatch(action,'perform')
  end
 end
 local function idle()
  for _=1,4 do
   for _,callback in ipairs(f.events.OnPlayerUpdate or {})do callback(f.player)end
   drain()
  end
 end
 return f,item,part,commands,drain,idle
end

local function selectGear(f,mask,torch)
 if mask then f.env.ISInventoryPaneContextMenu.wearItem(mask,f.player:getPlayerNum())end
 if torch then f.queueManualEquip(torch)end
 local manual={}
 for _,row in ipairs(f.queue.queue)do manual[row]=true end
 local start=f.start
 f.start=function(row)
  if (mask and row.item==mask or torch and row.item==torch) and
    (row.Type=='ISInventoryTransferAction' or row.Type=='ISWearClothing'
     or row.Type=='ISEquipWeaponAction' or row.Type=='ISUnequipAction')then
   assert(manual[row],'vehicle work repeated manual preparation via '..row.Type)
  end
  start(row)
 end
end

if VROPaidSetupOnly then return setup,selectGear end

local function serverRepair(f,part,source,command)
 local e=f.env;local vehicle=part:getVehicle()
 vehicle.getPartById=function(_,id)if id==part:getId():lower()or id==part:getId()then return part end end
 for _,name in ipairs({'updatePartStats','updateBulletStats','transmitPartCondition','transmitPartItem','transmitPartModData'})do vehicle[name]=function()end end
 e.getVehicleById=function(id)assert(id==201);return vehicle end
 e.ArrayList.new=function()
  local values={};local list=f.list(values)
  list.add=function(_,value)values[#values+1]=value end
  return list
 end
 e.ZombRand=function()return 3 end;e.addXp=function()end
 e.IsoObjectChange={MECHANIC_ACTION_DONE='done'};f.player.sendObjectChange=function()end
 execute(e,assert(source),'server/ELR_VehicleCommands.lua')
 assert(command.module==(source==VROHeaterCommandSource and 'EHR_vehicle'or 'ELR_vehicle'),'repair payment command changed')
 for _,callback in ipairs(f.events.OnClientCommand)do callback(command.module,command.command,command.actor,command.args)end
end

-- The heater command pays later than perform. Its native gear remains
-- available until the exact authoritative fuel, material and part result arrive.
for _,editor in ipairs({true,false})do
 for _,location in ipairs({'bag','held','root','worn-mask'})do
  local f,item,part,commands,drain,idle=setup(false,editor,false,'heater');local e=f.env
  local primary=item(1001,'Base.Hammer',nil,f.inventory)
  local secondary=item(1002,'Base.Pencil',nil,f.inventory)
  f.player.primary,f.player.secondary=primary,secondary
  local torch=item(1003,'Base.BlowTorch','BlowTorch',(location=='bag'or location=='worn-mask')and f.source or f.inventory)
  local decoy=item(1004,'Base.BlowTorch','BlowTorch')
  if location=='held'then f.player.primary=torch end
  local mask=f.mask(1005,location=='worn-mask'and f.inventory or f.source,location=='worn-mask',location=='root'and 'Example.TaggedWeldingMask'or nil)
  local material=item(1006,'Base.SmallSheetMetal')
  local secondMaterial=item(1007,'Base.SmallSheetMetal')
  local thirdMaterial=item(1008,'Base.SmallSheetMetal')
  local spare=item(1009,'Base.SmallSheetMetal')
  local heater=part('Heater')
  e.ISVehicleMechanics.EHR_onRepairHeater(f.player,heater,{['Base.SmallSheetMetal']=3},torch,mask,84,1,2)
  local body
  for _,action in ipairs(f.queue.queue)do if action.Type=='EHRRepairHeater'then body=action end end
  drain(assert(body));f.start(body)
  assert(torch.container==f.inventory and f.player.primary==torch and f.player:isEquippedClothing(mask),
   'heater lost exact selected equipment before paid use')
  f.dispatch(body,'perform');drain();idle()
  assert(f.materialScans['Base.SmallSheetMetal']==1,'unresolved heater outcome repeatedly scanned paid materials')
  assert(#commands==1 and torch.container==f.inventory and mask.container==f.inventory
   and f.player.primary==torch and f.player:isEquippedClothing(mask) and material.container==f.source,
   'heater cleanup ran before delayed native payment')
  serverRepair(f,heater,VROHeaterCommandSource,commands[1])
  local serverScans=f.materialScans['Base.SmallSheetMetal']
  drain();idle()
  assert(f.materialScans['Base.SmallSheetMetal']==serverScans+1,'heater payment rescanned a type for each consumed material')
  assert(torch.uses==10 and torch.container==((location=='bag'or location=='worn-mask')and f.source or f.inventory)
   and mask.container==(location=='worn-mask'and f.inventory or f.source) and f.player:isEquippedClothing(mask)==(location=='worn-mask') and decoy.container==f.source
   and material.container==nil and secondMaterial.container==nil and thirdMaterial.container==nil
   and spare.container==f.source and f.player.secondary==secondary,
   'heater paid cleanup lost fuel/material state, exact storage, tagged mask or other hand')
  assert((location=='bag'or location=='worn-mask')and f.player.primary==nil or location~='bag'and location~='worn-mask'and f.player.primary==torch,
   'heater root/held torch or release-only hand policy changed')
 end
 -- The heater menu always queues a final Wear, even for an equipped mask.
 -- The earlier removal has not run yet when the menu checks the outfit.
 do
  local f,item,part,commands,drain,idle=setup(false,editor,false,'heater');local e=f.env
  local torch=item(1030,'Base.BlowTorch','BlowTorch')
  local mask=f.mask(1031,f.inventory,true)
  item(1032,'Base.SmallSheetMetal')
  local heater,book=part('Heater'),f.book(1033,f.inventory)
  e.ISTimedActionQueue.add(e.ISUnequipAction:new(f.player,mask,50))
  e.ISVehicleMechanics.EHR_onRepairHeater(f.player,heater,{['Base.SmallSheetMetal']=1},torch,mask,84,1,2)
  e.ISInventoryPaneContextMenu.readItem(book,0)
  local body
  for _,action in ipairs(f.queue.queue)do
   if action.Type=='EHRRepairHeater'then body=action end
   assert(action.Type~='ISWearClothing','already-worn mask queued an unconditional Wear')
  end
  local start,wears=f.start,0
  f.start=function(action)
   if action.Type=='ISWearClothing'then
    assert(action.item==mask and not f.player:isEquippedClothing(mask),'wrong or redundant mask Wear')
    wears=wears+1
   end
   start(action)
  end
  drain(assert(body))
  assert(f.queue.current==body and wears==1 and f.player:isEquippedClothing(mask),
   'heater did not recheck the selected mask after the earlier removal')
  f.start(body);f.dispatch(body,'perform')
  serverRepair(f,heater,VROHeaterCommandSource,assert(commands[1]));idle()
  assert(wears==1 and f.player.readCount==1 and f.player.readItem==book and not f.queue.current,
   'deferred Wear repeated or lost the independent reader')
 end
 -- The repair sees inventory before an earlier menu selection takes effect.
 for _,choice in ipairs({'mask','torch','both'})do
  local f,item,part,commands,drain,idle=setup(true,editor,false,'heater');local e=f.env
  local torch=item(1050,'Base.BlowTorch','BlowTorch')
  local mask=f.mask(1051,choice=='both'and f.inventory or f.source)
  local material=item(1052,'Base.SmallSheetMetal')
  local heater,book=part('Heater'),f.book(1053,f.inventory)
  local wear,equip=choice~='torch',choice~='mask'
  selectGear(f,wear and mask,equip and torch)
  e.ISVehicleMechanics.EHR_onRepairHeater(f.player,heater,{['Base.SmallSheetMetal']=1},torch,mask,84,1,2)
  e.ISInventoryPaneContextMenu.readItem(book,0)
  local body
  for _,row in ipairs(f.queue.queue)do if row.Type=='EHRRepairHeater'then body=row end end
  drain(assert(body))
  assert(f.player.primary==torch and f.player:isEquippedClothing(mask) and torch.uses==20)
  f.start(body);f.dispatch(body,'perform')
  serverRepair(f,heater,VROHeaterCommandSource,assert(commands[1]));idle()
  assert(#commands==1 and material.container==nil and torch.uses==10 and f.player.readItem==book
   and f.player.readCount==1 and not f.queue.current,'heater payment or independent read changed')
  assert(mask.container==(wear and f.inventory or f.source) and f.player:isEquippedClothing(mask)==wear
   and torch.container==(equip and f.inventory or f.source) and (f.player.primary==torch)==equip,
   'heater failed to distinguish selected gear from borrowed gear')
 end
 -- Grab moves a tool to the main inventory without choosing a hand. When
 -- that row disappears, the work must perform and own its original pickup.
 for _,what in ipairs({'torch','mask','removed'})do
  local f,item,part,commands,drain,idle=setup(true,editor,false,'heater');local e=f.env
  local torch=item(1060,'Base.BlowTorch','BlowTorch')
  local mask=f.mask(1061,f.source)
  local material=item(1062,'Base.SmallSheetMetal')
  local heater,book=part('Heater'),f.book(1063,f.inventory)
  local choice=what=='torch'and torch or mask
  local menu=e.ISInventoryPaneContextMenu
  menu.readItem(book,0)
  if menu.onGrabItems then menu.onGrabItems({choice},0)else menu.transferIfNeeded(f.player,choice)end
  local pickup=assert(f.queue.queue[2])
  assert(pickup.Type=='ISInventoryTransferAction' and pickup.item==choice and pickup.srcContainer==f.source
   and pickup.destContainer==f.inventory and #f.queue.queue==2,'manual Grab was not a standalone native pickup')
  e.ISVehicleMechanics.EHR_onRepairHeater(f.player,heater,{['Base.SmallSheetMetal']=1},torch,mask,84,1,2)
  if what=='removed'then f.queue:removeFromQueue(pickup)end
  local body
  for _,row in ipairs(f.queue.queue)do if row.Type=='EHRRepairHeater'then body=row end end
  local start,fetched=f.start
  f.start=function(row)
   if row.Type=='ISInventoryTransferAction' and row.item==choice and row.destContainer==f.inventory then
    assert(not fetched and (row==pickup)==(what~='removed'),'heater repeated or replaced the wrong Grab')
    fetched=true
   end
   start(row)
  end
  drain(assert(body))
  assert(fetched and f.player.primary==torch and f.player:isEquippedClothing(mask))
  f.start(body);f.dispatch(body,'perform')
  serverRepair(f,heater,VROHeaterCommandSource,assert(commands[1]));idle()
  assert(#commands==1 and material.container==nil and torch.uses==10 and f.player.readItem==book
   and f.player.readCount==1 and not f.queue.current)
  assert(torch.container==(what=='torch'and f.inventory or f.source) and (f.player.primary==torch)==(what=='torch')
   and mask.container==(what=='mask'and f.inventory or f.source) and not f.player:isEquippedClothing(mask),
   'heater borrowed the manual pickup or lost its own return')
 end
 -- During a Host refresh the worn slot can still contain the previous replica.
 do
  local f,item,part,commands,drain=setup(false,editor,false,'heater',true);local e=f.env
  local torch=item(1064,'Base.BlowTorch','BlowTorch',f.inventory)
  f.player.primary=torch
  local old=f.mask(1065,f.inventory,true)
  old.container=nil
  local mask=f.mask(1065,f.inventory)
  assert(f.inventory:getItemById(mask:getID())==mask and f.player:getWornItem(mask:getBodyLocation())==old)
  local wear=e.require('PZSurvivorToolkit/ActionQueueToolWear')
  local prep=e.require('PZSurvivorToolkit/ActionQueueToolPreparation')
  local episode={actor=f.player,clientTool={paid=true,checkQueuedGear=true}}
  local member={item=prep.reference(mask)}
  assert(not wear.capture(episode,member,mask),'switching the inventory replica earned removal of a worn mask')
  local spare=f.mask(1067,f.source)
  assert(wear.capture(episode,{item=prep.reference(spare)},spare),'a different mask of the same type suppressed native wear')
  item(1066,'Base.SmallSheetMetal')
  local heater=part('Heater')
  e.ISVehicleMechanics.EHR_onRepairHeater(f.player,heater,{['Base.SmallSheetMetal']=1},torch,mask,84,1,2)
  local body
  for _,row in ipairs(f.queue.queue)do
   if row.Type=='EHRRepairHeater'then body=row end
   assert(row.Type~='ISWearClothing','Host tried to wear a fresh replica of the same worn mask')
  end
  local start=f.start
  f.start=function(row)
   assert(row.Type~='ISWearClothing','Host repeated the wear after reading the worn slot')
   start(row)
  end
  drain(assert(body))
  assert(f.queue.current==body and f.player:getWornItem(mask:getBodyLocation())==old and #commands==0)
 end
 -- Cancellation before dispatch never pays, returns borrowed gear or replays
 -- independent work that the native stop discarded.
 do
  local f,item,part,commands,drain,idle=setup(false,editor,false,'heater');local e=f.env
  local torch=item(1010,'Base.BlowTorch','BlowTorch');local mask=f.mask(1011,f.source)
  local material=item(1012,'Base.SmallSheetMetal');local heater=part('Heater')
  e.ISVehicleMechanics.EHR_onRepairHeater(f.player,heater,{['Base.SmallSheetMetal']=1},torch,mask,84,1,2)
  local body;for _,action in ipairs(f.queue.queue)do if action.Type=='EHRRepairHeater'then body=action end end
  drain(assert(body));f.start(body);f.phase(body,'stop');f.remove(body);f.queue:tick();idle()
  assert(#commands==0 and torch.uses==20 and material.container==f.source and heater:getCondition()==50
   and torch.container==f.inventory and mask.container==f.inventory and f.player:isEquippedClothing(mask),
   'heater Stop paid a repair or earned a completed gear return')
 end
 for _,failure in ipairs({'missing-result','pending-stop','explicit-primary','explicit-secondary'})do
  local f,item,part,commands,drain,idle=setup(false,editor,false,'heater');local e=f.env
  local torch=item(1020,'Base.BlowTorch','BlowTorch');local mask=f.mask(1021,f.source)
  local material=item(1022,'Base.SmallSheetMetal');local heater=part('Heater')
  e.ISVehicleMechanics.EHR_onRepairHeater(f.player,heater,{['Base.SmallSheetMetal']=1},torch,mask,84,1,2)
  local body;for _,action in ipairs(f.queue.queue)do if action.Type=='EHRRepairHeater'then body=action end end
  drain(assert(body));f.start(body)
  if failure=='explicit-primary'or failure=='explicit-secondary'then
   local callback=failure=='explicit-primary'and e.ISInventoryPaneContextMenu.OnPrimaryWeapon or e.ISInventoryPaneContextMenu.OnSecondWeapon
   callback({torch},0)
  end
  f.dispatch(body,'perform');drain()
  if failure=='pending-stop'then
   local pending=assert(f.queue.current);f.start(pending);f.phase(pending,'stop');f.remove(pending);f.queue:tick()
   serverRepair(f,heater,VROHeaterCommandSource,commands[1]);idle()
   assert(torch.container==f.inventory and mask.container==f.inventory and f.player:isEquippedClothing(mask),
    'canceled pending heater payment earned a late gear return')
  elseif failure=='missing-result'then
   torch.uses=10;f.advance(30001);drain();idle()
   assert(torch.container==f.inventory and mask.container==f.inventory and heater:getCondition()==50,
    'fuel change without the selected paid repair earned a gear return')
  else
   serverRepair(f,heater,VROHeaterCommandSource,commands[1]);drain();idle()
   assert(torch.container==f.inventory and mask.container==f.source
    and (failure=='explicit-primary'and f.player.primary==torch or failure=='explicit-secondary'and f.player.secondary==torch),
    'heater cleanup overrode later exact equipment intent')
  end
 end
end

-- Full upstream menu: counts recursive parts, prefers a held screwdriver and
-- computes the exact consumed block. A broken lightbar needs extra components.
do
 local f,item,part=setup(false);local e=f.env
 local screwdriver=item(801,'Base.Screwdriver','Screwdriver')
 for i=1,5 do item(810+i,'Base.ElectronicsScrap')end
 item(820,'Base.ElectricWire')
 local options={}
 local context={options=options,numOptions=2,
  addOption=function(self,name,target,callback,...)
   local option={name=name,target=target,onSelect=callback,args={...}}
   options[#options+1]=option;return option
  end,setVisible=function()end,getIsVisible=function()return true end}
 e.UIManager={getSpeedControls=function()return {getCurrentGameSpeed=function()return 1 end}end}
 e.JoypadState={players={}};e.getItemDisplayName=function(value)return value end
 e.ISToolTip={new=function()return {initialise=function()end,setVisible=function()end}end}
 e.string.trim=function(value)return value:match('^%s*(.-)%s*$')end
 local mechanics=setmetatable({chr=f.player,playerNum=0,context=context},{__index=e.ISVehicleMechanics})
 local lightbar=part('Lightbar')
 mechanics:doPartContextMenu(lightbar,0,0)
 local selected=options[#options]
 assert(not selected.notAvailable and selected.onSelect==e.ISVehicleMechanics.ELR_onRepairLightbar,
  'actual lightbar menu rejected recursively carried screwdriver/materials')
 assert(selected.param2==1 and selected.param3['Base.ElectronicsScrap']==5
  and selected.param3['Base.ElectricWire']==1 and selected.param4==60,'lightbar block payment differs')
 selected.onSelect(selected.target,selected.param1,selected.param2,selected.param3,selected.param4,selected.param5)
 local body
 for _,action in ipairs(f.queue.queue)do if action.Type=='ELRRepairLightbar'then body=action end end
 assert(body and body.item==screwdriver,'menu lost the selected exact tool')
end

do
 -- Heater keeps its parts in the carried bag. The server consumes that exact
 -- recursive supply and torch fuel; it does not borrow or consume the mask.
 do
  local f,item,part,commands,drain,idle=setup(false);local e=f.env
  local original=item(840,'Base.Hammer',nil,f.inventory);f.player.primary=original
  local torch=item(841,'Base.BlowTorch','BlowTorch')
  local mask=item(842,'Base.WeldingMask','WeldingMask',f.inventory)
  mask.isEquipped=function()return true end
  local worn={}
  e.ISInventoryPaneContextMenu.wearItem=function(value,playerNum)
   assert(value==mask and playerNum==0);worn[#worn+1]=value
  end
  local sheets={}
  for i=1,4 do sheets[i]=item(850+i,'Base.SmallSheetMetal')end
  local heater=part('Heater');local vehicle=heater:getVehicle()
  e.ISVehicleMechanics.EHR_onRepairHeater(f.player,heater,{['Base.SmallSheetMetal']=3},torch,mask,84,1,2)
  for _,action in ipairs(f.queue.queue)do
   if action.Type=='ISInventoryTransferAction'then assert(action.item==torch,'heater staged consumed parts or mask')end
  end
  assert(#worn==1,'already worn heater mask should skip the early wear request')
  drain()
  assert(torch.uses==20 and sheets[1].container==f.source,'heater consumed locally before its command')
  vehicle.getPartById=function(_,id)if id=='Heater'then return heater end end
  for _,name in ipairs({'updatePartStats','updateBulletStats','transmitPartCondition','transmitPartItem','transmitPartModData'})do vehicle[name]=function()end end
  e.getVehicleById=function(id)assert(id==201);return vehicle end
  e.ArrayList.new=function()
   local values={};local list=f.list(values)
   list.add=function(_,value)values[#values+1]=value end
   return list
  end
  e.ZombRand=function()return 3 end;e.addXp=function()end
  e.IsoObjectChange={MECHANIC_ACTION_DONE='done'};f.player.sendObjectChange=function()end
  execute(e,VROHeaterCommandSource,'server/EHR_VehicleCommands.lua')
  local sent=commands[1]
  assert(sent.module=='EHR_vehicle'and sent.command=='repairHeater')
  for _,callback in ipairs(f.events.OnClientCommand)do callback(sent.module,sent.command,sent.actor,sent.args)end
  assert(heater:getCondition()==84 and torch.uses==10 and torch.container==f.inventory,
   'heater server repair/fuel debit differs')
  assert(sheets[1].container==nil and sheets[2].container==nil and sheets[3].container==nil
   and sheets[4].container==f.source and mask.container==f.inventory,'heater consumed the wrong material/tool boundary')
  idle()
  assert(torch.container==(f.inventory)and torch.uses==10 and sheets[4].container==f.source,
   'heater cleanup lost paid fuel/material state')
  assert(f.player.primary~=original,'heater unexpectedly restores displaced hands')
 end
 -- A screwdriver already in the secondary hand must remain there. Native
 -- transfer preparation is a no-op for this root item.
 do
  local f,item,part,_,drain,idle=setup(false)
  local primary=item(860,'Base.Hammer',nil,f.inventory)
  local screwdriver=item(861,'Base.Screwdriver','Screwdriver',f.inventory)
  f.player.primary=primary;f.player.secondary=screwdriver
  f.env.ISVehicleMechanics.ELR_onRepairLightbar(f.player,part('Lightbar'),1,{},60,1)
  for _,action in ipairs(f.queue.queue)do
   assert(action.Type~='ISEquipWeaponAction'and action.Type~='ISInventoryTransferAction','held screwdriver acquired new prep')
  end
  drain();idle()
  assert(f.player.primary==primary and f.player.secondary==screwdriver and screwdriver.container==f.inventory,
   'held screwdriver lost its existing hand/storage')
 end
 -- Lightbar: the native producer explicitly equips a borrowed screwdriver.
 -- Engine rebuild: it transfers a wrench and uses only a temporary hand model.
 for _,family in ipairs({'lightbar','engine'})do
  local f,item,part,commands,drain,idle=setup(false);local e=f.env
  local original=item(830,'Base.Hammer',nil,f.inventory);f.player.primary=original
  local tool=item(831,family=='engine'and 'Base.Wrench'or 'Base.Screwdriver',family=='engine'and 'Wrench'or 'Screwdriver')
  if family=='lightbar'then
   e.ISVehicleMechanics.ELR_onRepairLightbar(f.player,part('Lightbar'),1,{['Base.ElectronicsScrap']=5,['Base.ElectricWire']=1},60,1)
  else e.ISVehicleMechanics.EER_onRebuildEngine(f.player,part('Engine'))end
  local equipCount=0
  for _,action in ipairs(f.queue.queue)do if action.Type=='ISEquipWeaponAction'then equipCount=equipCount+1 end end
  assert(equipCount==(family=='lightbar'and 1 or 0),'special producer direct equipment changed: '..family)
  drain()
  assert(tool.container==(f.source)
   and #commands==(family=='engine'and 2 or 1),'special repair payment command missing: '..family..' container='..tostring(tool.container and tool.container.kind)..' commands='..#commands)
  if family=='lightbar'then
   assert(f.player.primary==nil,'Toolkit cleanup reequipped the displaced primary')
  else assert(f.player.primary==original,'engine model changed the held primary')end
  idle()
  assert(tool.container==f.source,'borrowed special tool return differs: '..family)
  if family=='engine'then assert(f.player.primary==original,'engine hand model replaced held item')end
  if family=='lightbar'then assert(f.player.primary~=original,'special repair unexpectedly restored displaced hands')end
  if family=='lightbar'then
   assert(commands[1].args.repairParts['Base.ElectronicsScrap']==5 and commands[1].args.repairParts['Base.ElectricWire']==1)
  else assert(commands[2].args.consumeParts==10,'engine rebuild material debit differs')end
 end
end

-- Toolkit owns the exact carried screwdriver return, with the queue editor
-- enabled or disabled. A root/held tool has no borrowed storage to restore.
for _,editor in ipairs({true,false})do
 for _,location in ipairs({'bag','root','secondary','broken-bag'})do
  local f,item,part,commands,drain,idle=setup(false,editor);local e=f.env
  local primary=item(900,'Base.Hammer',nil,f.inventory)
  local secondary=item(901,'Base.Pencil',nil,f.inventory)
  f.player.primary,f.player.secondary=primary,secondary
  local borrowed=location=='bag'or location=='broken-bag'
  local screwdriver=item(902,'Base.Screwdriver','Screwdriver',borrowed and f.source or f.inventory)
  if location=='broken-bag'then screwdriver.isBroken=function()return true end end
  local decoy=item(903,'Base.Screwdriver','Screwdriver')
  if location=='secondary'then f.player.secondary=screwdriver;secondary=screwdriver end
  local scrap={}
  for i=1,6 do scrap[i]=item(910+i,'Base.ElectronicsScrap')end
  local wire=item(920,'Base.ElectricWire')
  local lightbar=part('Lightbar')
  e.ISVehicleMechanics.ELR_onRepairLightbar(f.player,lightbar,1,
   {['Base.ElectronicsScrap']=5,['Base.ElectricWire']=1},60,1)
  local body
  for _,action in ipairs(f.queue.queue)do
   if action.Type=='ELRRepairLightbar'then body=action end
   if action.Type=='ISInventoryTransferAction'then
    assert(action.item==screwdriver,'lightbar staged consumable parts or an equal unselected screwdriver')
   end
   if location=='secondary'then assert(action.Type~='ISEquipWeaponAction','held screwdriver was equipped again')end
  end
  assert(body and body.item==screwdriver,'lightbar producer selected an equal screwdriver decoy')
  drain(body);f.start(body)
  assert(screwdriver.container==f.inventory and f.player.primary==(location=='secondary'and primary or screwdriver)
   and f.player.secondary==secondary,'lightbar preparation changed unrelated hands or lost its selected tool')
  f.dispatch(body,'perform');drain();idle()
  assert(#commands==1 and lightbar:getCondition()==50 and scrap[1].container==f.source,
   'lightbar consumed material locally or lost its repair command')
  assert(screwdriver.container==(borrowed and f.source or f.inventory)and decoy.container==f.source
   and primary.container==f.inventory and f.player.secondary==secondary,
   'lightbar cleanup returned a root/held item, moved a decoy or changed the other hand')
  if borrowed then assert(f.player.primary==nil,'lightbar cleanup reequipped the displaced primary')
  else assert(f.player.primary==(location=='secondary'and primary or screwdriver),'unborrowed lightbar tool lost its native hand')end
  local returns=0
  for _,effect in ipairs(f.effects)do
   assert(effect.item~=decoy,'lightbar cleanup moved an equal unselected screwdriver')
   if effect.destination==f.source then returns=returns+1;assert(effect.item==screwdriver)end
  end
  assert(returns==(borrowed and 1 or 0),'lightbar cleanup duplicated or invented a return')
  -- Replay the real server command after automatic cleanup: material payment
  -- comes from recursive inventory, independently of the returned tool.
  serverRepair(f,lightbar,VROLightbarCommandSource,commands[1])
  assert(lightbar:getCondition()==60 and screwdriver.container==(borrowed and f.source or f.inventory)
   and decoy.container==f.source and scrap[6].container==f.source and wire.container==nil,
   'authoritative lightbar repair consumed or moved the wrong material/tool')
  for i=1,5 do assert(scrap[i].container==nil,'server missed a recursive lightbar material debit')end
 end
 -- Ordinary Stop earns no completion return, pays no parts and discards the
 -- existing queue tail. The natively equipped borrowed screwdriver stays held.
 do
  local f,item,part,commands,drain,idle=setup(false,editor);local e=f.env
  local primary=item(930,'Base.Hammer',nil,f.inventory)
  local secondary=item(931,'Base.Pencil',nil,f.inventory)
  f.player.primary,f.player.secondary=primary,secondary
  local screwdriver=item(932,'Base.Screwdriver','Screwdriver')
  local material=item(933,'Base.ElectronicsScrap')
  local lightbar=part('Lightbar')
  e.ISVehicleMechanics.ELR_onRepairLightbar(f.player,lightbar,1,{['Base.ElectronicsScrap']=1},60,1)
  local body
  for _,action in ipairs(f.queue.queue)do if action.Type=='ELRRepairLightbar'then body=action end end
  e.ISInventoryPaneContextMenu.readItem(f.book(934,f.inventory),0)
  drain(assert(body));f.start(body);f.phase(body,'stop');f.remove(body);f.queue:tick();idle()
  assert(#commands==0 and lightbar:getCondition()==50 and material.container==f.source
   and screwdriver.container==f.inventory and f.player.primary==screwdriver and f.player.secondary==secondary
   and not f.player.readItem and not f.queue.current,
   'ordinary lightbar cancellation paid a repair/return, changed hands or replayed its tail')
 end
 -- A later explicit equip or grip owns the selected exact screwdriver.
 for _,choice in ipairs({'primary','secondary','both'})do
  local f,item,part,commands,drain,idle=setup(false,editor);local e=f.env
  local primary=item(940,'Base.Hammer',nil,f.inventory)
  local secondary=item(941,'Base.Pencil',nil,f.inventory)
  f.player.primary,f.player.secondary=primary,secondary
  local screwdriver=item(942,'Base.Screwdriver','Screwdriver')
  local decoy=item(943,'Base.Screwdriver','Screwdriver')
  e.ISVehicleMechanics.ELR_onRepairLightbar(f.player,part('Lightbar'),1,{},60,1)
  local body
  for _,action in ipairs(f.queue.queue)do if action.Type=='ELRRepairLightbar'then body=action end end
  drain(assert(body));f.start(body)
  local callback=choice=='primary'and e.ISInventoryPaneContextMenu.OnPrimaryWeapon
   or choice=='secondary'and e.ISInventoryPaneContextMenu.OnSecondWeapon or e.ISInventoryPaneContextMenu.OnTwoHandsEquip
  callback({screwdriver},0)
  f.dispatch(body,'perform');drain();idle()
  assert(#commands==1 and screwdriver.container==f.inventory and decoy.container==f.source,
   'lightbar cleanup returned a screwdriver retained by later explicit hand intent')
  if choice=='secondary'then assert(f.player.primary==nil and f.player.secondary==screwdriver,'later secondary equip lost its hands')
  elseif choice=='both'then assert(f.player.primary==screwdriver and f.player.secondary==screwdriver,'later two-hand grip was lost')
  else assert(f.player.primary==screwdriver and f.player.secondary==secondary,'later primary equip changed unrelated hand')end
 end
end

-- Movement cancellation keeps the native prepared grip and tool location.
-- The obsolete ForceReequip setting cannot dispatch cleanup or repair.
do
 local f,item,part,commands,drain=setup(false,true)
 local actor,e=f.player,f.env
 e.PZSurvivorToolkit.Settings.forceReequip=function()return true end
 local primary=item(960,'Base.Hammer',nil,f.inventory)
 local secondary=item(961,'Base.Pencil',nil,f.inventory)
 actor.primary,actor.secondary=primary,secondary
 local screwdriver=item(962,'Base.Screwdriver','Screwdriver')
 e.ISVehicleMechanics.ELR_onRepairLightbar(actor,part('Lightbar'),1,{},60,1)
 local body
 for _,row in ipairs(f.queue.queue)do if row.Type=='ELRRepairLightbar'then body=row end end
 drain(assert(body));f.start(body)
 assert(actor.primary==screwdriver)
 f.phase(body,'stop');f.remove(body)
 f.queue:tick()
 drain()
 assert(actor.primary==screwdriver and actor.secondary==secondary and screwdriver.container==f.inventory and #commands==0,
  'unfinished repair stop must keep the prepared grip and borrowed tool in pockets')
end

-- The selected rebuild uses a hand model only. Toolkit owns the earned return
-- of the selected physical wrench, independently of the queue editor setting.
for _,editor in ipairs({true,false})do
 for _,location in ipairs({'bag','root','secondary'})do
  local f,item,part,commands,drain,idle=setup(false,editor);local e=f.env
  local primary=item(880,'Base.Hammer',nil,f.inventory)
  local secondary=item(881,'Base.Pencil',nil,f.inventory)
  f.player.primary,f.player.secondary=primary,secondary
  local wrench=item(882,'Base.Wrench','Wrench',location=='bag'and f.source or f.inventory)
  local decoy=item(883,'Base.Wrench','Wrench',f.source)
  if location=='secondary'then f.player.secondary=wrench;secondary=wrench end
  local engine=part('Engine')
  e.ISVehicleMechanics.EER_onRebuildEngine(f.player,engine)
  local body
  for _,action in ipairs(f.queue.queue)do
   if action.Type=='ISRebuildEngine'then body=action end
   assert(action.Type~='ISEquipWeaponAction','engine producer equipped its visual prop')
  end
  assert(body and body.item==wrench,'rebuild replaced the exact selected wrench with its equal decoy')
  drain(body);f.start(body)
  assert(wrench.container==f.inventory and f.player.primary==primary and f.player.secondary==secondary,
   'engine preparation/model displaced an existing hand or missed the selected wrench')
  f.dispatch(body,'perform');drain();idle()
  assert(engine:getCondition()==100 and #commands==2 and commands[2].args.consumeParts==10,
   'actual engine completion/material command changed')
  assert(wrench.container==(location=='bag'and f.source or f.inventory)and decoy.container==f.source
   and f.player.primary==primary and f.player.secondary==secondary,
   'engine completion returned a root/held wrench, moved its decoy or changed a hand')
  local returns=0
  for _,effect in ipairs(f.effects)do
   assert(effect.item~=decoy,'engine cleanup moved an equal unselected wrench')
   if effect.destination==f.source then returns=returns+1;assert(effect.item==wrench)end
  end
  assert(returns==(location=='bag'and 1 or 0),'engine cleanup duplicated or invented a physical return')
 end
 -- A closed hood keeps the native open/rebuild/close sequence. A borrowed
 -- ratchet is returned only after that selected hood has actually closed.
 do
  local f,item,part,commands,drain,idle=setup(false,editor,true);local e=f.env
  local primary=item(884,'Base.Hammer',nil,f.inventory)
  local secondary=item(885,'Base.Pencil',nil,f.inventory)
  f.player.primary,f.player.secondary=primary,secondary
  local ratchet=item(886,'Base.Ratchet','Wrench')
  local decoy=item(887,'Base.Ratchet','Wrench')
  local engine=part('Engine');local vehicle=engine:getVehicle()
  local door={open=false,isOpen=function(self)return self.open end,isLocked=function()return false end,
   setOpen=function(self,value)self.open=value end}
  local hood={getDoor=function()return door end,getInventoryItem=function()return {}end,
   getId=function()return 'EngineDoor'end,getContainerSeatNumber=function()end}
  vehicle.getPartById=function(_,id)if id=='EngineDoor'then return hood end end
  vehicle.playPartAnim=function()end;vehicle.playPartSound=function()end;vehicle.playActorAnim=function()end
  vehicle.transmitPartDoor=function(_,value)assert(value==hood)end
  vehicle.isPreviouslyEntered=function()return true end;vehicle.getPartCount=function()return 0 end
  f.player.PlayAnim=function()end;e.triggerEvent=function()end
  e.ISVehicleMechanics.EER_onRebuildEngine(f.player,engine)
  local open,body,close,openIndex,bodyIndex,closeIndex
  for index,action in ipairs(f.queue.queue)do
   if action.Type=='ISOpenVehicleDoor'then open,openIndex=action,index end
   if action.Type=='ISRebuildEngine'then body,bodyIndex=action,index end
   if action.Type=='ISCloseVehicleDoor'then close,closeIndex=action,index end
  end
  assert(open and body and close and openIndex+1==bodyIndex and bodyIndex+1==closeIndex
   and body.item==ratchet and open.part==hood and close.part==hood,
   'closed-hood producer lost its exact ratchet or native open/rebuild/close order')
  drain(body)
  assert(door.open and ratchet.container==f.inventory and open:isValid()==false,
   'native hood open did not finish before the borrowed-ratchet rebuild')
  f.start(body);f.dispatch(body,'perform');drain(close)
  assert(door.open and ratchet.container==f.inventory and engine:getCondition()==100 and #commands==2,
   'borrowed ratchet returned before the native hood-close action')
  f.start(close);f.dispatch(close,'perform')
  assert(not door.open and ratchet.container==f.inventory,'native hood close did not finish before restoration')
  drain();idle()
  assert(ratchet.container==f.source and decoy.container==f.source and f.player.primary==primary
   and f.player.secondary==secondary and not f.queue.current,
   'closed-hood cleanup stranded the selected ratchet, moved a decoy or changed hands')
 end
 -- Ordinary Stop pays no rebuild and earns no borrowed return, even though
 -- the exact wrench was already transferred to the player's root inventory.
 do
  local f,item,part,commands,drain,idle=setup(false,editor);local e=f.env
  local primary=item(890,'Base.Hammer',nil,f.inventory)
  local secondary=item(891,'Base.Pencil',nil,f.inventory)
  f.player.primary,f.player.secondary=primary,secondary
  local wrench=item(892,'Base.Wrench','Wrench')
  local engine=part('Engine')
  e.ISVehicleMechanics.EER_onRebuildEngine(f.player,engine)
  local body
  for _,action in ipairs(f.queue.queue)do if action.Type=='ISRebuildEngine'then body=action end end
  e.ISInventoryPaneContextMenu.readItem(f.book(893,f.inventory),0)
  drain(assert(body));f.start(body);f.phase(body,'stop');f.remove(body);f.queue:tick();idle()
  assert(engine:getCondition()==50 and #commands==0 and wrench.container==f.inventory
   and f.player.primary==primary and f.player.secondary==secondary and not f.player.readItem
   and not f.queue.current,'ordinary engine cancellation paid a rebuild/return, changed hands or replayed the tail')
 end
 -- A later explicit hand request retains this exact borrowed wrench. It also
 -- survives the older rebuild's cleanup without changing the unrelated hand.
 for _,primaryChoice in ipairs({true,false})do
  local f,item,part,commands,drain,idle=setup(false,editor);local e=f.env
  local primary=item(895,'Base.Hammer',nil,f.inventory)
  local secondary=item(896,'Base.Pencil',nil,f.inventory)
  f.player.primary,f.player.secondary=primary,secondary
  local wrench=item(897,'Base.Wrench','Wrench')
  local decoy=item(898,'Base.Wrench','Wrench')
  e.ISVehicleMechanics.EER_onRebuildEngine(f.player,part('Engine'))
  local body
  for _,action in ipairs(f.queue.queue)do if action.Type=='ISRebuildEngine'then body=action end end
  drain(assert(body));f.start(body)
  local callback=primaryChoice and e.ISInventoryPaneContextMenu.OnPrimaryWeapon or e.ISInventoryPaneContextMenu.OnSecondWeapon
  callback({wrench},0)
  f.dispatch(body,'perform');drain();idle()
  assert(#commands==2 and wrench.container==f.inventory and decoy.container==f.source
   and f.player.primary==(primaryChoice and wrench or primary)
   and f.player.secondary==(primaryChoice and secondary or wrench),
   'engine cleanup returned a wrench retained by a later explicit hand request or displaced its other hand')
 end
end

if TestCoverage then
 TestCoverage('source-contract','passed')
end
print('PASS actual VRO special menus/actions, authoritative heater/lightbar debit, exact lightbar screwdriver and engine wrench return and hand-model isolation, cancellation, later intent')
