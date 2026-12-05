local F={}
local Common=require 'QueueMedicalMusicRestoration'
local Placement=require 'QueueEnergyPlacement'
local function endpoint(item,root,bag,other)
 if not item then return false end
 local source=item:getContainer()
 if source==root then return 'root' elseif source==bag then return 'bag' elseif source==other then return 'other' end
 return 'foreign'
end
local function hand(item)return item and item:getID() or false end
local function worldStorage(ids)
 local spec=ids.world
 if not spec then return end
 local square=getCell():getGridSquare(spec.x,spec.y,spec.z)
 local objects=square and square:getObjects()
 local object=objects and spec.index<objects:size() and objects:get(spec.index)
 if object and object:getModData().QueueRepairOwner==ids.inputId then return object end
end
function F.findTarget(s)
 local root=s.player:getInventory()
 local object=worldStorage(s.ids)
 return root:getItemById(s.ids.inputId) or object and object:getContainer():getItemById(s.ids.inputId)
end
function F.removeStorage(s)
 local object=assert(worldStorage(s.ids),'owned repair crate missing')
 assert(object:getContainer():getItems():isEmpty(),'repair crate contains items')
 object:getSquare():transmitRemoveItemFromSquare(object)
 return not worldStorage(s.ids)
end
function F.snapshot(s)
 local root=s.player:getInventory()
 local ids=s.ids
 local bag,other=root:getItemById(ids.bagId),root:getItemById(ids.otherBagId)
 local target,tape,tail=F.findTarget(s),root:getItemById(ids.tapeId),root:getItemById(ids.tailId)
 if not bag or not other or not target or not tail then return end
 local source,destination=bag:getItemContainer(),other:getItemContainer()
 local object=worldStorage(ids)
 local storage=object and object:getContainer()
 return {case=ids.case,worldPresent=object~=nil,target={id=target:getID(),kind=target:getFullType(),condition=target:getCondition(),
  repairs=target:getHaveBeenRepaired(),container=storage and target:getContainer()==storage and 'world' or endpoint(target,root,source,destination)},
  tape=tape and {id=tape:getID(),kind=tape:getFullType(),uses=tape:getCurrentUses(),container=endpoint(tape,root,source,destination)} or false,
  water=tail:getFluidContainer():getAmount(),bagWorn=s.player:getWornItems():contains(bag),
  otherWorn=s.player:getWornItems():contains(other),primary=hand(s.player:getPrimaryHandItem()),secondary=hand(s.player:getSecondaryHandItem())}
end
function F.prepare(player,case,target,proof)
 assert(not isClient() and Placement.atCentered(player,target),'repair placement differs')
 local root=player:getInventory()
 assert(not player:getPrimaryHandItem() and not player:getSecondaryHandItem(),'repair fixture needs empty hands')
 local bag=assert(root:AddItem('Base.Bag_Military'))
 local other=assert(root:AddItem('Base.Bag_Satchel'))
 for _,container in ipairs({bag,other})do
  assert(not player:getWornItem(container:canBeEquipped()),'repair source slot occupied')
  container:getItemContainer():setExplored(true)
  player:setWornItem(container:canBeEquipped(),container)
 end
 local object,world
 local input=bag:getItemContainer()
 if case:match('^repair%-world%-')then
  local square=assert(getCell():getGridSquare(target.x+1,target.y,target.z))
  assert(player:getCurrentSquare():canReachTo(square),'repair crate is not reachable')
  object=IsoThumpable.new(getCell(),square,'carpentry_02_68',false,{})
  object:setCanPassThrough(true);object:setIsContainer(true)
  input=assert(object:getContainer());input:setType('crate');input:setCapacity(100);input:setExplored(true)
  square:AddSpecialObject(object)
  world={x=square:getX(),y=square:getY(),z=square:getZ(),index=object:getObjectIndex()}
 end
 local damage=assert(input:AddItem(object and 'Base.Shotgun' or 'Base.GloveBox1'))
 if object then object:getModData().QueueRepairOwner=damage:getID() end
 damage:setCondition(math.floor(damage:getConditionMax()/3));damage:setHaveBeenRepaired(0)
 local tape=assert(other:getItemContainer():AddItem(object and 'Base.ShotgunSawnoff' or 'Base.DuctTape'))
 if not object then
  tape:setUsedDelta(case=='repair-deplete' and .5 or 1)
  assert(tape:getCurrentUses()==(case=='repair-deplete'and 2 or 4),'repair tape dose differs')
 end
 local tail=assert(root:AddItem('Base.WaterBottle'))
 tail:getFluidContainer():Empty();tail:getFluidContainer():addFluid(Fluid.Water,1)
 local ids={case=case,bagId=bag:getID(),otherBagId=other:getID(),inputId=damage:getID(),tapeId=tape:getID(),tailId=tail:getID(),world=world}
 local perk=object and Perks.Aiming or Perks.Mechanics
 local level=player:getPerkLevel(perk)
 player:setPerkLevelDebug(perk,object and 10 or 4)
 if isServer()then
  if object then object:transmitCompleteItemToClients();object:transmitModData()end
  for _,item in ipairs({bag,other,tail})do sendAddItemToContainer(root,item)end
  for _,item in ipairs({bag,other})do sendClothing(player,item:canBeEquipped(),item)end
 end
 local s={ids=ids,player=player,level=level,perk=perk}
 ids.baseline=assert(F.snapshot(s))
 return s
end
function F.resolve(player,ids)
 local s={player=player,ids=ids}
 if Common.same(F.snapshot(s),ids.baseline)then return s end
end
function F.verify(s)
 local value=F.snapshot(s)
 if not value or math.abs(value.water)>.0001
  or s.ids.case=='repair-world-removed' and value.worldPresent then return end
 s.verified=true
 value.authority=not isClient()
 return value
end
function F.dispose(s)
 assert(s.verified,'unverified repair fixture cleanup')
 local player,ids=s.player,s.ids
 local root=player:getInventory()
 player:setPerkLevelDebug(s.perk,s.level)
 for _,id in ipairs({ids.inputId,ids.tapeId,ids.tailId,ids.bagId,ids.otherBagId})do
  local item=id==ids.inputId and F.findTarget(s) or root:getItemById(id)
  if item then
   if id==ids.bagId or id==ids.otherBagId then
    player:removeWornItem(item,false)
    if isServer()then sendClothing(player,item:canBeEquipped(),nil)end
   end
   local source=item:getContainer()
   source:Remove(item)
   if isServer()then sendRemoveItemFromContainer(source,item)end
  end
 end
 if worldStorage(ids) then F.removeStorage(s) end
end
return F
