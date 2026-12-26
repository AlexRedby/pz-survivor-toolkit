require 'Vehicles/ISUI/ISVehiclePartMenu'
require 'Vehicles/ISUI/ISVehicleMenu'
require 'Vehicles/TimedActions/ISRefuelFromGasPump'
local Station=require 'QueueVehicleFuelStation'
require 'Vehicles/TimedActions/ISAddGasolineToVehicle'
require 'Vehicles/TimedActions/ISTakeGasolineFromVehicle'
require 'PZSurvivorToolkit/ActionQueuePanel'
local F=require 'QueueVehicleFuelRestoration';local P=require 'QueueEnergyPlacement';local J=require 'QueueHealthEvents';local config=require 'QueueTestSelection';local T=PZSurvivorToolkit
local phase,index,since,started,done='layout',1,getTimestampMs(),false,false
local layout,ids,state,authority,previous,receipt,placing,proof,evidence,body,tail,quiet,lastDiagnostic
local seen={}
local owners,ownerCount={},0
local function owner(action)
 local operation=action and action.toolkitQueueOperation;if not operation then return false end
 if not owners[operation]then ownerCount=ownerCount+1;owners[operation]=ownerCount end;return owners[operation]
end
local bodies,bodySlots={},{}
local lastCurrent,lastFit
local function raw(name,value)print('[VEHICLE_FUEL_RESTORATION] '..name..' '..J.encode(value))end
local function q()return ISTimedActionQueue.getTimedActionQueue(getPlayer())end
local function empty()return #q().queue==0 and not getPlayer():hasTimedActions()end
local function request(command)
 local args={case=config.cases[index],layout=layout,proof=proof}
 if isClient()then sendClientCommand('VehicleFuelRestorationTest',command,args)
 elseif command=='Layout'then layout=F.layout(getPlayer(),args.case);if layout then raw('LAYOUT',layout)end
 elseif command=='Prepare'then authority=F.prepare(getPlayer(),args.case,layout,proof,previous);previous=nil;ids=authority.ids;raw('PREPARED',ids)
 else receipt=F.verify(authority);if receipt then raw('AUTHORITY',receipt)end end
end
Events.OnServerCommand.Add(function(module,command,args)
 if module~='VehicleFuelRestorationTest'or done then return end
 if command=='Failed'then print('[QUEUE_TEST] FAIL vehicle-fuel-restoration '..tostring(args.error));done=true
 elseif command=='FinishRequested'then assert(evidence and ids.residual,'unexpected authority finish request');evidence.finishRequest=args
 elseif command=='Layout'then layout=args elseif command=='Prepared'then ids=args elseif command=='Verified'then receipt=args end
end)
local function observeFit(source)
 if phase~='running'or not ids or not ids.device or not ids.batch then return end
 local snapshot=F.snapshot(state)
 if snapshot and not F.same(lastFit,snapshot.bag)then
  lastFit=snapshot.bag;evidence.fitObservations[#evidence.fitObservations+1]={source=source,snapshot=snapshot}
 end
end
local function bodyType()
 if ids.device=='pump' then return 'ISTakeFuel' end
 if ids.device=='generator' then return 'ISAddFuel' end
 return ids.station and 'ISRefuelFromGasPump' or ids.siphon and 'ISTakeGasolineFromVehicle' or 'ISAddGasolineToVehicle'
end
local function bodyItem(action)
 if action.Type=='ISTakeFuel' then return action.petrolCan end
 if action.Type=='ISAddFuel' then return action.petrol end
 return action.item
end
local function scan()
 local p=getPlayer();local root=p:getInventory();local bag=F.find(p,ids.bagId)
 for _,action in ipairs(q().queue)do
  if not seen[action]then
   seen[action]=true;evidence.actions[#evidence.actions+1]={type=action.Type,owner=owner(action),itemId=action.item and action.item:getID()or false,duration=action.maxTime,primary=action.primary==true,source=action.srcContainer==root and'root'or bag and action.srcContainer==bag:getItemContainer()and'bag'or false,destination=action.destContainer==root and'root'or bag and action.destContainer==bag:getItemContainer()and'bag'or false}
  end
  if action.Type==bodyType()then
   if ids.device then
    local item=bodyItem(action)
    assert(item and (item:getID()==ids.canId or ids.batch and item:getID()==ids.can2Id)and (action.fuelStation or action.generator)==F.deviceObject(ids),
      'native device selected another can or target')
   else
   local id=action.item and action.item:getID()or false;assert((ids.station and not id and action.fuelStation==Station.object(ids)or id==ids.canId or ids.batch and id==ids.can2Id)and action.vehicle:getId()==ids.vehicleId and action.part:getId()==ids.part,'native fuel body selected another can/pump/target')
   end
   assert(action.character==p,'native fuel body selected another actor')
   if not bodySlots[action]then assert(ids.batch or #bodies==0,'single-can producer created multiple fuel bodies');bodies[#bodies+1]=action;bodySlots[action]=#bodies end
   body=body or action
  end
 end
end
local function deviceMenu(p)
 local menu=ISWorldObjectContextMenu
 local object,can=assert(F.deviceObject(ids)),assert(F.find(p,ids.canId))
 local root=ISContextMenu.get(p:getPlayerNum(),0,0)
 if ids.device=='pump' then menu.doFillFuelMenu(object,p:getPlayerNum(),root)
 else menu.onAddFuelGenerator(nil,can,object,p:getPlayerNum(),root) end
 local driver=ids.device=='pump' and menu.onTakeFuelNew or menu.doAddFuelGenerator
 assert(#root.options==1 and not root.options[1].notAvailable,'enabled device option absent')
 local child=assert(root:getSubMenu(root.options[1].subOption))
 local option
 for _,candidate in ipairs(child.options) do
  local selected=ids.batch and type(candidate.param4)=='table'and #candidate.param4==2 and candidate.param5==nil or not ids.batch and candidate.param5==can
  if candidate.param1==driver and candidate.param3==object and selected and not candidate.notAvailable then
   assert(not option,'duplicate native device option');option=candidate
  end
 end
 assert(option,ids.batch and 'stock Fill All/Add All menu is missing'or 'stock take-one/add-one menu is missing')
 if ids.batch then
  assert(option.name==getText(ids.device=='pump'and 'ContextMenu_FillAll'or 'ContextMenu_AddAll'),'wrong native batch option label')
  evidence.submittedCanIds={};for _,item in ipairs(option.param4)do evidence.submittedCanIds[#evidence.submittedCanIds+1]=item:getID()end
  assert((evidence.submittedCanIds[1]==ids.canId or evidence.submittedCanIds[1]==ids.can2Id)and evidence.submittedCanIds[1]~=evidence.submittedCanIds[2],'native selected can identities differ')
  evidence.nativeMenu={label=option.name,enabled=true,callback=ids.device=='pump'and 'onTakeFuelNew'or 'doAddFuelGenerator'}
 end
 evidence.producer=ids.device=='pump' and 'onTakeFuelNew' or 'doAddFuelGenerator'
 option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4,option.param5,option.param6)
end
-- Click the single-can option before the inventory selection has moved
-- its item. Capture both actual rows before the work menu can add any.
local function manualFuel(p,part)
 local player=p:getPlayerNum()
 local menu=ISVehiclePartMenu
 local can=assert(F.find(p,ids.canId))
 local primary=not ids.case:find('-manual-secondary-',1,true)
 local item=ids.case:find('-manual-hose-',1,true) and assert(F.find(p,ids.hoseId)) or can
 local bag=assert(F.find(p,ids.bagId)):getItemContainer()
 local equip=primary and 'OnPrimaryWeapon' or 'OnSecondWeapon'
 assert(empty() and item:getContainer()==bag,'manual fuel request must start with the selected item in its bag')
 ISInventoryPaneContextMenu[equip]({item},player)
 local queue=q()
 local pickup,grip=queue.queue[1],queue.queue[2]
 assert(#queue.queue==2 and queue.current==pickup and pickup.Type=='ISInventoryTransferAction' and pickup.item==item
    and pickup.srcContainer==bag and pickup.destContainer==p:getInventory()
    and grip.Type=='ISEquipWeaponAction' and grip.item==item and grip.primary==primary and not grip.twoHands,
    'inventory did not queue the exact bag pickup and manual grip')
 scan()
 local root=ISContextMenu.get(player,0,0)
 local build=ids.siphon and menu.doSiphonFuelMenu or menu.doAddFuelMenu
 local callback=ids.siphon and 'onTakeFuelNew' or 'onAddFuelNew'
 build(p,part,root)
 local branch=assert(root.options[1],'no stock fuel option')
 assert(not branch.notAvailable and not branch.isDisabled,'stock fuel menu unavailable')
 local child=assert(root:getSubMenu(branch.subOption))
 local option
 for _,candidate in ipairs(child.options)do
  if candidate.onSelect==menu[callback] and candidate.param1==part and not candidate.param2
      and candidate.param3==can and candidate.param4==player and not candidate.notAvailable and not candidate.isDisabled then
   assert(not option,'duplicate stock option for the selected can')
   option=candidate
  end
 end
 assert(option,'no direct single-can stock option')
 assert(q()==queue and queue.current==pickup and queue.queue[2]==grip and item:getContainer()==bag,
    'manual pickup already completed before the menu selection')
 evidence.manual={itemId=item:getID(),primary=primary,source='bag',pending=true,canId=can:getID(),part=part:getId(),
    callback='ISInventoryPaneContextMenu.'..equip,fuelCallback='ISVehiclePartMenu.'..callback}
 raw('MANUAL',evidence.manual)
 root:closeAll()
 option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4)
end

local function produce()
 local p=getPlayer()
 local book=assert(F.find(p,ids.bookId));book:setAlreadyReadPages(book:getNumberOfPages()-1);p:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
 evidence={case=ids.case,clientPlacement=proof,editor=T.Settings.actionQueue()==true,noP4=true,menu=ids.menu,actions={},boundaries={},bodies={},transitions={},fitObservations={},bodyProgress=false,tailProgress=false,independentTail=false}
 phase='running';since=getTimestampMs();local vehicle=assert(F.vehicleFor(ids));local part=assert(vehicle:getPartById(ids.part))
 if ids.case:find('-manual-',1,true) then manualFuel(p,part)
 elseif ids.device then deviceMenu(p)
 elseif ids.station then
  local options={};local slice={addSlice=function(_,text,texture,callback,target,selectedPart)options[#options+1]={callback=callback,target=target,part=selectedPart}end}
  ISVehicleMenu.FillPartMenu(p:getPlayerNum(),nil,slice,vehicle)
  local option;for _,candidate in ipairs(options)do if candidate.callback==ISVehiclePartMenu.onPumpGasoline and candidate.target==p and candidate.part==part then assert(not option,'duplicate native pump option');option=candidate end end
  local pump=assert(Station.snapshot(ids));assert(option and pump.powered and pump.fuel>0,'native powered pump menu option missing')
  evidence.producer='ISVehiclePartMenu.onPumpGasoline';evidence.borrowed='none';evidence.menu={callback=evidence.producer,enabled=true,part=option.part:getId(),playerNum=p:getPlayerNum()}
  raw('MENU',{case=ids.case,callback=evidence.producer,found=true,enabled=true,snapshot=F.snapshot(state)})
  option.callback(option.target,option.part)
 elseif ids.batch then
  local cans={assert(F.find(p,ids.canId)),assert(F.find(p,ids.can2Id))};evidence.submittedCanIds={cans[1]:getID(),cans[2]:getID()}
  if ids.siphon then ISVehiclePartMenu.onTakeFuelNew(nil,part,cans,nil,p:getPlayerNum())else ISVehiclePartMenu.onAddFuelNew(nil,part,cans,nil,p:getPlayerNum())end
 elseif ids.siphon then
  if ids.menu=='radial'then ISVehiclePartMenu.onTakeGasoline(p,part)else ISVehiclePartMenu.onTakeFuelNew(nil,part,nil,assert(F.find(p,ids.canId)),p:getPlayerNum())end
 elseif ids.menu=='radial'then ISVehiclePartMenu.onAddGasoline(p,part)else ISVehiclePartMenu.onAddFuelNew(nil,part,nil,assert(F.find(p,ids.canId)),p:getPlayerNum())end
 scan();ISInventoryPaneContextMenu.readItem(book,p:getPlayerNum());for _,action in ipairs(q().queue)do if action.Type=='ISReadABook'and action.item:getID()==ids.bookId then tail=action end end
 assert(tail,'independent native reader absent');evidence.independentTail=true;evidence.bodyOwner=owner(body);evidence.tailOwner=owner(tail);scan();raw('PRODUCER',{case=ids.case,menu=evidence.menu,producer=evidence.producer,actions=evidence.actions})
end
assert(T.ActionQueueLifecycle.registerObserver('vehicle-fuel-restoration-test',{
 begin=function()observeFit('begin');return true end,
 finish=function(action,boundary,ok)
  observeFit(boundary)
  if phase=='running'and bodySlots[action]then evidence.boundaries[#evidence.boundaries+1]={phase=boundary,succeeded=ok==true,itemId=bodyItem(action)and bodyItem(action):getID()or false,snapshot=ids.device and F.snapshot(state)or nil};if boundary=='complete'and ok then evidence.complete=true end end
 end,
}))
require('QueuePreflight').onGameStart(Events,function()started=true;since=getTimestampMs()end)
require('QueuePreflight').onTick(Events,function()
 if not started or done then return end
 local ok,error=pcall(function()
  local p=getPlayer();if not p then return end;assert(getTimestampMs()-since<180000,'phase timeout '..phase)
  if phase=='layout'then
   if isClient()~=(config.kind=='mp')or isClient()and(p:getOnlineID()<0 or p:getUsername()~='client1')then return end
   assert(not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister'),'P4 must be absent');assert(not p:isTimedActionInstant(),'native durations required')
   -- Enter the selected mode before placement and the get-up menu producer.
   -- Toggling the editor with an action already starting is a separate case.
   local editor=not config.cases[index]:find('editor-off',1,true)
   PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(editor)
   p:setGodMod(true);p:setGhostMode(true);p:setAutoDrink(false);getCore():setOptionAutoDrink(false);getCore():setOptionPauseOnFocusloss(false)
   if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false)end;assert(empty())
   if isClient()then phase='layout-wait';request('Layout')else request('Layout');if layout then phase='placement'end end
  elseif phase=='layout-wait'and layout then
   -- Removal of the previous items can clear both hands after replacements
   -- arrive. Wait for the replica to finish cleanup before requesting them.
   if previous then
    if p:getPrimaryHandItem()or p:getSecondaryHandItem()or F.find(p,previous.ids.bagId)then return end
    for _,id in ipairs(previous.ids.itemIds)do if F.find(p,id)then return end end
    raw('CLEARED',{case=previous.ids.case,nextCase=layout.case})
    previous=nil
   end
   phase='placement'
  elseif phase=='placement'then
   if isClient()and not getVehicleById(layout.vehicleId)then return end
   placing=placing or P.beginCentered(p,layout.placement);proof=P.poll(placing);if not proof then return end
   phase='prepared';since=getTimestampMs();request('Prepare')
  elseif phase=='prepared'and ids then
   state=state or F.resolve(p,ids);if not state then
    if not lastDiagnostic or getTimestampMs()-lastDiagnostic>5000 then raw('BASELINE_WAIT',{case=ids.case,snapshot=F.snapshot({player=p,ids=ids})or false,expected=ids.baseline});lastDiagnostic=getTimestampMs()end
    return
   end;produce()
  elseif phase=='running'then
   scan();observeFit('tick')
   if ids.device and q().current and q().current~=lastCurrent then
    local current=q().current;lastCurrent=current
    evidence.transitions[#evidence.transitions+1]={type=current.Type,itemId=(current.item or bodyItem(current))and(current.item or bodyItem(current)):getID()or false,snapshot=F.snapshot(state)}
   end
   if ids.station and body then
    local current=q().current
    local stage=current and current.Type or 'idle'
    if evidence.stationStage~=stage then
     evidence.stationStage=stage
     local vehicle=body.vehicle
     local inlet=vehicle:getAreaCenter(body.part:getArea())
     raw('STATION_STAGE',{case=ids.case,stage=stage,x=p:getX(),y=p:getY(),inletX=inlet:getX(),inletY=inlet:getY(),
       inArea=vehicle:isInArea(body.part:getArea(),p),vehicleX=vehicle:getX(),vehicleY=vehicle:getY(),pump=ids.pump})
    end
   end
   for _,active in ipairs(bodies)do
    if q().current==active and active.action and active:isStarted()and active:getJobDelta()>0 then
     if ids.device then
      local item=assert(bodyItem(active))
      evidence.bodyProgress=true;evidence.duration=active.maxTime
      local observation={id=item:getID(),type=active.Type,amount=item:getFluidContainer():getAmount(),
       progress=active:getJobDelta(),duration=active.maxTime,itemStart=active.itemStart or false,itemTarget=active.itemTarget or false,
       startSnapshot=evidence.bodies[bodySlots[active]]and evidence.bodies[bodySlots[active]].startSnapshot or F.snapshot(state),snapshot=F.snapshot(state)}
      evidence.body=observation;evidence.bodies[bodySlots[active]]=observation
      -- Ask the actual native action to finish after observable paid work.
      -- No fuel callback or inventory/pump mutation is replaced by this fixture.
      if ids.residual and not isClient() and not evidence.finishRequest and observation.progress>0.15 then
       assert(observation.progress<0.4,'residual fixture missed the early native boundary')
       evidence.finishRequest={progress=observation.progress,snapshot=F.snapshot(state)}
       raw('FINISH_REQUEST',{case=ids.case,observation=evidence.finishRequest})
       active:forceComplete()
      end
      if ids.stop and not evidence.interrupted and observation.progress>0.25 then
       evidence.interrupted=true;active:forceStop()
      end
     else
     local item=active.item and assert(F.find(p,active.item:getID()))or nil;local bag=assert(F.find(p,ids.bagId));local hose=ids.hoseId and F.find(p,ids.hoseId);evidence.bodyProgress=true;evidence.duration=active.maxTime
     local row={type=active.Type,owner=owner(active),duration=active.maxTime,hoseId=hose and hose:getID()or false,hoseTagged=hose and hose:hasTag(ItemTag.SIPHON_GAS)or false,hoseSource=hose and(hose:getContainer()==p:getInventory()and'root'or hose:getContainer()==bag:getItemContainer()and'bag'or'other')or false,itemId=active.item and active.item:getID()or false,vehicleId=active.vehicle:getId(),part=active.part:getId(),tankStart=active.tankStart,tankTarget=active.tankTarget,itemStart=active.itemStart,itemTarget=active.itemTarget,source=item and(item:getContainer()==p:getInventory()and'root'or item:getContainer()==bag:getItemContainer()and'bag'or'other')or false,primary=p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()or false,secondary=p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false}
     if ids.station then
      row.fuelStation=Station.identity(active.fuelStation);row.pumpStart=active.pumpStart;row.pumpTarget=active.pumpTarget;row.lastProgress=active:getJobDelta();row.amountSent=active.amountSent;row.pumpFuel=active.fuelStation:getPipedFuelAmount();row.snapshot=F.snapshot(state)
      local operation=T.ActionQueueSettlement.operationState(active)
      if ids.editor then assert(operation and #operation.borrowings==0,'station body loan observation differs')else assert(not operation,'editor-off station unexpectedly owns settlement state')end
      row.borrowings=operation and operation.borrowings or false
     end
     evidence.body=row;evidence.bodies[bodySlots[active]]=row
     end
    end
   end
   if tail and q().current==tail and tail.action and tail:isStarted()and tail:getJobDelta()>0 then
    evidence.tailProgress=true;if not evidence.tailStart then evidence.tailStart={snapshot=F.snapshot(state),nativeBodies=#bodies};raw('TAIL_START',{case=ids.case,observation=evidence.tailStart})end
   end
   if not empty()then quiet=nil;return end;quiet=quiet or getTimestampMs();if getTimestampMs()-quiet<1200 then return end
   if ids.batch and not ids.device then assert(#bodies==2 and evidence.bodies[1]and evidence.bodies[2],'both stock continuation bodies must make real progress')end
   assert(evidence.bodyProgress and (ids.stop and evidence.interrupted or evidence.tailProgress),'actual fuel body/reader progress missing');raw('IDLE',{case=ids.case,snapshot=F.snapshot(state),evidence=evidence});phase='receipt';since=getTimestampMs();request('Verify')
  elseif phase=='receipt'then
   if not isClient()and not receipt then request('Verify')end;if not receipt then return end;local final=F.verify(state);if not final then return end
   local copy={};for k,v in pairs(receipt)do if k~='authority'then copy[k]=v end end;final.authority=nil
   if not F.same(final,copy)then assert(getTimestampMs()-since<5000,'authority/client fuel snapshot differs');return end
   evidence.after=final;evidence.authority=receipt;raw('EVIDENCE',evidence);previous=isClient()and state or authority
   index=index+1;if not config.cases[index]then raw('COMPLETE',{cases=config.cases});done=true;return end
   layout,ids,state,authority,receipt,placing,proof,evidence,body,tail,quiet,lastDiagnostic=nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil;seen={};bodies,bodySlots={},{};lastCurrent,lastFit=nil,nil;owners,ownerCount={},0;phase='layout';since=getTimestampMs()
  end
 end)
 if not ok then done=true;print('[QUEUE_TEST] FAIL vehicle-fuel-restoration '..tostring(error));raw('FAILED',{phase=phase,error=tostring(error),evidence=evidence or false,snapshot=state and F.snapshot(state)or false})end
end)
