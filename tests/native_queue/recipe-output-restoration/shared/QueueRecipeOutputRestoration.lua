-- Authority seeds and exact physical receipts; native crafting owns every effect.
local F={}
local P=require 'QueueEnergyPlacement'
function F.same(a,b)
 if type(a)~=type(b)then return false end
 if type(a)~='table'then return a==b end
 for k,v in pairs(a)do if not F.same(v,b[k])then return false end end
 for k in pairs(b)do if a[k]==nil then return false end end;return true
end
function F.spec(case)
 local kind=case:find('dismantle',1,true)and'dismantle'or'opening'
 local jar=case:find('jar',1,true)~=nil
 local unpack=case:find('unpack',1,true)~=nil
 local mixed=case=='mixed-dismantle'
 return{kind=kind,option=case:sub(-3)~='off',eat=case=='open-eat' or case=='open-eatsmart',jar=jar,mixed=mixed,
  recipe=jar and'Base.OpenJarOfFood'or unpack and'Base.UnpackBoxOfAdhesiveBandages'or mixed and'Base.DismantleR08MixedPowerBars'or kind=='dismantle'and'Base.DismantlePowerBar'or'Base.OpenCannedFood2',
  inputType=jar and'Base.CannedCarrots'or unpack and'Base.AdhesiveBandageBox'or kind=='dismantle'and'Base.PowerBar'or'Base.CannedSardines',
  outputType=jar and'Base.CannedCarrots_Open'or unpack and'Base.Bandaid'or kind=='dismantle'and'Base.ElectricWire'or'Base.CannedSardinesOpen',
  outputCount=unpack and 24 or 1}
end
function F.find(player,id)return player:getInventory():getItemById(id)end
local function all(c,out)
 for i=0,c:getItems():size()-1 do local item=c:getItems():get(i);out[#out+1]=item
  if instanceof(item,'InventoryContainer')then all(item:getItemContainer(),out)end
 end
end
function F.snapshot(s)
 local root=s.player:getInventory();local bag=F.find(s.player,s.ids.bagId);if not bag then return end
 local list,rows={},{};all(root,list)
 local wanted={[s.ids.inputType]=true,[s.ids.outputType]=true,['Base.JarLid']=true,['Base.Screwdriver']=true,['Base.Nails']=true,['Base.BookCarpentry1']=true}
 for _,item in ipairs(list)do if wanted[item:getFullType()]then
  local c=item:getContainer();local row={id=item:getID(),type=item:getFullType(),container=c==root and'root'or c==bag:getItemContainer()and'bag'or'other',
   condition=item:getCondition(),favorite=item:isFavorite(),weight=item:getActualWeight()}
  if instanceof(item,'Food')then row.hunger=item:getHungChange();row.baseHunger=item:getBaseHunger();row.cooked=item:isCooked()end
  if item:getFullType()=='Base.BookCarpentry1'then row.pages=item:getAlreadyReadPages();row.totalPages=item:getNumberOfPages()end
  rows[#rows+1]=row
 end end
 table.sort(rows,function(a,b)return a.id<b.id end)
 return{case=s.ids.case,bagId=bag:getID(),worn=s.player:getWornItems():contains(bag),items=rows}
end
function F.dispose(s)
 assert(s.verified or s.disposable,'unverified recipe-output cleanup')
 local root=s.player:getInventory();local bag=assert(F.find(s.player,s.ids.bagId))
 local owned={[s.ids.bagId]=true,[s.ids.tailId]=true,[s.ids.toolId]=true,[s.ids.unrelatedId]=true,[s.ids.decoyId]=true}
 for _,id in ipairs(s.ids.inputIds)do owned[id]=true end
 if s.injected then owned[s.injected.id]=true end
 for _,row in ipairs(s.final.items)do if not s.before[row.id]then owned[row.id]=true end end
 s.player:removeWornItem(bag,false);if isServer()then sendClothing(s.player,bag:canBeEquipped(),nil)end
 for id in pairs(owned)do local item=F.find(s.player,id);if item then
  if s.player:getPrimaryHandItem()==item then s.player:setPrimaryHandItem(nil)end
  if s.player:getSecondaryHandItem()==item then s.player:setSecondaryHandItem(nil)end
  local c=item:getContainer();c:Remove(item);if isServer()then sendRemoveItemFromContainer(c,item)end
 end end
end
function F.prepare(player,case,target,proof,previous)
 assert(not isClient()and P.atCentered(player,target),'recipe-output authority placement differs')
 if previous then F.dispose(previous)end
 local root=player:getInventory();local spec=F.spec(case)
 local bag=assert(root:AddItem('Base.Bag_Military'));local source=bag:getItemContainer();source:setExplored(true)
 assert(not player:getWornItem(bag:canBeEquipped()),'recipe-output source slot occupied')
 local input=assert(source:AddItem(spec.inputType));input:setFavorite(false)
 if spec.jar then input:setCooked(true);input:setAge(0);input:getModData().LidCondition=4 end
 local tool=assert((case=='dismantle-tools-separate'and root or source):AddItem('Base.Screwdriver'));tool:setFavorite(false)
 local decoy=assert(root:AddItem(spec.jar and'Base.JarLid'or spec.outputType));decoy:setFavorite(true)
 local unrelated=assert(root:AddItem('Base.Nails'));unrelated:setFavorite(true)
 local book=assert(root:AddItem('Base.BookCarpentry1'));book:setAlreadyReadPages(book:getNumberOfPages()-1)
 player:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
 local ids={case=case,recipe=spec.recipe,inputType=spec.inputType,outputType=spec.outputType,outputCount=spec.outputCount,
  option=spec.option,kind=spec.kind,eat=spec.eat,jar=spec.jar,mixed=spec.mixed,bagId=bag:getID(),inputIds={input:getID()},toolId=tool:getID(),
  decoyId=decoy:getID(),unrelatedId=unrelated:getID(),tailId=book:getID(),placement=P.target(target),placementProof=proof}
 if case=='open-eatsmart'then ids.eatSmart=true end
 if spec.mixed then local other=assert(root:AddItem(spec.inputType));other:setFavorite(false);ids.inputIds[#ids.inputIds+1]=other:getID()end
 player:setWornItem(bag:canBeEquipped(),bag)
 player:getStats():set(CharacterStat.HUNGER,.8);player:getBodyDamage():setHealthFromFoodTimer(0);player:getMoodles():Update()
 local s={player=player,ids=ids,bag=bag,before={}}
 ids.baseline=assert(F.snapshot(s));for _,row in ipairs(ids.baseline.items)do s.before[row.id]=row end
 if isServer()then
  sendAddItemToContainer(root,bag);if tool:getContainer()==root then sendAddItemToContainer(root,tool)end;for _,item in ipairs({decoy,unrelated,book})do sendAddItemToContainer(root,item)end
  if spec.mixed then sendAddItemToContainer(root,assert(F.find(player,ids.inputIds[2])))end
  sendClothing(player,bag:canBeEquipped(),bag)
 end
 return s
end
function F.resolve(player,ids)
 local bag=F.find(player,ids.bagId);if not bag then return end
 local s={player=player,ids=ids,bag=bag,before={}}
 for _,row in ipairs(ids.baseline.items)do s.before[row.id]=row end
 if F.same(F.snapshot(s),ids.baseline)then return s end
end
function F.inject(s)
 assert(not s.injected,'duplicate concurrent output decoy')
 local root=s.player:getInventory();local item=assert(root:AddItem(s.ids.jar and'Base.JarLid'or s.ids.outputType));item:setFavorite(true)
 if isServer()then sendAddItemToContainer(root,item)end
 local snapshot=F.snapshot(s);for _,row in ipairs(snapshot.items)do if row.id==item:getID()then s.injected=row end end
 return assert(s.injected)
end
function F.verify(s)
 local value=F.snapshot(s);if not value or not s.injected then return end
 local ids=s.ids;local found={};for _,row in ipairs(value.items)do if found[row.id]then return end;found[row.id]=row end
 if not value.worn then return end
 for _,id in ipairs(ids.inputIds)do if found[id]then return end end
 for _,key in ipairs({'decoyId','unrelatedId'})do if not F.same(found[ids[key]],s.before[ids[key]])then return end end
 if not F.same(found[s.injected.id],s.injected)then return end
 local tool=found[ids.toolId];local before=s.before[ids.toolId]
 if not tool or tool.type~=before.type or tool.condition~=before.condition or tool.favorite~=before.favorite or tool.weight~=before.weight then return end
 if ids.eatSmart and tool.container~=before.container then return end
 local tail=found[ids.tailId];if not tail or tail.pages~=tail.totalPages or tail.container~='root'then return end
 local outputs={};for _,row in ipairs(value.items)do if not s.before[row.id]and row.id~=s.injected.id then outputs[#outputs+1]=row end end
 local count,lids=0,0;local destination=ids.option and not ids.mixed and not ids.eat and'bag'or'root'
 for _,row in ipairs(outputs)do
  if row.container~=destination then return end
  if row.type==ids.outputType then
   count=count+1
   if ids.eat then
    local remaining=ids.eatSmart and .63 or .5
    local output=F.find(s.player,row.id);if not output or math.abs(row.hunger-output:getScriptItem():getHungerChange()/100*remaining)>.0001 then return end
   end
  elseif ids.jar and row.type=='Base.JarLid'then if row.condition~=4 then return end;lids=lids+1 else return end
 end
 if count~=ids.outputCount or lids~=(ids.jar and 1 or 0)then return end
 value.outputs=outputs;value.injected=s.injected;value.authority=not isClient();s.verified=true;s.final=value;return value
end
-- A failed destination receipt may be isolated only after all native work and
-- private restoration obligations have retired. The client checks that gate;
-- this authority check conserves exact costs, decoys, tools and output shapes.
function F.recordFailure(s)
 local value=F.snapshot(s);if not value or not s.injected or not value.worn then return end
 local ids=s.ids;local found={};for _,row in ipairs(value.items)do if found[row.id]then return end;found[row.id]=row end
 for _,id in ipairs(ids.inputIds)do if found[id]then return end end
 for _,key in ipairs({'decoyId','unrelatedId'})do if not F.same(found[ids[key]],s.before[ids[key]])then return end end
 if not F.same(found[s.injected.id],s.injected)then return end
 local tool=found[ids.toolId];local before=s.before[ids.toolId]
 if not tool or tool.type~=before.type or tool.condition~=before.condition or tool.favorite~=before.favorite or tool.weight~=before.weight then return end
 local tail=found[ids.tailId];if not tail or tail.pages~=tail.totalPages or tail.container~='root'then return end
 local outputs={};local count,lids=0,0
 for _,row in ipairs(value.items)do if not s.before[row.id]and row.id~=s.injected.id then
  if row.container~='root'and row.container~='bag'then return end
  if row.type==ids.outputType then count=count+1
  elseif ids.jar and row.type=='Base.JarLid'then lids=lids+1 else return end
  outputs[#outputs+1]=row
 end end
 if count~=ids.outputCount or lids~=(ids.jar and 1 or 0)then return end
 value.outputs=outputs;value.injected=s.injected;value.authority=not isClient()
 s.disposable=true;s.final=value;return value
end

require('QueueRecipeOutputWorld').install(F)
require('QueueRecipeOutputFloor').install(F)
require('QueueRecipeOutputCans').install(F)
return F
