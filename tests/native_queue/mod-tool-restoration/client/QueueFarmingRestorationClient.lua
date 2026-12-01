require 'Farming/ISUI/ISFarmingMenu'
require 'ISUI/ISWorldObjectContextMenu'
local F=require 'QueueFarmingRestoration'
local C={}
local observed
local function water(case)return string.sub(case,1,13)=='farming-water'end
function C.cancel(case)return string.sub(case,1,20)=='farming-water-cancel'end
local names={['farming-water']='onWater',['farming-water-control']='onWater',['farming-fertilize']='onFertilize',['farming-compost']='onCompost',
 ['farming-remove']='onShovel',['farming-cure-mildew']='onMildewCure',['farming-cure-flies']='onFliesCure',
 ['farming-dig']='onPlow',['farming-add-compost']='onAddCompost',['farming-compost-last-use']='onCompost'}
local bodies={['farming-water']='ISWaterPlantAction',['farming-water-control']='ISWaterPlantAction',['farming-fertilize']='ISFertilizeAction',['farming-compost']='ISFertilizeAction',
 ['farming-remove']='ISShovelAction',['farming-cure-mildew']='ISCurePlantAction',['farming-cure-flies']='ISCurePlantAction',
 ['farming-dig']='ISPlowAction',['farming-add-compost']='ISAddCompost',['farming-compost-last-use']='ISFertilizeAction'}
for _,case in ipairs({'farming-water-cancel','farming-water-cancel-force','farming-water-cancel-choice'})do names[case]='onWater';bodies[case]='ISWaterPlantAction'end
local function find(menu,callback,predicate)
 local found
 for _,option in ipairs(menu.options)do
  local selected=option
  local getUp=option.onSelect==ISContextMenu.onGetUpAndThen and option.param1==callback
  if getUp then selected={target=option.param2,param1=option.param3,param2=option.param4,param3=option.param5}end
  if(option.onSelect==callback or getUp)and(not predicate or predicate(selected))then assert(not found,'duplicate exact farming menu option');found=option end
  if option.subOption then local nested=find(menu:getSubMenu(option.subOption),callback,predicate)
   if nested then assert(not found,'duplicate farming submenu option');found=nested end
  end
 end
 return found
end
local function selectOption(option)
 assert(option and not option.notAvailable,'native farming menu option unavailable')
 option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4,option.param5,option.param6,option.param7,option.param8)
end
local function setRestoration(p,object,enabled)
 local menu=ISContextMenu.get(p:getPlayerNum(),0,0)
 triggerEvent('OnFillWorldObjectContextMenu',p:getPlayerNum(),menu,{object},false)
 local found,source
 for _,option in ipairs(menu.options)do
  if option.target==p and option.param1==enabled and type(option.onSelect)=='function'then
   local path=getFilenameOfClosure(option.onSelect)
   if path and path:match('RestorationContext.lua$')then assert(not found,'duplicate restoration preference option');found,source=option,path end
  end
 end
 assert(found and not found.notAvailable,'real restoration character preference option missing')
 found.onSelect(found.target,found.param1)
 menu:hideAndChildren()
 assert(PZSurvivorToolkit.Settings.automaticRestoration(p)==enabled,'real restoration preference did not change')
 return source
end
PZSurvivorToolkit.ActionQueueLifecycle.registerObserver('fixture-farming-body',{
 begin=function(action,phase)
  local o=observed;if not o then return false end
  if action==o.body then
   if phase=='perform'or phase=='complete'then o.evidence.bodyCommitted=true end
   return true
  end
  return false
 end,
})
Events.OnServerCommand.Add(function(module,command,args)
 local o=observed
 if not o or not o.receipt or module~='PZSurvivorToolkitActions'or command~='State'or type(args)~='table'then return end
 local r=o.receipt
 if args.player==o.state.player:getOnlineID()and args.protocol==1 and args.transaction==r.transaction and args.kind==r.kind and args.token==r.token then
  o.evidence.cancelReceipts[#o.evidence.cancelReceipts+1]=args
 end
end)
function C.produce(s,evidence)
 local p,ids=s.player,s.ids;local input=assert(p:getInventory():getItemById(ids.inputId))
 local square=assert(getCell():getGridSquare(ids.farm.x,ids.farm.y,ids.farm.z))
 local plant=CFarmingSystem.instance:getLuaObjectOnSquare(square)
 local world=ids.case=='farming-dig'or ids.case=='farming-add-compost'
 local object=ids.case=='farming-dig'and square:getFloor()or ids.case=='farming-add-compost'and F.composter(ids)or plant and plant:getIsoObject()
 if not object then return false end
 assert(PZSurvivorToolkit.Settings.automaticRestoration(p),'farming bank requires enabled restoration before each case')
 local force=ids.case=='farming-water-cancel-force'or ids.case=='farming-water-cancel-choice'
 local retired=PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ForceReequip')
 if retired then retired:setValue(false) end
 assert(not PZSurvivorToolkit.Settings.forceReequip or not PZSurvivorToolkit.Settings.forceReequip(),'retired forced restoration is active')
 evidence.forceReequip=false;evidence.bodyCommitted=false;evidence.cancelReceipts={}
 if ids.case=='farming-water-control'then
  local source=setRestoration(p,object,false)
  evidence.control={entrypoint='RestorationContext.setRestoration',source=source,before=true,during=PZSurvivorToolkit.Settings.automaticRestoration(p)}
 end
 local menu
 if world then menu=ISWorldObjectContextMenu.createMenu(p:getPlayerNum(),{object},0,0,false)
 else menu=ISContextMenu.get(p:getPlayerNum(),0,0);ISFarmingMenu.doFarmingMenu2(p:getPlayerNum(),menu,{object},false)end
 assert(menu,'native farming menu missing')
 local name=names[ids.case];local callback=assert((ids.case=='farming-add-compost'and ISWorldObjectContextMenu or ISFarmingMenu)[name])
 local option=assert(find(menu,callback,function(row)
  if water(ids.case)then return row.param1==(C.cancel(ids.case)and 3 or 1)and row.param2==input end
  if ids.case=='farming-add-compost'then return row.target==object and row.param1==input end
  if ids.case=='farming-dig'then return row.param1==p and row.param2==input end
  return true
 end),'real farming menu exact callback missing')
 local source=getFilenameOfClosure(callback)
 local contract=assert(PZSurvivorToolkit.ActionQueueFarmingRestoration)
 if ids.case~='farming-dig'then
  local original=assert(contract.original(name,callback),'farming wrapper lost native callback')
  source=getFilenameOfClosure(original)
 end
 assert(source and source:match(ids.case=='farming-add-compost'and'ISWorldObjectContextMenu.lua$'or'ISFarmingMenu.lua$'),'farming callback has foreign source')
 if ids.case=='farming-add-compost'then
  assert(option.onSelect==ISContextMenu.onGetUpAndThen and option.param1==callback,'native composter get-up wrapper missing')
  evidence.getUp={source=getFilenameOfClosure(option.onSelect),callbackSource=source,progressed=false}
 end
 selectOption(option);menu:hideAndChildren()
 local cursor=ids.case=='farming-dig'and getCell():getDrag(p:getPlayerNum())or ISFarmingMenu.cursor
 if ids.case=='farming-dig'then
  assert(cursor and cursor.character==p and cursor.handItem==input and cursor:isValid(square),'native dig cursor exact selection differs')
  local original=assert(contract.original('create',cursor.create),'farming plot wrapper lost native create')
  evidence.cursor={source=getFilenameOfClosure(original),inputId=cursor.handItem:getID(),x=ids.farm.x,y=ids.farm.y,z=ids.farm.z,valid=true}
  cursor:create(ids.farm.x,ids.farm.y,ids.farm.z,false,cursor.sprite)
 end
 if cursor and cursor.character==p then getCell():setDrag(nil,p:getPlayerNum());if ISFarmingMenu.cursor==cursor then ISFarmingMenu.cursor=nil end end
 local body
 for _,action in ipairs(ISTimedActionQueue.getTimedActionQueue(p).queue)do
  if action.Type==bodies[ids.case]then assert(not body,'duplicate farming body');body=action end
 end
 if ids.case=='farming-add-compost'and not body then
  local wait
  for _,action in ipairs(ISTimedActionQueue.getTimedActionQueue(p).queue)do
   if action.Type=='ISWaitWhileGettingUp'then assert(not wait,'duplicate composter native wait');wait=action end
  end
  assert(wait and wait.onCompleteFunc==callback and wait.onCompleteArgs.p1==object and wait.onCompleteArgs.p2==input and wait.onCompleteArgs.p3==p,'native composter deferred callback differs')
  s.farmingWait=wait
 else assert(body and body.item==input,'native farming producer selected a same-type decoy')end
 if C.cancel(ids.case)then assert(body.uses==3 and body.usesUsed==0,'native cancellation requires ongoing multi-dose watering')end
 s.farmingBody=body;observed={state=s,body=body,evidence=evidence}
 return{producer=(world and'ISWorldObjectContextMenu.createMenu/'or'ISFarmingMenu.doFarmingMenu2/')..name..(ids.case=='farming-dig'and'/farmingPlot.create'or''),
  bodyType=bodies[ids.case],expectedBodyItemId=ids.inputId,selectedInputId=ids.inputId,menuSource=source,menuExact=true,pocketWater=water(ids.case)}
end
local function manualChoice(o,queue)
 local p,ids=o.state.player,o.state.ids;local input=assert(p:getInventory():getItemById(ids.manualId))
 local menu=ISInventoryPaneContextMenu.createMenu(p:getPlayerNum(),true,{input},0,0,getPlayerInventory(p:getPlayerNum()).inventoryPane)
 local callback=ISInventoryPaneContextMenu.OnPrimaryWeapon
 local option=assert(find(menu,callback),'native later manual primary option missing')
 o.evidence.manualChoice={inputId=ids.manualId,producer='ISInventoryPaneContextMenu.createMenu/OnPrimaryWeapon',source=getFilenameOfClosure(callback),afterNativeStop=true,started=false}
 selectOption(option);menu:hideAndChildren()
 for _,action in ipairs(queue.queue)do
  if action.Type=='ISEquipWeaponAction'and action.item==input and action.primary then
   assert(not o.manualAction,'duplicate later manual equip');o.manualAction=action
  end
 end
 assert(o.manualAction,'later manual native equip missing')
end
function C.tick(s,evidence,queue)
 if s.ids.case=='farming-water-control'then assert(PZSurvivorToolkit.Settings.automaticRestoration(s.player)==false,'water control preference changed during native action')end
 if s.ids.case=='farming-add-compost'and not s.farmingBody then
  queue=queue or ISTimedActionQueue.getTimedActionQueue(s.player)
  for _,action in ipairs(queue.queue)do if action.Type=='ISAddCompost'then
   assert(not s.farmingBody and action.item and action.item:getID()==s.ids.inputId and action.compost==F.composter(s.ids),'deferred native composter body or exact inputs differ')
   s.farmingBody=action;observed.body=action;evidence.getUp.progressed=queue:indexOf(s.farmingWait)==-1
  end end
 end
 if not C.cancel(s.ids.case)then return end
 queue=queue or ISTimedActionQueue.getTimedActionQueue(s.player)
 local o=assert(observed);local body=o.body;local p=s.player
 if not evidence.canceled and queue.current==body and body.action and body:isStarted()and body.usesUsed>0 then
  assert(body.usesUsed==1 and body.uses==2 and body:getJobDelta()<2/3,'watering stop missed the first paid native step')
  local input=assert(p:getInventory():getItemById(s.ids.inputId));assert(input==body.item and math.abs(input:getFluidContainer():getAmount()-.8)<.00001,'watering stopped without one paid native dose')
  local acknowledgements=PZSurvivorToolkit.ActionQueueAcknowledgements
  o.receipt=o.receipt or acknowledgements.capture(body)
  if isClient()and(not o.receipt or acknowledgements.observe(body,o.receipt)~='started')then return end
  evidence.cancelBefore=F.snapshot(s);evidence.cancelDelta=body:getJobDelta();evidence.cancelUses=3;evidence.cancelUsesUsed=body.usesUsed;evidence.cancelRemaining=body.uses
  evidence.canceled=true;evidence.cancelEntrypoint='ISBaseTimedAction.forceStop';o.native=body.action;evidence.cancelNativeRef=tostring(o.native)
  evidence.cancelStopSource=assert(getFilenameOfClosure(body.stop));assert(evidence.cancelStopSource:match('ISWaterPlantAction.lua$'),'watering stop has foreign source')
  if isClient()then local r=o.receipt;evidence.cancelStarted={protocol=1,player=p:getOnlineID(),transaction=r.transaction,kind=r.kind,token=r.token,state=r.state}end
  body:forceStop()
 elseif evidence.canceled then
  evidence.nativeDrained=o.native==body.action and not p:getCharacterActions():contains(o.native)and queue:indexOf(body)==-1
  evidence.nativeStopCleanup=evidence.nativeDrained and body.item:getJobDelta()==0
  evidence.nativeStop=evidence.nativeStopCleanup and not evidence.bodyCommitted
  if s.ids.manualId and evidence.nativeStop and not evidence.manualChoice then manualChoice(o,queue)end
  local manual=o.manualAction
  if manual and queue.current==manual and manual.action and manual:isStarted()and manual:getJobDelta()>0 then
   evidence.manualChoice.started=true
  end
 end
end
function C.done(s,evidence)
 if s.ids.case=='farming-add-compost'then assert(evidence.getUp and evidence.getUp.progressed and s.farmingBody,'native composter get-up did not produce the body')end
 if s.ids.case=='farming-water-control'then
  C.tick(s,evidence)
  local at=s.ids.farm;local plant=assert(CFarmingSystem.instance:getLuaObjectAt(at.x,at.y,at.z))
  setRestoration(s.player,assert(plant:getIsoObject()),true);evidence.control.after=PZSurvivorToolkit.Settings.automaticRestoration(s.player)
 end
 if C.cancel(s.ids.case)then
  C.tick(s,evidence,ISTimedActionQueue.getTimedActionQueue(s.player))
  assert(evidence.canceled and evidence.nativeStop and not evidence.bodyCommitted and not evidence.tailProgress,'watering cancellation completed or lost native stop')
  if isClient()then assert(#evidence.cancelReceipts==1 and evidence.cancelReceipts[1].state=='canceled','native Host watering canceled receipt missing')end
  if s.ids.manualId then assert(evidence.manualChoice and evidence.manualChoice.started and s.player:getPrimaryHandItem():getID()==s.ids.manualId,'later manual primary choice was overwritten')end
 elseif s.ids.case=='farming-compost-last-use'then
  local after=assert(F.snapshot(s));local output
  local before={};for _,item in ipairs(s.ids.baseline.items)do before[item.id]=true end
  for _,item in ipairs(after.items)do if not before[item.id]then assert(not output,'duplicate native final-use output');output=item end end
  assert(output and output.type=='Base.EmptySandbag','native final-use empty bag missing')
  evidence.replacement={inputId=s.ids.inputId,outputId=output.id,source=getFilenameOfClosure(s.farmingBody.complete)}
 end
end
function C.diagnostics(s)
 local body=s.farmingBody
 return body and{type=body.Type,uses=body.uses or false,usesUsed=body.usesUsed or false,maxTime=body.maxTime}or false
end
C.setRestoration=setRestoration
return C
