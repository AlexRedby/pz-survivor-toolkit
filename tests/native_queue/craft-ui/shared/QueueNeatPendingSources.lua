-- Exact nested worn and direct parked cargo sources for one paid PutBack worker.
local F={}
function F.isCase(case)return case=='neat-move-pending-nested-cargo'end
local function rootBag(player,id)
 local root=player:getInventory();local bag=root:getItemById(id)
 return bag and instanceof(bag,'InventoryContainer')and bag:getContainer()==root and bag or nil
end
function F.vehicle(spec)
 local vehicle=getVehicleById(spec.vehicleId)
 if vehicle and vehicle:getScriptName()==spec.script and vehicle:getSquare()then return vehicle end
end
function F.source(player,spec,index)
 if index==1 then
  local outer=rootBag(player,spec.outerBag)
  local bag=outer and outer:getItemContainer():getItemById(spec.innerBag)
  return bag and instanceof(bag,'InventoryContainer')and bag:getContainer()==outer:getItemContainer()and bag:getItemContainer()or nil
 end
 local vehicle=F.vehicle(spec);local part=vehicle and vehicle:getPartById(spec.part)
 local source=part and part:getItemContainer()
 return source and source:getVehiclePart()==part and source:getType()==spec.containerType and source or nil
end
function F.prepareTool(state,bag,index,kind)
 state.returnSources=state.returnSources or {};state.returnContainers=state.returnContainers or {}
 local spec=state.returnSources
 if index==1 then
  local inner=assert(bag:getItemContainer():AddItem('Base.Bag_Schoolbag'))
  spec.outerBag=bag:getID();spec.innerBag=inner:getID();spec.location=tostring(bag:canBeEquipped())
  inner:getItemContainer():setExplored(true);state.returnContainers[1]=inner:getItemContainer()
  return assert(inner:getItemContainer():AddItem(kind))
 end
 local player=state.player;local px,py=math.floor(player:getX()),math.floor(player:getY());local square
 for radius=4,24 do
  for dx=-radius,radius do for dy=-radius,radius do
   if not square and(math.abs(dx)==radius or math.abs(dy)==radius)then
    local clear=true
    for x=-3,3 do for y=-4,4 do
     local q=getCell():getGridSquare(px+dx+x,py+dy+y,0)
     if not q or not q:isOutside()or not q:isFree(false)or q:getVehicleContainer()then clear=false end
    end end
    if clear then square=getCell():getGridSquare(px+dx,py+dy,0)end
   end
  end end
  if square then break end
 end
 assert(square,'pending cargo fixture requires clear outdoor parking')
 local vehicle=assert(addVehicleDebug('Base.CarNormal',IsoDirections.N,nil,square))
 assert(vehicle:getSquare(),'pending cargo native vehicle placement rejected')
 vehicle:repair();vehicle:setAlarmed(false);vehicle:shutOff()
 local part=assert(vehicle:getPartById('TruckBed'));local source=assert(part:getItemContainer())
 source:clear();source:setExplored(true)
 local door=assert(vehicle:getPartById('TrunkDoor'))
 assert(door:getDoor(),'pending cargo vehicle lacks stock trunk door')
 door:getDoor():setLocked(false);door:getDoor():setOpen(true)
 if isServer()then vehicle:transmitPartDoor(door)end
 local item=assert(source:AddItem(kind))
 spec.vehicleId=vehicle:getId();spec.script=vehicle:getScriptName();spec.part=part:getId();spec.containerType=source:getType()
 local sq=vehicle:getSquare();spec.x=sq:getX();spec.y=sq:getY();spec.z=sq:getZ()
 state.returnVehicle=vehicle;state.returnPart=part;state.returnContainers[2]=source
 if isServer()then assert(vehicle:getId()>=0,'pending cargo vehicle lacks network identity')end
 if isServer()then sendItemsInContainer(vehicle,source)end
 return item
end
function F.place(player,spec)
 local vehicle=F.vehicle(spec);local source=F.source(player,spec,2)
 if not vehicle or not source then return false end
 local part=source:getVehiclePart();local area=vehicle:getAreaCenter(part:getArea());if not area then return false end
 assert(not player:getVehicle(),'pending cargo actor must be outside vehicle')
 if not vehicle:isStopped()then return false end
 if vehicle:isInArea(part:getArea(),player)and vehicle:canAccessContainer(part:getIndex(),player)then return true end
 -- Setup only: native cargo uses the streamed client physics area center.
 player:teleportTo(math.floor(area:getX()),math.floor(area:getY()),spec.z)
 player:setX(area:getX());player:setY(area:getY());player:setZ(spec.z)
 player:setNextX(area:getX());player:setNextY(area:getY());player:setLastX(area:getX());player:setLastY(area:getY())
 return vehicle:isInArea(part:getArea(),player)and vehicle:canAccessContainer(part:getIndex(),player)
end
function F.exposeNestedSource(player,spec)
 local outer=assert(rootBag(player,spec.outerBag))
 assert(player:getWornItem(outer:canBeEquipped())==outer,'pending nested source requires its exact worn outer bag')
 local inner=assert(F.source(player,spec,1));local holder=inner:getContainingItem()
 -- The stock refresh drops a purely manual HandcraftLogic container list.
 -- Expose only this fixture's nested inventory through the native page API
 -- so that the original Neat producer can rediscover it during dispatch.
 local containers=ISInventoryPaneContextMenu.getContainers(player)
 if not containers:contains(inner)then
  getPlayerInventory(player:getPlayerNum()):addContainerButton(inner,holder:getTex(),holder:getName(),holder:getName())
  containers=ISInventoryPaneContextMenu.getContainers(player)
 end
 assert(containers:contains(inner),'native craft input discovery lost the exact inner bag')
 return containers
end
function F.snapshot(player,spec,cleanup)
 local outer=rootBag(player,spec.outerBag);local inner=F.source(player,spec,1)
 local vehicle=F.vehicle(spec);local cargo=F.source(player,spec,2)
 if not outer or not inner or not vehicle or not cargo then return nil,'pending source identity unavailable' end
 local part=cargo:getVehiclePart();local sq=vehicle:getCurrentSquare()
 local worn=player:getWornItem(outer:canBeEquipped())==outer
 local inArea=vehicle:isInArea(part:getArea(),player)
 local accessible=vehicle:canAccessContainer(part:getIndex(),player)
 if tostring(outer:canBeEquipped())~=spec.location or not cleanup and not worn then return nil,'pending outer bag no longer worn in its original slot' end
 if not sq or sq:getZ()~=spec.z or player:getVehicle()or not vehicle:isStopped() then
  return nil,'pending cargo vehicle went away, moved or was entered'
 end
 if not inArea or not accessible then
  return nil,'pending cargo access changed: inArea='..tostring(inArea)..' allowed='..tostring(accessible)
 end
 return {outerBag=outer:getID(),innerBag=inner:getContainingItem():getID(),location=spec.location,worn=worn,nested=true,
  vehicleId=vehicle:getId(),script=vehicle:getScriptName(),part=part:getId(),containerType=cargo:getType(),
  x=sq:getX(),y=sq:getY(),z=sq:getZ(),accessible=true,outsideVehicle=true}
end
function F.verify(state,cleanup)
 local snapshot,problem=F.snapshot(state.player,state.returnSources,cleanup)
 if not snapshot then return nil,problem end
 if F.vehicle(state.returnSources)~=state.returnVehicle or F.source(state.player,state.returnSources,2):getVehiclePart()~=state.returnPart then
  return nil,'pending original vehicle or cargo part replaced'
 end
 local root=state.player:getInventory();local resources={}
 for i,meta in ipairs(state.toolMeta)do
  local source=assert(F.source(state.player,state.returnSources,i));local item=source:getItemById(meta.id)
  if source~=state.returnContainers[i]then return nil,'pending original return container replaced'end
  if not item or item:getContainer()~=source or item:getFullType()~=meta.kind or item:getCondition()~=meta.condition
   or root:getItemById(meta.id)and root:getItemById(meta.id):getContainer()==root then return nil,'pending exact tool did not return to original endpoint'end
  local count=0
  local function scan(container)
   local items=container:getItems()
   for n=0,items:size()-1 do local value=items:get(n)
    if value:getID()==meta.id then count=count+1 end
    if instanceof(value,'InventoryContainer')then scan(value:getItemContainer())end
   end
  end
  scan(root)
  local vehicle=F.vehicle(state.returnSources)
  for n=0,vehicle:getPartCount()-1 do local container=vehicle:getPartByIndex(n):getItemContainer();if container then scan(container)end end
  if count~=1 then return nil,'pending returned tool identity duplicated'end
  resources[i]={id=meta.id,kind=meta.kind,condition=meta.condition,uses=meta.uses,sourceCount=1,rootCount=0}
 end
 return snapshot,resources
end
function F.cleanup(state)
 assert(state.verified and F.verify(state,true),'pending source cleanup requires unchanged authority receipt')
 local root=state.player:getInventory();local inner=assert(F.source(state.player,state.returnSources,1))
 assert(inner:getItems():size()==1 and rootBag(state.player,state.bags[1]):getItemContainer():getItems():size()==1
  and rootBag(state.player,state.bags[2]):getItemContainer():getItems():size()==0,
  'pending nested cleanup has unexpected contents')
 local cargo=assert(F.source(state.player,state.returnSources,2));assert(cargo:getItems():size()==1,'pending cargo cleanup has unexpected contents')
 for _,id in ipairs(state.bags)do assert(not state.player:isEquipped(rootBag(state.player,id)),'pending cleanup source remains equipped')end
 for _,meta in ipairs(state.cleanupRootItems)do
  local item=assert(root:getItemById(meta.id));assert(item:getContainer()==root and item:getFullType()==meta.kind,'pending cleanup exact root item changed')
 end
 for _,meta in ipairs(state.cleanupRootItems)do local item=root:getItemById(meta.id);root:Remove(item);if isServer()then sendRemoveItemFromContainer(root,item)end end
 for _,id in ipairs(state.bags)do local bag=rootBag(state.player,id);root:Remove(bag);if isServer()then sendRemoveItemFromContainer(root,bag)end end
 assert(state.returnVehicle==F.vehicle(state.returnSources),'pending cleanup vehicle replaced')
 state.returnVehicle:permanentlyRemove()
end
return F
