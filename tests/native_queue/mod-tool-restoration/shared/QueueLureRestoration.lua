-- A real, freely moving cow; all approach and food payment remain native.
local Loadout=require 'QueueRestorationLoadout'
local Inventory=require 'QueueMedicalMusicRestoration'
local F={};local seeded={}
local function id(item)return item and item:getID()or false end
function F.target(ids)
 local a=seeded[ids.targetId]
 if a and a:getSquare()and not a:isDead()and a:getAnimalID()==ids.targetId then return a end
 a=isClient()and ids.online>=0 and getAnimal(ids.online)or nil
 if a and a:getAnimalID()==ids.targetId then return a end
 local at=ids.placement
 for dx=-12,12 do for dy=-12,12 do
  local sq=getSquare(at.x+dx,at.y+dy,at.z);local list=sq and sq:getAnimals()
  if list then for i=0,list:size()-1 do a=list:get(i);if a:getAnimalID()==ids.targetId then return a end end end
 end end
end
function F.snapshot(state)
 local p,ids=state.player,state.ids;local root=p:getInventory()
 local bag,tail=root:getItemById(ids.bagId),root:getItemById(ids.tailId)
 if not bag or not tail then return end
 local item=root:getItemById(ids.toolId);local a=F.target(ids);if not a then return end
 local lured=p:getLuredAnimals();local owns=false
 for i=0,lured:size()-1 do if lured:get(i)==a then owns=true end end
 return{case=ids.case,primary=id(p:getPrimaryHandItem()),secondary=id(p:getSecondaryHandItem()),worn=p:getWornItems():contains(bag),
  tool=id(item),type=item and item:getFullType()or false,condition=item and item:getCondition()or false,
  food=item and item:getHungerChange()or false,
  source=item and(item:getContainer()==root and'root'or item:getContainer()==bag:getItemContainer()and'bag'or'other')or false,
  owner=item and item:getContainer():getParent()==p or false,tailAmount=tail:getFluidContainer():getAmount(),
  animal={id=a:getAnimalID(),kind=a:getAnimalType(),hunger=a:getStats():get(CharacterStat.HUNGER),
   acceptance=a:getAcceptanceLevel(p),distance=a:DistTo(p),lured=owns,luredCount=lured:size()}}
end
local function clearLane(at)
 -- Cow-sized clear straight corridor, including unobstructed adjacent edges.
 -- Select before spawning; a failed layout must never create a stranded cow.
 for _,direction in ipairs({{1,0},{-1,0},{0,1},{0,-1}})do
  local dx,dy=direction[1],direction[2];local clear=true;local previous={}
  for step=0,6 do
   for side=-1,1 do
    local sq=getSquare(at.x+dx*step-dy*side,at.y+dy*step+dx*side,at.z)
    if not sq or not sq:getFloor()or not sq:TreatAsSolidFloor()or not sq:canStand()
     or not sq:isFree(false)or sq:getRoom()or sq:isVehicleIntersecting()then clear=false
    elseif previous[side]and(sq:isBlockedTo(previous[side])or not sq:canReachTo(previous[side]))then clear=false end
    previous[side]=sq
   end
   if previous[-1]and previous[0]and previous[1]then
    if previous[-1]:isBlockedTo(previous[0])or previous[1]:isBlockedTo(previous[0])then clear=false end
   end
  end
  if clear then return assert(getSquare(at.x+dx*6,at.y+dy*6,at.z)),{dx=dx,dy=dy,length=6,halfWidth=1,open=true}end
 end
end
function F.hasLane(at)return clearLane(at)~=nil end
function F.prepare(p,case,at,proof)
 assert(case=='animal-lure'or case=='animal-lure-stop','unknown lure fixture')
 local sq,lane=clearLane(at)
 assert(sq and lane,'Authority found no open straight cow approach corridor at selected placement')
 local ids=Loadout.prepare(p,case,at,proof,nil,'Base.Screwdriver');ids.actor=p:getOnlineID();ids.lane=lane
 -- Stock getAllFoodsForAnimals examines only the root inventory. Seed the
 -- carrot there directly, with no transfer hidden in fixture preparation.
 local item=assert(p:getInventory():AddItem('Base.Carrots'));ids.toolId=item:getID()
 if isServer()then sendAddItemToContainer(p:getInventory(),item)end
 local def=assert(AnimalDefinitions.getDef('cow'):getBreedByName('holstein'))
 local a=assert(addAnimal(getCell(),sq:getX()+.5,sq:getY()+.5,sq:getZ(),'cow',def))
 a:setWild(false);a:addToWorld();a:stopAllMovementNow();a:setDebugAcceptance(p,90);a:changeStress(-100)
 a:getStats():set(CharacterStat.HUNGER,1);a:getStats():set(CharacterStat.THIRST,1)
 -- No blocked movement, tether, teleport or AI shortcut during the scenario.
 ids.targetId=a:getAnimalID();ids.online=a:getOnlineID();seeded[ids.targetId]=a
 local state={player=p,ids=ids};ids.baseline=assert(F.snapshot(state))
 assert(item:getContainer()==p:getInventory()and a:getPossibleLuringItems(p):contains(item)
  and ids.baseline.animal.distance>4 and ids.baseline.food<0,
  'native cow menu cannot select the exact carrot seeded in player pockets')
 return state
end
function F.resolve(p,ids)
 local state={player=p,ids=ids};local row=F.snapshot(state);if not row then return end
 -- Animal AI and stats run while Host replication arrives; compare the exact
 -- inventory seed without requiring a moving animal to freeze for a receipt.
 local actual,expected={},{}
 for key,value in pairs(row)do if key~='animal'then actual[key]=value end end
 for key,value in pairs(ids.baseline)do if key~='animal'then expected[key]=value end end
 if row.animal.distance>4 and Inventory.same(actual,expected)then return state end
end
function F.verify(state)local row=F.snapshot(state);if not row then return end;row.authority=not isClient();state.final=row;return row end
function F.dispose(state)
 assert(state.final,'unverified lure cleanup')
 local a=F.target(state.ids);seeded[state.ids.targetId]=nil
 if a then a:remove()end
 Loadout.dispose(state.player,state.ids)
end
return F
