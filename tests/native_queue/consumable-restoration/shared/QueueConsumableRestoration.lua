-- Authority seeds and exact physical receipts; every gameplay effect stays native.
local F={}
local P=require 'QueueEnergyPlacement'
function F.rowCancel(case)return case=='food-row-cancel'or case=='fluid-empty-row-cancel'end
function F.stopCase(case)return case=='food-stop'or case=='fluid-empty-stop'or F.rowCancel(case)end
function F.fluidCase(case)return case=='fluid-empty'or case=='fluid-empty-stop'or case=='fluid-empty-row-cancel'end
function F.find(player,id)return player:getInventory():getItemById(id)end
function F.same(a,b)
 if type(a)~=type(b)then return false end
 if type(a)~='table'then return a==b end
 for k,v in pairs(a)do if not F.same(v,b[k])then return false end end
 for k in pairs(b)do if a[k]==nil then return false end end;return true
end
local function all(container,result)
 local list=container:getItems()
 for i=0,list:size()-1 do local item=list:get(i);result[#result+1]=item
  if instanceof(item,'InventoryContainer')then all(item:getItemContainer(),result)end
 end
end
local function row(item,bag)
 local value={id=item:getID(),type=item:getFullType(),container=item:getContainer()==bag:getItemContainer()and'bag'or'root',favorite=item:isFavorite(),weight=item:getActualWeight()}
 if instanceof(item,'Food')then value.hunger=item:getHungChange();value.baseHunger=item:getBaseHunger()end
 local fluid=item:getFluidContainer();if fluid then value.amount=fluid:getAmount();value.capacity=fluid:getCapacity();value.water=fluid:isEmpty()or fluid:isPureFluid(Fluid.Water)end
 if instanceof(item,'DrainableComboItem')then value.uses=item:getCurrentUses();value.delta=item:getCurrentUsesFloat()end
 return value
end
function F.compost(ids)
 if ids.case~='compost'then return end
 local at=ids.composter;local square=getCell():getGridSquare(at.x,at.y,at.z);if not square then return end
 local objects=square:getObjects();local object=objects:get(at.index)
 if object and instanceof(object,'IsoCompost')then return object end
end
function F.snapshot(s)
 local player,ids=s.player,s.ids;local bag=F.find(player,ids.bagId);if not bag then return end
 local list,rows={},{};all(player:getInventory(),list)
 local types={['Base.CompostBag']=true,[ids.inputType]=true,['Base.WaterBottle']=true,['Base.EmptySandbag']=true}
 for _,item in ipairs(list)do if types[item:getFullType()]then rows[#rows+1]=row(item,bag)end end
 table.sort(rows,function(a,b)return a.id<b.id end)
 local compost=F.compost(ids)
 return{case=ids.case,bagId=bag:getID(),worn=player:getWornItems():contains(bag),items=rows,
  primary=player:getPrimaryHandItem()and player:getPrimaryHandItem():getID()or false,
  secondary=player:getSecondaryHandItem()and player:getSecondaryHandItem():getID()or false,
  compost=compost and compost:getCompost()or false}
end
function F.dispose(s)
 assert(s.verified or s.cleanupSafe,'unverified consumable fixture cleanup')
 local player=s.player;local bag=assert(F.find(player,s.ids.bagId));local root=player:getInventory()
 assert(not player:getPrimaryHandItem()and not player:getSecondaryHandItem(),'consumable fixture hands did not restore')
 local removing={bag};local owned={[s.ids.inputId]=true,[s.ids.decoyId]=true,[s.ids.neighborId]=true,[s.ids.tailId]=true};local baseline={}
 for _,spec in ipairs(s.ids.baseline.items)do baseline[spec.id]=true end
 for _,spec in ipairs(s.final.items)do local item=F.find(player,spec.id)
  if item and item:getContainer()==root and(owned[spec.id]or not baseline[spec.id])then removing[#removing+1]=item end
 end
 player:removeWornItem(bag,false);if isServer()then sendClothing(player,bag:canBeEquipped(),nil)end
 for _,item in ipairs(removing)do root:Remove(item);if isServer()then sendRemoveItemFromContainer(root,item)end end
 local compost=F.compost(s.ids);if compost then compost:getSquare():transmitRemoveItemFromSquare(compost)end
end
function F.prepare(player,case,target,proof,previous)
 assert(not isClient()and P.atCentered(player,target),'consumable authority placement differs')
 if previous then F.dispose(previous)end
 assert(not player:getPrimaryHandItem()and not player:getSecondaryHandItem(),'consumable fixture requires empty initial hands')
 player:setAutoDrink(false);getCore():setOptionAutoDrink(false)
 local root=player:getInventory();local bag=assert(root:AddItem('Base.Bag_Military'));local source=bag:getItemContainer();source:setExplored(true)
 assert(not player:getWornItem(bag:canBeEquipped()),'consumable fixture bag slot occupied')
 local kind=case=='compost'and'Base.EmptySandbag'or F.fluidCase(case)and'Base.WaterBottle'or'Base.Cereal'
 local input=assert(source:AddItem(kind));local decoy=assert(root:AddItem(case=='compost'and'Base.CompostBag'or kind));local neighbor=assert(source:AddItem(kind))
 local tail=assert(root:AddItem('Base.WaterBottle'))
 for _,item in ipairs({input,decoy,neighbor,tail})do
  item:setFavorite(true)
  local fluid=item:getFluidContainer();if fluid then fluid:Empty();fluid:addFluid(Fluid.Water,1)end
 end
 if case=='compost'then decoy:setUsedDelta(decoy:getUseDelta()*2)end
 player:setWornItem(bag:canBeEquipped(),bag)
 local ids={case=case,placement=P.target(target),placementProof=proof,bagId=bag:getID(),inputId=input:getID(),inputType=kind,decoyId=decoy:getID(),neighborId=neighbor:getID(),tailId=tail:getID()}
 if case=='compost'then ids.compostUses=math.floor(1/decoy:getUseDelta()+.001)end
 local s={player=player,ids=ids,bag=bag}
 if case=='compost'then
  local square=assert(getCell():getGridSquare(target.x+1,target.y,target.z));local object=IsoCompost.new(getCell(),square,'carpentry_02_124')
  square:AddSpecialObject(object);object:setCompost(35);object:updateSprite()
  if isServer()then object:transmitCompleteItemToClients();object:syncCompost()end
  ids.composter={x=square:getX(),y=square:getY(),z=square:getZ(),index=object:getObjectIndex()}
 end
 player:getStats():set(CharacterStat.HUNGER,.5);player:getStats():set(CharacterStat.THIRST,.8);player:getBodyDamage():setHealthFromFoodTimer(0);player:getMoodles():Update()
 if isServer()then sendAddItemToContainer(root,bag);sendAddItemToContainer(root,decoy);sendAddItemToContainer(root,tail);sendClothing(player,bag:canBeEquipped(),bag)end
 ids.baseline=assert(F.snapshot(s));return s
end
function F.resolve(player,ids)
 local bag=F.find(player,ids.bagId);if not bag then return end
 local s={player=player,bag=bag,ids=ids}
 if F.same(F.snapshot(s),ids.baseline)then return s end
end
-- A failed functional stop case may publish actual endpoints and continue only
-- when every remaining item is still an owned seed, the hands are empty and the
-- caller has proved native/Lua idle. This does not mark its behavior verified.
function F.observeStopped(s)
 local value=F.snapshot(s);if not value then return end
 local ids=s.ids;assert(F.stopCase(ids.case),'endpoint-only observation requires stop case')
 local before={};for _,item in ipairs(ids.baseline.items)do before[item.id]=item end
 local found={}
 for _,item in ipairs(value.items)do
  assert(before[item.id]and not found[item.id],'unsafe stopped consumable item identity')
  found[item.id]=item
 end
 assert(value.worn and value.primary==false and value.secondary==false,'unsafe stopped consumable bag or hand ownership')
 assert(F.same(found[ids.decoyId],before[ids.decoyId])and F.same(found[ids.neighborId],before[ids.neighborId]),'unsafe stopped consumable neighbors')
 local tail=found[ids.tailId];local seed=before[ids.tailId]
 assert(tail and tail.type==seed.type and tail.container=='root'and tail.favorite==seed.favorite
  and tail.capacity==seed.capacity and tail.weight==seed.weight and tail.water and tail.amount>=0 and tail.amount<=seed.amount,
  'unsafe stopped consumable tail ownership')
 local contents=assert(F.find(s.player,ids.bagId)):getItemContainer():getItems()
 for i=0,contents:size()-1 do
  local id=contents:get(i):getID();assert(id==ids.inputId or id==ids.neighborId,'unsafe foreign item in stopped consumable bag')
 end
 local input=found[ids.inputId]
 assert(not input and not F.fluidCase(ids.case)or input and input.type==ids.inputType
  and(input.container=='root'or input.container=='bag')and input.favorite==before[ids.inputId].favorite,
  'unsafe stopped consumable input ownership')
 value.authority=not isClient();s.cleanupSafe=true;s.final=value;return value
end
function F.verify(s)
 local value=F.snapshot(s);if not value then return end
 local ids=s.ids;local before={};for _,item in ipairs(ids.baseline.items)do before[item.id]=item end
 local found={};for _,item in ipairs(value.items)do if found[item.id]then return end;found[item.id]=item end
 if not value.worn or value.primary~=false or value.secondary~=false then return end
 if not F.same(found[ids.decoyId],before[ids.decoyId])or not F.same(found[ids.neighborId],before[ids.neighborId])then return end
 local tail=found[ids.tailId];if not tail or tail.container~='root'or tail.amount~=0 then return end
 local input=found[ids.inputId]
 if F.stopCase(ids.case)then
  if not input or input.container~='root'then return end
  local seed=before[ids.inputId]
  if not F.fluidCase(ids.case)then
   local fraction=input.hunger/seed.hunger
   if fraction<=0 or fraction>1 or math.abs(input.weight-seed.weight*fraction)>.0001 then return end
  elseif input.amount<0 or input.amount>seed.amount or not input.water then return end
 elseif ids.case=='food-partial'then
  if not input or input.container~='bag'or math.abs(input.hunger-before[ids.inputId].hunger*.5)>.00001 then return end
 elseif ids.case=='food-consumed'then if input then return end
 elseif ids.case=='fluid-empty'then if not input or input.container~='bag'or input.amount~=0 or not input.water then return end
 else
  if input or math.abs(value.compost-25)>.0001 then return end
  local output
  for _,item in ipairs(value.items)do if not before[item.id]then if output then return end;output=item end end
  if not output or output.type~='Base.CompostBag'or output.container~='bag'or output.uses~=ids.compostUses or math.abs(output.delta-1)>.00001 then return end
 end
 local expected=#ids.baseline.items+(ids.case=='food-consumed'and-1 or 0)
 if #value.items~=expected then return end
 value.authority=not isClient();s.verified=true;s.final=value;return value
end
return F
