local F={}
local Common=require 'QueueRestorationInventory'
local Placement=require 'QueueEnergyPlacement'
local Pending=require 'QueuePendingEditFixture'
local pendingDepletion='repair-deplete-pending'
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
local function floorSquare(ids)
 local spec=ids.floor
 return spec and getCell():getGridSquare(spec.x,spec.y,spec.z)
end
local function floorItem(square,id)
 local items=square and square:getWorldObjects()
 if not items then return end
 local found
 for index=0,items:size()-1 do
  local item=items:get(index):getItem()
  if item and item:getID()==id then assert(not found,'duplicate floor item');found=item end
 end
 return found
end
local function floorPose(item,square)
 local world=item:getWorldItem()
 if not world or world:getSquare()~=square then return false end
 return {offX=world:getOffX(),offY=world:getOffY(),offZ=world:getOffZ(),
  rx=item:getWorldXRotation(),ry=item:getWorldYRotation(),rz=item:getWorldZRotation(),
  extended=world:isExtendedPlacement(),persistent=world:isIgnoreRemoveSandbox()}
end
local function removeFloor(item)
 local world=assert(item:getWorldItem())
 local square=world:getSquare()
 square:transmitRemoveItemFromSquare(world)
 if square:getWorldObjects():contains(world)then square:removeWorldObject(world)end
 item:setWorldItem(nil)
end
function F.findTarget(s)
 local root=s.player:getInventory()
 local object=worldStorage(s.ids)
 local held,placed=root:getItemById(s.ids.inputId),floorItem(floorSquare(s.ids),s.ids.inputId)
 assert(not(held and placed),'repair target duplicated on floor and in inventory')
 return held or placed or object and object:getContainer():getItemById(s.ids.inputId)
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
 local spare=ids.spareId and root:getItemById(ids.spareId)
 local decoy=ids.decoyId and root:getItemById(ids.decoyId)
 if ids.decoyId and not decoy then return end
 if not bag or not other or not target or not tail then return end
 local source,destination=bag:getItemContainer(),other:getItemContainer()
 local object=worldStorage(ids)
 local storage=object and object:getContainer()
 local square=floorSquare(ids)
 local pose=square and floorPose(target,square)
 local ballastPresent=true
 if ids.floor then
  for _,id in ipairs(ids.floor.ballast)do if not floorItem(square,id)then ballastPresent=false end end
 end
 return {case=ids.case,worldPresent=object~=nil,target={id=target:getID(),kind=target:getFullType(),condition=target:getCondition(),
  repairs=target:getHaveBeenRepaired(),pose=ids.floor and (pose or false),container=pose and 'floor' or storage and target:getContainer()==storage and 'world' or endpoint(target,root,source,destination)},
  tape=tape and {id=tape:getID(),kind=tape:getFullType(),uses=tape:getCurrentUses(),container=endpoint(tape,root,source,destination)} or false,
  spare=spare and {id=spare:getID(),kind=spare:getFullType(),uses=spare:getCurrentUses(),container=endpoint(spare,root,source,destination)},
  decoy=decoy and {id=decoy:getID(),kind=decoy:getFullType(),condition=decoy:getCondition(),
   repairs=decoy:getHaveBeenRepaired(),container=endpoint(decoy,root,source,destination)},
  floorBallastPresent=ids.floor and ballastPresent,water=tail:getFluidContainer():getAmount(),bagWorn=s.player:getWornItems():contains(bag),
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
 local onFloor=case:match('^repair%-floor%-')~=nil
 local vro=case=='repair-vro-world'
 local ordinary=onFloor or case:match('^repair%-world%-')~=nil
 local input=bag:getItemContainer()
 if vro or case:match('^repair%-world%-')then
  local square=assert(getCell():getGridSquare(target.x+1,target.y,target.z))
  assert(player:getCurrentSquare():canReachTo(square),'repair crate is not reachable')
  object=IsoThumpable.new(getCell(),square,'carpentry_02_68',false,{})
  object:setCanPassThrough(true);object:setIsContainer(true)
  input=assert(object:getContainer());input:setType('crate');input:setCapacity(100);input:setExplored(true)
  square:AddSpecialObject(object)
  world={x=square:getX(),y=square:getY(),z=square:getZ(),index=object:getObjectIndex()}
 end
 local kind=ordinary and 'Base.Shotgun' or 'Base.GloveBox1'
 local damage=onFloor and assert(instanceItem(kind)) or assert(input:AddItem(kind))
 if object then object:getModData().QueueRepairOwner=damage:getID() end
 damage:setCondition(math.floor(damage:getConditionMax()/3));damage:setHaveBeenRepaired(0)
 local floor
 if onFloor then
  local square=player:getCurrentSquare()
  square:AddWorldInventoryItem(damage,.24,.38,.12,false)
  damage:setWorldXRotation(13);damage:setWorldYRotation(19);damage:setWorldZRotation(57)
  local placed=assert(damage:getWorldItem())
  placed:setExtendedPlacement(true);placed:setIgnoreRemoveSandbox(false)
  if isServer()then placed:transmitCompleteItemToClients()end
  floor={x=square:getX(),y=square:getY(),z=square:getZ(),ballast={}}
  if case=='repair-floor-full'then
   while square:getTotalWeightOfItemsOnFloor()-damage:getUnequippedWeight()<50 do
    assert(#floor.ballast<20,'repair floor capacity fixture did not fill')
    local log=assert(square:AddWorldInventoryItem('Base.Log',.65,.7,0))
    floor.ballast[#floor.ballast+1]=log:getID()
   end
  end
 end
 local tape=assert(other:getItemContainer():AddItem(ordinary and 'Base.ShotgunSawnoff' or 'Base.DuctTape'))
 if not ordinary then
  local depletes=case=='repair-deplete' or case==pendingDepletion
  tape:setUsedDelta(depletes and .5 or 1)
  assert(tape:getCurrentUses()==(depletes and 2 or 4),'repair tape dose differs')
 end
 local decoy=vro and assert(root:AddItem(kind))
 if decoy then decoy:setCondition(20);decoy:setHaveBeenRepaired(0)end
 local tail=assert(root:AddItem('Base.WaterBottle'))
 tail:getFluidContainer():Empty();tail:getFluidContainer():addFluid(Fluid.Water,1)
 local ids={case=case,bagId=bag:getID(),otherBagId=other:getID(),inputId=damage:getID(),tapeId=tape:getID(),tailId=tail:getID(),world=world,floor=floor,decoyId=decoy and decoy:getID() or nil}
 if case==pendingDepletion or case=='repair-complete'and require('QueueTestSelection').options.repair_pending_edits==true then
  local spare=assert(other:getItemContainer():AddItem('Base.DuctTape'))
  spare:setUsedDelta(1);ids.spareId=spare:getID()
  ids.readers=Pending.seed(player)
 end
 local perk=ordinary and Perks.Aiming or Perks.Mechanics
 local level=player:getPerkLevel(perk)
 player:setPerkLevelDebug(perk,(ordinary or vro) and 10 or 4)
 if isServer()then
  if object then object:transmitCompleteItemToClients();object:transmitModData()end
  if decoy then sendAddItemToContainer(root,decoy)end
  for _,item in ipairs({bag,other,tail})do sendAddItemToContainer(root,item)end
  for _,item in ipairs({bag,other})do sendClothing(player,item:canBeEquipped(),item)end
 end
 local s={ids=ids,player=player,level=level,perk=perk}
 ids.baseline=assert(F.snapshot(s))
 return s
end
function F.resolve(player,ids)
 local s={player=player,ids=ids}
 if Common.same(F.snapshot(s),ids.baseline)and Pending.resolve(player,ids.readers)then return s end
end
function F.verify(s)
 local value=F.snapshot(s)
 if not value or math.abs(value.water)>.0001
  or s.ids.case=='repair-world-removed' and value.worldPresent then return end
 if s.ids.case==pendingDepletion then
  local base=s.ids.baseline
  if value.target.container~='bag' or value.target.condition<=base.target.condition
   or value.target.repairs~=base.target.repairs+1 or value.tape~=false or not Common.same(value.spare,base.spare) then return end
 end
 s.verified=true
 value.authority=not isClient()
 return value
end
function F.dispose(s)
 assert(s.verified,'unverified repair fixture cleanup')
 local player,ids=s.player,s.ids
 local root=player:getInventory()
 player:setPerkLevelDebug(s.perk,s.level)
 Pending.dispose(player,ids.readers)
 for _,id in ipairs({ids.inputId,ids.tapeId,ids.tailId,ids.bagId,ids.otherBagId,ids.decoyId or ids.spareId})do
  local item=id==ids.inputId and F.findTarget(s) or root:getItemById(id)
  if item then
   if id==ids.bagId or id==ids.otherBagId then
    player:removeWornItem(item,false)
    if isServer()then sendClothing(player,item:canBeEquipped(),nil)end
   end
   if item:getWorldItem() then removeFloor(item)
   else
    local source=item:getContainer()
    source:Remove(item)
    if isServer()then sendRemoveItemFromContainer(source,item)end
   end
  end
 end
 if worldStorage(ids) then F.removeStorage(s) end
 if ids.floor then
  for _,id in ipairs(ids.floor.ballast)do removeFloor(assert(floorItem(floorSquare(ids),id))) end
 end
end
return F
