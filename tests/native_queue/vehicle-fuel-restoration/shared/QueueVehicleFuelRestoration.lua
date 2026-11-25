local F={}
local P=require 'QueueEnergyPlacement'
function F.same(a,b)
 if type(a)~=type(b)then return false end;if type(a)~='table'then return a==b end
 for k,v in pairs(a)do if not F.same(v,b[k])then return false end end
 for k in pairs(b)do if a[k]==nil then return false end end;return true
end
function F.find(p,id)return p:getInventory():getItemById(id)end
function F.vehicleFor(ids)return(not isClient()and F.vehicle)or getVehicleById(ids.vehicleId)end
local function spawn(p)
 local x,y=math.floor(p:getX()),math.floor(p:getY());local square
 for radius=4,22 do
  for dx=-radius,radius do for dy=-radius,radius do if not square and(math.abs(dx)==radius or math.abs(dy)==radius)then
   local clear=true;for a=-3,3 do for b=-4,4 do local candidate=getCell():getGridSquare(x+dx+a,y+dy+b,0)
    if not candidate or not candidate:isOutside()or not candidate:isFree(false)or candidate:getVehicleContainer()then clear=false end
   end end
   if clear then square=getCell():getGridSquare(x+dx,y+dy,0)end
  end end end;if square then break end
 end
 assert(square,'no clear native fuel vehicle area')
 local vehicle=assert(addVehicleDebug('Base.CarNormal',IsoDirections.N,nil,square))
 assert(vehicle:getSquare(),'native vehicle spawn rejected');vehicle:setAngles(0,182,0);vehicle:setAngles(0,180,0)
 vehicle:repair();vehicle:setAlarmed(false);vehicle:shutOff();return vehicle
end
function F.layout(p,case)
 if not F.vehicle then F.vehicle=spawn(p);F.spawned=getTimestampMs()end
 if getTimestampMs()-F.spawned<750 or isServer()and F.vehicle:getId()<0 then return end
 local part=assert(F.vehicle:getPartById('GasTank'));local area=assert(F.vehicle:getAreaCenter(part:getArea()));local placement
 for radius=2,4 do for dx=-radius,radius do for dy=-radius,radius do if not placement and(math.abs(dx)==radius or math.abs(dy)==radius)then
  local x,y=math.floor(area:getX())+dx,math.floor(area:getY())+dy;local square=getCell():getGridSquare(x,y,0)
  if square and square:getFloor()and square:isFree(false)and not square:isVehicleIntersecting()then placement={x=x,y=y,z=0}end
 end end end;if placement then break end end
 assert(placement,'no free native fuel inlet approach square')
 return{case=case,vehicleId=F.vehicle:getId(),script=F.vehicle:getScriptName(),placement=placement,inlet={x=area:getX(),y=area:getY(),z=0}}
end
function F.snapshot(state)
 local p,ids=state.player,state.ids;local root=p:getInventory();local bag=F.find(p,ids.bagId);local vehicle=F.vehicleFor(ids)
 if not bag or not vehicle then return end;local part=vehicle:getPartById(ids.part);if not part then return end
 local rows={};for _,id in ipairs(ids.itemIds)do local item=F.find(p,id);if not item then return end
  local fluid=(id==ids.canId or id==ids.can2Id)and item:getFluidContainer()or nil
  rows[#rows+1]={id=id,type=item:getFullType(),condition=item:getCondition(),container=item:getContainer()==root and'root'or item:getContainer()==bag:getItemContainer()and'bag'or'other',amount=fluid and fluid:getAmount()or false,capacity=fluid and fluid:getCapacity()or false,petrol=fluid and fluid:contains(Fluid.Petrol)or false,pages=id==ids.bookId and item:getAlreadyReadPages()or false,totalPages=id==ids.bookId and item:getNumberOfPages()or false}
 end
 return{case=ids.case,vehicleId=vehicle:getId(),script=vehicle:getScriptName(),part=part:getId(),tank=part:getContainerContentAmount(),tankCapacity=part:getContainerCapacity(),partCondition=part:getCondition(),engine=vehicle:isEngineStarted(),items=rows,bagWorn=p:getWornItems():contains(bag),primary=p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()or false,secondary=p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false}
end
function F.dispose(state)
 assert(state.verified,'unverified fuel fixture cleanup');local p,ids=state.player,state.ids;p:setPrimaryHandItem(nil);p:setSecondaryHandItem(nil)
 local bag=assert(F.find(p,ids.bagId));p:removeWornItem(bag,false)
 for _,id in ipairs(ids.itemIds)do local item=F.find(p,id);if item then local container=item:getContainer();container:Remove(item);if isServer()then sendRemoveItemFromContainer(container,item)end end end
 p:getInventory():Remove(bag);if isServer()then sendRemoveItemFromContainer(p:getInventory(),bag);sendClothing(p,bag:canBeEquipped(),nil);sendEquip(p)end
end
function F.prepare(p,case,layout,proof,previous)
 assert(not isClient()and P.atCentered(p,layout.placement),'authority fuel placement differs');if previous then F.dispose(previous)end
 local vehicle=assert(F.vehicle);local part=assert(vehicle:getPartById('GasTank'));assert(part:getInventoryItem()and part:getContainerCapacity()>7,'native fuel tank missing or too small')
 local batch=string.find(case,'-all-',1,true)~=nil
 local siphon=string.find(case,'siphon-',1,true)==1 or batch and string.find(case,'take-',1,true)==1
 local nativeCase=batch and'context-bag'or siphon and string.sub(case,8)or case
 vehicle:shutOff();part:setContainerContentAmount(siphon and 2 or 5);if isServer()then vehicle:transmitPartModData(part)end
 local root=p:getInventory();local bag=assert(root:AddItem('Base.Bag_Military'));bag:getItemContainer():setExplored(true)
 local held=string.find(case,'held',1,true)~=nil;local holdSlot=held and(siphon or nativeCase=='context-held')and'secondary'or held and'primary'or false;local context=string.find(nativeCase,'context-',1,true)==1
 local kind=not batch and nativeCase=='context-bag'and'Base.JerryCan'or'Base.PetrolCan';local can=assert((held and root or bag:getItemContainer()):AddItem(kind))
 local amount=siphon and(batch and 9 or 0)or 2
 local fluid=assert(can:getFluidContainer());fluid:Empty();if amount>0 then fluid:addFluid(Fluid.Petrol,amount)end;assert(fluid:getAmount()==amount,'stock can fuel seed failed')
 local can2=batch and bag:getItemContainer():AddItem('Base.PetrolCan')or nil
 if batch then assert(can2,'second stock can missing');local other=assert(can2:getFluidContainer());other:Empty();if not siphon then other:addFluid(Fluid.Petrol,3)end;assert(other:getAmount()==(siphon and 0 or 3),'second stock can seed failed')end
 local hose=siphon and bag:getItemContainer():AddItem('Base.RubberHose')or nil
 if siphon then assert(hose and hose:hasTag(ItemTag.SIPHON_GAS),'stock siphon hose missing native tag')end
 local primary=assert(root:AddItem('Base.Pen'));local secondary=assert(root:AddItem('Base.Pencil'));local book=assert(root:AddItem('Base.BookMechanic1'))
 book:setAlreadyReadPages(book:getNumberOfPages()-1);p:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
 p:setWornItem(bag:canBeEquipped(),bag);p:setPrimaryHandItem(holdSlot=='primary'and can or primary);p:setSecondaryHandItem(holdSlot=='secondary'and can or secondary)
 local ids={case=case,menu=context and'context'or'radial',siphon=siphon,batch=batch,can2Id=can2 and can2:getID()or false,canIds=can2 and{can:getID(),can2:getID()}or{can:getID()},hoseId=hose and hose:getID()or false,held=held,holdSlot=holdSlot,editor=not string.find(case,'editor-off',1,true),canType=kind,canId=can:getID(),bagId=bag:getID(),oldPrimaryId=primary:getID(),oldSecondaryId=secondary:getID(),bookId=book:getID(),itemIds={can:getID(),primary:getID(),secondary:getID(),book:getID()},vehicleId=vehicle:getId(),script=vehicle:getScriptName(),part=part:getId(),placement=layout.placement,placementProof=proof,inlet=layout.inlet}
 if can2 then ids.itemIds[#ids.itemIds+1]=can2:getID()end
 if hose then ids.itemIds[#ids.itemIds+1]=hose:getID()end
 local state={player=p,ids=ids};ids.baseline=assert(F.snapshot(state))
 if isServer()then sendAddItemToContainer(root,bag);for _,id in ipairs(ids.itemIds)do local item=assert(F.find(p,id));if item:getContainer()==root then sendAddItemToContainer(root,item)end end;sendClothing(p,bag:canBeEquipped(),bag);sendEquip(p)end
 return state
end
function F.resolve(p,ids)local state={player=p,ids=ids};if F.same(F.snapshot(state),ids.baseline)then return state end end
function F.verify(state)
 local result=F.snapshot(state);if not result then return end
 for _,item in ipairs(result.items)do if item.id==state.ids.bookId and item.pages~=item.totalPages then return end end
 state.verified=true;state.final=result;result.authority=not isClient();return result
end
return F
