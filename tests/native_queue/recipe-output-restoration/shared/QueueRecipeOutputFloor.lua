-- Native floor inputs and exact newly created output poses; no runtime hooks.
local Floor={}
function Floor.install(F)
 local old={spec=F.spec,find=F.find,snapshot=F.snapshot,prepare=F.prepare,resolve=F.resolve,dispose=F.dispose,verify=F.verify,recordFailure=F.recordFailure,location=F.location}
 local active={}
 function F.spec(case)
  local value=old.spec(case)
  if case=='floor-open-reachable'or case=='floor-unpack-reachable'or case=='floor-open-lost-reach'then value.floor=true;value.lostReach=case=='floor-open-lost-reach'end
  return value
 end
 local function square(ids)local at=ids.floorSource;return getCell():getGridSquare(at.x,at.y,at.z)end
 function F.floorPose(item)
  local world=item and item:getWorldItem();local sq=world and world:getSquare()
  if not sq or not sq:getWorldObjects():contains(world)then return false end
  assert(world:getItem()==item,'noncanonical recipe floor object')
  return{x=sq:getX(),y=sq:getY(),z=sq:getZ(),offX=world:getOffX(),offY=world:getOffY(),offZ=world:getOffZ(),
   rx=item:getWorldXRotation(),ry=item:getWorldYRotation(),rz=item:getWorldZRotation(),
   extended=world:isExtendedPlacement(),ignoreRemove=world:isIgnoreRemoveSandbox()}
 end
 local function floorFind(ids,id)
  local sq=square(ids);if not sq then return end;local found;local worlds=sq:getWorldObjects()
  for n=0,worlds:size()-1 do local item=worlds:get(n):getItem()
   if item and item:getID()==id then assert(not found,'duplicate exact floor recipe ID');found=item end
  end;return found
 end
 function F.find(player,id)
  local original=old.find(player,id);local ids=active[player];local ground=ids and floorFind(ids,id)
  assert(not(original and ground),'recipe item duplicated between inventory and floor');return original or ground
 end
 function F.location(s,container)
  if s.ids.floor and container and container:getType()=='floor'then return'floor'end
  return old.location(s,container)
 end
 function F.floorState(s)
  local sq=square(s.ids);if not sq then return end
  local here=s.player:getCurrentSquare();local at=s.ids.floorSource
  return{source=at,reachable=here and here:getZ()==at.z and math.max(math.abs(here:getX()-at.x),math.abs(here:getY()-at.y))<=1 and here:canReachTo(sq)or false,
   actor={x=here:getX(),y=here:getY(),z=here:getZ()}}
 end
 function F.snapshot(s)
  local value=old.snapshot(s);if not value or not s.ids.floor then return value end
  for _,row in ipairs(value.items)do local item=assert(F.find(s.player,row.id));row.pose=F.floorPose(item);row.count=item:getCount()end
  local sq=square(s.ids);if not sq then return end;local worlds=sq:getWorldObjects()
  for n=0,worlds:size()-1 do local item=worlds:get(n):getItem()
   if item and(item:getFullType()==s.ids.inputType or item:getFullType()==s.ids.outputType)then
    local row={id=item:getID(),type=item:getFullType(),container='floor',condition=item:getCondition(),favorite=item:isFavorite(),weight=item:getActualWeight(),count=item:getCount(),pose=F.floorPose(item)}
    if instanceof(item,'Food')then row.hunger=item:getHungChange();row.baseHunger=item:getBaseHunger();row.cooked=item:isCooked()end
    value.items[#value.items+1]=row
   end
  end
  table.sort(value.items,function(a,b)return a.id<b.id end);value.floor=F.floorState(s);return value
 end
 function F.dispose(s)
  if not s.ids.floor then return old.dispose(s)end
  assert(s.verified or s.disposable,'unverified floor recipe cleanup')
  local owned={[s.ids.inputIds[1]]=true,[s.ids.floorDecoyId]=true}
  for _,row in ipairs(s.final.outputs)do owned[row.id]=true end
  for id in pairs(owned)do local item=floorFind(s.ids,id)
   if item then local world=item:getWorldItem();local sq=world:getSquare();sq:transmitRemoveItemFromSquare(world)
    if sq:getWorldObjects():contains(world)then sq:removeWorldObject(world)end;item:setWorldItem(nil)
   end
  end
  old.dispose(s);active[s.player]=nil
 end
 function F.prepare(player,case,target,proof,previous)
  local spec=F.spec(case);if not spec.floor then return old.prepare(player,case,target,proof,previous)end
  assert(not isClient()and require('QueueEnergyPlacement').atCentered(player,target),'floor recipe authority placement differs')
  if previous then F.dispose(previous)end
  local root=player:getInventory();local sq=player:getCurrentSquare();local escape
  for _,offset in ipairs({{1,0},{-1,0},{0,1},{0,-1}})do
   local clear,last=true,sq
   for step=1,4 do local nextSquare=getCell():getGridSquare(sq:getX()+offset[1]*step,sq:getY()+offset[2]*step,sq:getZ())
    clear=clear and nextSquare and nextSquare:canStand()and nextSquare:isFree(false)and not last:isBlockedTo(nextSquare);last=nextSquare or last
   end
   if clear then escape={x=last:getX(),y=last:getY(),z=last:getZ()};break end
  end
  assert(escape,'no clear ordinary recipe floor escape')
  local bag=assert(root:AddItem('Base.Bag_Military'));bag:getItemContainer():setExplored(true)
  assert(not player:getWornItem(bag:canBeEquipped()),'floor recipe source slot occupied')
  local input=assert(instanceItem(spec.inputType));input:setFavorite(false);input:setWorldZRotation(37)
  sq:AddWorldInventoryItem(input,.23,.34,0,false)
  input:setWorldXRotation(23);input:setWorldYRotation(17)
  local world=assert(input:getWorldItem());world:setOffX(0);world:setExtendedPlacement(true);world:setIgnoreRemoveSandbox(false)
  local floorDecoy=assert(instanceItem(spec.outputType));floorDecoy:setFavorite(true);floorDecoy:setWorldZRotation(149)
  sq:AddWorldInventoryItem(floorDecoy,.76,.68,0,false)
  local decoyWorld=assert(floorDecoy:getWorldItem());decoyWorld:setExtendedPlacement(false);decoyWorld:setIgnoreRemoveSandbox(false)
  local tool=assert(bag:getItemContainer():AddItem('Base.Screwdriver'));tool:setFavorite(false)
  local decoy=assert(root:AddItem(spec.outputType));decoy:setFavorite(true)
  local unrelated=assert(root:AddItem('Base.Nails'));unrelated:setFavorite(true)
  local book=assert(root:AddItem('Base.BookCarpentry1'));book:setAlreadyReadPages(book:getNumberOfPages()-1);player:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
  player:setWornItem(bag:canBeEquipped(),bag)
  local ids={case=case,recipe=spec.recipe,inputType=spec.inputType,outputType=spec.outputType,outputCount=spec.outputCount,
   option=true,kind='opening',eat=false,jar=false,mixed=false,floor=true,lostReach=spec.lostReach,actorOnlineID=player:getOnlineID(),bagId=bag:getID(),inputIds={input:getID()},toolId=tool:getID(),
   decoyId=decoy:getID(),floorDecoyId=floorDecoy:getID(),unrelatedId=unrelated:getID(),tailId=book:getID(),placement=target,placementProof=proof,
   floorSource={x=sq:getX(),y=sq:getY(),z=sq:getZ()},floorPose=F.floorPose(input)}
  if spec.lostReach then ids.escape=escape end
  local s={player=player,ids=ids,bag=bag,before={}};active[player]=ids
  ids.baseline=assert(F.snapshot(s));for _,row in ipairs(ids.baseline.items)do s.before[row.id]=row end
  if isServer()then
   sendAddItemToContainer(root,bag);for _,item in ipairs({decoy,unrelated,book})do sendAddItemToContainer(root,item)end
   sendClothing(player,bag:canBeEquipped(),bag);world:transmitCompleteItemToClients();decoyWorld:transmitCompleteItemToClients()
  end;return s
 end
 function F.resolve(player,ids)if ids.floor then active[player]=ids end;return old.resolve(player,ids)end
 local function outputPose(ids)
  local pose={};for k,v in pairs(ids.floorPose)do pose[k]=v end
  pose.extended=false;pose.ignoreRemove=true;return pose
 end
 local function result(s,failed)
  local value=F.snapshot(s);if not value or not s.injected or not value.worn then return end
  local ids=s.ids;local found={};for _,row in ipairs(value.items)do if found[row.id]then return end;found[row.id]=row end
  if found[ids.inputIds[1]]then return end
  for _,key in ipairs({'decoyId','floorDecoyId','unrelatedId','toolId'})do if not F.same(found[ids[key]],s.before[ids[key]])then return end end
  if not F.same(found[s.injected.id],s.injected)then return end
  local tail=found[ids.tailId];if not tail or tail.pages~=tail.totalPages or tail.container~='root'then return end
  local outputs={};for _,row in ipairs(value.items)do if not s.before[row.id]and row.id~=s.injected.id then outputs[#outputs+1]=row end end
  if #outputs~=ids.outputCount or not failed and value.floor.reachable==ids.lostReach then return end
  for _,row in ipairs(outputs)do
   if row.type~=ids.outputType or(row.container~='root'and row.container~='floor')then return end
   if not failed and(row.container~=(ids.lostReach and'root'or'floor')or ids.lostReach and row.pose~=false or not ids.lostReach and not F.same(row.pose,outputPose(ids)))then return end
  end
  value.outputs=outputs;value.injected=s.injected;value.authority=not isClient();s.final=value
  if failed then s.disposable=true else s.verified=true end;return value
 end
 function F.verify(s)if s.ids.floor then return result(s,false)end;return old.verify(s)end
 function F.recordFailure(s)if s.ids.floor then return result(s,true)end;return old.recordFailure(s)end
end
return Floor
