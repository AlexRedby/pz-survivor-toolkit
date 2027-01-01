-- Pending ordinary native Equip: SP uses a source-owned effect projection;
-- Host edits only future native order, with unknown effects and no forecast.
require 'TimedActions/ISEquipWeaponAction'
local Proof=require 'PZSurvivorToolkit/SourceProof'
local Hands=require 'PZSurvivorToolkit/ActionQueueHands'
local Effects=require 'PZSurvivorToolkit/ActionQueueHandEffects'
local Toolkit=PZSurvivorToolkit
local Equip={}
Toolkit.ActionQueueEquip=Equip
local kind,equal,each,array,call=type,rawequal,pairs,ipairs,pcall
local meta=toolkitLuaMetatableMatches
local class,base,object=ISEquipWeaponAction,ISBaseTimedAction,ISBaseObject
local penTag,writeTag=ItemTag and ItemTag.PEN,ItemTag and ItemTag.WRITE
local chain,closure,matches,own=Proof.nativeActionClassChain,Proof.closure,Proof.matches,Proof.own
local handResource=Hands and Hands.equipResource
local certify=Effects and Effects.certify
local nativeQuiet,nativeAPI=toolkitEquipNativeQuiet,toolkitEquipEventDispatchApiMatches
local preparedQuiet=toolkitEquipNativePreparedQuiet
local inspect,inspectSchedule,bindingsTrusted,adoptBase,repeatedGrip
local function plain(value)return kind(value)=='table'and kind(meta)=='function'and meta(value,nil)end
local watch=Proof.captureBindings({{owner=_G,keys={'PZSurvivorToolkit','toolkitLuaMetatableMatches','type','rawequal','pairs','ipairs','pcall','select','math',
 'instanceof','getSpecificPlayer','getClassSimpleName','getFirstLineOfClosure','isClient','isServer','isMultiplayer','getPlayerHotbar',
 'getPlayerInventory','sendEquip','triggerEvent','syncItemActivated','ItemTag','ItemType',
 'toolkitEquipNativeQuiet','toolkitEquipNativePreparedQuiet','toolkitEquipEventDispatchApiMatches'}},
 {owner=Proof,keys={'nativeActionClassChain','closure','matches','own','captureBindings'}},
 {owner=Toolkit,keys={'ActionQueueHands','ActionQueueHandEffects','ActionQueueEquip'}}})
local line=getFirstLineOfClosure
local roles={isValid=6,update=16,start=20,animEvent=49,stop=63,isAlreadyEquipped=102,perform=114,complete=140,new=255}
local methods,baseMethods,inherited={},{},{}
local directBaseNames={'new','stop','perform'}
local inheritedNames={'begin','create','adjustMaxTime','isValidStart','isUsingTimeout','waitToStart','interruptWaitToStart',
 'isStarted','forceComplete','forceStop','forceCancel','getDeltaModifiers','getJobDelta','setJobDelta','resetJobDelta',
 'setActionAnim','setAnimVariable','setOverrideHandModels','setOverrideHandModelsString','overrideWeaponType','restoreWeaponType','getDuration'}
-- Native metadata reports the first compiled instruction, including an end
-- instruction for empty methods; it is not the declaration line.
local baseRoles={new=174,stop=64,perform=69,begin=84,create=79,adjustMaxTime=100,isValidStart=9,isUsingTimeout=17,waitToStart=49,interruptWaitToStart=53,
 isStarted=60,forceComplete=25,forceStop=29,forceCancel=34,getDeltaModifiers=171,getJobDelta=37,setJobDelta=41,resetJobDelta=45,
 setActionAnim=126,setAnimVariable=150,setOverrideHandModels=134,setOverrideHandModelsString=138,overrideWeaponType=142,restoreWeaponType=146,getDuration=75}
local optionalNames={'serverStart','serverStop','failedPathfind','succeededPathfind','timedActionPathfind'}
local initial=kind(chain)=='function'and chain(object,base,class,true)
if initial then
 for name in each(roles)do methods[name]=own(class,name)end
 for _,name in array(directBaseNames)do baseMethods[name]=base[name]or false end
 for _,name in array(inheritedNames)do inherited[name]=class[name]or false end
 for _,name in array(optionalNames)do inherited[name]=false;if class[name]~=nil then initial=false end end
end
local enums={}
for owner,names in each({[ItemTag or false]={'REPLACE_PRIMARY','WEARABLE','LIGHTER'},[ItemType or false]={'RADIO'}})do
 if kind(owner)=='table'or kind(owner)=='userdata'then
  for _,name in array(names)do enums[#enums+1]={owner=owner,name=name,value=owner[name]}end
 end
end
bindingsTrusted=function()
 return plain(_G)and plain(Toolkit)and plain(Equip)and plain(Proof)and plain(Hands)and plain(Effects)
  and equal(PZSurvivorToolkit,Toolkit)and equal(Toolkit.ActionQueueEquip,Equip)
  and equal(Equip.inspect,inspect)and equal(Equip.inspectSchedule,inspectSchedule)and equal(Equip.bindingsTrusted,bindingsTrusted)and equal(Equip.adoptBase,adoptBase)
  and equal(Equip.repeatedGrip,repeatedGrip)
  and equal(Toolkit.ActionQueueHands,Hands)and equal(Hands.equipResource,handResource)
  and equal(Toolkit.ActionQueueHandEffects,Effects)and equal(Effects.certify,certify)
  and kind(watch)=='function'and watch()
end
local nativeSources
local adoptedBase={}
adoptBase=function(name,previous,replacement)
 if (name~='begin'and name~='stop')or not bindingsTrusted()or not initial or ISBaseTimedAction~=base
  or base[name]~=replacement or baseMethods[name]~=nil and baseMethods[name]~=previous
  or inherited[name]~=nil and inherited[name]~=previous
  or kind(line)~='function'or getFirstLineOfClosure~=line
  or not closure(previous,'ISBaseTimedAction.lua')or line(previous)~=baseRoles[name]then return false end
 local lifecycle=Toolkit.ActionQueueLifecycle
 local reviewed=lifecycle and lifecycle.isReviewedControllerHook
 if not closure(reviewed,'ActionQueueLifecycle.lua')or not reviewed(name,replacement)then return false end
 adoptedBase[name]=replacement
 if baseMethods[name]~=nil then baseMethods[name]=replacement end
 if inherited[name]~=nil then inherited[name]=replacement end
 return true
end
local function nativeClass(action)
 -- Prove ancestry before any inherited action/class lookup on Kahlua.
 return bindingsTrusted()and initial and Proof.nativeActionClassChain==chain and chain(object,base,class,false)
  and ISEquipWeaponAction==class and ISBaseTimedAction==base
  and kind(action)=='table'and meta(action,class)and action.Type=='ISEquipWeaponAction'
end
local function source(action)
 if not nativeClass(action)or kind(line)~='function'or getFirstLineOfClosure~=line then return false end
 if nativeSources==nil then
  nativeSources=matches('media/lua/shared/TimedActions/ISEquipWeaponAction.lua',2424315264,nil,true)
   and matches('media/lua/shared/TimedActions/ISBaseTimedAction.lua',3104185167,nil,true)
   and matches('media/lua/client/PZSurvivorToolkit/ActionQueueHands.lua',430503623,'PZSurvivorToolkit',true)
   and matches('media/lua/client/PZSurvivorToolkit/ActionQueueHandEffects.lua',2939748877,'PZSurvivorToolkit',true)
   and closure(handResource,'ActionQueueHands.lua')and closure(certify,'ActionQueueHandEffects.lua')
 end
 if not nativeSources then return false end
 for name,first in each(roles)do
  local callback=methods[name]
  if kind(callback)~='function'or own(class,name)~=callback or action[name]~=callback
   or not closure(callback,'ISEquipWeaponAction.lua')or line(callback)~=first then return false end
 end
 for name,value in each(class)do if kind(value)=='function'and methods[name]~=value then return false end end
 for name,value in each(baseMethods)do
  if base[name]~=value or not(closure(value,'ISBaseTimedAction.lua')and line(value)==baseRoles[name]
   or adoptedBase[name]==value)then return false end
 end
 for name,value in each(inherited)do
  if (action[name]or false)~=value then return false end
  if value~=false and not(closure(value,'ISBaseTimedAction.lua')and line(value)==baseRoles[name]
   or adoptedBase[name]==value)then return false end
 end
 for _,slot in array(enums)do if slot.value==nil or slot.owner[slot.name]~=slot.value then return false end end
 if #enums~=4 then return false end
 for name,value in each(action)do if kind(value)=='function'and methods[name]~=value and inherited[name]~=value then return false end end
 return not action.onStartFunc and not action.onCompleteFunc and not action.onCancelFunc and not action.onFailFunc
  and not action.additionalTest and not action.additionalContext and not action.retriggerLastAction
end
local function finite(value)return kind(value)=='number'and value==value and value>-math.huge and value<math.huge end
local function booleanOrAbsent(value)return value==nil or kind(value)=='boolean'end
local function pending(action)
 local token=action.toolkitQueueOperation
 if token~=nil and not plain(token)then return false end
 if token and token.toolkitContinuations~=nil and token.toolkitContinuations~=0 then return false end
 return not action.action and not action.started and not action._isAddingActions
  and action.toolkitNativeTransaction==nil and action.toolkitNativeKind==nil
  and action.toolkitQueueReturn==nil and not action.toolkitQueueLinked
  and not(kind(token)=='table'and(token.toolkitStarted or token.toolkitCancelled))
  and not action.fromHotbar and action.sound==nil and action.weaponType==nil and action.animSpeed==1
  and action.ignoreHandsWounds==true and action.stopOnAim==false and action.stopOnWalk==false and action.stopOnRun==true
  and action.useProgressBar==true and action.caloriesModifier==1
  and booleanOrAbsent(action.primary)and booleanOrAbsent(action.twoHands)
  and booleanOrAbsent(action.alwaysTurnOn)and not action.alwaysTurnOn
  and finite(action.maxTimeInit)and action.maxTimeInit>=1 and finite(action.maxTime)and action.maxTime>=1
  and(action.maxTime==1 or action.maxTime==action.maxTimeInit)
end
local function itemFacts(actor,root,item,exceptions)
 if item==nil then return false end
 if not instanceof(item,'InventoryItem')then return end
 local javaClass=getClassSimpleName(item)
 -- Stock cleaning holds these cloths without using/depleting their uses.
 -- The named observation exception never participates in pending edit facts.
 local cleaningCloth=exceptions and item==exceptions.cleaningTool and javaClass=='DrainableComboItem'
  and(item:getFullType()=='Base.DishCloth'or item:getFullType()=='Base.BathTowel')
  and item:hasTag(ItemTag.CLEAN_STAINS)==true and item:isBroken()==false
 local groundSack=exceptions and item==exceptions.groundBag and (javaClass=='InventoryContainer' and item:hasTag(ItemTag.HOLD_DIRT)
  or javaClass=='DrainableComboItem' and (item:getFullType()=='Base.Dirtbag'
   or item:getFullType()=='Base.Sandbag' or item:getFullType()=='Base.Gravelbag'))
 if javaClass~='ComboItem'and javaClass~='HandWeapon'and not cleaningCloth and not groundSack then return end
 local id,fullType=item:getID(),item:getFullType()
 if not finite(id)or id%1~=0 or id==-1 or kind(fullType)~='string'or fullType==''
  or item:getContainer()~=root or root:getItemWithID(id)~=item
  or item:getAttachedSlot()~=-1 and not (exceptions and item==exceptions.attachedTool)
  or item:isForceDropHeavyItem()~=false or item:canBeActivated()~=false
  or item:getWorldItem()or item:getIsCraftingConsumed()~=false or item:hasTag(ItemTag.REPLACE_PRIMARY)~=false
  or item:hasTag(ItemTag.WEARABLE)~=false or actor:isEquippedClothing(item)~=false then return end
 local both=item:isRequiresEquippedBothHands()
 local weapon=instanceof(item,'HandWeapon')
 if kind(both)~='boolean'or kind(weapon)~='boolean'or weapon~=(javaClass=='HandWeapon')then return end
 local swing=weapon and item:getSwingAnim()or nil
 if swing~=nil and kind(swing)~='string'then return end
 return true,both,weapon,weapon and swing=='Handgun',id,fullType
end
local function itemRow(actor,root,item,items,types,resources,seen)
 local valid,both,weapon,handgun,id,fullType=itemFacts(actor,root,item,nil)
 if not valid then return valid end
 local row={item=item,requiresBoth=both,handWeapon=weapon,handgun=handgun}
 if seen[id]then if not equal(seen[id],item)then return end
 else
  seen[id]=item;items[#items+1]=item;types[fullType]=true
  resources[#resources+1]={domain='item',key=id,facts={item=item,location=root},requires={{field='location',equal=root}}}
 end
 return row
end
local function sameItem(actor,root,row)
 if row==false then return true end
 local valid,both,weapon,handgun=itemFacts(actor,root,row.item,nil)
 return valid and both==row.requiresBoth and weapon==row.handWeapon and handgun==row.handgun
end
local function pendingInventory(actor)
 if not instanceof(actor,'IsoPlayer')or getClassSimpleName(actor)~='IsoPlayer'
  or getSpecificPlayer(actor:getPlayerNum())~=actor or actor:isDead()or actor:isAsleep()then return end
 local root=actor:getInventory()
 if not instanceof(root,'ItemContainer')or root:getParent()~=actor or root:getContainingItem()~=nil then return end
 return root
end

-- Validate the flags left by ISEquipWeaponAction:new. Mandatory grips win
-- over optional weapon support. Keep the observed capability for revalidation
-- after native callbacks, even when this particular action uses one hand.
local function pendingGrip(item,requiresBoth,weapon,two)
 local supportsTwo=false
 if weapon then
  supportsTwo=item:isTwoHandWeapon()
  if kind(supportsTwo)~='boolean'then return end
 end
 if requiresBoth then
  if not two then return end
 elseif two and weapon and not supportsTwo then return end
 return true,supportsTwo
end

-- Host permission is only for editing an unsubmitted native command. The
-- server and selected callbacks keep their normal effects/validity checks;
-- unlike the SP certificate this makes no hand, inventory or output forecast.
local function inspectNativeSchedule(action,container,allowSP)
 if isServer()or not isClient()and(not allowSP or isMultiplayer())then return end
 local actor=action.character
 local root=pendingInventory(actor)
 if not root then return end
 local location=container or root
 if location~=root and(not instanceof(location,'ItemContainer')or location:getParent()~=nil
  or location:isInCharacterInventory(actor)~=true or not instanceof(location:getContainingItem(),'InventoryContainer')
  or location:getContainingItem():getInventory()~=location)then return end
 local item,savedPrimary,savedTwo=action.item,action.primary,action.twoHands
 local valid,both,weapon,handgun,id,fullType=itemFacts(actor,location,item,nil)
 if not valid then return end
 local allowed,supportsTwo=pendingGrip(item,both,weapon,savedTwo==true)
 if not allowed then return end
 local quiet=location==root and nativeQuiet or preparedQuiet
 if toolkitEquipNativeQuiet~=nativeQuiet or toolkitEquipNativePreparedQuiet~=preparedQuiet
  or toolkitEquipEventDispatchApiMatches~=nativeAPI or kind(quiet)~='function'
  or kind(nativeAPI)~='function'or not nativeAPI(quiet)then return end
 if location==root then if quiet(actor,{item})~=true then return end
 elseif quiet(actor,{item},location)~=true then return end
 -- Native metadata calls may reenter. The outer Policy additionally rechecks
 -- the live operation ledger and queue before any actual schedule mutation.
 local again,aBoth,aWeapon,aHandgun,aId,aType=itemFacts(actor,location,item,nil)
 if not again or aBoth~=both or aWeapon~=weapon or aHandgun~=handgun or aId~=id or aType~=fullType
  or action.item~=item or action.primary~=savedPrimary or action.twoHands~=savedTwo
  or weapon and item:isTwoHandWeapon()~=supportsTwo
  or actor:getInventory()~=root or not source(action)or not pending(action)
  or isServer()or not isClient()and(not allowSP or isMultiplayer())
  or location~=root and(location:getParent()~=nil or location:isInCharacterInventory(actor)~=true)
  or getSpecificPlayer(actor:getPlayerNum())~=actor then return end
 return {items={[id]=true},itemTypes={[fullType]=true},targets={},hands=actor,equipment=actor,
  preparation=true,preparationFinish=true,cancelWaiting=true,cancelOperation=true,interrupt='finish-step',
  moveRequiresProjection=true,nativeSchedule='unsubmitted',unknownOutputs=true}
end
local function inspectPending(action)
 if not source(action)or not pending(action)then return end
 if isClient()then return inspectNativeSchedule(action)end
 if isServer()or isMultiplayer()then return end
 local actor=action.character
 local root=pendingInventory(actor)
 if not root then return end
 local items,types,resources,seen,locationReads={},{},{},{},{}
 -- The native replacement branch short-circuits on this exact false tag.
 -- Retain the canonical back item as an equipment/location dependency; do
 -- not inspect extras, create its replacement or claim a worn-state write.
 local back=actor:getClothingItem_Back()
 if back~=nil then
  if not instanceof(back,'InventoryItem')or getClassSimpleName(back)~='InventoryContainer'
   or back:hasTag(ItemTag.REPLACE_PRIMARY)~=false then return end
  local id,fullType=back:getID(),back:getFullType()
  if not finite(id)or id%1~=0 or id==-1 or kind(fullType)~='string'or fullType==''
   or back:getContainer()~=root or root:getItemWithID(id)~=back then return end
  seen[id]=back;types[fullType]=true;locationReads[id]=true
  resources[#resources+1]={domain='item',key=id,facts={item=back,location=root},requires={{field='location',equal=root}}}
 end
 local incoming=itemRow(actor,root,action.item,items,types,resources,seen)
 if not incoming then return end
 local primaryItem,secondaryItem=actor:getPrimaryHandItem(),actor:getSecondaryHandItem()
 local primary=itemRow(actor,root,primaryItem,items,types,resources,seen)
 local secondary=itemRow(actor,root,secondaryItem,items,types,resources,seen)
 if primary==nil or secondary==nil then return end
 local two=action.twoHands==true
 local allowed,supportsTwo=pendingGrip(action.item,incoming.requiresBoth,incoming.handWeapon,two)
 if not allowed then return end
 local savedPrimary,savedTwo,savedItem=action.primary,action.twoHands,action.item
 local mode=two and'both'or action.primary==true and'primary'or'secondary'
 local identityTypes={}
 for id,item in each(seen)do identityTypes[id]=item:getFullType()end
 local function stable()
  if not source(action)or not pending(action)or action.character~=actor or action.item~=savedItem
   or action.primary~=savedPrimary or action.twoHands~=savedTwo or actor:getInventory()~=root
   or root:getParent()~=actor or root:getContainingItem()~=nil or isClient()or isServer()or isMultiplayer()
   or getSpecificPlayer(actor:getPlayerNum())~=actor or actor:isDead()or actor:isAsleep()
   or actor:getPrimaryHandItem()~=primaryItem or actor:getSecondaryHandItem()~=secondaryItem
   or actor:getClothingItem_Back()~=back then return false end
  if back and back:hasTag(ItemTag.REPLACE_PRIMARY)~=false then return false end
  for id,item in each(seen)do
   if item:getID()~=id or item:getFullType()~=identityTypes[id]or item:getContainer()~=root or root:getItemWithID(id)~=item then return false end
  end
  if not sameItem(actor,root,incoming)or not sameItem(actor,root,primary)or not sameItem(actor,root,secondary)then return false end
  return not incoming.handWeapon or savedItem:isTwoHandWeapon()==supportsTwo
 end
 local check=certify(actor,items)
 if kind(check)~='function'then return end
 local hand=handResource(actor,{primary=primary,secondary=secondary},incoming,mode)
 -- Projection is pure; validate once after its callback boundary. The
 -- certifier already checked fresh effects after source input, and the final
 -- check covers all native/source observations below without a third walk.
 if not hand or not bindingsTrusted()or not stable()or check()~=true then return end
 resources[#resources+1]=hand
 local ids={};for id in each(seen)do if not locationReads[id]then ids[id]=true end end
 local contract={items=ids,locationReads=locationReads,itemTypes=types,targets={},hands=actor,equipment=actor,preparation=true,preparationFinish=true,
  cancelWaiting=true,cancelOperation=true,interrupt='finish-step',moveRequiresProjection=true,
  edit={version=1,complete=true,capacity='external',resources=resources}}
 -- Only a plain primary-hand assignment into empty hands has a reviewed
 -- interruption path. Keep its original proof separate from public edit data.
 if mode=='primary'and not primaryItem and not secondaryItem and not incoming.handgun and not supportsTwo then
  -- Build 42 represents writing pens as weapons. Retain the same native
  -- effect proof and recheck both tags before changing the queue.
  local function ordinary()
   return not incoming.handWeapon or penTag and writeTag and ItemTag.PEN==penTag and ItemTag.WRITE==writeTag
    and savedItem:hasTag(penTag)==true and savedItem:hasTag(writeTag)==true
  end
  if ordinary()then
   return contract,function()return bindingsTrusted()and ordinary()and stable()and check()==true end
  end
 end
 return contract
end
inspect=function(...)
 if select('#',...)~=1 then return end
 local ok,value,verify=call(inspectPending,...)
 if ok then return value,verify end
end
-- An immediate source observation for an already-owned preparation group.
-- Policy separately proves the complete carried route and private group; this
-- declares no future hand, inventory-space or transfer outcome.
inspectSchedule=function(...)
 if select('#',...)~=2 then return end
 local action,container=...
 local ok,value=call(function()
  if not source(action)or not pending(action)then return end
  return inspectNativeSchedule(action,container,true)
 end)
 if ok then return value end
end
-- Read both slots as one observation. false denotes an empty slot, nil an
-- unsupported item. Never pair an earlier grip with a later hand selection.
local function observeHands(actor,read,verify)
 local primary,secondary=actor:getPrimaryHandItem(),actor:getSecondaryHandItem()
 local shared=primary~=nil and primary==secondary
 local left=read(primary,shared)
 local right
 if shared then right=left else right=read(secondary,false) end
 if verify and not verify() or left==nil or right==nil
  or actor:getPrimaryHandItem()~=primary or actor:getSecondaryHandItem()~=secondary then return end
 return {primary=left,secondary=right}
end

-- Exact current ordinary hand state at a native tool boundary. A held item
-- must still be the same root inventory object; equipment with extra native
-- side effects is outside the automatic primary-hand restoration contract.
function Equip.restorationHands(actor, incoming, incomingBoth, exceptions)
 local function read()
  if not actor or getSpecificPlayer(actor:getPlayerNum())~=actor or actor:isDead() or actor:isAsleep() then return end
  local root,back=actor:getInventory(),actor:getClothingItem_Back()
  if back and back:hasTag(ItemTag.REPLACE_PRIMARY) then return end
  local function ordinary(item, sharedGrip)
   if not item then return false end
   local valid,both,weapon,handgun=itemFacts(actor,root,item,exceptions)
   if not valid or handgun or both and not sharedGrip then return end
   -- The scything cursor explicitly equips ordinary full-size scythes in
   -- both hands. Stock equip honors that flag for a non-weapon ComboItem.
   if sharedGrip and not (both or weapon and item:isTwoHandWeapon()==true
    or exceptions and exceptions.scything and not weapon and item:hasTag(ItemTag.SCYTHE)==true) then return end
   return {item=item,requiresBoth=both,handWeapon=weapon,handgun=handgun}
  end
  return observeHands(actor,ordinary,function()
   if incoming and not ordinary(incoming,incomingBoth==true) then return false end
   return actor:getInventory()==root and actor:getClothingItem_Back()==back
  end)
 end
 local ok,value=call(read)
 if ok then return value end
end

-- Only producers which can restore independent passive items (books, maps,
-- food) may use this fallback. Never mix the two policies across slots or
-- use passive items for a pending Equip projection.
function Equip.previousHands(actor,inventory)
 local hands=Equip.restorationHands(actor)
 if hands then return hands end
 local function passive(item,shared)
  if shared then return end
  if not item then return false end
  if not instanceof(item,'InventoryItem')or item:getContainer()~=inventory
      or inventory:getItemById(item:getID())~=item or item:getAttachedSlot()~=-1
      or item:isForceDropHeavyItem()or item:canBeActivated()or item:getWorldItem()
      or item:getIsCraftingConsumed()or item:hasTag(ItemTag.REPLACE_PRIMARY)
      or item:hasTag(ItemTag.WEARABLE)or actor:isEquippedClothing(item)
      or item:isRequiresEquippedBothHands()then return end
  local weapon=instanceof(item,'HandWeapon')
  if weapon and item:getSwingAnim()=='Handgun'then return end
  return {item=item,requiresBoth=false,handWeapon=weapon,handgun=false}
 end
 return observeHands(actor,passive,nil)
end

-- Stock complete returns false before doing any work when this exact grip
-- is already satisfied. Check both sides of that call. A later hand change
-- alone cannot distinguish this branch from another native refusal.
repeatedGrip=function(action)
 if isClient()or isServer()or isMultiplayer()or not nativeClass(action)or not action.action or action.fromHotbar then return end
 local actor,item,native=action.character,action.item,action.action
 local primary,two=action.primary,action.twoHands
 if not booleanOrAbsent(primary)or not booleanOrAbsent(two)or not instanceof(item,'InventoryItem')then return end
 local root=pendingInventory(actor)
 if not root then return end
 local main,off=actor:getPrimaryHandItem(),actor:getSecondaryHandItem()
 if equal(main,item)~=(two==true or primary==true)or equal(off,item)~=(two==true or not primary)then return end
 local id=item:getID()
 local function unchanged()
  if isClient()or isServer()or isMultiplayer()or not source(action)
   or not equal(action.character,actor)or not equal(action.action,native)or not equal(action.item,item)
   or action.primary~=primary or action.twoHands~=two or action.fromHotbar
   or not equal(pendingInventory(actor),root)then return false end
  local valid,both,weapon,_,currentId=itemFacts(actor,root,item)
  return valid and currentId==id and pendingGrip(item,both,weapon,two)
   and equal(actor:getPrimaryHandItem(),main)and equal(actor:getSecondaryHandItem(),off)
 end
 if unchanged()then return unchanged end
end
Equip.repeatedGrip=repeatedGrip
Equip.inspect,Equip.inspectSchedule,Equip.bindingsTrusted,Equip.adoptBase=inspect,inspectSchedule,bindingsTrusted,adoptBase
return Equip
