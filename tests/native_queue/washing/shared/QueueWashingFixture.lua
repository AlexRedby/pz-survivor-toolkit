require 'TimedActions/ISWashClothing'
local JSON=require 'QueueHealthEvents'
local function bandageCase(case)return case=='bandage-all'or case=='bandage-reset-after-body'or case=='bandage-multiple'end
local function bandageFixture()return require 'QueueWashingBandageFixture'end
local function mixedCase(case)return case=='mixed-all'or case=='mixed-partial'or case=='mixed-reset-after-body'or bandageCase(case)end
local function bodyCase(case)return case=='body-full'or case=='body-water-limited'or case=='body-cancel'end
local function bodyFixture()return require 'QueueWashingBodyFixture'end
local F={bagType='Base.Bag_ALICEpack_Army',sinkSprite='location_business_office_generic_01_49',sinkEntity='Base.WaterDispenser'}
local function array(a)local r={};for i=0,a:size()-1 do r[#r+1]=a:get(i)end;return r end
local function all(c,r)r=r or {};for _,v in ipairs(array(c:getItems()))do r[#r+1]=v;if instanceof(v,'InventoryContainer')then all(v:getItemContainer(),r)end end;return r end
local function count(c,id)local n=0;for _,v in ipairs(all(c))do if v:getID()==id then n=n+1 end end;return n end
local function itemIds(c)local r={};for _,v in ipairs(all(c))do r[#r+1]=v:getID()end;table.sort(r);return r end
function F.isMixed(case)return mixedCase(case)end
function F.isCancel(case)return case=='cancel-after-pickup'end
function F.isBatch(case)
 return case=='borrowed-batch'or case=='borrowed-batch-partial'or case=='borrowed-batch-empty'or case=='borrowed-batch-lost'
end
function F.noSoap(case)return F.isBatch(case)end
function F.snapshot(item)
 local covered=assert(BloodClothingType.getCoveredParts(item:getBloodClothingType()))
 local r={id=item:getID(),kind=item:getFullType(),blood=item:getBloodLevel(),dirt=item:getDirtiness(),wetness=item:getWetness(),parts={},transforming=false}
 local after=item:getItemAfterCleaning();assert(not after or after=='','fixture garment transforms when cleaned')
 for _,part in ipairs(array(covered))do r.parts[#r.parts+1]={index=part:index(),blood=item:getBlood(part),dirt=item:getDirt(part)}end
 return r
end
function F.resolveSink(spec)
 local sq=getCell():getGridSquare(spec.x,spec.y,spec.z)
 if not sq then return nil,'square-not-loaded'end
 if spec.objectIndex<0 or spec.objectIndex>=sq:getObjects():size()then return nil,'object-index-out-of-range'end
 local obj=sq:getObjects():get(spec.objectIndex)
 if not obj then return nil,'object-index-empty'end
 if obj:getSquare()~=sq then return nil,'object-square-identity'end
 if not obj:getSprite()or obj:getSprite():getName()~=spec.sprite then return nil,'object-sprite'end
 if obj:getModData().QueueWashingOwner~=spec.ownerToken then return nil,'owner-token'end
 if obj:getUsesExternalWaterSource()then return nil,'uses-external-water'end
 if obj:getModData().canBeWaterPiped~=true then return nil,'native-unplumbed-flag'end
 if not obj:isMovedThumpable()then return nil,'native-moved-flag'end
 if not obj:getFluidContainer()then return nil,'fluid-component-missing'end
 if spec.entity~=F.sinkEntity then return nil,'declared-entity-script'end
 if obj:getEntityScript()~=getScriptManager():getGameEntityScript(F.sinkEntity)then return nil,'live-entity-script-identity'end
 if not obj:getFluidContainer():isInputLocked()then return nil,'native-input-lock-changed'end
 return obj
end
function F.sinkDiagnostic(obj,spec)
 local sq=obj:getSquare();local fluid=obj:getFluidContainer();local sprite=obj:getSprite();local script=getScriptManager():getGameEntityScript(F.sinkEntity)
 local r={declared=spec,index=obj:getObjectIndex(),objectCount=sq and sq:getObjects():size()or -1,
  squareMatches=sq==getCell():getGridSquare(spec.x,spec.y,spec.z),sprite=sprite and sprite:getName()or 'nil',
  ownerToken=tostring(obj:getModData().QueueWashingOwner),ownerMatches=obj:getModData().QueueWashingOwner==spec.ownerToken,
  usesExternalWaterSource=obj:getUsesExternalWaterSource(),canBeWaterPiped=tostring(obj:getModData().canBeWaterPiped),moved=obj:isMovedThumpable(),
  declaredIndex=spec.objectIndex,entity=tostring(obj:getEntityScript()),expectedEntity=tostring(script),entityMatches=obj:getEntityScript()==script,
  objectAmount=obj:getFluidAmount(),fluidPresent=fluid~=nil,hasWater='not-exposed'}
 local props=sprite and sprite:getProperties()
 r.spriteWaterAmount=tostring(props and props:get('waterAmount'))
 r.spriteWaterPiped=props and props:has(IsoFlagType.waterPiped)or false
 r.roomPresent=sq and sq:getRoom()~=nil or false;r.squareNoWater=sq and sq:isNoWater()or false
 r.mainsFixRecognizesPlumbed=obj:getModData().canBeWaterPiped==false
 if sq and spec.objectIndex>=0 and spec.objectIndex<sq:getObjects():size()then r.indexObjectMatches=sq:getObjects():get(spec.objectIndex)==obj end
 if obj.hasWater then local ok,value=pcall(obj.hasWater,obj);r.hasWater=tostring(value);r.hasWaterCallOk=ok end
 if fluid then
  r.fluidAmount=fluid:getAmount();r.capacity=fluid:getCapacity();r.pureWater=fluid:isPureFluid(Fluid.Water)
  r.inputLocked=fluid:isInputLocked();r.canAddWater=fluid:canAddFluid(Fluid.Water);r.canPlayerEmpty='not-exposed'
  if fluid.canPlayerEmpty then local ok,value=pcall(fluid.canPlayerEmpty,fluid);r.canPlayerEmpty=ok and value or tostring(value)end
 end
 return r
end
local function sink(player,case)
 local origin=assert(player:getSquare());local sq
 for _,d in ipairs({{1,0},{-1,0},{0,1},{0,-1}})do
  local v=getCell():getGridSquare(origin:getX()+d[1],origin:getY()+d[2],origin:getZ())
  if v and v:canStand()and v:isFree(false)and not origin:isBlockedTo(v)and v:getBuilding()==player:getBuilding()then sq=v;break end
 end
 assert(sq,'no accessible adjacent fixture sink tile')
 local obj=IsoObject.new(getCell(),sq,assert(getSprite(F.sinkSprite)))
 obj:setMovedThumpable(true);obj:setUsesExternalWaterSource(false)
 -- Native placed-but-not-plumbed state; isWaterInfinite() is private Java.
 obj:getModData().canBeWaterPiped=true
 -- Explicit native entity construction, as used by ISBuildIsoEntity. Generic sink
 -- sprites do not necessarily declare an entity or a FluidContainer in B42.21.
 local entity=assert(getScriptManager():getGameEntityScript(F.sinkEntity),'native water-dispenser entity missing')
 GameEntityFactory.CreateIsoObjectEntity(obj,entity,true);sq:AddSpecialObject(obj)
 local fluid=assert(obj:getFluidContainer(),'native water-dispenser entity did not create a fluid container')
 assert(obj:getEntityScript()==entity,'native water-dispenser entity identity: actual='..tostring(obj:getEntityScript())..' expected='..tostring(entity))
 assert(math.abs(fluid:getCapacity()-15)<.00001,'native water-dispenser capacity: actual='..tostring(fluid:getCapacity())..' expected=15')
 -- Prepare-only deterministic water seed. Native addFluid rejects InputLocked;
 -- restore the script's original lock before publishing or queuing any action.
 local inputLocked=fluid:isInputLocked();assert(inputLocked==true,'native water-dispenser initial input lock differs')
 fluid:setInputLocked(false)
 local filled,problem=pcall(function()fluid:Empty();fluid:addFluid(Fluid.Water,fluid:getCapacity())end)
 fluid:setInputLocked(inputLocked)
 assert(filled,'native water-dispenser water seed: '..tostring(problem))
 obj:getModData().QueueWashingOwner=case..':'..player:getUsername()..':'..getTimestampMs()
 local spec={x=sq:getX(),y=sq:getY(),z=sq:getZ(),objectIndex=obj:getObjectIndex(),sprite=F.sinkSprite,entity=F.sinkEntity,
  ownerToken=obj:getModData().QueueWashingOwner,amount=obj:getFluidAmount(),capacity=fluid:getCapacity(),
  moved=obj:isMovedThumpable(),usesExternalWaterSource=obj:getUsesExternalWaterSource(),canBeWaterPiped=obj:getModData().canBeWaterPiped,inputLocked=fluid:isInputLocked()}
 local diagnostic=F.sinkDiagnostic(obj,spec);local resolved,reason=F.resolveSink(spec)
 diagnostic.resolveReason=reason or 'resolved';print('[WASHING_TEST] SOURCE '..JSON.encode(diagnostic))
 assert(resolved==obj,'washing source identity predicate: '..tostring(reason)..' actual='..JSON.encode(diagnostic))
 assert(fluid:isPureFluid(Fluid.Water),'washing source pureWater=false actual='..JSON.encode(diagnostic))
 assert(math.abs(spec.amount-fluid:getAmount())<.00001,'washing source public/component amount mismatch actual='..JSON.encode(diagnostic))
 assert(math.abs(fluid:getAmount()-fluid:getCapacity())<.00001 and spec.amount<10000,'washing source finite/full amount predicate actual='..JSON.encode(diagnostic))
 if fluid.canPlayerEmpty then assert(fluid:canPlayerEmpty(),'washing source public empty/wash menu predicate=false actual='..JSON.encode(diagnostic))end
 assert(sq:getBuilding()==player:getBuilding(),'washing source public washing menu building identity differs')
 return obj,spec
end
F.createSource=sink
local function cleanup(s)
 if bodyCase(s.case)then return bodyFixture().cleanup(s,F)end
 if mixedCase(s.case)then assert(not s.root:getItemById(s.ids.makeup.id)and not s.player:getWornItem(ItemBodyLocation.MAKE_UP_EYES),'paid mixed body makeup survived')end
 assert(s.verified and s.player:getInventory()==s.root,'previous washing fixture was not verified')
 local bag=assert(s.root:getItemById(s.ids.bagId));assert(bag:getContainer()==s.root and bag:getFullType()==s.ids.bagType
  and count(s.root,bag:getID())==1 and not s.player:isEquipped(bag),'previous washing bag changed or remains equipped')
 local receipt=assert(s.verifiedReceipt,'previous washing receipt missing')
 assert(receipt.case==s.case and receipt.actorId==s.player:getOnlineID()and receipt.bagId==s.ids.bagId
  and receipt.bagType==s.ids.bagType and receipt.bagRootCount==1 and #receipt.garments==#s.ids.garments,'previous washing receipt identity changed')
 local verified={};for _,value in ipairs(receipt.garments)do
  assert(not verified[value.id]and value.totalCount==1 and(value.rootCount==1 and value.sourceCount==0 or value.rootCount==0 and value.sourceCount==1),'previous garment receipt endpoint invalid')
  verified[value.id]=value
 end
 local rootIds={s.ids.bagId,s.ids.book}
 local soapId=s.ids.soap.id
 if soapId then
  assert(receipt.soap.id==soapId and count(s.root,soapId)==receipt.soap.totalCount,'previous soap identity or count changed')
  if receipt.soap.rootCount==1 then rootIds[#rootIds+1]=soapId end
 end
 local allowed={};for _,meta in ipairs(s.ids.garments)do allowed[meta.id]=meta.kind end
 local bandageId
 if s.case=='bandage-multiple'then
  for _,item in ipairs(bandageFixture().cleanupMultiple(s))do allowed[item.id]=item.kind end
  rootIds[#rootIds+1]=s.ids.bandage.controlId
 elseif bandageCase(s.case)then
  local kind;bandageId,kind=bandageFixture().cleanup(s);allowed[bandageId]=kind
 end
 for _,item in ipairs(all(bag:getItemContainer()))do
  assert(allowed[item:getID()]==item:getFullType(),'foreign contents in previous washing bag')
 end
 for _,meta in ipairs(s.ids.garments)do
  local item=assert(s.root:getItemById(meta.id));assert(count(s.root,meta.id)==1 and item:getFullType()==meta.kind,'previous garment identity changed')
  local value=assert(verified[meta.id],'previous garment absent from receipt')
  assert(value.kind==meta.kind and item:getContainer()==(value.rootCount==1 and s.root or bag:getItemContainer()),'previous garment left verified endpoint')
 end
 for _,meta in ipairs(s.ids.garments)do
  local item=assert(s.root:getItemById(meta.id))
  if item:getContainer()==s.root then s.root:Remove(item);if isServer()then sendRemoveItemFromContainer(s.root,item)end end
 end
 if bandageId then bandageFixture().removeRoot(s,bandageId)end
 for _,id in ipairs(rootIds)do
  local item=assert(s.root:getItemById(id));assert(item:getContainer()==s.root and not s.player:isEquipped(item),'previous root item changed')
  s.root:Remove(item);if isServer()then sendRemoveItemFromContainer(s.root,item)end
 end
 local obj=assert(F.resolveSink(s.ids.sink));assert(obj==s.sink,'previous sink identity changed')
 local sq=obj:getSquare();sq:transmitRemoveItemFromSquare(obj)
 if obj:getObjectIndex()>=0 then obj:removeFromWorld();obj:removeFromSquare()end
end
function F.prepare(player,case,previous)
 if bodyCase(case)then if previous then cleanup(previous)end;return bodyFixture().prepare(player,case,F)end
 local mixedPartial=case=='mixed-partial'
 assert(F.isBatch(case)or mixedPartial or case=='borrowed-single-soap'or F.isCancel(case),'unknown washing case')
 if previous then cleanup(previous)end
 local root=player:getInventory();local s={player=player,root=root,case=case}
 s.sink,s.sinkSpec=sink(player,case)
 local bag=assert(root:AddItem(F.bagType));local source=bag:getItemContainer();local garments={}
 for _,kind in ipairs((F.isBatch(case)or mixedPartial)and {'Base.Tshirt_DefaultTEXTURE_TINT','Base.Shirt_FormalWhite'}or {'Base.Tshirt_DefaultTEXTURE_TINT'})do
  local item=assert(source:AddItem(kind));assert(instanceof(item,'Clothing'))
  local parts=assert(BloodClothingType.getCoveredParts(item:getBloodClothingType()));assert(parts:size()>0)
  for j=0,parts:size()-1 do item:setBlood(parts:get(j),j==0 and .15 or 0);item:setDirt(parts:get(j),j==0 and .10 or 0)end
  BloodClothingType.calcTotalBloodLevel(item);BloodClothingType.calcTotalDirtLevel(item)
  item:setWetness(0)
  local meta=F.snapshot(item);meta.requiredWater=ISWashClothing.GetRequiredWater(item);meta.requiredSoap=ISWashClothing.GetRequiredSoap(item)
  assert(meta.blood>0 and meta.dirt>0 and meta.requiredWater>0 and meta.requiredSoap==1,'dirty clothing seed differs')
  garments[#garments+1]=meta
 end
 local soap,soapSeed
 if case=='borrowed-batch-empty'then soapSeed={uses=0}
 else
  soap=assert(root:AddItem('Base.Soap2'))
  if case=='borrowed-batch-partial'or mixedPartial then
   local uses=mixedPartial and 2 or 1
   soap:setCurrentUses(uses)
   assert(soap:getCurrentUses()==uses and soap:isDisappearOnUse() and not soap:isKeepOnDeplete(),'Soap2 depletion rules changed')
  else assert(soap:getCurrentUses()>#garments,'fixture lacks soap uses')end
  soapSeed={id=soap:getID(),kind=soap:getFullType(),uses=soap:getCurrentUses()}
 end
 s.soap=soap
 local book=assert(root:AddItem('Base.BookCarpentry1'))
 book:setAlreadyReadPages(book:getNumberOfPages()-1);player:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
 local water=0;for _,meta in ipairs(garments)do water=water+meta.requiredWater end
 assert(s.sink:getFluidAmount()>water,'fixture lacks washing water')
 s.ids={case=case,actorId=player:getOnlineID(),bagId=bag:getID(),bagType=bag:getFullType(),sink=s.sinkSpec,
  garments=garments,soap=soapSeed,book=book:getID(),allIds=itemIds(root)}
 if isServer()then
  sendAddItemToContainer(root,bag);if soap then sendAddItemToContainer(root,soap)end;sendAddItemToContainer(root,book)
  s.sink:transmitCompleteItemToClients();s.sink:transmitModData();s.sink:sendSyncEntity(nil)
 end
 return s
end
function F.resolve(player,ids)
 if bodyCase(ids.case)then return bodyFixture().resolve(player,ids,F)end
 local root=player:getInventory();local bag=root:getItemById(ids.bagId);local soap=ids.soap.id and root:getItemById(ids.soap.id)
 local book=root:getItemById(ids.book);local obj=F.resolveSink(ids.sink)
 if ids.soap.id and (not soap or soap:getContainer()~=root or soap:getFullType()~=ids.soap.kind
  or soap:getCurrentUses()~=ids.soap.uses or count(root,ids.soap.id)~=1)then return end
 if not obj or not bag or bag:getFullType()~=ids.bagType or bag:getContainer()~=root or not book
  or math.abs(obj:getFluidAmount()-ids.sink.amount)>.00001
  or not obj:getFluidContainer():isPureFluid(Fluid.Water)or math.abs(obj:getFluidContainer():getAmount()-obj:getFluidAmount())>.00001 then return end
 local source=bag:getItemContainer()
 for _,meta in ipairs(ids.garments)do
  local item=root:getItemById(meta.id)
  if not item or item:getContainer()~=source or item:getFullType()~=meta.kind or math.abs(item:getBloodLevel()-meta.blood)>.00001
   or math.abs(item:getDirtiness()-meta.dirt)>.00001 then return end
 end
 return {root=root,bag=bag,source=source,soap=soap,book=book,sink=obj}
end
function F.removeSoap(s,firstId,secondId)
 assert(s.case=='borrowed-batch-lost'and not s.soapRemoval and firstId~=secondId,'unexpected soap removal')
 local ids,root=s.ids,s.root
 local bag=assert(root:getItemById(ids.bagId));local source=bag:getItemContainer()
 local first,second=root:getItemById(firstId),root:getItemById(secondId)
 local before={}
 for _,g in ipairs(ids.garments)do before[g.id]=g end
 assert(s.player:isEquipped(bag)and bag:getContainer()==root and bag:getFullType()==ids.bagType
  and count(root,ids.bagId)==1 and first and second and before[firstId]and before[secondId]
  and first:getContainer()==source and second:getContainer()==source and root:getItemById(ids.soap.id)==s.soap
  and count(root,firstId)==1 and count(root,secondId)==1 and count(root,ids.soap.id)==1,'soap loss missed the two original garments')
 local a,b=F.snapshot(first),F.snapshot(second)
 assert(a.blood==0 and a.dirt==0 and math.abs(b.blood-before[secondId].blood)<.00001
  and math.abs(b.dirt-before[secondId].dirt)<.00001,'soap removal missed the between-washes boundary')
 for i,part in ipairs(a.parts)do
  assert(part.blood==0 and part.dirt==0 and part.index==before[firstId].parts[i].index,'first wash was not complete')
 end
 for i,part in ipairs(b.parts)do
  local original=before[secondId].parts[i]
  assert(part.index==original.index and math.abs(part.blood-original.blood)<.00001
   and math.abs(part.dirt-original.dirt)<.00001,'second wash had already changed clothing')
 end
 local soap=s.soap;local uses,water=soap:getCurrentUses(),s.sink:getFluidAmount()
 assert(soap:getContainer()==root and soap:getFullType()==ids.soap.kind and uses==ids.soap.uses-1 and uses>0
  and F.resolveSink(ids.sink)==s.sink and math.abs(water-(ids.sink.amount-before[firstId].requiredWater))<.00001,
  'soap removal did not observe exactly one paid wash')
 root:Remove(soap);if isServer()then sendRemoveItemFromContainer(root,soap)end
 assert(not root:getItemById(ids.soap.id)and count(root,ids.soap.id)==0,'authority retained removed soap')
 s.soapRemoval={case=s.case,actorId=s.player:getOnlineID(),id=ids.soap.id,kind=ids.soap.kind,remainingUses=uses,
  firstId=firstId,secondId=secondId,sourceBagId=bag:getID(),waterAmount=water,authorityAbsent=true}
 return s.soapRemoval
end
function F.verify(s)
 if bodyCase(s.case)then return bodyFixture().verify(s,F)end
 local ids,root=s.ids,s.root;local bag=root:getItemById(ids.bagId);local soap=ids.soap.id and root:getItemById(ids.soap.id)
 local book=root:getItemById(ids.book)
 local depleted=s.case=='borrowed-batch-partial'or s.case=='mixed-partial'
 local absent=s.case=='borrowed-batch-empty'or s.case=='borrowed-batch-lost'or depleted
 if not bag or bag:getContainer()~=root or not book or book:getContainer()~=root or F.resolveSink(ids.sink)~=s.sink
  or absent and soap or not absent and (not soap or soap:getContainer()~=root) then return nil,'washing owned root resources differ'end
 if depleted and not isClient()and(not s.soap or s.soap:getCurrentUses()~=0)then return nil,'Soap2 disappeared without native depletion'end
 local r={case=s.case,actorId=s.player:getOnlineID(),bagId=bag:getID(),bagType=bag:getFullType(),bagRootCount=count(root,bag:getID()),
  soap={id=ids.soap.id,kind=soap and soap:getFullType()or ids.soap.kind,uses=soap and soap:getCurrentUses()or 0,
   rootCount=soap and 1 or 0,totalCount=ids.soap.id and count(root,ids.soap.id)or 0},
  soapRemoval=s.soapRemoval,depletedUses=depleted and not isClient()and s.soap and s.soap:getCurrentUses()or nil,
  sink={source=ids.sink,amount=s.sink:getFluidAmount(),fluidAmount=s.sink:getFluidContainer():getAmount(),pureWater=s.sink:getFluidContainer():isPureFluid(Fluid.Water),
   moved=s.sink:isMovedThumpable(),usesExternalWaterSource=s.sink:getUsesExternalWaterSource(),canBeWaterPiped=s.sink:getModData().canBeWaterPiped,inputLocked=s.sink:getFluidContainer():isInputLocked()},
  garments={},bookId=book:getID(),tailRead=book:getAlreadyReadPages()==book:getNumberOfPages(),allIds=itemIds(root)}
 for _,meta in ipairs(ids.garments)do
  local item=root:getItemById(meta.id);if not item then return nil,'washing garment disappeared'end
  local v=F.snapshot(item);v.rootCount=item:getContainer()==root and 1 or 0;v.sourceCount=item:getContainer()==bag:getItemContainer()and 1 or 0;v.totalCount=count(root,meta.id)
  r.garments[#r.garments+1]=v
 end
 if not r.tailRead then return nil,'independent washing reader incomplete'end
 s.verified=true;s.verifiedReceipt=r;return r
end
function F.checkSources(case,evidence)
 evidence.p4Absent=not getActivatedMods():contains('P4TidyUpMeister')
 assert(evidence.p4Absent,'washing requires P4 absent')
 if not bodyCase(case)then
  local bound,reason=require('PZSurvivorToolkit/WashWaterRule').matchesComplete(ISWashClothing.complete)
  assert(bound,'reviewed water rule cleanup is not installed: '..tostring(reason))
  evidence.waterRuleVerified=true
 end
end
local basePrepare,baseResolve,baseVerify=F.prepare,F.resolve,F.verify
function F.prepare(player,case,previous)
 if not mixedCase(case)then
  local s=basePrepare(player,case,previous)
  F.checkSources(case,s.ids)
  return s
 end
 if previous then cleanup(previous)end
 local seedCase=bandageCase(case)and 'borrowed-single-soap'or case=='mixed-partial'and case or 'borrowed-batch'
 local s=basePrepare(player,seedCase);local clothing=s.ids
 if bandageCase(case)then clothing.bandage=bandageFixture().seed(s,case)end
 local token=case..':'..player:getUsername()..':'..getTimestampMs();s.sink:getModData().QueueWashingOwner=token;clothing.sink.ownerToken=token
 local body=bodyFixture().prepare(player,'body-full',F,s)
 s.ids=body.ids;s.case=case;s.ids.case=case;s.ids.bagId=clothing.bagId;s.ids.bagType=clothing.bagType;s.ids.garments=clothing.garments;s.ids.bandage=clothing.bandage
 local water,soap=s.ids.requiredWater,s.ids.requiredSoap;for _,item in ipairs(s.ids.garments)do water=water+item.requiredWater;soap=soap+item.requiredSoap end
 if s.ids.bandage then water=water+#bandageFixture().inputs(s.ids.bandage)*s.ids.bandage.waterOverride end
 assert(s.sink:getFluidAmount()>=water,'mixed native water budget insufficient')
 if case=='mixed-partial'then
  assert(soap==3 and s.ids.soap.uses==2,'mixed partial must pay for the body and exactly one garment')
 else
  assert(s.ids.soap.uses>=soap,'mixed native soap budget insufficient')
 end
 F.checkSources(case,s.ids)
 return s
end
function F.resolve(player,ids)
 if not mixedCase(ids.case)then return baseResolve(player,ids)end
 local s=baseResolve(player,ids);if not s or not bodyFixture().resolve(player,ids,F)or ids.bandage and not bandageFixture().resolve(player,ids)then return end
 s.player,s.case,s.ids=player,ids.case,ids;return s
end
function F.verify(s)
 if not mixedCase(s.case)then return baseVerify(s)end
 local clothing,reason=baseVerify(s);if not clothing then return nil,reason end
 local body,problem=bodyFixture().verify(s,F);if not body then return nil,problem end
 for k,v in pairs(body)do clothing[k]=v end
 if s.case=='bandage-multiple'then
  local bandage,why=bandageFixture().multipleResult(s.player,s.ids)
  if not bandage then return nil,why end
  clothing.bandage=bandage
 elseif s.ids.bandage then clothing.bandage=bandageFixture().snapshot(s.player,s.ids)end
 s.verifiedReceipt=clothing;return clothing
end
return F
