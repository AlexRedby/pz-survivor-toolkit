local F={}
local P=require 'QueueEnergyPlacement'
function F.same(a,b)
 if type(a)~=type(b)then return false end;if type(a)~='table'then return a==b end
 for k,v in pairs(a)do if not F.same(v,b[k])then return false end end
 for k in pairs(b)do if a[k]==nil then return false end end;return true
end
function F.find(p,id)return p:getInventory():getItemById(id)end
function F.square(target)return assert(getCell():getGridSquare(target.x,target.y,target.z))end
function F.object(target)
 local square=F.square(target)
 for n=0,square:getObjects():size()-1 do local object=square:getObjects():get(n)
  if object:getModData().BushRestorationOwner==target.owner then return object end
 end
end
function F.snapshot(state)
 local p,ids=state.player,state.ids;local root=p:getInventory();local bag=F.find(p,ids.bagId);if not bag then return end
 local rows={};for _,id in ipairs(ids.itemIds)do local item=F.find(p,id);if not item then return end
  rows[#rows+1]={id=id,type=item:getFullType(),condition=item:getCondition(),conditionMax=item:getConditionMax(),container=item:getContainer()==root and'root'or item:getContainer()==bag:getItemContainer()and'bag'or'other',pages=id==ids.bookId and item:getAlreadyReadPages()or false,totalPages=id==ids.bookId and item:getNumberOfPages()or false}
 end
 local targets={};for _,target in ipairs(ids.targets)do local square=F.square(target);local object=F.object(target);local drops={};local count=0
  for n=0,square:getObjects():size()-1 do local obj=square:getObjects():get(n);if obj:getProperties():has(IsoFlagType.canBeCut)then count=count+1 end end
  for n=0,square:getWorldObjects():size()-1 do local item=square:getWorldObjects():get(n):getItem();drops[#drops+1]={id=item:getID(),type=item:getFullType(),x=target.x,y=target.y,z=target.z}end
  table.sort(drops,function(a,b)return a.id<b.id end)
  targets[#targets+1]={present=object~=nil,sprite=object and object:getSprite():getName()or false,index=object and object:getObjectIndex()or false,cuttableCount=count,drops=drops}
 end
 return{case=ids.case,items=rows,targets=targets,bagWorn=p:getWornItems():contains(bag),primary=p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()or false,secondary=p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false}
end
function F.dispose(state)
 assert(state.verified,'unverified bush fixture cleanup');local p,ids=state.player,state.ids
 for _,target in ipairs(ids.targets)do local square=F.square(target);local object=F.object(target);if object then square:transmitRemoveItemFromSquare(object)end
  for n=square:getWorldObjects():size()-1,0,-1 do local object=square:getWorldObjects():get(n);square:transmitRemoveItemFromSquare(object)end
 end
 p:setPrimaryHandItem(nil);p:setSecondaryHandItem(nil);local bag=assert(F.find(p,ids.bagId));p:removeWornItem(bag,false)
 for _,id in ipairs(ids.itemIds)do local item=F.find(p,id);if item then local container=item:getContainer();container:Remove(item);if isServer()then sendRemoveItemFromContainer(container,item)end end end
 p:getInventory():Remove(bag);if isServer()then sendRemoveItemFromContainer(p:getInventory(),bag);sendClothing(p,bag:canBeEquipped(),nil);sendEquip(p)end
end
function F.prepare(p,case,placement,proof,previous)
 assert(not isClient()and P.atCentered(p,placement),'authority placement differs');if previous then F.dispose(previous)end
 local sprite=assert(getSprite('f_bushes_1_0'));assert(sprite:getProperties():has(IsoFlagType.canBeCut),'stock bush flag missing')
 local root=p:getInventory();local bag=assert(root:AddItem('Base.Bag_Military'));bag:getItemContainer():setExplored(true)
 local held=case=='held';local series=case=='series'or case=='series-editor-off'
 local tool=assert((held and root or bag:getItemContainer()):AddItem('Base.HandAxe'));assert(tool:hasTag(ItemTag.CUT_PLANT)and not tool:isTwoHandWeapon(),'native one-hand cutting tool differs')
 local primary=assert(root:AddItem('Base.Pen'));local secondary=assert(root:AddItem('Base.Pencil'));local book=assert(root:AddItem('Base.BookMechanic1'))
 book:setAlreadyReadPages(book:getNumberOfPages()-1);p:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
 p:setWornItem(bag:canBeEquipped(),bag);p:setPrimaryHandItem(held and tool or primary);p:setSecondaryHandItem(secondary)
 local ids={case=case,held=held,series=series,editor=case~='series-editor-off',bagId=bag:getID(),toolId=tool:getID(),oldPrimaryId=primary:getID(),oldSecondaryId=secondary:getID(),bookId=book:getID(),itemIds={tool:getID(),primary:getID(),secondary:getID(),book:getID()},placement=placement,placementProof=proof,targets={}}
 for n=1,series and 2 or 1 do local square=assert(getCell():getGridSquare(placement.x+(n==1 and 1 or 0),placement.y+(n==2 and 1 or 0),placement.z));assert(square:isFree(false)and square:getObjects():size()<=1 and square:getWorldObjects():isEmpty(),'bush target square occupied')
  local target={x=square:getX(),y=square:getY(),z=square:getZ(),owner=case..':'..tostring(book:getID())..':'..tostring(n),sprite=sprite:getName()}
  local object=IsoObject.new(getCell(),square,sprite:getName());object:getModData().BushRestorationOwner=target.owner;square:AddTileObject(object);square:RecalcAllWithNeighbours(true);ids.targets[#ids.targets+1]=target
  if isServer()then object:transmitCompleteItemToClients();object:transmitModData()end
 end
 local state={player=p,ids=ids};ids.baseline=assert(F.snapshot(state))
 if isServer()then sendAddItemToContainer(root,bag);for _,id in ipairs(ids.itemIds)do local item=assert(F.find(p,id));if item:getContainer()==root then sendAddItemToContainer(root,item)end end;sendClothing(p,bag:canBeEquipped(),bag);sendEquip(p)end
 return state
end
function F.resolve(p,ids)local state={player=p,ids=ids};if F.same(F.snapshot(state),ids.baseline)then return state end end
function F.verify(state)
 local result=F.snapshot(state);if not result then return end
 for _,target in ipairs(result.targets)do if target.present or target.cuttableCount~=0 then return end end
 for _,item in ipairs(result.items)do if item.id==state.ids.bookId and item.pages~=item.totalPages then return end end
 state.verified=true;result.authority=not isClient();state.final=result;return result
end
return F
