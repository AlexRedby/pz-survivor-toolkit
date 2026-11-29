-- Test-only setup/observation. Native VRO alone repairs and consumes parts.
local F={}
local P=require 'QueueEnergyPlacement'
function F.same(a,b)
 if type(a)~=type(b)then return false end;if type(a)~='table'then return a==b end
 for k,v in pairs(a)do if not F.same(v,b[k])then return false end end
 for k in pairs(b)do if a[k]==nil then return false end end;return true
end
function F.lightbar(case)return case=='borrowed-screwdriver-lightbar'or case=='borrowed-screwdriver-lightbar-editor-off'end
function F.find(p,id)return p:getInventory():getItemById(id)end
function F.vehicle(ids)return(not isClient()and F.ownedVehicle)or getVehicleById(ids.vehicleId)end
function F.snapshot(s)
 local p,ids=s.player,s.ids;local root=p:getInventory();local bag=F.find(p,ids.bagId);local tool=F.find(p,ids.toolId);local v=F.vehicle(ids)
 if not bag or not tool or not v then return end
 local items={}
 for _,id in ipairs(ids.partIds)do local item=F.find(p,id);items[#items+1]={id=id,present=item~=nil,type=item and item:getFullType()or false}end
 local hood=v:getPartById('EngineDoor');local door=hood and hood:getDoor()
 return {case=ids.case,vehicleId=v:getId(),partId=ids.partId,condition=v:getPartById(ids.partId):getCondition(),quality=v:getEngineQuality(),
  toolId=tool:getID(),toolType=tool:getFullType(),toolCondition=tool:getCondition(),
  bagId=bag:getID(),toolSource=tool:getContainer()==bag:getItemContainer()and'bag'or tool:getContainer()==root and'root'or'other',
  bagWorn=p:getWornItems():contains(bag),primary=p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()or false,
  secondary=p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false,originalPrimaryPresent=F.find(p,ids.primaryId)~=nil,parts=items,hoodOpen=door and door:isOpen()or false}
end
function F.valid(ids,a)
 local lightbar=F.lightbar(ids.case);local primary=ids.primaryId;if lightbar then primary=false end
 if not a or a.case~=ids.case or a.vehicleId~=ids.vehicleId or a.partId~=ids.partId or a.condition~=100 or a.quality~=(lightbar and 50 or 100)
  or a.toolId~=ids.toolId or a.toolType~=ids.toolType or a.toolCondition~=ids.toolCondition
  or a.bagId~=ids.bagId or a.toolSource~='bag'or not a.bagWorn or a.primary~=primary or not a.originalPrimaryPresent
  or a.secondary~=ids.secondaryId or a.hoodOpen or #a.parts~=#ids.partIds then return false end
 for n,row in ipairs(a.parts)do if row.id~=ids.partIds[n]or row.present~=false or row.type~=false then return false end end
 return true
end
function F.verify(s)
 local result=F.snapshot(s);if not F.valid(s.ids,result)then return end
 s.verified=true;return result
end
function F.dispose(s)
 assert(s.verified,'unverified rebuild cleanup')
 local p,ids=s.player,s.ids;local bag=assert(F.find(p,ids.bagId))
 p:setPrimaryHandItem(nil);p:setSecondaryHandItem(nil);p:removeWornItem(bag,false)
 for _,id in ipairs({ids.toolId,ids.primaryId,ids.secondaryId})do
  local item=assert(F.find(p,id));local pool=item:getContainer();pool:Remove(item)
  if isServer()then sendRemoveItemFromContainer(pool,item)end
 end
 assert(bag:getItemContainer():getItems():isEmpty(),'foreign item prevents rebuild cleanup')
 p:getInventory():Remove(bag)
 if isServer()then sendRemoveItemFromContainer(p:getInventory(),bag);sendClothing(p,bag:canBeEquipped(),nil);sendEquip(p)end
end
local function spawn(p)
 local x,y=math.floor(p:getX()),math.floor(p:getY())
 for radius=6,25 do for dx=-radius,radius do for dy=-radius,radius do
  if math.abs(dx)==radius or math.abs(dy)==radius then
   local clear=true
   for ox=-4,4 do for oy=-5,5 do local sq=getCell():getGridSquare(x+dx+ox,y+dy+oy,0)
    if not sq or not sq:isOutside()or not sq:isFree(false)or sq:isVehicleIntersecting()then clear=false end
   end end
   if clear then
    local v=assert(addVehicleDebug('Base.CarLightsMuldraughPolice',IsoDirections.N,nil,getCell():getGridSquare(x+dx,y+dy,0)))
    assert(v:getSquare(),'rebuild vehicle spawn rejected');v:repair();v:setAlarmed(false);v:shutOff()
    v:setAngles(0,2,0);v:setAngles(0,0,0);return v
   end
  end
 end end end;error('no clear rebuild vehicle area')
end
function F.layout(p,case)
 if not F.ownedVehicle then F.ownedVehicle=spawn(p);F.spawned=getTimestampMs()end
 local v=F.ownedVehicle
 if getTimestampMs()-F.spawned<750 or isServer()and v:getId()<0 then return end
 local part=assert(v:getPartById('Engine'))
 local engine=assert(v:getAreaCenter(part:getArea()))
 local square=assert(v:getSquare())
 -- Keep the native path action. Begin on an open tile of the fixture pad:
 -- the west side for the lightbar and beyond the hood for the engine.
 local lightbar=F.lightbar(case)or case:find('borrowed%-whole%-salvage')~=nil
 for distance=3,4 do
  local x=lightbar and square:getX()-distance or math.floor(engine:getX())
  local y=lightbar and square:getY() or square:getY()+(engine:getY()>v:getY() and distance or -distance)
  local target=getCell():getGridSquare(x,y,0)
  if target and target:getFloor() and target:isFree(false) and not target:isVehicleIntersecting()then
   return {case=case,vehicleId=v:getId(),placement=P.target({x=x,y=y,z=0})}
  end
 end
 error('no open approach beside the selected vehicle area')
end
function F.prepare(p,case,layout,proof,previous)
 assert(not isClient()and P.atCentered(p,layout.placement),'authority rebuild placement differs')
 assert(case=='borrowed-wrench'or case=='borrowed-wrench-editor-off'or F.lightbar(case),'foreign rebuild case')
 local lightbar=F.lightbar(case);local partId=lightbar and'lightbar'or'Engine';local toolType=lightbar and'Base.Screwdriver'or'Base.Wrench'
 if previous then F.dispose(previous)end
 local v=assert(F.ownedVehicle);assert(v:getId()==layout.vehicleId,'rebuild vehicle replaced')
 local level=v:getScript():getEngineRepairLevel();assert(level>0,'engine repair level invalid')
 if lightbar then level=math.min(5,level-1)end
 local types={};if lightbar then for n=1,5 do types[#types+1]='Base.ElectronicsScrap'end;types[#types+1]='Base.ElectricWire'
 else for n=1,level*5 do types[#types+1]='Base.EngineParts'end end
 for _,fullType in ipairs(types)do assert(p:getInventory():getNumberOfItem(fullType,false,true)==0,'foreign repair parts would hide consumption')end
 local perk=lightbar and Perks.Electricity or Perks.Mechanics;p:setPerkLevelDebug(perk,level);p:getXp():setXPToLevel(perk,level)
 local root=p:getInventory();local bag=assert(root:AddItem('Base.Bag_Military'));bag:getItemContainer():setExplored(true)
 local tool=assert(bag:getItemContainer():AddItem(toolType))
 assert(root:getFirstTypeRecurse(toolType)==tool,'foreign tool changes native selection')
 if lightbar then assert(root:getFirstTagRecurse(ItemTag.SCREWDRIVER)==tool,'foreign tagged screwdriver changes native selection')end
 local primary=assert(root:AddItem('Base.Pen'));local secondary=assert(root:AddItem('Base.Pencil'))
 p:setWornItem(bag:canBeEquipped(),bag);p:setPrimaryHandItem(primary);p:setSecondaryHandItem(secondary)
 local parts={};for _,fullType in ipairs(types)do parts[#parts+1]=assert(root:AddItem(fullType))end
 local engine=assert(v:getPartById('Engine'));engine:setCondition(90)
 local target=assert(v:getPartById(partId));target:setCondition(90)
 if lightbar then v:setLightbarLightsMode(0);v:setLightbarSirenMode(0)end
 v:setEngineFeature(50,v:getScript():getEngineLoudness(),v:getScript():getEngineForce())
 for n=0,v:getPartCount()-1 do local part=v:getPartByIndex(n);if part:getDoor()then part:getDoor():setLocked(false);if isServer()then v:transmitPartDoor(part)end end end
 local hood=v:getPartById('EngineDoor');if hood and hood:getDoor()then hood:getDoor():setLocked(false);hood:getDoor():setOpen(false)end
 local ids={case=case,vehicleId=v:getId(),placement=layout.placement,placementProof=proof,partId=partId,toolType=toolType,bagId=bag:getID(),toolId=tool:getID(),toolCondition=tool:getCondition(),
  primaryId=primary:getID(),secondaryId=secondary:getID(),level=level,duration=lightbar and 100 or level*200,partTypes=types,partIds={}}
 for _,item in ipairs(parts)do ids.partIds[#ids.partIds+1]=item:getID()end
 local s={player=p,ids=ids};ids.baseline=assert(F.snapshot(s))
 assert(ids.baseline.condition==90 and ids.baseline.quality==50 and ids.baseline.toolSource=='bag','rebuild baseline differs')
 if isServer()then
  sendAddItemToContainer(root,bag);sendAddItemToContainer(root,primary);sendAddItemToContainer(root,secondary)
  for _,item in ipairs(parts)do sendAddItemToContainer(root,item)end
  sendClothing(p,bag:canBeEquipped(),bag);sendEquip(p);v:transmitEngine();v:transmitPartCondition(engine);if lightbar then v:transmitPartCondition(target)end
  if hood and hood:getDoor()then v:transmitPartDoor(hood)end
 end
 return s
end
function F.resolve(p,ids)local s={player=p,ids=ids};if F.same(F.snapshot(s),ids.baseline)then return s end end
require('QueueVROBorrowedEffects').attach(F)
return F
