-- Fixed native world-container extension of the recipe acceptance bank.
local World={}
function World.install(F)
 local old={spec=F.spec,find=F.find,snapshot=F.snapshot,prepare=F.prepare,resolve=F.resolve,dispose=F.dispose,verify=F.verify,recordFailure=F.recordFailure}
 local active={}
 function F.spec(case)
  local value=old.spec(case)
  if case=='world-open-reachable'or case=='world-open-lost-reach'or case=='world-unpack-cancel-one'then value.world=true;value.lostReach=case=='world-open-lost-reach'end
  if case=='world-unpack-cancel-one'then value.cancelOne=true end
  return value
 end
 function F.worldSource(ids)
  local at=ids and ids.worldSource;if not at then return end
  local square=getCell():getGridSquare(at.x,at.y,at.z)
  local objects=square and square:getObjects()
  if not objects or at.objectIndex<0 or at.objectIndex>=objects:size()then return end
  local object=objects:get(at.objectIndex)
  if not object or not instanceof(object,'IsoThumpable')or object:getSquare()~=square
   or object:getSprite():getName()~=at.sprite or object:getModData().RecipeOutputWorldOwner~=at.ownerToken then return end
  local source=object:getContainerByIndex(at.containerIndex)
  if not source or source:getParent()~=object or source:getSourceGrid()~=square or source:getType()~='crate'then return end
  return source,object
 end
 function F.find(player,id)
  local source=active[player]and F.worldSource(active[player])
  return old.find(player,id)or source and source:getItemById(id)
 end
 function F.location(s,container)
  if container==s.player:getInventory()then return'root'end
  if container==s.bag:getItemContainer()then return'bag'end
  if s.ids.world and container==F.worldSource(s.ids)then return'world'end
  return'other'
 end
 function F.worldAccess(s)
  local source,object=F.worldSource(s.ids);if not source then return end
  return{canAccess=s.player:canAccessContainer(source)==true,
   safeHouseAllowed=not isClient()or SafeHouse.isSafehouseAllowLoot(object:getSquare(),s.player)==true}
 end
 function F.worldState(s)
  local source,object=F.worldSource(s.ids);if not source then return end
  local here=s.player:getCurrentSquare();local at=s.ids.worldSource
  local reachable=here and here:getZ()==at.z and math.abs(here:getX()-at.x)<=1 and math.abs(here:getY()-at.y)<=1
   and here:canReachTo(object:getSquare())or false
  return{source=s.ids.worldSource,live=true,reachable=reachable,actor={x=here:getX(),y=here:getY(),z=here:getZ()},count=source:getItems():size()}
 end
 function F.snapshot(s)
  local value=old.snapshot(s);if not value or not s.ids.world then return value end
  local source=F.worldSource(s.ids);if not source then return end
  for n=0,source:getItems():size()-1 do
   local item=source:getItems():get(n)
   local row={id=item:getID(),type=item:getFullType(),container='world',condition=item:getCondition(),favorite=item:isFavorite(),weight=item:getActualWeight()}
   if instanceof(item,'Food')then row.hunger=item:getHungChange();row.baseHunger=item:getBaseHunger();row.cooked=item:isCooked()end
   value.items[#value.items+1]=row
  end
  table.sort(value.items,function(a,b)return a.id<b.id end);value.world=F.worldState(s)
  return value
 end
 function F.dispose(s)
  if not s.ids.world then return old.dispose(s)end
  local source,object=F.worldSource(s.ids);assert(source,'owned fixed recipe source missing before cleanup')
  old.dispose(s)
  assert(source:getItems():isEmpty(),'fixed recipe source has unowned contents')
  object:getSquare():transmitRemoveItemFromSquare(object);active[s.player]=nil
 end
 function F.prepare(player,case,target,proof,previous)
  local spec=F.spec(case)
  if not spec.world then return old.prepare(player,case,target,proof,previous)end
  assert(not isClient()and require('QueueEnergyPlacement').atCentered(player,target),'world recipe authority placement differs')
  if previous then F.dispose(previous)end
  local root=player:getInventory();local bag=assert(root:AddItem('Base.Bag_Military'));bag:getItemContainer():setExplored(true)
  assert(not player:getWornItem(bag:canBeEquipped()),'world recipe source slot occupied')
  local origin=player:getCurrentSquare();local square,escape
  for _,offset in ipairs({{1,0},{-1,0},{0,1},{0,-1}})do
   local candidate=getCell():getGridSquare(origin:getX()+offset[1],origin:getY()+offset[2],origin:getZ())
   local clear=candidate and candidate:canStand()and candidate:isFree(false)and not origin:isBlockedTo(candidate)
   local last=origin
   for step=1,3 do
    local nextSquare=getCell():getGridSquare(origin:getX()-offset[1]*step,origin:getY()-offset[2]*step,origin:getZ())
    clear=clear and nextSquare and nextSquare:canStand()and nextSquare:isFree(false)and not last:isBlockedTo(nextSquare)
    last=nextSquare or last
   end
   if clear then square=candidate;escape={x=last:getX(),y=last:getY(),z=last:getZ()};break end
  end
  assert(square,'no fixed recipe source with ordinary clear escape path')
  local object=IsoThumpable.new(getCell(),square,'carpentry_01_16',false,{})
  object:setBlockAllTheSquare(true);object:setIsContainer(true)
  local source=assert(object:getContainer());source:setType('crate');source:setCapacity(20);source:setExplored(true)
  square:AddSpecialObject(object)
  local input=assert(source:AddItem(spec.inputType));input:setFavorite(false)
  local tool=assert(bag:getItemContainer():AddItem('Base.Screwdriver'));tool:setFavorite(false)
  local decoy=assert(root:AddItem(spec.outputType));decoy:setFavorite(true)
  local unrelated=assert(root:AddItem('Base.Nails'));unrelated:setFavorite(true)
  local book=assert(root:AddItem('Base.BookCarpentry1'));book:setAlreadyReadPages(book:getNumberOfPages()-1)
  player:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
  player:setWornItem(bag:canBeEquipped(),bag)
  local ids={case=case,recipe=spec.recipe,inputType=spec.inputType,outputType=spec.outputType,outputCount=spec.outputCount,
   option=true,kind='opening',eat=false,jar=false,mixed=false,bagId=bag:getID(),inputIds={input:getID()},toolId=tool:getID(),
   decoyId=decoy:getID(),unrelatedId=unrelated:getID(),tailId=book:getID(),placement=target,placementProof=proof}
  local s={player=player,ids=ids,bag=bag,before={}}
  local token=case..':'..tostring(input:getID());object:getModData().RecipeOutputWorldOwner=token
  s.ids.world=true;s.ids.lostReach=spec.lostReach
  if spec.cancelOne then s.ids.cancelOne=true end
  s.ids.worldSource={x=square:getX(),y=square:getY(),z=square:getZ(),objectIndex=object:getObjectIndex(),
   containerIndex=object:getContainerIndex(source),sprite='carpentry_01_16',containerType='crate',ownerToken=token}
  if spec.lostReach then s.ids.escape=escape end
  active[player]=s.ids
  s.ids.baseline=assert(F.snapshot(s));s.before={};for _,row in ipairs(s.ids.baseline.items)do s.before[row.id]=row end
  if isServer()then
   sendAddItemToContainer(root,bag);for _,item in ipairs({decoy,unrelated,book})do sendAddItemToContainer(root,item)end
   sendClothing(player,bag:canBeEquipped(),bag);object:transmitCompleteItemToClients();object:transmitModData()
  end
  return s
 end
 function F.resolve(player,ids)
  if ids.world then active[player]=ids;if not F.worldSource(ids)then return end end
  return old.resolve(player,ids)
 end
 local function result(s,failed)
  local value=F.snapshot(s);if not value or not s.injected or not value.worn then return end
  local ids=s.ids;local found={};for _,row in ipairs(value.items)do if found[row.id]then return end;found[row.id]=row end
  if found[ids.inputIds[1]]then return end
  for _,key in ipairs({'decoyId','unrelatedId','toolId'})do if not F.same(found[ids[key]],s.before[ids[key]])then return end end
  if not F.same(found[s.injected.id],s.injected)then return end
  local tail=found[ids.tailId];if not tail or tail.pages~=tail.totalPages or tail.container~='root'then return end
  local outputs={};for _,row in ipairs(value.items)do if not s.before[row.id]and row.id~=s.injected.id then outputs[#outputs+1]=row end end
  if #outputs~=ids.outputCount or ids.cancelOne and not s.cancelledId then return end
  if not failed and value.world.reachable==ids.lostReach then return end
  local cancelled=false
  for _,row in ipairs(outputs)do
   if row.type~=ids.outputType or(row.container~='root'and row.container~='world')then return end
   local isCancelled=ids.cancelOne and row.id==s.cancelledId
   local destination=(ids.lostReach or isCancelled)and'root'or'world'
   if not failed and row.container~=destination then return end
   cancelled=cancelled or isCancelled
  end
  if ids.cancelOne and not cancelled then return end
  value.outputs=outputs;value.injected=s.injected;value.authority=not isClient()
  if ids.cancelOne then value.cancelledId=s.cancelledId end
  s.final=value;if failed then s.disposable=true else s.verified=true end;return value
 end
 function F.verify(s)if s.ids.world then return result(s,false)end;return old.verify(s)end
 function F.recordFailure(s)if s.ids.world then return result(s,true)end;return old.recordFailure(s)end
end
return World
