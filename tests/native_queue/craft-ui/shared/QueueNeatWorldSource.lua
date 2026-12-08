-- Fixed direct world sources. No movement, lock or capacity intervention.
local F={}
function F.isCase(case)return case=='neat-cancel-all-world-pickup'end
function F.object(spec)
 local square=getCell():getGridSquare(spec.x,spec.y,spec.z)
 if not square then return end
 for i=0,square:getObjects():size()-1 do
  local object=square:getObjects():get(i)
  if object:getObjectIndex()==spec.index and instanceof(object,'IsoThumpable')
   and object:getContainerCount()==1 and object:getContainerByIndex(spec.slot)==object:getContainer()then return object end
 end
end
function F.container(spec)
 local object=F.object(spec)
 return object and object:getContainerByIndex(spec.slot)
end
function F.fixed(spec,player,expected)
 local object=F.object(spec);local source=object and object:getContainerByIndex(spec.slot)
 if not source or expected and source~=expected or source:getType()~='shelf'
  or source:getContainingItem()or not source:isExistYet()or source:getAcceptItemFunction()
  or source:getOnlyAcceptCategory()or source:getVehiclePart()or source:getSourceGrid()~=object:getSquare()
  or object:isDoor()or object:isDoorFrame()or object:isWindowN()or object:isWindowW()or object:isBarricaded()
  or object:isLocked()or object:isLockedByKey()or object:isLockedByPadlock()or object:getLockedByCode()~=0 then return end
 local square,origin=object:getSquare(),player:getCurrentSquare()
 if not origin or square:getZ()~=origin:getZ()or math.abs(square:getX()-origin:getX())>1
  or math.abs(square:getY()-origin:getY())>1 or not origin:canReachTo(square)then return end
 return source
end
function F.prepare(player,kind,index,first)
 local origin=assert(player:getCurrentSquare());local square
 -- Match the stock loot-pane reachability filter instead of exposing a
 -- geometrically adjacent source through a wall. Keep the actor stationary.
 for _,offset in ipairs({{0,-1},{1,0},{0,1},{-1,0}})do
  local candidate=getCell():getGridSquare(origin:getX()+offset[1],origin:getY()+offset[2],origin:getZ())
  if candidate and candidate:getFloor()and candidate:canStand()and candidate:isFree(false)
   and not origin:isBlockedTo(candidate)and origin:canReachTo(candidate)
   and(not first or candidate:getX()~=first.x or candidate:getY()~=first.y)then square=candidate;break end
 end
 if not square and first then
  local candidate=getCell():getGridSquare(first.x,first.y,first.z)
  if candidate and candidate:getFloor()and origin:canReachTo(candidate)then square=candidate end
 end
 assert(square,'world pickup fixture requires a reachable adjacent floor')
 local object=IsoThumpable.new(getCell(),square,'furniture_storage_01_8',false,{})
 object:setCanPassThrough(true);object:setIsContainer(true);object:setName('Craft pickup fixture');square:AddSpecialObject(object)
 local source=assert(object:getContainer());source:setType('shelf');source:setCapacity(100);source:setExplored(true)
 local item=assert(source:AddItem(kind))
 local spec={x=square:getX(),y=square:getY(),z=square:getZ(),index=object:getObjectIndex(),slot=0,kind='shelf',id=item:getID()}
 assert(F.fixed(spec,player,source),'world pickup source is not exact unlocked adjacent storage')
 if isServer()then object:transmitCompleteItemToClients()end
 return item,spec,source
end
function F.verify(state)
 local result={}
 for i,spec in ipairs(state.worldSources)do
  local source=F.fixed(spec,state.player,state.worldContainers[i]);if not source then return nil,'world pickup fixed source changed'end
  local tool=state.root:getItemById(spec.id)or source:getItemById(spec.id);local meta=state.toolMeta[i]
  if not tool or tool:getFullType()~=meta.kind or tool:getCondition()~=meta.condition then return nil,'world pickup tool changed'end
  local sourceCount,rootCount=0,0
  for n=0,source:getItems():size()-1 do
   if source:getItems():get(n):getID()==spec.id then sourceCount=sourceCount+1 end
  end
  if tool:getContainer()==state.root and state.root:getItemById(spec.id)==tool then rootCount=1 end
  if sourceCount~=(i==2 and 1 or 0)or rootCount~=(i==1 and 1 or 0)
   or source:getItems():size()~=sourceCount then return nil,'world pickup exact settled/pending endpoint differs'end
  local value={};for key,item in pairs(spec)do value[key]=item end
  value.sourceCount=sourceCount;value.rootCount=rootCount;value.totalCount=sourceCount+rootCount
  value.direct=true;value.adjacent=true;value.unlocked=true;value.reachable=true;result[i]=value
 end
 return result
end
function F.cleanup(state)
 if not state.worldSources then return end
 assert(state.verified and F.verify(state),'world pickup cleanup requires unchanged verified endpoints')
 for _,spec in ipairs(state.worldSources)do
  local object=assert(F.object(spec));object:getSquare():transmitRemoveItemFromSquare(object)
 end
end
return F
