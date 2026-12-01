local F={}
local Station=require 'QueueVehicleFuelStation'
local P=require 'QueueEnergyPlacement'
function F.same(a,b)
 if type(a)~=type(b)then return false end;if type(a)~='table'then return a==b end
 for k,v in pairs(a)do if not F.same(v,b[k])then return false end end
 for k in pairs(b)do if a[k]==nil then return false end end;return true
end
function F.find(p,id)return p:getInventory():getItemById(id)end
function F.vehicleFor(ids)return(not isClient()and F.vehicle)or getVehicleById(ids.vehicleId)end
local Layout=require 'QueueVehicleServiceLayout'
function F.layout(p,case)
 local layout=Layout.forPart(F,p,case,'GasTank')
 if layout and Station.isCase(case)then Station.layout(F.vehicle,layout)end;return layout
end
function F.snapshot(state)
 local p,ids=state.player,state.ids;local root=p:getInventory();local bag=F.find(p,ids.bagId);local vehicle=F.vehicleFor(ids)
 if not bag or not vehicle then return end;local part=vehicle:getPartById(ids.part);if not part then return end
 local pump=ids.station and Station.snapshot(ids)or nil;if ids.station and not pump then return end
 local rows={};for _,id in ipairs(ids.itemIds)do local item=F.find(p,id);if not item then return end
  local fluid=(id==ids.canId or id==ids.can2Id)and item:getFluidContainer()or nil
  rows[#rows+1]={id=id,type=item:getFullType(),condition=item:getCondition(),container=item:getContainer()==root and'root'or item:getContainer()==bag:getItemContainer()and'bag'or'other',amount=fluid and fluid:getAmount()or false,capacity=fluid and fluid:getCapacity()or false,petrol=fluid and fluid:contains(Fluid.Petrol)or false,pages=id==ids.bookId and item:getAlreadyReadPages()or false,totalPages=id==ids.bookId and item:getNumberOfPages()or false}
 end
 return{pump=pump,case=ids.case,vehicleId=vehicle:getId(),script=vehicle:getScriptName(),part=part:getId(),tank=part:getContainerContentAmount(),tankCapacity=part:getContainerCapacity(),partCondition=part:getCondition(),engine=vehicle:isEngineStarted(),items=rows,bagWorn=p:getWornItems():contains(bag),primary=p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()or false,secondary=p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false}
end
function F.dispose(state)
 assert(state.verified,'unverified fuel fixture cleanup');if state.ids.station then Station.dispose(state)end;local p,ids=state.player,state.ids;p:setPrimaryHandItem(nil);p:setSecondaryHandItem(nil)
 local bag=assert(F.find(p,ids.bagId));p:removeWornItem(bag,false)
 for _,id in ipairs(ids.itemIds)do local item=F.find(p,id);if item then local container=item:getContainer();container:Remove(item);if isServer()then sendRemoveItemFromContainer(container,item)end end end
 p:getInventory():Remove(bag);if isServer()then sendRemoveItemFromContainer(p:getInventory(),bag);sendClothing(p,bag:canBeEquipped(),nil);sendEquip(p)end
end
function F.prepare(p,case,layout,proof,previous)
 assert(not isClient()and P.atCentered(p,layout.placement),'authority fuel placement differs');if previous then F.dispose(previous)end
 local vehicle=assert(F.vehicle);local part=assert(vehicle:getPartById('GasTank'));assert(part:getInventoryItem()and part:getContainerCapacity()>7,'native fuel tank missing or too small')
 local station=Station.isCase(case)
 local batch=string.find(case,'-all-',1,true)~=nil
 local siphon=string.find(case,'siphon-',1,true)==1 or batch and string.find(case,'take-',1,true)==1
 local nativeCase=batch and'context-bag'or siphon and string.sub(case,8)or case
 vehicle:shutOff();part:setContainerContentAmount(station and part:getContainerCapacity()-2 or siphon and 2 or 5);if isServer()then vehicle:transmitPartModData(part)end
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
 local ids={case=case,station=station or nil,menu=station and'station'or context and'context'or'radial',siphon=siphon,batch=batch,can2Id=can2 and can2:getID()or false,canIds=can2 and{can:getID(),can2:getID()}or{can:getID()},hoseId=hose and hose:getID()or false,held=held,holdSlot=holdSlot,editor=not string.find(case,'editor-off',1,true),canType=kind,canId=can:getID(),bagId=bag:getID(),oldPrimaryId=primary:getID(),oldSecondaryId=secondary:getID(),bookId=book:getID(),itemIds={can:getID(),primary:getID(),secondary:getID(),book:getID()},vehicleId=vehicle:getId(),script=vehicle:getScriptName(),part=part:getId(),placement=layout.placement,placementProof=proof,inlet=layout.inlet}
 if can2 then ids.itemIds[#ids.itemIds+1]=can2:getID()end
 if hose then ids.itemIds[#ids.itemIds+1]=hose:getID()end
 local state={player=p,ids=ids};if station then Station.prepare(state,layout)end;ids.baseline=assert(F.snapshot(state))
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
