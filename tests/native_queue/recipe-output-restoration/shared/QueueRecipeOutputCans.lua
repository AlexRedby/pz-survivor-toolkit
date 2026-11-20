-- Ordinary shipped can recipes; random results are never selected or replaced.
local Can={}
local randomTypes={'Base.CannedBologneseOpen','Base.CannedCarrotsOpen','Base.CannedChiliOpen','Base.CannedCornOpen','Base.CannedFruitCocktailOpen','Base.CannedPeachesOpen','Base.CannedPeasOpen','Base.CannedPineappleOpen','Base.CannedPotatoOpen','Base.CannedTomatoOpen','Base.DogfoodOpen','Base.OpenBeans'}
local cases={
 ['can-mystery-off']={'OpenUnlabeledCan','MysteryCan','mystery','openMysteryCan',false},
 ['can-water-opener']={'OpenWaterRationCan','WaterRationCan','water','openWaterCan',false},
 ['can-mystery-opener']={'OpenUnlabeledCan','MysteryCan','mystery','openMysteryCan',false},
 ['can-dented-opener']={'OpenDentedUnlabeledCan','DentedCan','dented','openDentedCan',false},
 ['can-water-knife']={'OpenWaterRationCanWithKnifeOrSharpStoneFlake','WaterRationCan','water','openWaterCanKnife',true},
 ['can-dented-knife']={'OpenDentedUnlabeledCanWithKnifeOrSharpStoneFlake','DentedCan','dented','openDentedCanKnife',true},
 ['can-labeled-knife']={'OpenCannedFoodWithKnifeOrSharpStoneFlake','TinnedBeans','labeled','openCan',true},
 ['can-mystery-knife']={'OpenUnlabeledCanWithKnifeOrSharpStoneFlake','MysteryCan','mystery','openMysteryCan',true},
}
function Can.spec(case)
 local row=cases[case];if not row then return end
 local types=row[3]=='water'and{'Base.WaterRationCanEmpty'}or row[3]=='labeled'and{'Base.OpenBeans'}or randomTypes
 return{can=true,canKind=row[3],canKnife=row[5],nativeCallback='RecipeCodeOnCreate.'..row[4],kind='opening',option=case~='can-mystery-off',eat=false,jar=false,mixed=false,
  recipe='Base.'..row[1],inputType='Base.'..row[2],outputType=row[3]=='water'and'Base.WaterRationCanEmpty'or'Base.OpenBeans',outputTypes=types,outputCount=1,toolType=row[5]and'Base.KitchenKnife'or'Base.TinOpener'}
end
function Can.install(F)
 local old={spec=F.spec,snapshot=F.snapshot,prepare=F.prepare,dispose=F.dispose,verify=F.verify,recordFailure=F.recordFailure}
 function F.spec(case)return Can.spec(case)or old.spec(case)end
 local function append(c,list)
  for n=0,c:getItems():size()-1 do local item=c:getItems():get(n);list[#list+1]=item
   if instanceof(item,'InventoryContainer')then append(item:getItemContainer(),list)end
  end
 end
 local function itemRow(s,item)
  local root=s.player:getInventory();local c=item:getContainer()
  local row={id=item:getID(),type=item:getFullType(),container=c==root and'root'or c==s.bag:getItemContainer()and'bag'or'other',
   condition=item:getCondition(),conditionMax=item:getConditionMax(),favorite=item:isFavorite(),weight=item:getActualWeight(),count=item:getCount()}
  if instanceof(item,'Food')then
   local age=item:getAge();local off,max=item:getOffAge(),item:getOffAgeMax()
   row.food={scriptHunger=item:getScriptItem():getHungerChange()/100,hunger=item:getHungChange(),baseHunger=item:getBaseHunger(),cooked=item:isCooked(),noLabel=(item:getModData().NoLabel==true or item:getModData().NoLabel=='true'),
    ageBand=age>=max and'rotten'or age>=off and'stale'or'fresh',fresh=item:isFresh(),rotten=item:isRotten(),
    offAge=off,offAgeMax=max,poisonPower=item:getPoisonPower(),poisonDetection=item:getPoisonDetectionLevel(),
    calories=item:getCalories(),carbohydrates=item:getCarbohydrates(),lipids=item:getLipids(),proteins=item:getProteins(),
    staticModel=item:getStaticModel(),worldModel=item:getWorldStaticModel()}
  end
  local fluid=item:getFluidContainer()
  if fluid then local primary=fluid:getPrimaryFluid()
   row.fluid={amount=fluid:getAmount(),capacity=fluid:getCapacity(),primary=primary and primary:getFluidTypeString()or false,
    water=fluid:getSpecificFluidAmount(Fluid.Water),pureWater=fluid:isPureFluid(Fluid.Water),tainted=fluid:isTainted(),poisonous=fluid:isPoisonous()}
  end
  if row.type=='Base.BookCarpentry1'then row.pages=item:getAlreadyReadPages();row.totalPages=item:getNumberOfPages()end
  return row
 end
 function F.canSurfaceObject(ids)
  local at=ids.canSurface;if not at then return end
  local square=getCell():getGridSquare(at.x,at.y,at.z);local objects=square and square:getObjects()
  if not objects or at.objectIndex<0 or at.objectIndex>=objects:size()then return end
  local object=objects:get(at.objectIndex)
  if not object or not instanceof(object,'IsoThumpable')or object:getSquare()~=square
   or object:getSprite():getName()~=at.sprite or object:getModData().RecipeCanSurfaceOwner~=at.ownerToken then return end
  return object
 end
 function F.canSurfaceState(s)
  local object=F.canSurfaceObject(s.ids);if not object then return end
  return{source=s.ids.canSurface,generic=object:isGenericCraftingSurface(),usable=s.player:canUseAsGenericCraftingSurface(object)}
 end
 function F.snapshot(s)
  if not s.ids.can then return old.snapshot(s)end
  local list,rows={},{};append(s.player:getInventory(),list)
  local wanted={[s.ids.inputType]=true,[s.ids.toolType]=true,['Base.Nails']=true,['Base.BookCarpentry1']=true}
  for _,kind in ipairs(s.ids.outputTypes)do wanted[kind]=true end
  for _,item in ipairs(list)do if wanted[item:getFullType()]then rows[#rows+1]=itemRow(s,item)end end
  table.sort(rows,function(a,b)return a.id<b.id end)
  local value={case=s.ids.case,bagId=s.bag:getID(),worn=s.player:getWornItems():contains(s.bag),items=rows}
  if s.ids.canKnife then value.surface=F.canSurfaceState(s);if not value.surface then return end end
  return value
 end
 function F.canPresentation(s,ids)
  local rows={};for _,id in ipairs(ids)do local item=F.find(s.player,id);local texture=item and item:getTexture()
   rows[#rows+1]={id=id,texture=texture and texture:getName()or false}
  end;return rows
 end
 function F.canDetails(s)
  local rows={};local snapshot=F.snapshot(s)
  for _,row in ipairs(snapshot.items)do local item=F.find(s.player,row.id)
   if instanceof(item,'Food')then rows[#rows+1]={id=row.id,age=item:getAge(),offAge=item:getOffAge(),offAgeMax=item:getOffAgeMax()}end
  end;return rows
 end
 function F.prepare(player,case,target,proof,previous)
  local spec=Can.spec(case);if not spec then return old.prepare(player,case,target,proof,previous)end
  assert(not isClient()and require('QueueEnergyPlacement').atCentered(player,target),'can recipe authority placement differs')
  if previous then F.dispose(previous)end
  local root=player:getInventory();local bag=assert(root:AddItem('Base.Bag_Military'));local source=bag:getItemContainer();source:setExplored(true)
  assert(not player:getWornItem(bag:canBeEquipped()),'can recipe source slot occupied')
  local input=assert(source:AddItem(spec.inputType));input:setFavorite(false)
  local tool=assert(source:AddItem(spec.toolType));tool:setFavorite(false);tool:setCondition(tool:getConditionMax())
  local decoys={};for _,kind in ipairs(spec.outputTypes)do local item=assert(root:AddItem(kind));item:setFavorite(true);decoys[#decoys+1]=item end
  local unrelated=assert(root:AddItem('Base.Nails'));unrelated:setFavorite(true)
  local book=assert(root:AddItem('Base.BookCarpentry1'));book:setAlreadyReadPages(book:getNumberOfPages()-1);player:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
  local ids={};for k,v in pairs(spec)do ids[k]=v end
  ids.case=case;ids.actorOnlineID=player:getOnlineID();ids.bagId=bag:getID();ids.inputIds={input:getID()};ids.toolId=tool:getID()
  ids.decoyId=decoys[#decoys]:getID();ids.decoyIds={};for _,item in ipairs(decoys)do ids.decoyIds[#ids.decoyIds+1]=item:getID()end
  ids.unrelatedId=unrelated:getID();ids.tailId=book:getID();ids.placement=target;ids.placementProof=proof
  local surface
  if spec.canKnife then
   local origin=player:getCurrentSquare();local square
   for _,offset in ipairs({{1,0},{0,1},{-1,0},{0,-1}})do
    local candidate=getCell():getGridSquare(origin:getX()+offset[1],origin:getY()+offset[2],origin:getZ())
    if candidate and candidate:canStand()and candidate:isFree(false)and origin:canReachTo(candidate)then square=candidate;break end
   end
   assert(square,'no reachable ordinary can crafting table square')
   for _,sprite in ipairs({'furniture_tables_low_01_0','furniture_tables_high_01_0','furniture_tables_low_01_1','furniture_tables_high_01_1'})do
    local object=IsoThumpable.new(getCell(),square,sprite,false,{})
    if object:isGenericCraftingSurface()then surface=object;break end
   end
   assert(surface,'stock table sprites have no native generic crafting surface')
   surface:setCanPassThrough(true);surface:getModData().RecipeCanSurfaceOwner=case..':'..tostring(input:getID())
   square:AddSpecialObject(surface);square:RecalcProperties();square:RecalcAllWithNeighbours(true)
   assert(player:canUseAsGenericCraftingSurface(surface),'authority cannot use native can table')
   ids.canSurface={x=square:getX(),y=square:getY(),z=square:getZ(),objectIndex=surface:getObjectIndex(),
    sprite=surface:getSprite():getName(),ownerToken=surface:getModData().RecipeCanSurfaceOwner}
  end
  player:setWornItem(bag:canBeEquipped(),bag)
  local s={player=player,ids=ids,bag=bag,before={}};ids.baseline=F.snapshot(s)
  for _,row in ipairs(ids.baseline.items)do s.before[row.id]=row end
  if isServer()then sendAddItemToContainer(root,bag)
   for _,item in ipairs(decoys)do sendAddItemToContainer(root,item)end
   for _,item in ipairs({unrelated,book})do sendAddItemToContainer(root,item)end
   sendClothing(player,bag:canBeEquipped(),bag)
   if surface then surface:transmitCompleteItemToClients();surface:transmitModData()end
  end;return s
 end
 function F.dispose(s)
  if s.ids.can then
   assert(s.verified or s.disposable,'unverified can cleanup')
   local root=s.player:getInventory()
   for _,id in ipairs(s.ids.decoyIds)do if id~=s.ids.decoyId then
    local item=assert(F.find(s.player,id));local c=item:getContainer();c:Remove(item);if isServer()then sendRemoveItemFromContainer(c,item)end
   end end
  end
  local surface=s.ids.canKnife and assert(F.canSurfaceObject(s.ids),'owned can surface missing before cleanup')
  local result=old.dispose(s)
  if surface then surface:getSquare():transmitRemoveItemFromSquare(surface)end
  return result
 end
 local function sameDecoy(a,b)
  -- Food freshness advances naturally; identity, contents and presentation do not.
  if not a or not b then return false end
  local first,second={},{};for k,v in pairs(a)do first[k]=v end;for k,v in pairs(b)do second[k]=v end
  if a.food and b.food then first.food={};second.food={}
   for k,v in pairs(a.food)do if k~='ageBand'and k~='fresh'and k~='rotten'then first.food[k]=v end end
   for k,v in pairs(b.food)do if k~='ageBand'and k~='fresh'and k~='rotten'then second.food[k]=v end end
  end
  return F.same(first,second)
 end
 local function result(s,failed)
  local value=F.snapshot(s);if not value or not s.injected or not value.worn then return end
  local ids=s.ids;local found={};for _,row in ipairs(value.items)do if found[row.id]then return end;found[row.id]=row end
  if found[ids.inputIds[1]]then return end
  for _,id in ipairs(ids.decoyIds)do if not sameDecoy(found[id],s.before[id])then return end end
  if not F.same(found[ids.unrelatedId],s.before[ids.unrelatedId])or not sameDecoy(found[s.injected.id],s.injected)then return end
  local tool,before=found[ids.toolId],s.before[ids.toolId]
  if not tool or tool.type~=before.type or tool.count~=1 or tool.favorite~=before.favorite or tool.weight~=before.weight
   or tool.condition<0 or tool.condition>before.condition or tool.container~='bag'then return end
  local tail=found[ids.tailId];if not tail or tail.pages~=tail.totalPages or tail.container~='root'then return end
  local outputs={};local types={};for _,kind in ipairs(ids.outputTypes)do types[kind]=true end
  for _,row in ipairs(value.items)do if not s.before[row.id]and row.id~=s.injected.id then outputs[#outputs+1]=row end end
  if #outputs~=1 then return end;local output=outputs[1]
  if not types[output.type]or output.count~=1 or not failed and output.container~=(ids.option and'bag'or'root')or(output.container~='bag'and output.container~='root')then return end
  if ids.canKind=='water'then
   local fluid=output.fluid
   if not fluid or math.abs(fluid.amount-.3)>.00001 or math.abs(fluid.water-.3)>.00001 or not fluid.pureWater or fluid.tainted or fluid.poisonous then return end
  else
   local food=output.food;if not food or food.hunger>=0 then return end
   if ids.canKind~='labeled'and not food.noLabel then return end
  end
  value.outputs=outputs;value.injected=s.injected;value.authority=not isClient();s.final=value
  if failed then s.disposable=true else s.verified=true end;return value
 end
 function F.verify(s)if s.ids.can then return result(s,false)end;return old.verify(s)end
 function F.recordFailure(s)if s.ids.can then return result(s,true)end;return old.recordFailure(s)end
end
return Can
