-- Disposable live animals only. Never create AnimalItem: its constructor may
-- initialise another live animal. Killing and corpse construction remain native.
require 'Definitions/animal/AnimalPartsDefinitions'
require 'Definitions/animal/ButcheringUtil'
local Loadout=require 'QueueRestorationLoadout'
local Inventory=require 'QueueMedicalMusicRestoration'
local F={}
local J=require 'QueueHealthEvents'
local resolveAttempt
local function id(item)return item and item:getID()or false end
function F.unarmed(case)return case=='animal-slaughter-unarmed'end
function F.stop(case)return case=='animal-slaughter-stop'end
local function visit(ids,callback)
 local at=ids.placement
 for dx=-4,4 do for dy=-4,4 do
  local sq=getSquare(at.x+dx,at.y+dy,at.z)
  if sq then callback(sq)end
 end end
end
function F.target(ids)
 local animal=isClient()and ids.online>=0 and getAnimal(ids.online)or nil
 if animal and animal:getAnimalID()==ids.targetId and not animal:isDead()then return animal end
 visit(ids,function(sq)
  local animals=sq:getAnimals()
  for i=0,animals:size()-1 do local a=animals:get(i)
   if a:getAnimalID()==ids.targetId and not a:isDead()then animal=a end
  end
 end)
 if animal and animal:getAnimalID()==ids.targetId and not animal:isDead()then return animal end
end
local function allCorpses(ids)
 local result={}
 visit(ids,function(sq)
  local bodies=sq:getStaticMovingObjects()
  for i=0,bodies:size()-1 do local body=bodies:get(i)
   if instanceof(body,'IsoDeadBody')then result[#result+1]=body end
  end
 end)
 return result
end
local function newCorpses(ids)
 local result={}
 for _,body in ipairs(allCorpses(ids))do
  local old=false
  for _,known in ipairs(ids.originalCorpses or{})do if body:getObjectIDAsLong()==known then old=true end end
  if not old then result[#result+1]=body end
 end
 return result
end
local function inventoryItems(container,ids)
 local rows={};local items=container:getItems()
 for i=0,items:size()-1 do local item=items:get(i)
  local key=item:getID()
  if not ids or key==ids.bagId or key==ids.primaryId or key==ids.secondaryId or key==ids.tailId or key==ids.toolId then
   rows[#rows+1]={id=key,type=item:getFullType(),condition=item:getCondition(),broken=item:isBroken()}
  end
 end
 table.sort(rows,function(a,b)return a.id<b.id end);return rows
end
function F.snapshot(state)
 local p,ids=state.player,state.ids;local root=p:getInventory()
 local bag,tail=root:getItemById(ids.bagId),root:getItemById(ids.tailId)
 if not bag or not tail or not state.animal then return end
 local tool=ids.toolId and root:getItemById(ids.toolId)
 local a=state.animal;local animalSquare=a:getSquare();local corpses={}
 for _,body in ipairs(newCorpses(ids))do
  local sq=assert(body:getSquare())
  corpses[#corpses+1]={id=body:getObjectIDAsLong(),online=body:getCharacterOnlineID(),
   animal=body:isAnimal(),kind=body:getAnimalType(),breed=body:getBreed(),parts=body:hasAnimalParts(),
   x=sq:getX(),y=sq:getY(),z=sq:getZ()}
 end
 table.sort(corpses,function(left,right)return left.id<right.id end)
 return {case=ids.case,primary=id(p:getPrimaryHandItem()),secondary=id(p:getSecondaryHandItem()),
  worn=p:getWornItems():contains(bag),tool=id(tool),type=tool and tool:getFullType()or false,
  condition=tool and tool:getCondition()or false,broken=tool and tool:isBroken()or false,
  killTag=tool and tool:hasTag(ItemTag.KILL_ANIMAL)or false,twoHands=tool and tool:isTwoHandWeapon()or false,
  source=tool and(tool:getContainer()==root and'root'or'other')or false,
  rootItems=inventoryItems(root,ids),bagItems=inventoryItems(bag:getItemContainer()),
  tailAmount=tail:getFluidContainer():getAmount(),livePresent=F.target(ids)~=nil,corpses=corpses,
  animal={id=a:getAnimalID(),online=a:getOnlineID(),kind=a:getAnimalType(),breed=a:getBreed():getName(),
   health=a:getHealth(),dead=a:isDead(),world=a:isExistInTheWorld(),unarmed=a:canBeKilledWithoutWeapon(),
   registered=animalSquare~=nil and animalSquare:getAnimals():contains(a),
   square=animalSquare and{x=animalSquare:getX(),y=animalSquare:getY(),z=animalSquare:getZ()}or false}}
end
function F.prepare(p,case,at,proof)
 assert(case=='animal-slaughter'or F.stop(case)or F.unarmed(case),'unknown slaughter fixture')
 local sq=assert(getSquare(at.x+1,at.y,at.z))
 assert(sq:isFree(false)and p:getSquare():canReachTo(sq),'slaughter animal square unavailable')
 local ids=Loadout.prepare(p,case,at,proof,nil,'Base.Screwdriver');ids.actor=p:getOnlineID()
 ids.originalCorpses={}
 for _,body in ipairs(allCorpses(ids))do ids.originalCorpses[#ids.originalCorpses+1]=body:getObjectIDAsLong()end
 ids.kind=F.unarmed(case)and'hen'or'cow';ids.breed=F.unarmed(case)and'rhodeisland'or'holstein'
 ids.animalSquare={x=sq:getX(),y=sq:getY(),z=sq:getZ()}
 if not F.unarmed(case)then
  -- The stock world menu uses getAllTagEval, which only searches pockets.
  local tool=assert(p:getInventory():AddItem(F.stop(case)and'Base.Crowbar'or'Base.HuntingKnife'))
  assert(tool:hasTag(ItemTag.KILL_ANIMAL)and not tool:isBroken()and tool:isTwoHandWeapon()==F.stop(case),
   'native slaughter menu has no usable pocket tool with the required grip')
  ids.toolId=tool:getID()
  if isServer()then sendAddItemToContainer(p:getInventory(),tool)end
 end
 local breed=assert(AnimalDefinitions.getDef(ids.kind):getBreedByName(ids.breed))
 local a=assert(addAnimal(getCell(),sq:getX()+.5,sq:getY()+.5,sq:getZ(),ids.kind,breed))
 a:setWild(false);a:addToWorld();a:stopAllMovementNow();a:getBehavior():setBlockMovement(true)
 a:setDebugAcceptance(p,90);a:changeStress(-100)
 ids.targetId=a:getAnimalID();ids.online=a:getOnlineID()
 local state={player=p,ids=ids,animal=a};ids.baseline=assert(F.snapshot(state))
 assert(a:canBeKilledWithoutWeapon()==F.unarmed(case)and a:getHealth()>0 and not a:isDead(),
  'native slaughter target capability or living state differs')
 return state
end
local function seedComparable(row)
 if not row then return false end
 local result={}
 for key,value in pairs(row)do
  if key=='animal'then
   local animal={};for name,field in pairs(value)do if name~='world'then animal[name]=field end end
   result.animal=animal
  else result[key]=value end
 end
 return result
end
local function unresolved(wait,ids,actual,reason,now)
 -- Bound diagnostics per case: immediate, after replication has had time to
 -- arrive, and once more well before the harness's overall phase deadline.
 local thresholds={0,3000,15000}
 if wait.logged<#thresholds and now-wait.started>=thresholds[wait.logged+1]then
  wait.logged=wait.logged+1
  print('[MOD_TOOL_RESTORATION] RESOLVE_WAIT '..J.encode({case=ids.case,reason=reason,
   elapsedMs=now-wait.started,baseline=ids.baseline,actual=actual or false}))
 end
end
function F.resolve(p,ids)
 local now=getTimestampMs()
 if not resolveAttempt or resolveAttempt.ids~=ids then resolveAttempt={ids=ids,started=now,logged=0}end
 local wait=resolveAttempt;local a=F.target(ids)
 local state=a and{player=p,ids=ids,animal=a}or nil
 local row=state and F.snapshot(state)or nil;local reason
 if not a then reason='exact-animal-missing'
 elseif not row then reason='owned-loadout-missing'
 elseif not Inventory.same(seedComparable(row),seedComparable(ids.baseline))then reason='seed-state-differs'
 elseif not row.animal.registered or not Inventory.same(row.animal.square,ids.animalSquare)then reason='exact-square-registration-missing'
 else
  -- Exact native square:getAnimals() membership authenticates the live world
  -- target. Moving-object membership may still be false after addAnimal;
  -- keep both actual world values in seed and pre-action snapshots.
  resolveAttempt=nil;return state
 end
 unresolved(wait,ids,row,reason,now)
end
function F.verify(state)
 local row=F.snapshot(state);if not row then return end
 -- Preserve both actual observations even if a detached client reference
 -- stays stale. The verifier rejects unpaid death; polling must not erase the
 -- failure diagnostics or prevent the next independent case from running.
 row.authority=not isClient();state.final=row;return row
end
function F.dispose(state)
 assert(state.final,'unverified slaughter cleanup')
 local ids=state.ids
 for _,body in ipairs(newCorpses(ids))do
  -- Cleanup only the unique, verified carcass from this disposable scenario.
  assert(not F.stop(ids.case)and #state.final.corpses==1
   and body:getObjectIDAsLong()==state.final.corpses[1].id,'unowned slaughter corpse cleanup')
  body:getSquare():removeCorpse(body,false)
 end
 local a=state.animal
 local sq=a and a:getSquare()
 if a and(a:isExistInTheWorld()or sq and sq:getAnimals():contains(a))then
  a:getBehavior():setBlockMovement(false);a:remove()
 end
 Loadout.dispose(state.player,ids)
end
return F
