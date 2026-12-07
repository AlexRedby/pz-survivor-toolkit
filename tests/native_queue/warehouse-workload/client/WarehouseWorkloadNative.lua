-- Observe native row-build counters and timed actions without replacing any
-- class methods, instance methods or InventoryRefresh's pane gate.
require 'TimedActions/ISInventoryTransferUtil'
require 'TimedActions/WalkToTimedAction'
local Proximity=require 'BetterContainers/Proximity'
local Model=require 'PZSurvivorToolkit/ManifestModel'
local InventoryCategory=require 'BetterContainers/Categorize/InventoryCategory'
local N={}
local methodNames={'new','start','waitToStart','update','perform','complete','stop','getDuration','isValid','isValidStart','onStartFunc','onCompleteFunc','onCancelFunc','onStartTarget','onCompleteTarget','onCancelTarget','addActionsFunction'}
local function sortedKeys(values)local out={};for id in pairs(values)do out[#out+1]=id end;table.sort(out);return out end
local function sameIds(a,b)if #a~=#b then return false end;for i,id in ipairs(a)do if id~=b[i]then return false end end;return true end
function N.queue(player)return ISTimedActionQueue.getTimedActionQueue(player)end
function N.idle(player)return #N.queue(player).queue==0 and not player:hasTimedActions()end
function N.ids(container)local out={};for i=0,container:getItems():size()-1 do out[#out+1]=container:getItems():get(i):getID()end;table.sort(out);return out end
local function nativeBuilds(pane)
 -- Both installed native pane implementations increment this only after an
 -- actual details rebuild (and reset above 10000). Sparse functional phases
 -- must remain below that reset boundary; a reset cannot pass a reopen gate.
 local value=pane.refreshContainerCount
 assert(type(value)=='number'and value>=0 and value<=10000,'native pane row-build counter unavailable')
 return value
end
function N.startObservation(player,phase)
 local run={player=player,phase=phase,records={},actions={},owned={}}
 for _,entry in ipairs(phase.items)do run.owned[entry.id]=true end
 nativeBuilds(getPlayerLoot(player:getPlayerNum()).inventoryPane)
 return run
end
local function endpoint(run,container)
 if container==run.player:getInventory()then return run.player:getUsername()end
 for i,c in ipairs(run.state.stores)do if c==container then return 'crate'..i end end
 return container and container:getType()or 'none'
end
function N.remember(run,action)
 if run.actions[action]then return end
 local record={type=action.Type,step=run.step,progressSamples=0,duration=action:getDuration(),methods={}}
 for _,key in ipairs(methodNames)do record.methods[key]=action[key]end
 if action.item then
  record.id=action.item:getID();record.ft=action.item:getFullType();record.source=endpoint(run,action.srcContainer);record.destination=endpoint(run,action.destContainer)
 end
 if action.craftRecipe then record.recipe=action.craftRecipe:getName()end
 run.actions[action]=record;run.records[#run.records+1]=record
end
local function preparation(run,action)
 local lease=run.craftPreparation;local q=N.queue(run.player)
 assert(lease and lease.command==action and run.step=='peer-craft'and run.phase==lease.phase
  and run.phase.phaseToken==lease.phaseToken and q==lease.queue and q.queue==lease.list
  and q.toolkitOperationGeneration==lease.generation,'foreign/stale warehouse preparation')
 local approach=PZSurvivorToolkit.ActionQueueApproach
 assert(approach==lease.approach and approach.isContainer==lease.predicate
  and lease.predicate(action,lease.source,run.player),'warehouse preparation callback/source changed')
 local token=lease.token;local transfer,craft=lease.transfer,lease.craft or lease.wait
 local commandIndex,transferIndex,craftIndex
 for index,queued in ipairs(q.queue)do
  if queued==action then assert(not commandIndex,'duplicate warehouse preparation');commandIndex=index
  elseif queued==transfer then assert(not transferIndex,'duplicate warehouse ingredient transfer');transferIndex=index
  elseif queued==craft then assert(not craftIndex,'duplicate warehouse handcraft');craftIndex=index end
 end
 assert(commandIndex and transferIndex and craftIndex and commandIndex<transferIndex and transferIndex<craftIndex,
  'warehouse preparation consumers removed/reordered')
 assert(type(token)=='table'and not token.toolkitCancelled and action.toolkitQueueOperation==token
  and transfer.toolkitQueueOperation==token and craft.toolkitQueueOperation==token,
  'warehouse preparation operation changed')
 assert(action.character==run.player and transfer.character==run.player and craft.character==run.player
  and run.state.stores[4]==lease.source and transfer.item==lease.input
  and lease.input:getID()==run.phase.craftInputId and lease.input:getFullType()=='Base.HotdogPack'
  and transfer.srcContainer==lease.source and transfer.destContainer==run.player:getInventory()
  and (lease.wait and craft.onCompleteFunc==lease.owner.onNCInputTransfersReady and craft.onCompleteArgs[1]==lease.owner
   or not lease.wait and craft.craftRecipe==run.recipe and craft.onStartTarget==lease.owner and craft.onCompleteTarget==lease.owner),
  'warehouse preparation consumer/input changed')
 local request=action.toolkitQueueCommand.snapshot
 assert(request==lease.request and request.args==lease.args and request.args.n==2
  and request.args[1]==lease.source and request.args[2]==lease.playerNum,
  'warehouse preparation arguments changed')
 for key in pairs(request.args)do assert(key=='n'or key==1 or key==2,'extra warehouse preparation argument')end
end
local function optionalReturn(run,action)
 local lease=run.craftReturn;local q=N.queue(run.player)
 assert(lease and lease.action==action and run.step=='peer-craft'and run.phase==lease.phase
  and run.phase.phaseToken==lease.phaseToken
  and q==lease.queue and q.queue==lease.list and q.toolkitOperationGeneration==lease.generation,
  'foreign/stale warehouse craft return')
 assert(type(lease.token)=='table'and not lease.token.toolkitCancelled and action.toolkitQueueOperation==lease.token
  and lease.craft.toolkitQueueOperation==lease.token,'warehouse craft return operation changed')
 assert(action.character==run.player,'warehouse craft return actor changed')
 assert(action.srcContainer==run.player:getInventory()
  and action.destContainer==run.state.stores[4]and action.destContainer==lease.source,'warehouse craft return route changed')
 assert(action.allowMissingItems==true,'warehouse craft return missing-item policy changed')
 local pickup=lease.pickup
 local pickupQueued=false;for _,queued in ipairs(q.queue)do if queued==pickup then pickupQueued=true end end
 local completedPickup=not pickupQueued and #lease.groups==0 and pickup.item==lease.input
 assert(pickup.toolkitQueueOperation==lease.token and pickup.character==run.player
  and pickup.srcContainer==lease.source and pickup.destContainer==run.player:getInventory()
  and pickup.queueList==lease.groups and(#lease.groups==1 and lease.groups[1]==lease.group
   or #lease.groups==0 and not pickupQueued)
  and lease.group.items==lease.items and #lease.items==1 and lease.items[1]==lease.input,
  'warehouse craft pickup binding changed')
 if action.item~=lease.accepted then
  -- Native ActionManager replaces top-level InventoryItem fields by ID when
  -- the MP pickup replica arrives. It leaves the nested queueList/return list
  -- untouched. Accept that one observed physical transition, never ID alone.
  local item=action.item;local root=run.player:getInventory()
  assert(not lease.remapped and(item==pickup.item or completedPickup)and item:getID()==run.phase.craftInputId
   and item:getFullType()=='Base.HotdogPack'and item:getContainer()==root
   and root:getItemById(run.phase.craftInputId)==item and not lease.source:getItemById(run.phase.craftInputId),
   'warehouse craft return replica is not the exact received pickup')
  lease.accepted=item;lease.remapped=true
 end
 -- perform() drains the group and assigns its original item back to pickup.item
 -- before removing the completed pickup; the pending return keeps the replica.
 assert(action.item==lease.accepted and(pickup.item==lease.accepted or completedPickup)and action.item:getID()==run.phase.craftInputId
  and action.item:getFullType()=='Base.HotdogPack','warehouse craft return item changed')
 local craftIndex,returnIndex
 for index,queued in ipairs(q.queue)do
  if queued==lease.craft then craftIndex=index elseif queued==action then returnIndex=index end
 end
 assert(returnIndex and(not craftIndex or craftIndex<returnIndex),'warehouse craft return reordered before craft')
 assert(type(lease.returns)=='table'and lease.owner.returnToContainer==lease.returns and #lease.returns==1 and lease.returns[1]==lease.input
  and lease.craft.craftRecipe==run.recipe and lease.craft.onStartTarget==lease.owner
  and lease.craft.onCompleteTarget==lease.owner,'warehouse craft return consumer changed')
end
-- Neat's transfer mode creates the handcraft only in the native wait callback.
-- Observe that lifecycle without replacing the callback or synthesizing its action.
local function neatContinuation(run,q)
 local lease=run.neatContinuation
 if not lease or run.step~='peer-craft'then return end
 local owner=lease.owner;local root=run.player:getInventory()
 assert(q==lease.queue and q.queue==lease.list and q.toolkitOperationGeneration==lease.generation
  and run.phase.phaseToken==lease.phaseToken and run.phase.craftInputId==lease.input:getID()
  and run.state.stores[4]==lease.source and getmetatable(owner)==lease.class and owner.logic==lease.logic
  and owner.player==run.player,'foreign/stale Neat warehouse continuation')
 for name,callback in pairs(lease.callbacks)do
  assert(lease.class[name]==callback and owner[name]==callback,'Neat warehouse owner callback changed: '..name)
 end
 local pickupQueued=false
 for _,action in ipairs(q.queue)do if action==lease.pickup then pickupQueued=true end end
 for _,action in ipairs(q.queue)do
  if action.Type=='NC_InputTransferWait'then
   assert(not lease.craft and action.character==run.player and getmetatable(action)==lease.waitClass
    and action:getDuration()==1 and action.onCompleteFunc==lease.callbacks.onNCInputTransfersReady
    and type(action.onCompleteArgs)=='table'and action.onCompleteArgs[1]==owner,
    'foreign Neat warehouse input barrier')
   for key in pairs(action.onCompleteArgs)do assert(key==1,'extra Neat warehouse barrier argument')end
   if not lease.barriers[action] then
    run.craftDispatch.waitCount=run.craftDispatch.waitCount+1
    assert(run.craftDispatch.waitCount<=61,'excess Neat warehouse confirmation barriers')
    lease.barriers[action]={producer='neat.input-transfer',inputId=run.phase.craftInputId,source='crate4',
     ownerBound=true,callbackBound=true,selectedInputBound=true}
   end
  elseif action.Type=='ISInventoryTransferAction'and action.srcContainer==lease.source then
   assert(action==lease.pickup and action.character==run.player and action.destContainer==root
    and action.toolkitQueueOperation==lease.token,'Neat warehouse pickup changed')
   if action.item~=lease.input then
    assert(action.item:getID()==run.phase.craftInputId and action.item:getFullType()=='Base.HotdogPack'
     and action.item:getContainer()==root and root:getItemById(run.phase.craftInputId)==action.item
     and not lease.source:getItemById(run.phase.craftInputId),'Neat warehouse pickup replica unconfirmed')
    assert(not lease.received or lease.received==action.item,'Neat warehouse pickup replica replaced')
    lease.received=action.item
   end
  elseif action.Type=='ISHandcraftAction'then
   assert(not pickupQueued and (not lease.craft or lease.craft==action),'Neat warehouse handcraft duplicated/before pickup')
   assert(action.character==run.player and action.craftRecipe==run.recipe and action:getDuration()==run.craftDispatch.nativeDuration
    and action.onStartTarget==owner and action.onCompleteTarget==owner and action.onCancelTarget==owner
    and action.onStartFunc==lease.callbacks.onHandcraftActionStart
    and action.onCompleteFunc==lease.callbacks.onHandcraftActionComplete
    and action.onCancelFunc==lease.callbacks.onHandcraftActionCancelled,'Neat warehouse handcraft callback/recipe changed')
   local selected=action.manualInputs
   assert(type(selected)=='table','Neat warehouse handcraft concrete input missing')
   local count=0;local material
   for index,items in pairs(selected)do
    assert(index==lease.inputIndex,'Neat warehouse handcraft input script changed')
    assert(items:size()==1,'Neat warehouse handcraft material count changed');count=count+1;material=items:get(0)
   end
   assert(count==1 and material and material:getID()==run.phase.craftInputId
    and material:getFullType()=='Base.HotdogPack','Neat warehouse handcraft selected another input')
   if not lease.craft then
    assert(root:getItemById(run.phase.craftInputId)==material and material:getContainer()==root
     and not lease.source:getItemById(run.phase.craftInputId)
     and (not lease.received or lease.received==material),'Neat warehouse handcraft input is not the physical received replica')
    lease.craft=action;lease.received=material;lease.manualInputs=selected;lease.craftToken=action.toolkitQueueOperation
    N.remember(run,action)
    run.actions[action].continuation={producer='neat.input-transfer',inputId=run.phase.craftInputId,
     source='crate4',destination=run.player:getUsername(),ownerBound=true,callbackBound=true,
     selectedInputBound=true,replicaBound=true}
   end
   assert(action.manualInputs==lease.manualInputs and material==lease.received
    and action.toolkitQueueOperation==lease.craftToken,'Neat warehouse handcraft binding changed')
  end
 end
end
function N.observe(run)
 local q=N.queue(run.player)
 neatContinuation(run,q)
 for _,action in ipairs(q.queue)do
  if action.Type=='ISInventoryTransferAction'then
   assert(action.item and run.owned[action.item:getID()],'native warehouse action selected an unowned item');N.remember(run,action)
   if run.step=='peer-craft'and action.srcContainer==run.player:getInventory()then
    optionalReturn(run,action)
    run.actions[action].optionalReturn={source=run.player:getUsername(),destination='crate4',inputId=run.phase.craftInputId,
     nativeReturnList=true,operationBound=true,allowMissingItems=true}
   end
  elseif action.Type=='ISHandcraftAction'then
   assert(action.craftRecipe==run.recipe,'native warehouse action selected another recipe');N.remember(run,action)
  elseif action.Type=='ISQueueActionsAction'then
   preparation(run,action);N.remember(run,action)
   local record=run.actions[action]
   record.preparation={producer='toolkit.approach',source='crate4',inputId=run.phase.craftInputId,
    operationBound=true,callbackBound=true}
  elseif action.Type=='NC_InputTransferWait'then
   assert(run.neatContinuation and run.step=='peer-craft'and run.neatContinuation.barriers[action],'unbound Neat warehouse input barrier')
   N.remember(run,action);run.actions[action].inputBarrier=run.neatContinuation.barriers[action]
  elseif action.Type=='ISWalkToTimedAction'then N.remember(run,action)
  else error('unexpected native warehouse timed action: '..tostring(action.Type))end
 end
 for action,record in pairs(run.actions)do
  for _,key in ipairs(methodNames)do assert(action[key]==record.methods[key],'native warehouse action callback changed: '..key)end
  if q.current==action and action:isStarted()then
   record.started=true;if action:getJobDelta()>0 then record.progressSamples=record.progressSamples+1 end
   if action.transactionId and action.transactionId~=0 then
    record.transactionId=action.transactionId;local duration=getItemTransactionDuration(action.transactionId)
    if duration>0 then record.transactionDuration=duration end
   end
  end
 end
end
function N.actionProof(run)
 N.observe(run)
 if run.neatContinuation and run.step=='peer-craft'then assert(run.neatContinuation.craft,'Neat warehouse barrier never produced a handcraft')end
 local out={};for _,record in ipairs(run.records)do
  local value={};for key,v in pairs(record)do if key~='methods'then value[key]=v end end
  value.sourceMethodsUnchanged=true;out[#out+1]=value
 end;return out
end
function N.walk(run,x,y,z)
 local square=assert(getCell():getGridSquare(x,y,z),'native walk square unavailable')
 assert(square:canStand()and square:isFree(false),'native warehouse aisle blocked')
 local action=ISWalkToTimedAction:new(run.player,square);ISTimedActionQueue.add(action);N.remember(run,action);return action
end
function N.transfer(run,id,from,to)
 local item=assert(from:getItemById(id),'native source identity missing')
 assert(run.owned[id]and item:getContainer()==from,'native transfer selected a foreign identity')
 local physical=from==run.player:getInventory()and to or from;local object=physical:getParent()
 assert(object and luautils.walkAdj(run.player,object:getSquare()),'native transfer approach failed')
 local action=assert(ISInventoryTransferUtil.newInventoryTransferAction(run.player,item,from,to,nil))
 action:setAllowMissingItems(false);ISTimedActionQueue.add(action);N.remember(run,action);return action
end
function N.craft(run)
 assert(N.idle(run.player),'native craft dispatch requires an idle queue')
 local player=run.player;local num=player:getPlayerNum();local input=assert(run.state.stores[4]:getItemById(run.phase.craftInputId))
 assert(input:getFullType()=='Base.HotdogPack','native crafting input changed')
 local old=ISEntityUI.GetWindowInstance(num,'HandcraftWindow')
 assert(not old,'unrelated native craft window already exists')
 local recipe=assert(getScriptManager():getCraftRecipe('OpenHotdogPack'));run.recipe=recipe
 assert(recipe:getInputs():size()==1,'native OpenHotdogPack input contract changed')
 ISEntityUI.OpenHandcraftWindow(player,nil,nil,true,recipe)
 local window=assert(ISEntityUI.GetWindowInstance(num,'HandcraftWindow'));run.craftWindow=window
 local panel=assert(window.HandCraftPanel or window.handCraftPanel);local logic=panel.logic
 local containers=ISInventoryPaneContextMenu.getContainers(player);local found=false
 for i=0,containers:size()-1 do if containers:get(i)==run.state.stores[4]then found=true end end
 assert(found,'native material collection omitted the exact shared craft crate')
 logic:setContainers(containers);logic:setRecipe(recipe);logic:setManualSelectInputs(true);logic:clearManualInputs()
 local selected=ArrayList.new();selected:add(input)
 assert(logic:setManualInputsFor(recipe:getInputs():get(0),selected),'native material selection rejected the exact HotdogPack')
 assert(logic:canPerformCurrentRecipe(),'native OpenHotdogPack eligibility failed')
 local materials=logic:getRecipeData():getAllInputItems();local selectedId=false
 for i=0,materials:size()-1 do if materials:get(i):getID()==run.phase.craftInputId then selectedId=true end end
 assert(selectedId,'native recipe data omitted the declared input ID')
 local owner=panel.craftActionPanel or panel.recipePanel and panel.recipePanel.craftControl
 assert(owner,'installed native craft control absent')
 local controlType,button,callback
 if NC_CraftActionPanel and getmetatable(owner)==NC_CraftActionPanel then
  controlType='NC_CraftActionPanel';button=owner.craftButton;callback=NC_CraftActionPanel.onCraftButtonClick
 elseif ISWidgetHandCraftControl and getmetatable(owner)==ISWidgetHandCraftControl then
  controlType='ISWidgetHandCraftControl';button=owner.buttonCraft;callback=ISWidgetHandCraftControl.onButtonClick
 else error('unsupported installed craft control')end
 assert(button and button.target==owner and type(callback)=='function'and button.onclick==callback
  and owner[controlType=='NC_CraftActionPanel'and'onCraftButtonClick'or'onButtonClick']==callback,'installed craft button binding differs')
 if controlType=='NC_CraftActionPanel'then owner.quantityInput:setText('1');owner:updateCraftAction()
 else owner:setCraftQuantity(1);owner:prerender()end
 assert(not player:isTimedActionInstant(),'native action timing is instant')
 run.craftDispatch={inputId=input:getID(),source='crate4',nativeMaterials=true,recipe='OpenHotdogPack',outputType='Base.Hotdog_single',outputCount=4,recipeTime=recipe:getTime(player),nativeDuration=recipe:getTime(player)*5,controlType=controlType,callbackBound=true,callback=tostring(button.onclick)}
 button:forceClick()
 -- Vanilla collects this exact ingredient before crafting. Toolkit defers the
 -- native container approach in the same synchronous button operation. Neat
 -- transfer mode defers handcraft creation until its native input barrier.
 local q=N.queue(player);local command
 run.craftPreparation=nil;run.craftReturn=nil;run.neatContinuation=nil;run.craftDispatch.preparationCount=0;run.craftDispatch.returnCount=0
 for _,action in ipairs(q.queue)do if action.Type=='ISQueueActionsAction'then
  assert(not command,'multiple warehouse preparation commands');command=action
 end end
 local barrier=q.queue[#q.queue]
 local delayed=controlType=='NC_CraftActionPanel'and barrier and barrier.Type=='NC_InputTransferWait'
 if delayed then
  local pickup=q.queue[command and 2 or 1]
  assert(#q.queue==(command and 3 or 2)and pickup.Type=='ISInventoryTransferAction'
   and pickup.item==input and pickup.srcContainer==run.state.stores[4]and pickup.destContainer==player:getInventory(),
   'unsupported Neat warehouse transfer/barrier sequence')
  local callbacks={}
  for _,name in ipairs({'onNCInputTransfersReady','onHandcraftActionStart','onHandcraftActionComplete','onHandcraftActionCancelled'})do
   assert(type(NC_CraftActionPanel[name])=='function'and owner[name]==NC_CraftActionPanel[name],'Neat warehouse callback absent/changed')
   callbacks[name]=NC_CraftActionPanel[name]
  end
  local snapshot=owner.ncIterationInputs;local selected=snapshot and snapshot[1]and snapshot[1].items
  assert(snapshot and #snapshot==1 and snapshot[1].script==recipe:getInputs():get(0)and selected and #selected==1 and selected[1].item==input
   and selected[1].id==input:getID()and owner.ncPendingTransferIds and #owner.ncPendingTransferIds==1
   and owner.ncPendingTransferIds[1]==input:getID(),'Neat warehouse iteration lost the exact selected input')
  run.neatContinuation={barriers={},inputIndex=recipe:getIndexForIO(recipe:getInputs():get(0)),owner=owner,class=NC_CraftActionPanel,logic=logic,callbacks=callbacks,
   pickup=pickup,input=input,source=run.state.stores[4],phaseToken=run.phase.phaseToken,
   queue=q,list=q.queue,generation=q.toolkitOperationGeneration,token=pickup.toolkitQueueOperation,waitClass=getmetatable(barrier)}
  run.craftDispatch.inputLifecycle='transfer-wait';run.craftDispatch.waitCount=0
 end
 if command then
  local transfer,craft=q.queue[2],q.queue[3]
  local shape={};for _,action in ipairs(q.queue)do shape[#shape+1]=tostring(action.Type)end
  assert((controlType=='ISWidgetHandCraftControl'and (#q.queue==3 or #q.queue==4)and craft.Type=='ISHandcraftAction'
   or delayed and #q.queue==3 and craft==barrier)and q.queue[1]==command and transfer.Type=='ISInventoryTransferAction',
   'unsupported warehouse preparation sequence: '..controlType..' '..table.concat(shape,','))
  local approach=assert(PZSurvivorToolkit.ActionQueueApproach,'warehouse approach contract absent')
  local request=assert(command.toolkitQueueCommand and command.toolkitQueueCommand.snapshot,'foreign warehouse preparation')
  run.craftPreparation={command=command,transfer=transfer,craft=not delayed and craft or nil,wait=delayed and barrier or nil,owner=owner,input=input,source=run.state.stores[4],
   phase=run.phase,phaseToken=run.phase.phaseToken,queue=q,list=q.queue,generation=q.toolkitOperationGeneration,
   token=craft.toolkitQueueOperation,approach=approach,predicate=approach.isContainer,
   request=request,args=request.args,playerNum=num}
  preparation(run,command);run.craftDispatch.preparationCount=1
 end
 local offset=command and 1 or 0;local returned=q.queue[offset+3]
 if returned and returned.Type=='ISInventoryTransferAction'then
  local craft=q.queue[offset+2]
  assert(controlType=='ISWidgetHandCraftControl'and #q.queue==offset+3 and craft.Type=='ISHandcraftAction',
   'unsupported warehouse optional return sequence')
  local pickup=q.queue[offset+1];local groups=assert(pickup.queueList,'native craft pickup queue list missing')
  local group=assert(groups[1],'native craft pickup group missing')
  run.craftReturn={action=returned,craft=craft,owner=owner,returns=owner.returnToContainer,input=input,accepted=input,
   pickup=pickup,groups=groups,group=group,items=group.items,source=run.state.stores[4],
   phase=run.phase,phaseToken=run.phase.phaseToken,queue=q,list=q.queue,generation=q.toolkitOperationGeneration,token=craft.toolkitQueueOperation}
  optionalReturn(run,returned);run.craftDispatch.returnCount=1
 end
 N.observe(run)
 local count=0;for action,record in pairs(run.actions)do if record.step==run.step and action.Type=='ISHandcraftAction'then
  count=count+1;assert(action.craftRecipe==recipe and action:getDuration()==recipe:getTime(player)*5,'native OpenHotdogPack duration/recipe changed')
  assert(action.onStartTarget==owner and action.onCompleteTarget==owner,'native craft callback owner changed')
 end end
 assert(delayed and count==0 or not delayed and count==1,'native craft button did not queue exactly one handcraft action')
end
function N.closeCraft(run)
 if not run.craftWindow then return end
 assert(N.idle(run.player),'native craft actions still running')
 local window=run.craftWindow
 if window.close then window:close()elseif window.onClose then window:onClose()else error('native craft window has no close callback')end
 run.craftWindow=nil
end
function N.aggregate(player)
 return Proximity.GetItemContainer(player:getPlayerNum())
end
function N.selectAggregate(player)
 local loot=getPlayerLoot(player:getPlayerNum());local target=N.aggregate(player)
 for _,button in ipairs(loot.backpacks or {})do if button.inventory==target then loot:onBackpackClick(button);return loot end end
 return nil
end
function N.hidden(run)
 local loot=getPlayerLoot(run.player:getPlayerNum());local pane=loot.inventoryPane;local state=loot.toolkitRefreshState or {}
 return {visible=loot:getIsVisible(),rowsPending=state.rowsPending==true,countPending=state.countPending==true,tooltipsPending=state.tooltipsPending==true,
  nativeBuilds=nativeBuilds(pane),nativeRefreshCount=nativeBuilds(pane),rawAggregateIds=N.ids(N.aggregate(run.player)),selectedContainerIds=N.ids(pane.inventory)}
end
function N.hide(run)
 local loot=getPlayerLoot(run.player:getPlayerNum());local pane=loot.inventoryPane
 pane.selected={};pane.firstSelect=nil;pane.doController=nil;pane.joyfocus=nil;loot.joyfocus=nil;loot.mouseOverButton=nil
 loot:setVisible(false);loot:refreshBackpacks()
 local snapshot=N.hidden(run)
 assert(not snapshot.visible and snapshot.rowsPending,'hidden native details did not enter deferred state');return snapshot
end
local function reopenButton(loot,target)
 local button
 for _,entry in ipairs(loot.backpacks or {})do if entry.inventory==target then assert(not button,'duplicate native reopen target button');button=entry end end
 assert(button and button.target==loot and type(button.onclick)=='function','intended native reopen target button unavailable')
 return button
end
local function holdDeadline(loot)
 if not loot.forceSelectedContainer then return nil end
 local value=loot.forceSelectedContainerTime
 assert(type(value)=='number'and value==value and value>-math.huge and value<math.huge,'native transfer container hold deadline unavailable')
 return value
end
function N.reopenReady(run)
 local loot=getPlayerLoot(run.player:getPlayerNum())
 local deadline=holdDeadline(loot)
 local target=run.phase.transferMethod and run.state.stores[3]or run.step=='hidden-loot'and run.state.stores[5]or N.aggregate(run.player)
 -- Transfer actions hold their physical container while turning. Native
 -- refreshBackpacks honours that hold even after an explicit button click.
 -- Wait hidden for natural expiry instead of cancelling the native hold.
 return not deadline or loot.forceSelectedContainer==target or deadline<=getTimestampMs()
end
function N.reopen(run,preOpen)
 -- Preserve the raw hidden cache observation before visibility/click can run
 -- discovery. Remote physical replicas can legitimately precede this UI cache.
 local observed=N.aggregateObservation(run)
 assert(preOpen and preOpen.nativeAggregate and preOpen.fresh==observed.fresh
  and sameIds(preOpen.actualIds,observed.actualIds)and sameIds(preOpen.expectedIds,observed.expectedIds)
  and sameIds(preOpen.discoveredSlots,observed.discoveredSlots),'pre-open native aggregate observation missing or changed')
 assert(N.reopenReady(run),'native reopen still held by a transfer container')
 local loot=getPlayerLoot(run.player:getPlayerNum());local before=N.hidden(run);loot:setVisible(true)
 local selectedKind=run.phase.transferMethod and'crate3'or run.step=='hidden-loot'and'crate5'or'aggregate'
 local target=selectedKind=='crate3'and run.state.stores[3]or selectedKind=='crate5'and run.state.stores[5]or N.aggregate(run.player);local button=reopenButton(loot,target)
 local callback=button.onclick;callback(button.target,button)
 -- Native selectContainer refreshes backpacks: the pool can rebind this button
 -- to another inventory, and BC installs a fresh onclick closure per rebuild.
 -- Validate the live target binding rather than retaining the old UI object's
 -- lifetime as part of the selection contract.
 reopenButton(loot,target)
 assert(loot.inventory==target and loot.inventoryPane.inventory==target,'native reopen selected another container')
 local postProof=assert(N.aggregateProof(run),'native reopened aggregate differs from physical discovered containers')
 local pane=loot.inventoryPane;local pending=loot.toolkitRefreshState
 assert(not pending or not pending.rowsPending and not pending.countPending and not pending.tooltipsPending,'native reopen left pending presentation')
 local physical={};for i=0,pane.inventory:getItems():size()-1 do local item=pane.inventory:getItems():get(i);physical[item:getID()]=item end
 local rows={};local groups={}
 for _,group in ipairs(pane.itemslist or {})do local groupIds,itemCategories={},{};local seen={};local rawCategory,expectedGroupCategory
  for _,item in ipairs(group.items or {})do
   local id=item:getID();assert(physical[id]and item==physical[id],'reopened native row contains a stale/foreign physical item')
   if not seen[id]then
    seen[id]=true;assert(not rows[id],'reopened native row duplicates an item across groups');rows[id]=true;groupIds[#groupIds+1]=id
    local meta=assert(Model.item(item));local raw=item:getDisplayCategory()or item:getCategory();local resolved=InventoryCategory.get(item)
    local detail=' id='..tostring(id)..' type='..tostring(item:getFullType())..' group='..tostring(group.name)
     ..' observedGroup='..tostring(group.cat)..' displayCategory='..tostring(item:getDisplayCategory())..' nativeCategory='..tostring(item:getCategory())
     ..' modelCategory='..tostring(meta.cat)..' resolvedCategory='..tostring(resolved)
    -- BC's row decorator owns its sorting/compatibility category independently
    -- of the physical item's raw display-category identity.
    assert(meta.cat==raw,'reopened model/native category differs'..detail)
    assert(group.cat==resolved,'reopened native group category differs'..detail)
    assert(rawCategory==nil or rawCategory==raw,'reopened native group mixes raw categories'..detail)
    assert(expectedGroupCategory==nil or expectedGroupCategory==resolved,'reopened native group mixes resolved categories'..detail)
    rawCategory=raw;expectedGroupCategory=resolved
    itemCategories[#itemCategories+1]={id=id,rawCategory=raw,modelCategory=meta.cat,resolvedCategory=resolved}
   end
  end
  assert(group.count==#groupIds+1,'reopened native stack count differs')
  if group.realCount~=nil then assert(group.realCount==#groupIds,'reopened CleanUI physical stack count differs')end
  table.sort(groupIds);table.sort(itemCategories,function(a,b)return a.id<b.id end)
  groups[#groups+1]={name=group.name,category=rawCategory,groupCategory=group.cat,expectedGroupCategory=expectedGroupCategory,
   rawLocalizedCategory=rawCategory and getText('IGUI_ItemCat_'..rawCategory),itemCategories=itemCategories,ids=groupIds,count=#groupIds,nativeCount=group.count,realCount=group.realCount}
 end
 local expected=N.ids(pane.inventory);local actual=sortedKeys(rows)
 assert(sameIds(actual,expected),'native reopened row IDs/count differ from live selected inventory')
 local count=luautils.countItemsRecursive({luautils.findRootInventory(pane.inventory)})
 assert(loot.totalItems==count,'native reopened title count differs')
 if before.rowsPending then assert(nativeBuilds(pane)>before.nativeBuilds,'native reopen did not run the installed class row builder')end
 return {nativeRows=true,selectedBound=true,selectedKind=selectedKind,rowIds=actual,containerIds=expected,totalItems=loot.totalItems,expectedTotal=count,groups=groups,before=before,after=N.hidden(run)},postProof
end
function N.diagnostics(run)
 local loot=getPlayerLoot(run.player:getPlayerNum());local pane=loot.inventoryPane;local refresh=loot.toolkitRefreshState or {}
 local deadline=holdDeadline(loot)
 local row={nativeRefreshCount=nativeBuilds(pane),visible=loot:getIsVisible(),rowsPending=refresh.rowsPending==true,
  countPending=refresh.countPending==true,tooltipsPending=refresh.tooltipsPending==true,
  selectedType=pane.inventory and pane.inventory:getType(),selectedIds=pane.inventory and N.ids(pane.inventory)or {},
  aggregateIds=N.ids(N.aggregate(run.player)),paneClass=tostring(getmetatable(pane).Type),
  forceSelectedType=loot.forceSelectedContainer and loot.forceSelectedContainer:getType(),
  forceSelectedIds=loot.forceSelectedContainer and N.ids(loot.forceSelectedContainer)or {},
  forceSelectedRemainingMs=deadline and math.max(0,deadline-getTimestampMs())or 0,
  classRefresh=tostring(getmetatable(pane).refreshContainer),paneRefresh=tostring(pane.refreshContainer),buttons={}}
 for i,button in ipairs(loot.backpacks or {})do local container=button.inventory;local slot
  for j,owned in ipairs(run.state.stores)do if container==owned then slot=j end end
  row.buttons[#row.buttons+1]={index=i,type=container and container:getType(),ownedSlot=slot,itemIds=container and N.ids(container)or {}}
 end
 return row
end
local function observeAggregate(run)
 local loot=getPlayerLoot(run.player:getPlayerNum());local physical={};local slots={};local expected={}
 for _,button in ipairs(loot.backpacks or {})do
  for i,container in ipairs(run.state.stores)do if button.inventory==container and not physical[container]then
   physical[container]=true;slots[#slots+1]=i
   for j=0,container:getItems():size()-1 do expected[container:getItems():get(j):getID()]=true end
  end end
 end
 local aggregate=N.aggregate(run.player);local actual=N.ids(aggregate);local expectedIds=sortedKeys(expected)
 table.sort(slots)
 return {nativeAggregate=true,actualIds=actual,expectedIds=expectedIds,discoveredSlots=slots,fresh=sameIds(actual,expectedIds)},physical
end
function N.aggregateObservation(run)
 local observation=observeAggregate(run);return observation
end
function N.aggregateProof(run)
 local observation,physical=observeAggregate(run)
 if not observation.fresh then return nil end
 local aggregate=N.aggregate(run.player)
 local identities={}
 for i=0,aggregate:getItems():size()-1 do local item=aggregate:getItems():get(i);local id=item:getID()
  assert(physical[item:getContainer()],'native aggregate item lost its physical discovered source')
  local meta=assert(Model.item(item));identities[#identities+1]={id=id,key=meta.key,cat=meta.cat}
 end
 table.sort(identities,function(a,b)return a.id<b.id end)
 observation.identities=identities;return observation
end
function N.quick(run)
 local loot=getPlayerLoot(run.player:getPlayerNum());assert(not loot:getIsVisible(),'quick transfer requires the observer loot page hidden')
 assert(loot.inventoryPane.inventory==run.state.stores[5],'hidden quick transfer lost its physical crate binding')
 local button,callback
 if run.phase.mode=='clean'then
  button=assert(loot.transferByNameButton,'installed CleanUI quick-transfer button missing');callback='ISInventoryPage.onTransferByNameClick'
  assert(button.target==loot and button.onclick==loot.onTransferByNameClick,'installed CleanUI quick-transfer callback differs')
 else
  button=assert(loot.lootAll,'installed vanilla Loot All button missing');callback='ISInventoryPage.lootAll'
  assert(button.target==loot and button.onclick==getmetatable(loot).lootAll,'installed vanilla Loot All callback differs')
 end
 local before=N.hidden(run);button.onclick(button.target,button);assert(not loot:getIsVisible(),'quick transfer exposed loot page')
 N.observe(run);local count=0
 for action,record in pairs(run.actions)do if record.step=='hidden-loot'and action.Type=='ISInventoryTransferAction'then
  assert(action.item:getID()==run.phase.quickId and action.srcContainer==run.state.stores[5]and action.destContainer==run.player:getInventory(),'hidden quick transfer selected wrong identity/endpoint');count=count+1
 end end
 assert(count==1,'installed hidden quick callback did not queue one exact item')
 return {callback=callback,installedButton=true,hiddenBefore=not before.visible,hiddenAfter=not loot:getIsVisible(),id=run.phase.quickId,source='crate5',destination='client1'}
end
N.sameIds=sameIds
return N
