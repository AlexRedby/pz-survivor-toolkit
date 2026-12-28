local M={}
function M.isCase(case)return case=='bandage-all'or case=='bandage-reset-after-body'or case=='bandage-multiple'end
function M.inputs(spec)return spec.inputs or {spec}end
local function all(container,result)
 result=result or{};local values=container:getItems()
 for i=0,values:size()-1 do local item=values:get(i);result[#result+1]=item;if instanceof(item,'InventoryContainer')then all(item:getItemContainer(),result)end end
 return result
end
local function snapshot(root,source,id)
 local item=root:getItemById(id);local total=0;for _,value in ipairs(all(root))do if value:getID()==id then total=total+1 end end
 return{id=id,kind=item and item:getFullType()or false,favorite=item and item:isFavorite()or false,blood=item and item:getBloodLevel()or false,
  rootCount=item and item:getContainer()==root and 1 or 0,sourceCount=item and item:getContainer()==source and 1 or 0,totalCount=total}
end
function M.seed(state,case)
 local root=state.root;local source=assert(root:getItemById(state.ids.bagId)):getItemContainer()
 local multiple=case=='bandage-multiple'or case=='all-bandage-reset'
 local control
 if multiple then
  control=assert(root:AddItem('Base.Bandage'))
  if isServer()then sendAddItemToContainer(root,control)end
 end
 local baseline={};for _,item in ipairs(all(root))do if item:getFullType()=='Base.Bandage'then baseline[#baseline+1]=snapshot(root,source,item:getID())end end
 table.sort(baseline,function(a,b)return a.id<b.id end)
 local option=assert(getSandboxOptions():getOptionByName('WashSmart.BandageWaterPerItem'),'native selected WashFix water option missing')
 local water=option:getValue();assert(type(water)=='number'and water==water and water>=.5 and water<=10,'selected bandage water rule invalid')
 local function seed(favorite)
  local item=assert(source:AddItem('Base.BandageDirty'));item:setFavorite(favorite)
  assert(not instanceof(item,'Clothing')and not instanceof(item,'InventoryContainer')and item:getItemAfterCleaning()=='Base.Bandage','native transforming bandage script differs')
  if isServer()then sendAddItemToContainer(source,item)end
  return{id=item:getID(),kind=item:getFullType(),afterType=item:getItemAfterCleaning(),favorite=item:isFavorite(),blood=item:getBloodLevel()}
 end
 if multiple then
  return{inputs={seed(true),seed(false)},afterType='Base.Bandage',waterOverride=water,baselineClean=baseline,controlId=control:getID()}
 end
 local input=seed(true);input.waterOverride=water;input.baselineClean=baseline
 return input
end
function M.resolve(player,ids)
 local root=player:getInventory();local bag=root:getItemById(ids.bagId);local spec=ids.bandage
 if not bag then return false end
 local source=bag:getItemContainer()
 for _,input in ipairs(M.inputs(spec))do
  local item=root:getItemById(input.id);local actual=snapshot(root,source,input.id)
  if not item or item:getItemAfterCleaning()~=input.afterType or actual.kind~=input.kind or actual.favorite~=input.favorite
   or actual.blood~=input.blood or actual.rootCount~=0 or actual.sourceCount~=1 or actual.totalCount~=1 then return false end
 end
 if spec.inputs then
  local control=snapshot(root,source,spec.controlId)
  return control.kind==spec.afterType and control.rootCount==1 and control.totalCount==1
 end
 return true
end
function M.snapshot(player,ids,controls,source)
 local root=player:getInventory();source=source or assert(root:getItemById(ids.bagId)):getItemContainer();local spec=ids.bandage
 local baseline,known={},{};for _,value in ipairs(spec.baselineClean)do known[value.id]=true;baseline[#baseline+1]=snapshot(root,source,value.id)end
 for _,value in ipairs(controls or {})do known[value.id]=true end
 local created={};for _,item in ipairs(all(root))do
  if item:getFullType()==spec.afterType and not known[item:getID()]then created[#created+1]=snapshot(root,source,item:getID())end
 end
 table.sort(created,function(a,b)return a.id<b.id end)
 if not spec.inputs then return{input=snapshot(root,source,spec.id),baselineClean=baseline,created=created}end
 local inputs={};for _,input in ipairs(spec.inputs)do inputs[#inputs+1]=snapshot(root,source,input.id)end
 return{inputs=inputs,baselineClean=baseline,created=created}
end
local function sameSnapshot(actual,expected)
 for key,value in pairs(expected)do if actual[key]~=value then return false end end
 return true
end
function M.multipleResult(player,ids)
 local result=M.snapshot(player,ids);local spec=ids.bandage
 for i,baseline in ipairs(spec.baselineClean)do
  if not sameSnapshot(result.baselineClean[i],baseline)then return nil,'preexisting clean bandage changed' end
 end
 for _,input in ipairs(result.inputs)do
  if input.totalCount~=0 then return nil,'dirty bandage survived' end
 end
 if #result.created~=#spec.inputs then return nil,'clean bandage count differs' end
 local existing={};for _,id in ipairs(ids.allIds)do existing[id]=true end
 local favorites={}
 for _,item in ipairs(result.created)do
  if existing[item.id]or item.kind~=spec.afterType or item.blood~=0 or item.sourceCount~=1 or item.totalCount~=1
   or favorites[item.favorite]then return nil,'clean bandage identity, endpoint or favorite differs' end
  existing[item.id]=true;favorites[item.favorite]=true
 end
 return result
end
function M.paidInput(player,ids)
 local value=M.snapshot(player,ids);local item=player:getInventory():getItemById(ids.bandage.id)
 if value.input.totalCount~=1 or value.input.kind~=ids.bandage.kind or value.input.favorite~=true or #value.created~=0
  or not item or item:getBloodLevel()~=ids.bandage.blood then return end
 return value
end
function M.cleanup(state)
 local receipt=assert(state.verifiedReceipt and state.verifiedReceipt.bandage,'unverified bandage cleanup')
 local actual=M.snapshot(state.player,state.ids);local root=state.root;local source=assert(root:getItemById(state.ids.bagId)):getItemContainer()
 local expected=state.case=='bandage-all'and receipt.created[1]or receipt.input
 assert(expected and expected.totalCount==1 and expected.favorite==true and(expected.rootCount==1 and expected.sourceCount==0 or expected.rootCount==0 and expected.sourceCount==1),'invalid verified bandage endpoint')
 local value=snapshot(root,source,expected.id)
 assert(value.kind==expected.kind and value.favorite==expected.favorite and value.blood==expected.blood and value.totalCount==1 and value.rootCount==expected.rootCount and value.sourceCount==expected.sourceCount,'bandage left verified endpoint')
 if state.case=='bandage-all'then assert(actual.input.totalCount==0 and #actual.created==1 and actual.created[1].id==expected.id,'bandage output identity changed')
 else assert(#actual.created==0 and actual.input.id==expected.id,'unpaid bandage transformed')end
 return expected.id,expected.kind
end
function M.cleanupMultiple(state)
 local previous=assert(state.verifiedReceipt and state.verifiedReceipt.bandage,'unverified multiple bandage cleanup')
 local actual=assert(M.multipleResult(state.player,state.ids))
 for i,expected in ipairs(previous.created)do assert(sameSnapshot(actual.created[i],expected),'bandage left verified endpoint')end
 return actual.created
end
function M.removeRoot(state,id)
 local item=state.root:getItemById(id)
 if item and item:getContainer()==state.root then state.root:Remove(item);if isServer()then sendRemoveItemFromContainer(state.root,item)end end
end
return M
