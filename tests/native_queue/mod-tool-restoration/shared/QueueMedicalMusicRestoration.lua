-- Real authority-owned inventory and treatment state; native effects are unchanged.
local F={}
local outputTypes={['Base.Aluminum']=true,['Base.Amplifier']=true,['Base.ElectricWire']=true,
 ['Base.ElectronicsScrap']=true,['Base.LightBulb']=true,['Base.LightBulbBlue']=true}
local function watched(case,kind)
 if kind=='Base.WaterBottle'then return true end
 if case=='medical-disinfect'then return kind=='Base.Disinfectant' end
 if case=='medical-stitch'then return kind=='Base.Needle'or kind=='Base.Thread'or kind=='Base.SutureNeedle' end
 return kind=='Base.Screwdriver'or kind=='NewMusic.WalkmanBlue'or outputTypes[kind]==true
end
local P=require 'QueueEnergyPlacement'
local J=require 'QueueHealthEvents'
local resolveLoggedAt=0
function F.find(player,id)return player:getInventory():getItemById(id)end
function F.same(a,b)
 if type(a)~=type(b)then return false end;if type(a)~='table'then return a==b end
 for k,v in pairs(a)do if not F.same(v,b[k])then return false end end
 for k in pairs(b)do if a[k]==nil then return false end end;return true
end
local function all(container,result)
 local items=container:getItems();for i=0,items:size()-1 do local item=items:get(i);result[#result+1]=item
  if instanceof(item,'InventoryContainer')then all(item:getItemContainer(),result)end
 end
end
local function part(player)return player:getBodyDamage():getBodyPart(BodyPartType.ForeArm_L)end
function F.snapshot(s)
 local player,ids=s.player,s.ids;local bag=F.find(player,ids.bagId);local other=F.find(player,ids.otherBagId)
 if not bag or not other then return end
 local items,rows={},{};all(player:getInventory(),items)
 for _,item in ipairs(items)do
  if watched(ids.case,item:getFullType())then
   local row={id=item:getID(),type=item:getFullType(),favorite=item:isFavorite(),condition=item:getCondition(),
    container=item:getContainer()==bag:getItemContainer()and'bag'or item:getContainer()==other:getItemContainer()and'other'or'root'}
   if instanceof(item,'DrainableComboItem')then row.uses=item:getCurrentUses();row.delta=item:getCurrentUsesFloat()end
   local fluid=item:getFluidContainer();if fluid then row.amount=fluid:getAmount();row.capacity=fluid:getCapacity()end
   rows[#rows+1]=row
  end
 end
 table.sort(rows,function(a,b)return a.id<b.id end)
 local body=part(player)
 return{case=ids.case,bagId=bag:getID(),otherBagId=other:getID(),worn=player:getWornItems():contains(bag),otherWorn=player:getWornItems():contains(other),items=rows,
  primary=player:getPrimaryHandItem()and player:getPrimaryHandItem():getID()or false,
  secondary=player:getSecondaryHandItem()and player:getSecondaryHandItem():getID()or false,
  alcohol=body:getAlcoholLevel()>0,stitched=body:stitched(),deep=body:isDeepWounded()}
end
function F.dispose(s)
 assert(s.verified,'unverified medical/music cleanup');local root=s.player:getInventory()
 if s.ids.case=='music-explicit-equip'then
  assert(s.player:getPrimaryHandItem()and s.player:getPrimaryHandItem():getID()==s.ids.deviceId,'explicit New Music hand changed before cleanup')
  s.player:setPrimaryHandItem(nil);if isServer()then sendEquip(s.player)end
 end
 assert(not s.player:getPrimaryHandItem()and not s.player:getSecondaryHandItem(),'restored hands differ')
 local bag=assert(F.find(s.player,s.ids.bagId));local other=assert(F.find(s.player,s.ids.otherBagId))
 s.player:removeWornItem(bag,false);s.player:removeWornItem(other,false)
 if isServer()then sendClothing(s.player,bag:canBeEquipped(),nil);sendClothing(s.player,other:canBeEquipped(),nil)end
 local remove={bag,other}
 local before={};for _,row in ipairs(s.ids.baseline.items)do before[row.id]=true end
 for _,row in ipairs(s.final.items)do
  if s.ids.owned[tostring(row.id)]or s.ids.case=='music-disassemble'and outputTypes[row.type]and not before[row.id]then local item=F.find(s.player,row.id);if item and item:getContainer()==root then remove[#remove+1]=item end end
 end
 for _,item in ipairs(remove)do root:Remove(item);if isServer()then sendRemoveItemFromContainer(root,item)end end
end
function F.prepare(player,case,target,proof)
 assert(not isClient()and P.atCentered(player,target),'medical/music seed authority placement differs')
 assert(not player:getPrimaryHandItem()and not player:getSecondaryHandItem(),'medical/music seed requires empty hands')
 local root=player:getInventory();local bag=assert(root:AddItem('Base.Bag_Military'));local other=assert(root:AddItem('Base.Bag_FannyPackFront'))
 assert(bag:canBeEquipped()~=other:canBeEquipped()and not player:getWornItem(bag:canBeEquipped())and not player:getWornItem(other:canBeEquipped()),'medical/music distinct bag slots occupied')
 bag:getItemContainer():setExplored(true);other:getItemContainer():setExplored(true)
 player:setWornItem(bag:canBeEquipped(),bag);player:setWornItem(other:canBeEquipped(),other)
 local ids={case=case,placement=P.target(target),placementProof=proof,bagId=bag:getID(),otherBagId=other:getID(),owned={}}
 local function add(name,kind,where)
  local item=assert(where:AddItem(kind));item:setFavorite(true);ids[name]=item:getID();ids.owned[tostring(item:getID())]=true;return item
 end
 if case=='medical-disinfect'then
  local item=add('inputId','Base.Disinfectant',bag:getItemContainer());local fluid=item:getFluidContainer();fluid:adjustAmount(.3);assert(math.abs(fluid:getAmount()-.3)<.0001,'native disinfectant .3 seed failed')
  add('decoyId','Base.Disinfectant',other:getItemContainer())
 elseif case=='medical-stitch'then
  add('inputId','Base.Needle',bag:getItemContainer());local thread=add('threadId','Base.Thread',other:getItemContainer());thread:setUsedDelta(1)
  add('decoyId','Base.SutureNeedle',root)
 else
  add('inputId','Base.Screwdriver',bag:getItemContainer());add('decoyId','Base.Screwdriver',other:getItemContainer())
  local device=add('deviceId','NewMusic.WalkmanBlue',case=='music-disassemble'and root or bag:getItemContainer())
  local profile=assert(NMDeviceProfiles.getForItem(device));local state=NMDeviceState.ensure(device,profile)
  state.isOn=false;state.desiredIsOn=false;state.batteryPresent=false;state.batteryCharge=0
  state.mediaFullType=nil;state.mediaEjectFullType=nil;state.headphoneItemFullType=nil
 end
 local tail=add('tailId','Base.WaterBottle',root);tail:getFluidContainer():Empty();tail:getFluidContainer():addFluid(Fluid.Water,1)
 local body=part(player);body:RestoreToFullHealth()
 if case=='medical-stitch'then body:generateDeepWound();body:setHaveGlass(false)
 elseif case=='medical-disinfect'then body:setScratched(true,false);body:setScratchTime(20);body:setAlcoholLevel(0)end
 if isServer()then syncBodyPart(body,0xffffffffffff)
  local items=root:getItems();for i=0,items:size()-1 do local item=items:get(i)
   if item==bag or item==other or ids.owned[tostring(item:getID())]then sendAddItemToContainer(root,item)end
  end
  sendClothing(player,bag:canBeEquipped(),bag);sendClothing(player,other:canBeEquipped(),other)
 end
 local s={player=player,ids=ids,bag=bag,other=other};ids.baseline=assert(F.snapshot(s))
 local rows={};for _,row in ipairs(ids.baseline.items)do rows[row.id]=row end
 assert(ids.baseline.worn and ids.baseline.otherWorn and ids.baseline.primary==false and ids.baseline.secondary==false,'medical/music seed ownership differs')
 assert(rows[ids.inputId].container=='bag'and rows[ids.decoyId].container==(case=='medical-stitch'and'root'or'other'),'medical/music exact seed source differs')
 assert(rows[ids.tailId].container=='root'and rows[ids.tailId].amount==1,'medical/music independent tail seed differs')
 if case=='medical-disinfect'then
  assert(math.abs(rows[ids.inputId].amount-.3)<.0001 and not ids.baseline.alcohol and not ids.baseline.stitched,'disinfectant quantity or wound baseline differs')
 elseif case=='medical-stitch'then
  assert(rows[ids.threadId].container=='other'and rows[ids.threadId].uses>1 and ids.baseline.deep and not ids.baseline.stitched,'separate-bag needle/thread baseline differs')
 else
  assert(rows[ids.deviceId].type=='NewMusic.WalkmanBlue'and rows[ids.deviceId].container==(case=='music-disassemble'and'root'or'bag'),'native New Music device baseline differs')
 end
 return s
end
function F.resolve(player,ids)
 local s={player=player,ids=ids,bag=F.find(player,ids.bagId),other=F.find(player,ids.otherBagId)}
 if s.bag and s.other and F.same(F.snapshot(s),ids.baseline)then return s end
 if getTimestampMs()-resolveLoggedAt>3000 then resolveLoggedAt=getTimestampMs();print('[MOD_TOOL_RESTORATION] RESOLVE_WAIT '..J.encode({case=ids.case,baseline=ids.baseline,actual=F.snapshot(s)or false}))end
end
function F.verify(s)
 local value=F.snapshot(s);local primary=s.ids.case=='music-explicit-equip'and s.ids.deviceId or false
 if not value or not value.worn or not value.otherWorn or value.primary~=primary or value.secondary~=false then return end
 local ids=s.ids;local rows,before={},{};for _,v in ipairs(value.items)do rows[v.id]=v end
 for _,v in ipairs(ids.baseline.items)do before[v.id]=v end
 local input,tail=rows[ids.inputId],rows[ids.tailId]
 if not input or input.container~='bag'or not tail or tail.container~='root'or tail.amount~=0 then return end
 if not F.same(rows[ids.decoyId],before[ids.decoyId])then return end
 if ids.case=='medical-disinfect'then
  if math.abs(input.amount-.15)>.0001 or not value.alcohol or #value.items~=#ids.baseline.items then return end
 elseif ids.case=='medical-stitch'then
  local thread=rows[ids.threadId];if not thread or thread.container~='other'or thread.uses~=before[ids.threadId].uses-1 or not value.stitched or #value.items~=#ids.baseline.items then return end
 elseif ids.case=='music-explicit-equip'or ids.case=='music-manual-transfer'then
  local expected={};for key,item in pairs(before[ids.deviceId])do expected[key]=item end
  expected.container=ids.case=='music-manual-transfer'and'other'or'root'
  if not F.same(rows[ids.deviceId],expected)or not F.same(input,before[ids.inputId])or #value.items~=#ids.baseline.items then return end
 else
  if rows[ids.deviceId]or not F.same(input,before[ids.inputId])then return end
  local scrap=0;for _,v in ipairs(value.items)do if not before[v.id]and v.type=='Base.ElectronicsScrap'and v.container=='root'then scrap=scrap+1 end end
  if scrap<1 or scrap>5 then return end
 end
 value.authority=not isClient();s.verified=true;s.final=value;return value
end
return F
