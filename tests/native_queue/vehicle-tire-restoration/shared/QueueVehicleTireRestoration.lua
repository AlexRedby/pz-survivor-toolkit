local F={}
local P=require 'QueueEnergyPlacement'
function F.interrupted(case)return case=='inflate-stop-force-off'or case=='inflate-stop-force-on'end
function F.same(a,b)
 if type(a)~=type(b)then return false end;if type(a)~='table'then return a==b end
 for k,v in pairs(a)do if not F.same(v,b[k])then return false end end
 for k in pairs(b)do if a[k]==nil then return false end end;return true
end
function F.find(p,id)return p:getInventory():getItemById(id)end
function F.vehicleFor(ids)return(not isClient()and F.vehicle)or getVehicleById(ids.vehicleId)end
local Layout=require 'QueueVehicleServiceLayout'
function F.layout(p,case)
 return Layout.forPart(F,p,case,'TireFrontLeft')
end
local function tireSnapshot(part)
 local tire=part and part:getInventoryItem();if not tire then return end
 return {part=part:getId(),pressure=part:getContainerContentAmount(),capacity=part:getContainerCapacity(),
  partCondition=part:getCondition(),tireId=tire:getID(),tireType=tire:getFullType(),wheelIndex=part:getWheelIndex()}
end
function F.snapshot(state)
 local p,ids=state.player,state.ids;local root=p:getInventory();local bag=F.find(p,ids.bagId);local vehicle=F.vehicleFor(ids)
 if not bag or not vehicle then return end
 local result=tireSnapshot(vehicle:getPartById(ids.part));if not result then return end
 if ids.adjacentPart then
  result.adjacent=tireSnapshot(vehicle:getPartById(ids.adjacentPart));if not result.adjacent then return end
 end
 local rows={};for _,id in ipairs(ids.itemIds)do local item=F.find(p,id);if not item then return end
  rows[#rows+1]={id=id,type=item:getFullType(),condition=item:getCondition(),container=item:getContainer()==root and'root'or item:getContainer()==bag:getItemContainer()and'bag'or'other',pages=id==ids.bookId and item:getAlreadyReadPages()or false,totalPages=id==ids.bookId and item:getNumberOfPages()or false}
 end
 result.case=ids.case;result.vehicleId=vehicle:getId();result.script=vehicle:getScriptName();result.engine=vehicle:isEngineStarted()
 result.items=rows;result.bagId=bag:getID();result.bagWorn=p:getWornItems():contains(bag)
 result.primary=p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()or false
 result.secondary=p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false
 return result
end
function F.dispose(state)
 assert(state.verified,'unverified tire fixture cleanup');local p,ids=state.player,state.ids
 local current=assert(F.snapshot(state));local final={};for k,v in pairs(state.final)do if k~='authority'then final[k]=v end end
 assert(F.same(current,final),'verified tire fixture changed before cleanup')
 assert(F.find(p,ids.bagId)==state.bag,'exact fixture bag changed before cleanup')
 local contents=state.bag:getItemContainer():getItems();assert(F.interrupted(ids.case)and contents:size()==0 or not F.interrupted(ids.case)and contents:size()==1 and contents:get(0)==state.refs[ids.pumpId],'foreign source bag contents before cleanup')
 for _,id in ipairs(ids.itemIds)do assert(F.find(p,id)==state.refs[id],'exact fixture item changed before cleanup')end
 p:setPrimaryHandItem(nil);p:setSecondaryHandItem(nil)
 local bag=assert(F.find(p,ids.bagId));p:removeWornItem(bag,false)
 for _,id in ipairs(ids.itemIds)do local item=F.find(p,id);if item then local container=item:getContainer();container:Remove(item);if isServer()then sendRemoveItemFromContainer(container,item)end end end
 p:getInventory():Remove(bag);if isServer()then sendRemoveItemFromContainer(p:getInventory(),bag);sendClothing(p,bag:canBeEquipped(),nil);sendEquip(p)end
end
local function setPressure(vehicle,part,pressure)
 part:setContainerContentAmount(pressure,true,true)
 if isServer()then
  vehicle:transmitPartModData(part)
 else
  vehicle:setTireInflation(part:getWheelIndex(),pressure/part:getContainerCapacity())
 end
end
function F.prepare(p,case,layout,proof,previous)
 assert(not isClient()and P.atCentered(p,layout.placement),'authority tire placement differs');if previous then F.dispose(previous)end
 local vehicle=assert(F.vehicle);local part=assert(vehicle:getPartById('TireFrontLeft'));assert(part:getInventoryItem()and part:getContainerCapacity()>5,'native tire missing or too small')
 local inflate=case~='deflate-bare';local pressure=inflate and part:getContainerCapacity()-(F.interrupted(case)and 6 or 2)or 2
 vehicle:shutOff()
 setPressure(vehicle,part,pressure)
 local adjacentPart
 if case=='inflate-adjacent'then
  local adjacent=assert(vehicle:getPartById('TireFrontRight'))
  assert(adjacent:getInventoryItem()and adjacent:getContainerCapacity()>6,'adjacent native tire missing or too small')
  setPressure(vehicle,adjacent,adjacent:getContainerCapacity()-6)
  adjacentPart=adjacent:getId()
 end
 local root=p:getInventory();local bag=assert(root:AddItem('Base.Bag_Military'));bag:getItemContainer():setExplored(true)
 local pump=assert(bag:getItemContainer():AddItem('Base.TirePump'));local primary=assert(root:AddItem('Base.Pen'));local secondary=assert(root:AddItem('Base.Pencil'));local book=assert(root:AddItem('Base.BookMechanic1'))
 book:setAlreadyReadPages(book:getNumberOfPages()-1);p:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
 p:setWornItem(bag:canBeEquipped(),bag);p:setPrimaryHandItem(inflate and primary or nil);p:setSecondaryHandItem(inflate and secondary or nil)
 local ids={case=case,inflate=inflate,interrupted=F.interrupted(case),forceReequip=false,pumpId=pump:getID(),bagId=bag:getID(),oldPrimaryId=inflate and primary:getID()or false,oldSecondaryId=inflate and secondary:getID()or false,bookId=book:getID(),itemIds={pump:getID(),primary:getID(),secondary:getID(),book:getID()},vehicleId=vehicle:getId(),script=vehicle:getScriptName(),part=part:getId(),adjacentPart=adjacentPart,placement=layout.placement,placementProof=proof,inlet=layout.inlet}
 local refs={};for _,id in ipairs(ids.itemIds)do refs[id]=assert(F.find(p,id))end
 local state={player=p,ids=ids,bag=bag,refs=refs};ids.baseline=assert(F.snapshot(state))
 if isServer()then sendAddItemToContainer(root,bag);for _,id in ipairs(ids.itemIds)do local item=assert(F.find(p,id));if item:getContainer()==root then sendAddItemToContainer(root,item)end end;sendClothing(p,bag:canBeEquipped(),bag);sendEquip(p)end
 return state
end
function F.resolve(p,ids)local state={player=p,ids=ids};if F.same(F.snapshot(state),ids.baseline)then return state end end
function F.verify(state)
 local result=F.snapshot(state);if not result then return end
 -- Host's final part updates may arrive after the local queue has drained.
 if isServer()and result.adjacent and(result.pressure~=result.capacity or result.adjacent.pressure~=result.adjacent.capacity)then return end
 for _,item in ipairs(result.items)do if item.id==state.ids.bookId and item.pages~=item.totalPages then return end end
 state.verified=true;state.final=result;result.authority=not isClient();return result
end
return F
