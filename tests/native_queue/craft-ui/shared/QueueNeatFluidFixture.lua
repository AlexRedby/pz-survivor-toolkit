local F={}
function F.bodyCase(case)return case=='neat-cancel-body-fluid'end
function F.pickupCase(case)return case=='neat-cancel-pickup-fluid'end
function F.isCase(case)return case=='neat-cancel-waiting-fluid'or F.moveCase(case)or F.pickupCase(case)or F.bodyCase(case)end
function F.moveCase(case)return case=='neat-move-waiting-fluid'end
local function count(container,id)
 local total=0
 for i=0,container:getItems():size()-1 do
  local item=container:getItems():get(i)
  if item:getID()==id then total=total+1 end
  if instanceof(item,'InventoryContainer')then total=total+count(item:getItemContainer(),id)end
 end
 return total
end
function F.read(player,meta)
 local root=player:getInventory();local bag=root:getItemById(meta.bag)
 if not bag or bag:getFullType()~='Base.Bag_Schoolbag'or bag:getContainer()~=root or count(root,meta.bag)~=1 then return end
 local source=bag:getItemContainer();local item=root:getItemById(meta.id)
 if not item or item:getFullType()~=meta.kind then return end
 local fluid=item:getFluidContainer();local alcohol=Fluid.Get('RubbingAlcohol')
 if not fluid or not alcohol then return end
 return {id=item:getID(),kind=item:getFullType(),bag=bag:getID(),amount=fluid:getAmount(),capacity=fluid:getCapacity(),
  pureRubbingAlcohol=fluid:isPureFluid(alcohol),sourceCount=count(source,meta.id),
  rootCount=item:getContainer()==root and 1 or 0,totalCount=count(root,meta.id)}
end
function F.verify(player,meta)
 local value=F.read(player,meta)
 if not value or value.id~=meta.id or value.kind~=meta.kind or value.bag~=meta.bag
  or math.abs(value.amount-meta.amount)>0.00001 or math.abs(value.capacity-meta.capacity)>0.00001
  or value.pureRubbingAlcohol~=true or meta.pureRubbingAlcohol~=true
  or value.sourceCount~=1 or value.rootCount~=0 or value.totalCount~=1 then return end
 return value
end
-- Exact body-stage endpoint; a receipt decides whether the dose was paid.
function F.bodySnapshot(player,meta,spent,returned)
 if returned then
  local expected={};for key,value in pairs(meta)do expected[key]=value end
  expected.amount=meta.amount-(spent and 0.1 or 0)
  return F.verify(player,expected)
 end
 local value=F.read(player,meta)
 if not value or value.id~=meta.id or value.kind~=meta.kind or value.bag~=meta.bag
  or math.abs(value.amount-(meta.amount-(spent and 0.1 or 0)))>0.00001
  or math.abs(value.capacity-meta.capacity)>0.00001 or value.pureRubbingAlcohol~=true
  or value.sourceCount~=0 or value.rootCount~=1 or value.totalCount~=1 then return end
 return value
end
function F.bodyProof(action,meta)
 local recipe=action.craftRecipe;local input=recipe:getInputs():get(3)
 local consume=input:getConsumeFromItemScript()
 assert(input:getResourceType()==ResourceType.Item and input:isKeep()and input:isItemCount()
  and input:getIntAmount()==1 and not input:isVariableAmount()and not input:isApplyOnTick()
  and not input:isReplace()and not input:getCreateToItemScript()
  and consume and consume:getResourceType()==ResourceType.Fluid
  and not consume:isVariableAmount()and not consume:isApplyOnTick()
  and math.abs(consume:getAmount()-0.1)<0.00001,'body carrier is not the fixed kept fluid input')
 local logic=assert(action.logic);local data=assert(logic:getRecipeData():getDataForInputScript(input))
 local item=assert(data:getAppliedItem(0));local root=action.character:getInventory()
 assert(logic:getRecipe()==recipe and logic:getPlayer()==action.character and data:getAppliedItemsCount()==1
  and item:getID()==meta.id and item==root:getItemById(meta.id)and item:getContainer()==root,
  'started native body lost the exact applied kept carrier')
 return {selectedId=item:getID(),fixedDose=consume:getAmount(),kept=true,itemCount=1,applyOnTick=false,
  before=assert(F.bodySnapshot(action.character,meta,false))}
end
function F.unpaid(player,ids)
 local root=player:getInventory()
 for _,id in ipairs(ids.materials)do
  local item=root:getItemById(id)
  assert(item and item:getFullType()=='Base.Plank'and item:getContainer()==root and count(root,id)==1,
   'Neat moving fluid craft debited its original plank during drag')
 end
 local baseline={}
 for _,id in ipairs(ids.baselineOutputIds)do baseline[id]=true end
 local outputs=0
 for i=0,root:getItems():size()-1 do
  local item=root:getItems():get(i)
  if item:getFullType()=='Base.WoodenStick2'then
   assert(baseline[item:getID()],'Neat moving fluid craft produced an output during drag')
   outputs=outputs+1
  end
 end
 assert(outputs==#ids.baselineOutputIds,'Neat moving fluid craft changed a baseline output during drag')
 return assert(F.verify(player,ids.fluidInput),'Neat moving fluid craft changed its unpaid bottle')
end
function F.completed(player,meta)
 local expected={}
 for key,value in pairs(meta)do expected[key]=value end
 expected.amount=meta.amount-0.1
 return F.verify(player,expected)
end
function F.prove(recipe,logic,meta)
 local inputs=assert(recipe:getInputs());assert(inputs:size()==4,'fluid fixture recipe input shape differs')
 local input=inputs:get(3)
 assert(input:getResourceType()==ResourceType.Item and input:hasConsumeFromItem(),'fluid fixture has no carrier input')
 local fluid=assert(input:getConsumeFromItemScript())
 assert(fluid:getResourceType()==ResourceType.Fluid and math.abs(fluid:getAmount()-0.1)<0.00001,
  'hydrated fixture does not consume the exact nested fluid dose')
 local data=assert(logic:getRecipeData():getDataForInputScript(input))
 assert(data:getAppliedItemsCount()==1,'fluid carrier selection is not exact')
 local item=assert(data:getAppliedItem(0))
 assert(item:getID()==meta.id and item:getFullType()==meta.kind and F.verify(logic:getPlayer(),meta),
  'fluid fixture selected another carrier or source')
 return {nestedFluid=true,amount=fluid:getAmount(),selectedId=item:getID()}
end
function F.prepare(state,bag,index)
 if not F.isCase(state.case)or index~=1 then return end
 local item=assert(bag:getItemContainer():AddItem('Base.Disinfectant'))
 local fluid=assert(item:getFluidContainer());local alcohol=assert(Fluid.Get('RubbingAlcohol'))
 fluid:Empty();fluid:addFluid(alcohol,fluid:getCapacity())
 state.fluidInput={id=item:getID(),kind=item:getFullType(),bag=bag:getID(),amount=0.5,capacity=0.5,pureRubbingAlcohol=true}
 local observed=F.read(state.player,state.fluidInput)
 assert(F.verify(state.player,state.fluidInput),
  'fluid fixture is not the exact full pure source bottle: '..tostring(observed and observed.amount)..'/'..
   tostring(observed and observed.capacity)..' pure='..tostring(observed and observed.pureRubbingAlcohol)..' source='..
   tostring(observed and observed.sourceCount)..' root='..tostring(observed and observed.rootCount))
end
return F
