local F=require 'QueueFirearmRestoration'
local Weight={}

local function close(label,actual,expected)
 -- Native inventory totals accumulate in binary32.
 assert(math.abs(actual-expected)<0.0001,label..' weight '..tostring(actual)..' expected '..tostring(expected))
end

-- Read the native inventory only at a change of grip, location or tube count.
-- All measurements stop before the independent drink changes the bottle.
local function sample(s,gun)
 local p,ids=s.player,s.ids
 local inv=p:getInventory()
 local weights=PZSurvivorToolkit.ActionQueueWeights
 assert(weights.factoryFree(inv),'unsafe inventory weight probe')
 local capacity,lower=weights.capacity(inv,p)
 assert(capacity==lower and capacity==inv:getCapacityWeight(),'native root capacity differs')
 local bag=assert(inv:getItemById(ids.bagId))
 local function carried(id)
  local item=assert(inv:getItemById(id))
  return p:isEquipped(item)and item:getEquippedWeight()or item:getUnequippedWeight()
 end
 local raw,minimum=weights.unequipped(gun)
 assert(raw==minimum and raw==gun:getUnequippedWeight(),'inexact firearm weight')
 return {total=p:getInventoryWeight(),gun=raw,held=gun:getEquippedWeight(),body=gun:getActualWeight(),
  hands=carried(ids.primaryId)+carried(ids.secondaryId),bag=bag:getEquippedWeight(),
  contents=bag:getItemContainer():getCapacityWeight(),retained=1-bag:getWeightReduction()/100,
  count=gun:getCurrentAmmoCount(),chamber=gun:isRoundChambered()}
end

-- A Host weapon update and its loose item can arrive in different ticks.
-- Do not infer a payment from a lower tube count alone.
local function outputs(s,trace)
 local ids=s.ids
 local count,loose,unit=0,0,nil
 local items=s.player:getInventory():getItems()
 local found={}
 for i=0,items:size()-1 do
  local item=items:get(i)
  if item:getFullType()==ids.ammoType then
   local id=item:getID()
   assert(not ids.owned[tostring(id)]and not found[id]and item:getCurrentUses()==1,'unexpected loose ammunition')
   found[id]=true
   unit=unit or item:getUnequippedWeight()
   assert(unit>0 and unit==item:getUnequippedWeight(),'loose ammunition weight differs')
   count=count+1;loose=loose+unit
  end
 end
 for id in pairs(trace.paid)do assert(found[id],'released round disappeared')end
 return count,loose,unit,found
end

local function check(s,trace,gun,returned)
 local before=trace.held
 local now=sample(s,gun)
 local count,loose,unit,paid=outputs(s,trace)
 if count+now.count~=before.count then return end
 assert(now.chamber==before.chamber and now.body==before.body,'firearm or chamber changed')
 close('released rounds',before.gun-now.gun,loose)
 if unit then close('retained ammunition',now.gun-now.body,(now.count+(now.chamber and 1 or 0))*unit)end
 local stowed=returned and now.gun or 0
 close('bag contents',now.contents-before.contents,stowed)
 close('worn bag',now.bag-before.bag,stowed*before.retained)
 local held=s.player:isEquipped(gun)
 local placed=returned and stowed*before.retained or held and now.held or now.gun
 close('carried',now.total-before.total,loose+placed-before.held+now.hands-before.hands)
 trace.paid=paid
 trace.peak=math.max(trace.peak,now.total)
 if held and count>0 and now.count>0 then trace.partial=true end
 if not held and not returned and now.count==0 then trace.released=now.total end
 return now,loose,placed
end

function Weight.tick(s,action)
 local ids,p=s.ids,s.player
 if s.weightVerified or not (F.unload(ids.case)or ids.case=='firearm-unload')then return end
 local trace=s.unloadWeight
 local inv=p:getInventory()
 if not trace then
  if not action or action.Type~='ISEquipWeaponAction'or not action.item or action.item:getID()~=ids.gunId
   or F.unload(ids.case)and action~=s.secondEquip or not action.action or not action:isStarted()then return end
  local gun=assert(inv:getItemById(ids.gunId))
  assert(not p:isEquipped(gun),'missed unheld pickup')
  local pickup=sample(s,gun)
  s.unloadWeight={pickup=pickup,peak=pickup.total,paid={}}
  return
 end
 if not trace.held then
  if not action or action.Type~='ISUnloadBulletsFromFirearm'or not action.action or not action:isStarted()then return end
  local gun=assert(inv:getItemById(ids.gunId))
  assert(p:getPrimaryHandItem()==gun and action.gun==gun,'unload started without the live firearm in hand')
  local held=sample(s,gun)
  assert(held.count==trace.pickup.count and held.count>0,'missed initial tube count')
  close('pickup',trace.pickup.total-held.total,held.gun-held.held+trace.pickup.hands-held.hands)
  trace.held=held
 end
 local gun=inv:getItemById(ids.gunId)
 if not gun then return end
 local primary,secondary=p:getPrimaryHandItem(),p:getSecondaryHandItem()
 local rounds=gun:getCurrentAmmoCount()
 if primary==trace.primary and secondary==trace.secondary and rounds==trace.count then return end
 if check(s,trace,gun,false)then trace.primary,trace.secondary,trace.count=primary,secondary,rounds end
end

function Weight.finish(s,gun,returned)
 local trace=assert(s.unloadWeight,'missing firearm pickup')
 local final,loose,placed=check(s,trace,gun,returned)
 assert(final and final.count==0 and trace.partial and trace.released,'missing firearm payment or release')
 assert(trace.peak>trace.held.total and (not returned or trace.peak>final.total),'missed transfer peak')
 print('[FIREARM_WEIGHT] '..s.ids.case..' held='..trace.held.held..' loose='..loose..' placed='..placed
  ..' delta='..(final.total-trace.held.total)..' pickup='..trace.pickup.total..' peak='..trace.peak
  ..' released='..trace.released..' final='..final.total)
 s.weightVerified=true
end
return Weight
