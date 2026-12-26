-- Full installed generic menus/actions plus Toolkit preparation/settlement.
-- World navigation and Java inventory delivery remain modeled boundaries.
return function()
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function execute(e,source,path)
 local chunk=assert(loadstring(source,'@media/lua/'..path));setfenv(chunk,e);return chunk()
end
local function setup(installed,kind,editor,scenario)
 local fixed=scenario and scenario:sub(1,6)=='fixed-'
 local external={}
 for _,entry in ipairs({
  {'VRO/Core',VROCoreSource,'shared/VRO/Core.lua'},
  {'VRO_NearbyInventory',VRONearbySource,'client/VRO_NearbyInventory.lua'},
  {'TimedActions/VRO_DoFixAction',VRODoFixSource,'shared/TimedActions/VRO_DoFixAction.lua'},
  {'VRO_VehicleCommands',VROCommandSource,'server/VRO_VehicleCommands.lua'},
  {'zzz_VRO_Fixing',VROFixingSource,'client/zzz_VRO_Fixing.lua'},
 })do external[entry[1]]={source=entry[2],path='media/lua/'..entry[3],mod='VehicleRepairOverhaul'}end
 local f=create(false,{p4=false,carried=not fixed,anchored=fixed,queue=editor,externalSources=external,
  activeMods={VehicleRepairOverhaul=true},beforeQueueLoad=function(e,native,nativeFunction)
   e.triggerEvent=function()end;e.sendEquip=function()end
   e.ISVehicleMechanics={doPartContextMenu=function()end};e.ISVehiclePartMenu={};e.ISMoveableSpriteProps={}
   nativeFunction('client/Vehicles/ISUI/ISVehiclePartMenu.lua','function ISVehiclePartMenu.toPlayerInventory(')
   nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')
   e.ISPathFindAction=e.ISBaseTimedAction:derive('ISPathFindAction')
   e.ISPathFindAction.__index=e.ISPathFindAction
   e.ISPathFindAction.pathToVehicleArea=function(self,actor,vehicle,area)
    return setmetatable({character=actor,goal={'VehicleArea',vehicle,area},maxTime=1},self)
   end
   e.ScriptManager={instance={FindItem=function()return {}end}}
   e.require('VRO/Core');e.require('TimedActions/VRO_DoFixAction');e.require('zzz_VRO_Fixing')
   -- Decorators loaded before the observer are UI only; they grant no debt.
   local inner=e.ISVehicleMechanics.doPartContextMenu
   e.ISVehicleMechanics.doPartContextMenu=function(self,...)return inner(self,...)end
  end})
 local e,p=f.env,f.player
 if fixed then
  f.source.kind='crate'
  p.canAccessContainer=function(_,source)return source==f.source end
 end
 e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
 local scrap=e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
 assert(e.require('PZSurvivorToolkit/ActionQueueVRORepair').install(),'actual generic producer failed source qualification')
 -- Toolkit/Wishlist may also retain the observer under a later decorator.
 local observed=e.ISVehicleMechanics.doPartContextMenu
 e.ISVehicleMechanics.doPartContextMenu=function(self,...)return observed(self,...)end
 e.PZSurvivorToolkit.Settings.forceReequip=function()return false end
 e.Perks={Mechanics='Mechanics'};p.getPerkLevel=function()return 10 end
 p.isEquipped=function(self,it)return self.primary==it or self.secondary==it end
 p.getWornItems=function()return {getItem=function()end,size=function()return 0 end,contains=function()return false end}end
 p.faceLocation=function()end;p.faceThisObject=function()end
 e.addSound=function()end
 e.ItemTag.get=nil
 local all={}
 local function item(id,fullType,location,uses,tag)
  local it=f.tool(id,fullType,location or f.source)
  it.uses=uses;it.condition=25;it.repairs=0
  if uses then it.class='DrainableComboItem'end
  it.getDrainableUsesInt=function(self)return self.uses end
  it.getCurrentUses=it.getDrainableUsesInt
  it.Use=function(self)self.uses=self.uses-1 end
  it.getCondition=function(self)return self.condition end
  it.setCondition=function(self,value)self.condition=value end
  it.getConditionMax=function()return 100 end
  it.getHaveBeenRepaired=function(self)return self.repairs end
  it.setHaveBeenRepaired=function(self,value)self.repairs=value end
  it.hasTag=function(_,value)return value==tag end
  all[#all+1]=it;return it
 end
 local function find(predicate)
  for _,it in ipairs(all)do if it.container and it.container:isInCharacterInventory(p)and predicate(it)then return it end end
 end
 f.inventory.getFirstEvalRecurse=function(_,predicate)return find(predicate)end
 f.inventory.getFirstTagRecurse=function(_,tag)return find(function(it)return it:hasTag(tag)end)end
 f.inventory.getAllTypeRecurse=function(_,fullType,out)
  for _,it in ipairs(all)do if it.container and it.container:isInCharacterInventory(p)and it:getFullType()==fullType then out:add(it)end end
 end
 f.inventory.Remove=function(_,it)it.container=nil end
 e.ArrayList.new=function()
  local values={};local out=f.list(values);out.add=function(_,value)values[#values+1]=value end;return out
 end
 local broken=item(510,'Base.Tire',fixed and f.source or f.inventory)
 local welding=kind=='Base.BlowTorch'
 local foam=kind=='VRO.FixAFlat'
 local tag=kind=='Base.Needle'and 'SewingNeedle'or kind:match('[^.]+$')
 local gear=item(511,kind,nil,(welding or foam)and (scenario=='depleted'and 1 or 8)or nil,tag)
 local material=not foam and item(512,'Base.DuctTape',f.inventory,6)or gear
 local recipe={name='Generic repair fixture',require='Base.Tire',equip={primary=kind},
  fixers={{item=material:getFullType(),uses=foam and 1 or 2}}}
 if not welding and not foam then recipe.equip={primaryTag=tag}end
 if welding then recipe.globalItem={item='Base.BlowTorch',uses=3}end
 local kept,mask
 if scenario=='kept'or scenario=='kept-knife'or scenario=='host-kept-proxy-start'then
  local cuttingTag=scenario=='kept-knife'and 'SharpKnife'or 'Scissors'
  kept=item(513,scenario=='kept-knife'and 'Base.KitchenKnife'or 'Base.Scissors',f.source,nil,cuttingTag)
  recipe.globalItems={{tags={'Scissors','SharpKnife'},consume=false}}
 elseif scenario=='mask'or scenario=='worn-mask'or scenario=='manual-mask'or scenario=='manual-torch'or scenario=='manual-both'then
  mask=item(514,'Base.WeldingMask',f.source,nil,'WeldingMask')
  mask.class='Clothing';mask.IsClothing=function()return true end
  mask.getCategory=function()return 'Clothing'end;mask.getBodyLocation=function()return 'MaskEyes'end
  mask.getClothingItem=function()return {}end
  local clothes={}
  if scenario=='worn-mask'then mask.container=f.inventory;clothes.MaskEyes=mask end
  p.getWornItems=function()
   local values={}
   for location,it in pairs(clothes)do values[#values+1]={getLocation=function()return location end,getItem=function()return it end}end
   local list=f.list(values)
   list.contains=function(_,it)for _,worn in pairs(clothes)do if worn==it then return true end end return false end
   list.getItem=function(_,slot)return clothes[slot]end
   return list
  end
  p.getWornItem=function(_,slot)return clothes[slot]end
  p.setWornItem=function(_,slot,it)clothes[slot]=it end
  p.removeWornItem=function(_,it)for slot,worn in pairs(clothes)do if worn==it then clothes[slot]=nil end end end
  p.isEquippedClothing=function(_,it)return p:getWornItems():contains(it)end
  p.isEquipped=function(self,it)return self.primary==it or self.secondary==it or self:isEquippedClothing(it)end
  p.getHumanVisual=function()return {getHairModel=function()return {contains=function()return false end}end}end
  p.hasEquipped=function(_,value)return p.primary and p.primary:getType()==value end
  mask.isEquipped=function()return p:isEquippedClothing(mask)end
  recipe.equip.wearTag='WeldingMask'
 end
 if fixed or scenario=='root'or scenario=='held'then
  gear.container=f.inventory
  if fixed or scenario=='held'then p.primary=gear end
 end
 e.VRO.Recipes={recipe}
 local vehicle={getId=function()return 710 end}
 local part=installed and {getVehicle=function()return vehicle end,getId=function()return 'TireFrontLeft'end,
  getInventoryItem=function()return broken end,getCondition=function()return broken.condition end,
  setCondition=function(_,value)broken.condition=value end,getArea=function()return 'Engine'end,
  getItemType=function()return {isEmpty=function()return false end}end,
  getTable=function()end,getWheelIndex=function()return -1 end,getSquare=function()end}or nil
 vehicle.getScript=function()return {}end
 vehicle.getPartById=function(_,id)if part and id==part:getId()then return part end end
 for _,key in ipairs({'updatePartStats','updateBulletStats','transmitPartCondition','transmitPartItem','transmitPartModData'})do vehicle[key]=function()end end
 e.getVehicleById=function()return vehicle end
 local submenus,nextSubmenu={},0
 local function context()
  local menu={options={},numOptions=0}
  menu.addOption=function(self,name,target,callback,...)
   local option={name=name,target=target,onSelect=callback}
   for i=1,select('#',...)do option['param'..i]=select(i,...)end
   self.options[#self.options+1]=option;self.numOptions=#self.options;return option
  end
  menu.addSubMenu=function(_,parent,sub)nextSubmenu=nextSubmenu+1;submenus[nextSubmenu]=sub;parent.subOption=nextSubmenu end
  menu.getSubMenu=function(_,id)return submenus[id]end
  menu.setVisible=function()end
  return menu
 end
 e.ISContextMenu.getNew=function()return context()end
 e.JoypadState={players={}}
 e.getItemNameFromFullType=function(value)return value end
 e.getTexture=function()end
 e.ColorInfo={new=function()return {getR=function()return 1 end,getG=function()return 1 end,getB=function()return 1 end}end}
 local color={interp=function()end}
 e.getCore=function()return {getBadHighlitedColor=function()return color end,getGoodHighlitedColor=function()return color end}end
 e.ISToolTip={new=function()return {initialise=function()end,setVisible=function()end,setName=function()end}end}
 local function queueRepair(target)
  local menu=context()
  if installed then
   local mechanics=setmetatable({playerNum=0,context=menu},{__index=e.ISVehicleMechanics})
   mechanics:doPartContextMenu(part,0,0)
  else e.VRO.handlers.invMenu(0,menu,{target})end
  local sub=menu.options[1]and menu:getSubMenu(menu.options[1].subOption)
  local option=sub and sub.options[1]
  assert(option and option.onSelect and not option.notAvailable,'actual generic menu produced no selectable repair')
  option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4,option.param5,option.param6,option.param7,option.param8,option.param9,option.param10)
  for i=#f.queue.queue,1,-1 do
   local action=f.queue.queue[i]
   if action.Type=='VRO_DoFixAction'then
    assert(action.expectedPrimary==gear,'actual generic producer lost selected gear')
    return action
   end
  end
  error('actual generic producer queued no repair')
 end
 local manualMask=scenario=='manual-mask'or scenario=='manual-both'
 local manualGear=scenario=='manual-gear'or scenario=='manual-torch'or scenario=='manual-both'
 local pickup
 if manualMask or manualGear then
  assert(e.PZSurvivorToolkit.ActionQueueRestoration.prepareOwnHandIntent())
  f:queueManualGear(manualMask and mask,manualGear and gear)
 elseif scenario=='withdrawn'then
  local menu=e.ISInventoryPaneContextMenu
  menu.readItem(f.book(514,f.inventory),p:getPlayerNum())
  if menu.onGrabItems then menu.onGrabItems({gear},0)else menu.transferIfNeeded(p,gear)end
  pickup=assert(f.queue.queue[2])
  assert(pickup.Type=='ISInventoryTransferAction'and pickup.item==gear)
 end
 local body=queueRepair(broken)
 if pickup then f.queue:removeFromQueue(pickup)end
 if scenario~='root'and scenario~='held'then assert(#f.queue.queue>=3,'generic repair got no borrowed cleanup continuation')end
 local command
 e.sendClientCommand=function(actor,module,name,args)command={actor=actor,module=module,name=name,args=args}end
 e.ZombRand=function()return 99 end;e.addXp=function()end
 e.IsoObjectChange={MECHANIC_ACTION_DONE='done'};p.sendObjectChange=function()end
 e.require('VRO_VehicleCommands')
 local function drain(untilAction)
  local steps=0
  while #f.queue.queue>0 and f.queue.current~=untilAction do
   steps=steps+1;assert(steps<30,'generic repair queue loop')
   local action=f.queue.current
   if action.toolkitQueueCommand then
    action:waitToStart()
    if action:waitToStart()then return end
   end
   f.start(action);f.dispatch(action,'perform')
  end
 end
 drain(body)
 assert(gear:getContainer()==f.inventory and p.primary==gear,'generic tool preparation did not earn its exact loan')
 assert(body.action,'generic body never started: '..tostring(scenario))
 if fixed then assert(broken:getContainer()==f.inventory,'VRO did not take the selected part from the crate')end
 if scenario and scenario:find('proxy-start',1,true)then
  -- Read the already-owned test episode; this does not mint any product loan.
  local episode
  for _,value in pairs(body)do if type(value)=='table'and value.body==body and value.target and value.target.binding then episode=value end end
  assert(episode,'generic paid episode missing')
  local canonical=item((scenario=='host-wrong-proxy-start'or scenario=='host-body-wrong-proxy-start')and 999 or gear:getID(),kind,f.inventory,gear.uses,tag)
  gear.container=nil;p.primary=canonical
  if scenario=='host-body-proxy-start'or scenario=='host-kept-proxy-start'or scenario=='host-body-wrong-proxy-start'or scenario=='sp-body-proxy-start'then body.expectedPrimary=canonical end
  if scenario=='host-kept-proxy-start'then
   local replacement=item(kept:getID(),kept:getFullType(),f.inventory,nil,'Scissors');kept.container=nil
   for _,entry in ipairs(body.keepFlagTargets or{})do if entry.item==kept then entry.item=replacement end end
  end
  if scenario=='host-stale-proxy-start'then p.primary=gear end
  if scenario=='host-opposite-proxy-start'then p.primary=nil;p.secondary=canonical end
  if scenario=='host-no-expected-proxy-start'then body.expectedPrimary=nil;body.expectedSecondary=nil end
  local client=e.isClient;e.isClient=function()return scenario:sub(1,3)~='sp-'end
  local captured=episode.target.binding.observeStarted(body,episode.target)
  if scenario=='host-kept-proxy-start'then
   assert(captured and episode.target.binding.matchesBody(body,episode.target),'canonical kept Host proxy lost exact gear membership')
  elseif scenario=='host-proxy-start'or scenario=='host-body-proxy-start'then
   assert(captured and captured.torch and captured.torch.item==canonical and captured.torchBefore==gear.uses,
    'same-ID canonical Host torch did not establish the paid start snapshot')
  else assert(captured==nil,'unowned, stale-held or SP replacement torch established a paid snapshot: '..tostring(scenario))end
  e.isClient=client;return
 end
 f.start(body)
 if scenario=='cancel'then
  f.phase(body,'stop');f.remove(body);f.queue:tick();drain()
  assert(not command and gear:getContainer()==f.inventory and p.primary==gear,'canceling generic repair paid or returned prepared gear')
  return
 end
 if scenario=='explicit-primary'or scenario=='explicit-secondary'or scenario=='explicit-both'then
  local callback=scenario=='explicit-primary'and e.ISInventoryPaneContextMenu.OnPrimaryWeapon
   or scenario=='explicit-secondary'and e.ISInventoryPaneContextMenu.OnSecondWeapon or e.ISInventoryPaneContextMenu.OnTwoHandsEquip
  callback({gear},0)
 end
 f.dispatch(body,'perform')
 assert(command and command.module=='VRO_vehicle'and command.name==(installed and 'doFix'or 'doFixInventory'))
 drain()
 assert(gear:getContainer()==f.inventory and p.primary==gear,'generic gear returned before server payment')
 local nextRepair
 if fixed then
  assert(broken:getContainer()==f.inventory,'VRO returned the part before server payment')
  if scenario=='fixed-reused'or scenario=='fixed-different'then
   local target=scenario=='fixed-reused'and broken or item(515,'Base.Tire',f.inventory)
   nextRepair=queueRepair(target)
   assert(nextRepair~=body and not nextRepair.item and nextRepair.brokenItem==target,'second VRO repair lost its exact detached target')
  elseif scenario=='fixed-full'then f.source.room=false
  elseif scenario=='fixed-removed'then f.world.fixtureObjects[1]=nil end
 end
 if scenario=='missing-result'then
  if welding then gear.uses=5 end
  f.advance(30001);drain()
  assert(gear:getContainer()==f.inventory and p.primary==gear,'unconfirmed repair payment authorized early gear return')
  return
 end
 if scenario=='pending-stop'then
  local pending=assert(f.queue.current);f.start(pending);f.phase(pending,'stop');f.remove(pending);f.queue:tick()
 end
 for _,callback in ipairs(f.events.OnClientCommand)do callback(command.module,command.name,command.actor,command.args)end
 assert(broken.condition>25,'actual server did not complete selected generic repair')
 for _=1,5 do
  for _,callback in ipairs(f.events.OnPlayerUpdate)do callback(p)end
  drain(nextRepair)
 end
 if nextRepair then assert(f.queue.current==nextRepair,'first repair cleanup did not reach the next VRO repair')
 else assert(#f.queue.queue==0,'paid generic cleanup did not drain')end
 if fixed then
  local shouldReturn=scenario=='fixed-return'or scenario=='fixed-different'
  local expected=shouldReturn and f.source or f.inventory
  assert(broken:getContainer()==expected,'paid VRO repair returned the wrong detached part or destination: '..scenario)
 end
 if scenario=='depleted'then
  assert(gear:getContainer()==nil,'depleted FixAFlat was recreated or returned')
 elseif fixed or scenario=='root'or scenario=='held'or scenario=='pending-stop'or manualGear then
  assert(gear:getContainer()==f.inventory and p.primary==gear,'generic cleanup changed retained native gear')
 elseif scenario=='explicit-primary'or scenario=='explicit-secondary'or scenario=='explicit-both'then
  assert(gear:getContainer()==f.inventory,'generic cleanup returned gear retained by explicit intent')
  if scenario=='explicit-secondary'then assert(p.primary==nil and p.secondary==gear)
  elseif scenario=='explicit-both'then assert(p.primary==gear and p.secondary==gear)
  else assert(p.primary==gear)end
 else assert(gear:getContainer()==f.source and p.primary==nil,'paid generic exact gear was not released and returned '..kind..' installed='..tostring(installed)..' editor='..tostring(editor))end
 if kept then assert(kept:getContainer()==f.source,'separate kept tool was stranded with consumed materials')end
 if mask then
  if scenario=='worn-mask'or manualMask then assert(mask:getContainer()==f.inventory and p:isEquippedClothing(mask),'preworn mask was removed')
  else assert(mask:getContainer()==f.source and not p:isEquippedClothing(mask),'borrowed welding mask was not returned')end
 end
 if manualGear and welding then assert(gear.uses==5,'manual torch did not pay exactly three charges')end
 if not foam then assert(material:getContainer()==f.inventory and material.uses==4,'staged materials were incorrectly returned')end
end
for _,installed in ipairs({false,true})do
 for _,editor in ipairs({true,false})do
  setup(installed,'Base.BlowTorch',editor,'manual-mask')
  setup(installed,'Base.BlowTorch',editor,'manual-torch')
  setup(installed,'Base.Wrench',editor,'manual-gear')
  setup(installed,'Base.BlowTorch',editor,'manual-both')
  setup(installed,'Base.BlowTorch',editor,'withdrawn')
 end
 for _,kind in ipairs({'Base.Hammer','Base.Screwdriver','Base.Needle','Base.Wrench','Base.BlowTorch','VRO.FixAFlat'})do
  setup(installed,kind,true)
  setup(installed,kind,false)
 end
 for _,scenario in ipairs({'cancel','pending-stop','missing-result','explicit-primary','explicit-secondary','explicit-both','root','held','kept','kept-knife','mask','worn-mask'})do
  setup(installed,(scenario=='kept'or scenario=='kept-knife')and 'Base.Needle'or 'Base.BlowTorch',true,scenario)
 end
 for _,scenario in ipairs({'host-proxy-start','host-body-proxy-start','host-body-wrong-proxy-start','sp-body-proxy-start','host-wrong-proxy-start','host-stale-proxy-start','host-opposite-proxy-start','host-no-expected-proxy-start','sp-proxy-start'})do
  setup(installed,'Base.BlowTorch',true,scenario)
 end
 setup(installed,'Base.Needle',true,'host-kept-proxy-start')
 setup(installed,'VRO.FixAFlat',true,'depleted')
end
for _,scenario in ipairs({'fixed-return','fixed-reused','fixed-different','fixed-full','fixed-removed'})do
 setup(false,'Base.Hammer',true,scenario)
end
print('PASS VRO generic repair native menu, delayed paid result and exact gear and detached part return')
end
