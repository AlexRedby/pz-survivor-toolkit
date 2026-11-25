-- Complete selected VRO menus/actions and native transfer/equip, with modeled
-- navigation and Java inventory delivery. This does not establish live Host.
if not NativeActionRoot or not VROHeaterMenuSource then
 if TestCoverage then
  TestCoverage('source-contract','skipped','Requires --game and --vro-source.')
  TestCoverage('p4-controls','skipped','Requires --game, --vro-source and --p4-source.')
 end
 return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function execute(env,source,path)
 local chunk=assert(loadstring(source,'@media/lua/'..path));setfenv(chunk,env);return chunk()
end
local function setup(p4)
 local f=create(false,{p4=p4,queue=false,carried=true,beforeQueueLoad=function(e,native,nativeFunction)
  e.ISVehicleMechanics={doPartContextMenu=function()end}
  e.ISVehiclePartMenu={}
  nativeFunction('client/Vehicles/ISUI/ISVehiclePartMenu.lua','function ISVehiclePartMenu.toPlayerInventory(')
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
  for _,entry in ipairs({
   {VROHeaterActionSource,'shared/TimedActions/EHRRepairHeater.lua'},
   {VROLightbarActionSource,'shared/TimedActions/ELRRepairLightbar.lua'},
   {VROEngineActionSource,'shared/TimedActions/ISRebuildEngine.lua'},
   {VROHeaterMenuSource,'client/Vehicles/ISUI/EHR_ISVehicleMechanics_AddContextMenu.lua'},
   {VROLightbarMenuSource,'client/Vehicles/ISUI/ELR_ISVehicleMechanics_AddContextMenu.lua'},
   {VROEngineMenuSource,'client/Vehicles/ISUI/EER_ISVehicleMechanics_AddContextMenu.lua'},
  })do execute(e,assert(entry[1]),entry[2])end
 end})
 local e=f.env
 f.inventory.containsRecursive=function(_,value)
  return value:getContainer()and value:getContainer():isInCharacterInventory(f.player)or false
 end
 e.Perks={Mechanics='Mechanics',MetalWelding='MetalWelding',Electricity='Electricity'}
 e.ItemTag.get=nil -- The selected menus also support the plain tag fallback.
 f.player.getPerkLevel=function()return 10 end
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
 f.inventory.getAllTypeRecurse=function(_,fullType,out)
  for _,value in ipairs(items)do if value.container and value:getFullType()==fullType then out:add(value)end end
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
 local function drain()
  local steps=0
  while #f.queue.queue>0 do
   steps=steps+1;assert(steps<25,'unexpected special repair queue loop')
   local action=f.queue.current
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
 assert(f.queue.queue[#f.queue.queue].item==screwdriver,'menu lost the selected exact tool')
end

for _,p4 in ipairs(P4TidySource and {false,true}or {false})do
 -- Heater keeps its parts in the carried bag. The server consumes that exact
 -- recursive supply and torch fuel; it does not borrow or consume the mask.
 do
  local f,item,part,commands,drain,idle=setup(p4);local e=f.env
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
  assert(torch.container==(p4 and f.source or f.inventory)and torch.uses==10 and sheets[4].container==f.source,
   'heater cleanup lost paid fuel/material state')
  assert(f.player.primary~=original,'selected P4 unexpectedly restores heater displaced hands')
 end
 -- A screwdriver already in the secondary hand must remain there. Native
 -- transfer preparation is a no-op for this root item; P4 adds no return.
 do
  local f,item,part,_,drain,idle=setup(p4)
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
  local f,item,part,commands,drain,idle=setup(p4);local e=f.env
  local original=item(830,'Base.Hammer',nil,f.inventory);f.player.primary=original
  local tool=item(831,family=='engine'and 'Base.Wrench'or 'Base.Screwdriver',family=='engine'and 'Wrench'or 'Screwdriver')
  if family=='lightbar'then
   e.ISVehicleMechanics.ELR_onRepairLightbar(f.player,part('Lightbar'),1,{['Base.ElectronicsScrap']=5,['Base.ElectricWire']=1},60,1)
  else e.ISVehicleMechanics.EER_onRebuildEngine(f.player,part('Engine'))end
  local equipCount=0
  for _,action in ipairs(f.queue.queue)do if action.Type=='ISEquipWeaponAction'then equipCount=equipCount+1 end end
  assert(equipCount==(family=='lightbar'and 1 or 0),'special producer direct equipment changed: '..family)
  drain()
  assert(tool.container==f.inventory and #commands==(family=='engine'and 2 or 1),'special repair payment command missing')
  assert(f.player.primary==(family=='lightbar'and tool or original),'native special hand effect differs')
  idle()
  assert(tool.container==(p4 and f.source or f.inventory),'P4 borrowed special tool return differs')
  if family=='engine'then assert(f.player.primary==original,'engine hand model replaced held item')end
  if family=='lightbar'then assert(f.player.primary~=original,'P4 unexpectedly restored special repair displaced hands')end
  if family=='lightbar'then
   assert(commands[1].args.repairParts['Base.ElectronicsScrap']==5 and commands[1].args.repairParts['Base.ElectricWire']==1)
  else assert(commands[2].args.consumeParts==10,'engine rebuild material debit differs')end
 end
end
if TestCoverage then
 TestCoverage('source-contract','passed')
 TestCoverage('p4-controls',P4TidySource and 'passed'or 'skipped',P4TidySource and nil or 'Requires --p4-source.')
end
print('PASS actual VRO menu, special explicit equip versus hand model, authoritative heater material/fuel debit and selected P4 tool returns')
