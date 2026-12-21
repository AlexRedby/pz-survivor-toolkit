-- Ordinary exact-ID food portions. Native Eat uses original base hunger, not remaining fractions.
local Full
local function isFull(case)return type(case)=='string'and (case:find('food-full-replacement-',1,true)==1 or case:find('food-full-fluid-replacement-',1,true)==1)end
local function full()Full=Full or require 'QueueFoodFull';return Full end
local Fixture={bagType='Base.Bag_ALICEpack_Army',foodType='Base.Cereal',anchorType='Base.WaterBottle'}
local function finite(value)return type(value)=='number'and value==value and value~=math.huge and value~=-math.huge end
function Fixture.scenario(case)
 local worldCooked=case=='food-world-cooked-edit-pickup-return'or case=='food-world-bag-cooked-edit-pickup-return'
 local worldRaw=case=='food-world-raw-cookable-tight-capacity'
 local replacement=case=='food-cooking-replacement-move-portions'or case=='food-cooking-replacement-cancel-first-portion'
  or case=='food-world-cooking-replacement-edit-pickup-return'
 local customWeight=case=='food-custom-weight-move-portions'or case=='food-custom-weight-cancel-first-portion'
 local extraBag=case=='food-extra-weight-bag-edit-pickup-return'or case=='food-extra-weight-bag-capacity'
 local extraWeight=extraBag or case=='food-extra-weight-move-portions'or case=='food-extra-weight-cancel-first-portion'
 local worldBag=case=='food-world-bag-edit-pickup-return'or case=='food-world-bag-tight-capacity'
  or case=='food-world-bag-cooked-edit-pickup-return'
 local world=worldBag or worldCooked or worldRaw or case=='food-world-cooking-replacement-edit-pickup-return'
  or case=='food-world-edit-pickup-return'or case=='food-world-tight-capacity'
 local consumption=extraWeight or customWeight or case=='food-consumption-replacement-move-portions'or case=='food-consumption-replacement-cancel-first-portion'
 return {full=isFull(case),selected=case=='food-selected-half',bag=extraBag or case=='food-bag-edit-pickup-return',world=world,worldBag=worldBag,worldCapacity=worldRaw or case=='food-world-tight-capacity'or case=='food-world-bag-tight-capacity',capacity=case=='food-extra-weight-bag-capacity',
  cancel=case=='food-root-cancel-first-portion'or case=='food-smart-cancel-first-portion'or case=='food-utensil-cancel-first-portion'
   or case=='food-cooked-cancel-first-portion'or case=='food-raw-cookable-cancel-first-portion'
   or case=='food-cooking-replacement-cancel-first-portion'or case=='food-consumption-replacement-cancel-first-portion'
   or case=='food-custom-weight-cancel-first-portion'or case=='food-extra-weight-cancel-first-portion',
  smart=case=='food-smart-move-portions'or case=='food-smart-cancel-first-portion',
  utensil=case=='food-utensil-move-portions'or case=='food-utensil-cancel-first-portion',
  cooked=worldCooked or case=='food-cooked-move-portions'or case=='food-cooked-cancel-first-portion',
  replacement=replacement,consumption=consumption,customWeight=customWeight,extraWeight=extraWeight,
  cookable=worldCooked or worldRaw or replacement or case=='food-cooked-move-portions'or case=='food-cooked-cancel-first-portion'
   or case=='food-raw-cookable-move-portions'or case=='food-raw-cookable-cancel-first-portion',
  depletion=case=='food-root-depletion'}
end
local function foodType(case)
 local spec=Fixture.scenario(case)
 return spec.full and full().spec(case).foodType or spec.extraWeight and 'Base.Salad'or spec.consumption and 'Base.CannedPeachesOpen'or spec.replacement and 'Base.BreadSlices'
  or spec.cookable and (spec.cooked and 'Base.ChickenFillet'or 'Base.Cabbage')
  or spec.utensil and 'Base.OatsRaw'or Fixture.foodType
end
local function count(container,id,fullType)
 local n=0;local items=container:getItems()
 for i=0,items:size()-1 do local item=items:get(i)
  if fullType and item:getFullType()==fullType or not fullType and item:getID()==id then n=n+1 end
  if instanceof(item,'InventoryContainer')then n=n+count(item:getItemContainer(),id,fullType)end
 end
 return n
end
function Fixture.items(player,ids,allowDeleted)
 local root=player:getInventory();local bag=root:getItemById(ids.bagId)
 local storage,object
 if Fixture.scenario(ids.case).world then
  local square=getCell():getGridSquare(ids.storageX,ids.storageY,ids.storageZ)
  object=square and square:getObjects():get(ids.storageObjectIndex)
  if not object or object:getModData().QueueFoodWorld~=ids.foodId or object:getSquare()~=square then return end
  storage=object:getContainerByIndex(ids.storageContainerIndex)
  if not storage or storage:getParent()~=object or storage:getSourceGrid()~=square or storage:getType()~='crate'then return end
 end
 local food=root:getItemById(ids.foodId)or storage and storage:getItemById(ids.foodId);local anchor=root:getItemById(ids.anchorId)
 if not bag or bag:getFullType()~=Fixture.bagType or bag:getContainer()~=root
  or not food and not(allowDeleted and (Fixture.scenario(ids.case).depletion or Fixture.scenario(ids.case).full))
  or food and food:getFullType()~=foodType(ids.case) or not anchor or anchor:getFullType()~=Fixture.anchorType then return end
 local result={bag=bag,food=food,anchor=anchor,storage=storage,object=object}
 if ids.case=='food-selected-half'then
  local second=root:getItemById(ids.secondId)
  if not second or second==food or second:getContainer()~=root or second:getFullType()~=Fixture.foodType then return end
  result.second=second
 end
 if Fixture.scenario(ids.case).worldBag then
  local nested=storage:getItemById(ids.worldBagId)
  if not instanceof(nested,'InventoryContainer')or nested:getFullType()~='Base.Bag_Schoolbag'
   or nested:getContainer()~=storage or nested:getItemContainer():getContainingItem()~=nested
   or object:getContainerIndex(nested:getItemContainer())~=-1 then return end
  result.worldBag=nested;result.foodStorage=nested:getItemContainer()
 else result.foodStorage=storage end
 if storage then
  local filler=storage:getItemById(ids.storageFillerId)
  if not filler or filler:getFullType()~='Base.Nails'or filler:getContainer()~=storage then return end
  result.worldFiller=filler
 end
 if Fixture.scenario(ids.case).capacity then
  local filler=root:getItemById(ids.capacityFillerId)
  if not filler or filler:getFullType()~='Base.Nails'or filler:getContainer()~=bag:getItemContainer()then return end
  result.filler=filler
 end
 if Fixture.scenario(ids.case).utensil then
  for _,kind in ipairs({'fork','spoon'})do
   local item=root:getItemById(ids[kind..'Id'])
   if not instanceof(item,'HandWeapon')or item:getFullType()~=(kind=='fork'and 'Base.Fork'or 'Base.Spoon')then return end
   result[kind]=item
  end
 end
 return result
end
local function thermalEndpoint(result,container)
 local temperature,custom=container:getTemperature(),container:getCustomTemperature()
 if not finite(temperature)or not finite(custom)then return false end
 result.storageTemperature,result.storageCustomTemperature=temperature,custom
 result.storageFridge,result.storageFreezer=container:isFridge(),container:isFreezer()
 result.storageMicrowave,result.storageStove=container:isMicrowave(),container:isStove()
 result.storageTemperatureChanging=container:isTemperatureChanging()
 return true
end
function Fixture.snapshot(player,ids)
 local state=Fixture.items(player,ids,true);if not state then return end
 local root=player:getInventory();local food,anchor=state.food,state.anchor
 -- Non-finite values are never accepted for a present food instance.
 if food and(not finite(food:getBaseHunger())or not finite(food:getHungChange()))then return end
 local source=not food and 'deleted'or food:getContainer()==root and 'root'or food:getContainer()==state.bag:getItemContainer()and 'bag'
  or state.worldBag and food:getContainer()==state.foodStorage and 'world-bag'
  or state.storage and food:getContainer()==state.storage and 'world'
 if not source or anchor:getContainer()~=root then return end
 local result={case=ids.case,bagId=ids.bagId,bagType=state.bag:getFullType(),foodId=ids.foodId,foodType=food and food:getFullType()or ids.foodType,
  baseHunger=food and food:getBaseHunger()or ids.baseHunger,remaining=food and food:getHungChange()or 0,source=source,
  foodCount=count(root,ids.foodId),foodTypeCount=count(root,nil,foodType(ids.case)),deleted=not food,
  anchorId=ids.anchorId,anchorType=anchor:getFullType(),anchorAmount=anchor:getFluidContainer():getAmount(),anchorCount=count(root,ids.anchorId),anchorThirstChange=anchor:getFluidContainer():getProperties():getThirstChange(),
  hunger=player:getStats():get(CharacterStat.HUNGER),thirst=player:getStats():get(CharacterStat.THIRST),bagCount=count(root,ids.bagId)}
 if state.second then
  local second=state.second
  if not finite(second:getBaseHunger())or not finite(second:getHungChange())then return end
  result.secondId,result.secondType,result.secondSource=second:getID(),second:getFullType(),'root'
  result.secondCount=count(root,second:getID())
  result.secondBaseHunger,result.secondRemaining=second:getBaseHunger(),second:getHungChange()
 end
 if state.storage then
  local storage,object=state.storage,state.object;local square=object:getSquare()
  result.foodCount=result.foodCount+count(storage,ids.foodId);result.foodTypeCount=result.foodTypeCount+count(storage,nil,foodType(ids.case))
  result.storageX,result.storageY,result.storageZ=square:getX(),square:getY(),square:getZ()
  result.storageObjectIndex,result.storageContainerIndex=object:getObjectIndex(),0
  result.storageType,result.storageCapacity=storage:getType(),storage:getEffectiveCapacity(player)
  result.storageLoad,result.storageItemCount=storage:getCapacityWeight(),storage:getItems():size()
  result.storageFoodCount,result.storageFoodWeight=count(storage,ids.foodId),food:getUnequippedWeight()
  result.storageFillerId,result.storageFillerType=state.worldFiller:getID(),state.worldFiller:getFullType()
  result.storageFillerCount=count(root,state.worldFiller:getID())+count(storage,state.worldFiller:getID())
  result.storageFillerWeight=state.worldFiller:getActualWeight()
  if state.worldBag then
   local nested=state.worldBag;local inventory=state.foodStorage
   result.worldBagId,result.worldBagType=nested:getID(),nested:getFullType()
   result.worldBagCount=count(root,nested:getID())+count(storage,nested:getID())
   result.worldBagInStorage=nested:getContainer()==storage
   result.worldBagContainerIndex=object:getContainerIndex(inventory)
   result.worldBagCapacity,result.worldBagLoad=inventory:getEffectiveCapacity(player),inventory:getCapacityWeight()
   result.worldBagWeight=nested:getUnequippedWeight()
  end
 end
 if Fixture.scenario(ids.case).cookable then
  if not food or not finite(food:getHeat())or not finite(root:getTemperature())then return end
  result.cookable,result.cooked=food:isCookable(),food:isCooked()
  result.burnt,result.rotten,result.fertilized=food:isBurnt(),food:isRotten(),food:isFertilized()
  result.heat,result.inventoryTemperature=food:getHeat(),root:getTemperature()
  if state.storage then
   if not thermalEndpoint(result,state.storage)then return end
   if not finite(food:getCookingTime())then return end
   result.cookingTime=food:getCookingTime()
  end
 end
 if Fixture.scenario(ids.case).replacement then
  local outputs=food:getReplaceOnCooked()
  if not outputs or outputs:size()~=1 or not finite(food:getCookingTime())then return end
  result.replacementType=outputs:get(0)
  result.replacementCount=count(root,nil,result.replacementType)+(state.storage and count(state.storage,nil,result.replacementType)or 0)
  result.cookingTime=food:getCookingTime()
 end
 if Fixture.scenario(ids.case).consumption then
  if not food or not finite(food:getActualWeight())or not food:getReplaceOnUseFullType()then return end
  result.consumptionReplacementType=food:getReplaceOnUseFullType()
  result.consumptionReplacementCount=count(root,nil,result.consumptionReplacementType)
  result.foodWeight=food:getActualWeight()
  result.customWeight,result.extraItems=food:isCustomWeight(),food:haveExtraItems()
 end
 if Fixture.scenario(ids.case).extraWeight then
  local extras=food:getExtraItems();result.extraTypes={}
  for i=0,extras:size()-1 do result.extraTypes[#result.extraTypes+1]=extras:get(i)end
  result.baseFoodWeight=food:getActualWeightUnmodded()
  result.extraScriptWeight=ScriptManager.instance:getItem('Base.Tomato'):getActualWeight()
  result.emptyWeight=ScriptManager.instance:getItem('Base.Bowl'):getActualWeight()
  result.foodThirstChange=food:getThirstChange()
  result.extraIngredientCount=count(root,nil,'Base.Tomato')
 end
 if Fixture.scenario(ids.case).capacity then
  result.capacityFillerId,result.capacityFillerType=state.filler:getID(),state.filler:getFullType()
  result.capacityFillerWeight,result.capacityFillerCount=state.filler:getActualWeight(),count(root,ids.capacityFillerId)
  result.bagCapacity=state.bag:getItemContainer():getEffectiveCapacity(player)
  result.bagLoad=state.bag:getItemContainer():getCapacityWeight()
 end
 for _,kind in ipairs({'fork','spoon'})do
  local item=state[kind]
  if item then
   local source=item:getContainer()==root and 'root'or item:getContainer()==state.bag:getItemContainer()and 'bag'
   if not source then return end
   result[kind..'Id'],result[kind..'Type']=item:getID(),item:getFullType()
   result[kind..'Source'],result[kind..'Condition'],result[kind..'Count']=source,item:getCondition(),count(root,item:getID())
  end
 end
 if Fixture.scenario(ids.case).full then full().snapshot(player,ids,result,food)end
 return result
end
function Fixture.prepare(player,case,previous)
 -- Host player-state packets can overwrite setAutoDrink after preparation.
 -- Disable the isolated process option too, before publishing thirsty actors' water.
 getCore():setOptionAutoDrink(false);player:setAutoDrink(false)
 local root=player:getInventory()
 if previous and isFull(previous.case)then full().cleanup(previous)end
 if previous then
  assert(previous.player==player and previous.verified,'unverified previous food fixture')
  local old=assert(Fixture.items(player,previous.ids,true),'previous fixture identities missing')
  assert(not player:isEquipped(old.bag)and count(root,old.bag:getID())==1,'previous bag equipped/duplicated')
  local cleanup={old.anchor}
  if old.second then cleanup[#cleanup+1]=old.second end
  if old.worldFiller then cleanup[#cleanup+1]=old.worldFiller end
  if old.filler then cleanup[#cleanup+1]=old.filler end
  if old.fork then cleanup[#cleanup+1]=old.fork;cleanup[#cleanup+1]=old.spoon end
  if old.food then cleanup[#cleanup+1]=old.food else
   assert(previous.receipt and previous.receipt.deleted and previous.receipt.foodCount==0
    and count(root,previous.ids.foodId)==0,'previous missing food was not verified deleted')
  end
  for _,item in ipairs(cleanup)do
   assert(not player:isEquipped(item)and count(root,item:getID())+(old.storage and count(old.storage,item:getID())or 0)==1,'previous food fixture changed')
   local source=item:getContainer();source:Remove(item);if isServer()then sendRemoveItemFromContainer(source,item)end
  end
  if old.worldBag then
   assert(old.foodStorage:getItems():isEmpty(),'previous world bag has foreign contents')
   old.storage:Remove(old.worldBag)
  end
  assert(old.bag:getItemContainer():getItems():isEmpty(),'previous bag has foreign contents')
  root:Remove(old.bag);if isServer()then sendRemoveItemFromContainer(root,old.bag)end
  if old.object then
   assert(old.storage:getItems():isEmpty(),'previous world storage has foreign contents')
   old.object:getSquare():transmitRemoveItemFromSquare(old.object)
  end
 end
 local spec=Fixture.scenario(case)
 assert(not spec.worldBag or not isServer()and not isClient(),'nested world food fixtures require SP: native MP ContainerID cannot address this inventory')
 local bag=assert(root:AddItem(Fixture.bagType))
 local object,storage
 if spec.world then
  local origin=player:getCurrentSquare();local square
  for _,offset in ipairs({{1,0},{-1,0},{0,1},{0,-1}})do
   local candidate=getCell():getGridSquare(origin:getX()+offset[1],origin:getY()+offset[2],origin:getZ())
   if not square and candidate and candidate:canStand()and candidate:isFree(false)and not origin:isBlockedTo(candidate)then square=candidate end
  end
  assert(square,'no adjacent clear world-food storage tile')
  object=IsoThumpable.new(getCell(),square,'carpentry_01_16',false,{})
  object:setBlockAllTheSquare(true);object:setIsContainer(true)
  storage=assert(object:getContainer());storage:setType('crate');storage:setCapacity(5);storage:setExplored(true)
  square:AddSpecialObject(object)
 end
 local worldBag=spec.worldBag and assert(storage:AddItem('Base.Bag_Schoolbag'))or nil
 local foodStorage=worldBag and worldBag:getItemContainer()or storage
 local food=assert((foodStorage or spec.bag and bag:getItemContainer()or root):AddItem(foodType(case)))
 assert(instanceof(food,'Food')and food:getBaseHunger()<-.04 and food:getHungChange()==food:getBaseHunger()
  and not food:getOnEat()and (spec.full or spec.consumption or not food:getReplaceOnUse())
  and (not food:getRequireInHandOrInventory()or food:getRequireInHandOrInventory():isEmpty())
  and not food:hasTag(ItemTag.SMOKABLE),'fixture must be ordinary unreplaced food')
 if spec.cookable then
  -- No cooking callback or special cooked mutation runs during preparation.
  -- Bread keeps its native replacement, which is dormant throughout this cold range.
  -- Native setCooked also establishes the minimum cooking time.
  food:setCooked(spec.cooked);food:setHeat(1)
  assert(food:isCookable()and food:isCooked()==spec.cooked and not food:isBurnt()and not food:isRotten()
   and not food:isFertilized()and not food:getOnCooked()and root:getTemperature()==1,
   'cold carried cookable fixture differs')
 end
 if spec.replacement then
  local outputs=food:getReplaceOnCooked()
  assert(outputs and outputs:size()==1 and outputs:get(0)=='Base.Toast'and food:getCookingTime()==0,
   'native cold bread replacement differs')
 end
 if spec.extraWeight then
  -- Prepare a settled native Salad ingredient state before Host publication.
  -- This tests eating, not ingredient application or its network producer.
  local script=assert(ScriptManager.instance:getItem('Base.Tomato'))
  assert(tostring(script:getItemType())=='base:food'and not script:hasComponents()
   and not script:getLuaCreate()and not script:getItemConfig()and not script:getItemConfigKey(),
   'native tomato creation metadata differs')
  food:setBaseHunger(-.06);food:setHungChange(-.06);food:setThirstChange(-.04)
  food:addExtraItem('Base.Tomato')
  assert(food:getReplaceOnUseFullType()=='Base.Bowl'and food:haveExtraItems()
   and not food:isCustomWeight()and not food:isCookable()and not food:isCooked()
   and math.abs(food:getActualWeight()-.62)<.00001,'native salad extra weight differs')
 elseif spec.consumption then
  assert(food:getReplaceOnUseFullType()=='Base.TinCanEmpty'and not food:isCookable()and not food:isCooked()
   and not food:isCustomWeight()and not food:haveExtraItems()and not food:getOnCooked()
   and math.abs(food:getActualWeight()-.8)<.00001,'native partial can replacement differs')
  if spec.customWeight then
   -- Exercise the native per-item weight branch without evolved ingredients.
   -- Set fields before publication; no eating callback or timer is replaced.
   food:setActualWeight(1.1);food:setWeight(1.1);food:setCustomWeight(true)
   assert(math.abs(food:getActualWeight()-1.1)<.00001 and food:isCustomWeight(),
    'custom food weight preparation differs')
  end
 end
 local worldFiller
 if storage then
  local nativeWeight=spec.replacement and .1 or spec.cooked and .3 or .2
  assert(not food:isCustomWeight()and math.abs(food:getUnequippedWeight()-nativeWeight)<.00001,
   'world fixture requires native food weight')
  if spec.cookable then
   assert(storage:getTemperature()==1 and storage:getCustomTemperature()==0
    and not storage:isFridge()and not storage:isFreezer()and not storage:isMicrowave()
    and not storage:isStove()and not storage:isTemperatureChanging(),'world food endpoint must remain ordinary and cold')
  end
  worldFiller=assert(storage:AddItem('Base.Nails'))
  local weight=spec.worldCapacity and storage:getEffectiveCapacity(player)-(worldBag and worldBag:getUnequippedWeight()or food:getUnequippedWeight())-.1 or .05
  assert(weight>0 and weight<5,'world-food capacity fixture differs')
  worldFiller:setActualWeight(weight);worldFiller:setWeight(weight);worldFiller:setCustomWeight(true)
  object:getModData().QueueFoodWorld=food:getID()
 end
 local filler
 if spec.capacity then
  local inventory=bag:getItemContainer();local capacity=inventory:getEffectiveCapacity(player)
  filler=assert(inventory:AddItem('Base.Nails'))
  local weight=capacity-food:getActualWeight()-.1
  assert(weight>0 and weight<100,'tight bag fixture capacity differs')
  filler:setActualWeight(weight);filler:setWeight(weight);filler:setCustomWeight(true)
  assert(math.abs(inventory:getCapacityWeight()-(capacity-.1))<.0001,'tight bag fixture load differs')
 end
 local anchor=assert(root:AddItem(Fixture.anchorType));local fluid=assert(anchor:getFluidContainer())
 fluid:Empty();fluid:addFluid(Fluid.Water,1)
 local fork,spoon
 if spec.utensil then
  -- Fork wins even over a root spoon; a broken fork is skipped by the native
  -- constructor and leaves the bag spoon selected for the cancellation case.
  fork=assert((spec.cancel and root or bag:getItemContainer()):AddItem('Base.Fork'))
  spoon=assert((spec.cancel and bag:getItemContainer()or root):AddItem('Base.Spoon'))
  if spec.cancel then fork:setCondition(0)end
  assert(spoon:getCondition()>0 and (spec.cancel or fork:getCondition()>0),'utensil fixture condition differs')
 end
 -- Native Eat uses this helper for remaining hunger/nutrients. Prepare before
 -- publication without Eat's premature SyncItemFields for an unknown client ID.
 if spec.smart then
  local base=food:getBaseHunger()
  assert(not food:isCustomWeight(),'partial food fixture needs native derived weight')
  food:multiplyFoodValues(.75)
  assert(food:getContainer()==root and food:getBaseHunger()==base and math.abs(food:getHungChange()-base*.75)<.00001,
   'native partial-food preparation failed')
 end
 player:getStats():set(CharacterStat.HUNGER,spec.smart and .2 or spec.selected and .5 or .8);player:getStats():set(CharacterStat.THIRST,.8)
 player:getBodyDamage():setHealthFromFoodTimer(0);player:getMoodles():Update()
 if isServer()then
  sendAddItemToContainer(root,bag);if not spec.bag and not storage then sendAddItemToContainer(root,food)end;sendAddItemToContainer(root,anchor)
  if object then object:transmitCompleteItemToClients();object:transmitModData()end
  if spec.utensil then sendAddItemToContainer(root,spec.cancel and fork or spoon)end
 end
 local ids={case=case,bagId=bag:getID(),foodId=food:getID(),anchorId=anchor:getID()}
 if spec.selected then
  local second=assert(root:AddItem(Fixture.foodType))
  assert(second~=food and second:getID()~=food:getID()and second:getHungChange()==food:getHungChange())
  ids.secondId=second:getID()
  if isServer()then sendAddItemToContainer(root,second)end
 end
 if worldBag then ids.worldBagId=worldBag:getID()end
 if storage then
  local square=object:getSquare()
  ids.storageX,ids.storageY,ids.storageZ=square:getX(),square:getY(),square:getZ()
  ids.storageObjectIndex,ids.storageContainerIndex,ids.storageFillerId=object:getObjectIndex(),0,worldFiller:getID()
 end
 if filler then ids.capacityFillerId=filler:getID()end
 if spec.utensil then ids.forkId,ids.spoonId=fork:getID(),spoon:getID()end
 if spec.full then full().prepare(player,food,ids)end
 local initial=assert(Fixture.snapshot(player,ids));initial.foodTimer=0;initial.foodLevel=player:getMoodles():getMoodleLevel(MoodleType.FOOD_EATEN)
 assert((storage or root):getItemById(food:getID())==food,'prepared original food reference differs from exact source item')
 return {player=player,case=case,ids=initial,originalFood=food}
end
function Fixture.resolve(player,ids)
 local result=Fixture.items(player,ids);local current=result and Fixture.snapshot(player,ids)
 if not current or current.source~=ids.source or math.abs(current.remaining-ids.remaining)>.00001
  or result.second and math.abs(current.secondRemaining-ids.secondRemaining)>.00001
  or math.abs(current.anchorAmount-ids.anchorAmount)>.00001 then return end
 return result
end
function Fixture.checkDeletion(state,value)
 local original=state.originalFood;local container=original:getContainer();local world=original:getWorldItem()
 local remaining=original:getHungChange()
 local serializedRemaining=remaining~=remaining and 'NaN'or remaining==math.huge and 'Infinity'or remaining==-math.huge and '-Infinity'or remaining
 local proof={case=state.case,expectedId=state.ids.foodId,expectedType=state.ids.foodType,
  id=original:getID(),foodType=original:getFullType(),remaining=serializedRemaining,uses=original:getCurrentUses(),
  deleted=value.deleted,foodCount=value.foodCount,foodTypeCount=value.foodTypeCount,
  hasContainer=container~=nil,hasWorldItem=world~=nil,
  containerContainsId=container~=nil and container:getItemById(state.ids.foodId)~=nil,
  worldOnSquare=world~=nil and world:getSquare()~=nil}
 -- B42.21 Eat(full) sets hunger0; UseAndSync -> Food.setCurrentUses(0) ->
 -- consumeHunger(0) divides 0/0, leaving NaN before Use removes the exhausted item.
 -- Only an exact absent, detached, zero-use original may have this disposal artifact.
 local disposedHunger=remaining==0 or remaining~=remaining
 local expectedHunger=state.ids.hunger+state.ids.baseHunger
 local reason=not Fixture.scenario(state.case).depletion and 'not-depletion-case'
  or not value.deleted and 'still-present'
  or (value.foodCount~=0 or value.foodTypeCount~=state.ids.foodTypeCount-1)and 'inventory-count'
  or proof.id~=state.ids.foodId and 'original-id'
  or proof.foodType~=state.ids.foodType and 'original-type'
  or proof.hasContainer and 'original-container'
  or proof.hasWorldItem and 'original-world-item'
  or proof.uses~=0 and 'original-uses'
  or not disposedHunger and 'original-hunger'
  or (not finite(value.hunger)or math.abs(value.hunger-expectedHunger)>.01)and 'actor-hunger'
 return reason,proof
end
function Fixture.verify(state)
 local value=Fixture.snapshot(state.player,state.ids)
 if not value then return nil,'food fixture exact identity/endpoint missing'end
 if isFull(state.case)then return full().verify(state,value)end
 if state.ids.secondId then
  local expected=require('QueueTestSelection').mode=='toolkit'and .5 or 1
  if value.secondCount~=1 or value.secondId~=state.ids.secondId
   or math.abs(value.secondRemaining-state.ids.secondRemaining*expected)>.00001
   or math.abs(value.remaining-state.ids.remaining*.5)>.00001 then return nil,'pending or incorrect selected food effect'end
 end
 local depletion=Fixture.scenario(state.case).depletion
 if value.foodCount~=(depletion and 0 or 1)or value.bagCount~=1 or value.anchorCount~=1
  or value.foodTypeCount~=state.ids.foodTypeCount-(depletion and 1 or 0)then return nil,'food fixture identity count differs'end
 if Fixture.scenario(state.case).utensil then
  for _,kind in ipairs({'fork','spoon'})do
   for _,suffix in ipairs({'Id','Type','Source','Condition','Count'})do
    local field=kind..suffix
    if value[field]~=state.ids[field]then return nil,'food utensil changed: '..field end
   end
  end
 end
 if Fixture.scenario(state.case).cookable then
  for _,field in ipairs({'cookable','cooked','burnt','rotten','fertilized','inventoryTemperature'})do
   if value[field]~=state.ids[field]then return nil,'cookable food state changed: '..field end
  end
  if value.heat<0 or value.heat>1.6 then return nil,'cookable food left the cold range'end
  if Fixture.scenario(state.case).world then
   if value.cookingTime~=state.ids.cookingTime then return nil,'world food cooking time changed'end
   for _,field in ipairs({'storageTemperature','storageCustomTemperature','storageFridge','storageFreezer',
    'storageMicrowave','storageStove','storageTemperatureChanging'})do
    if value[field]~=state.ids[field]then return nil,'world food thermal endpoint changed: '..field end
   end
  end
 end
 if Fixture.scenario(state.case).replacement then
  for _,field in ipairs({'replacementType','replacementCount','cookingTime'})do
   if value[field]~=state.ids[field]then return nil,'cold cooking replacement changed: '..field end
  end
 end
 if Fixture.scenario(state.case).consumption then
  for _,field in ipairs({'consumptionReplacementType','consumptionReplacementCount','customWeight','extraItems'})do
   if value[field]~=state.ids[field]then return nil,'partial consumption replacement changed: '..field end
  end
 end
 if Fixture.scenario(state.case).extraWeight then
  if #value.extraTypes~=1 or value.extraTypes[1]~='Base.Tomato'then return nil,'salad ingredient identity changed'end
  for _,field in ipairs({'baseFoodWeight','extraScriptWeight','emptyWeight','extraIngredientCount'})do
   if value[field]~=state.ids[field]then return nil,'salad ingredient state changed: '..field end
  end
 end
 if Fixture.scenario(state.case).capacity then
  for _,field in ipairs({'capacityFillerId','capacityFillerType','capacityFillerWeight','capacityFillerCount','bagCapacity'})do
   if value[field]~=state.ids[field]then return nil,'tight bag fixture changed: '..field end
  end
 end
 if Fixture.scenario(state.case).worldBag then
  for _,field in ipairs({'worldBagId','worldBagType','worldBagCount','worldBagInStorage','worldBagContainerIndex','worldBagCapacity'})do
   if value[field]~=state.ids[field]then return nil,'world bag ancestry changed: '..field end
  end
 end
 if Fixture.scenario(state.case).world then
  for _,field in ipairs({'storageX','storageY','storageZ','storageObjectIndex','storageContainerIndex','storageType','storageCapacity',
   'storageFillerId','storageFillerType','storageFillerCount','storageFillerWeight'})do
   if value[field]~=state.ids[field]then return nil,'world storage changed: '..field end
  end
  if math.abs(value.storageFoodWeight-state.ids.storageFoodWeight*.5)>.00001 then return nil,'world food native partial weight differs'end
 end
 if depletion then
  local reason,proof=Fixture.checkDeletion(state,value)
  print('[FOOD_TEST] DELETION_PROOF '..require('QueueHealthEvents').encode(proof))
  if reason then return nil,'food deletion proof differs: '..reason end
 end
 state.verified=true;state.receipt=value;return value
end
return Fixture
