local M={}
local Placement=require 'QueueNeatPlacement'
local World=require 'QueueNeatWorldSource'
local run
function M.isFixedCase(case)return case=='neat-move-active-fixed-world-tool'end
function M.isMoveCase(case)return M.isFixedCase(case)or case=='neat-move-active-return'or case=='neat-move-active-return-tail'or Placement.activeMovingCase(case)end
function M.isCase(case)return case=='neat-keep-tool-return'or M.isMoveCase(case)or Placement.activeCase(case)end
function M.reset()run=nil end
local function boundary()return {starts=0,performBegin=0,performFinish=0,stopBegin=0,stopFinish=0,succeeded=true}end
function M.start(player,state,ids,owner)
 assert(not run,'duplicate Neat keep return dispatch')
 assert(not owner.outputDestination or owner.outputDestination.mode=='inventory','Neat keep return output destination differs')
 local proof={outputMode='inventory',transfers={},order={}}
 if Placement.activeCase(ids.case)then
  if not M.isMoveCase(ids.case)then proof.readerTrace=boundary()end
  if isClient()then proof.outcomeTrace={}end
 end
 run={player=player,state=state,ids=ids,owner=owner,proof=proof,records={},moving=M.isMoveCase(ids.case),placed=Placement.activeCase(ids.case)}
 if M.isFixedCase(ids.case)then
  run.fixedSquare=player:getCurrentSquare()
  proof.position={sameTile=true,walkingStarts=0}
 end
 for i,meta in ipairs(ids.toolMeta)do
  local transfer={id=meta.id,pickup=boundary(),putback=boundary()}
  if run.fixedSquare then transfer.storage=ids.worldSources[i]else transfer.bag=ids.bags[i]end
  proof.transfers[i]=transfer
 end
end
local function record(action)
 if not run then return end
 local existing=run.records[action];if existing then return existing end
 if(action.Type~='ISInventoryTransferAction'and not(run.placed and action.Type=='NC_ReturnPlacedItemAction'))or not action.item then return end
 for i,meta in ipairs(run.ids.toolMeta)do if meta.id==action.item:getID()then
  local root=run.state.root
  local destination=run.fixedSquare and assert(World.fixed(run.ids.worldSources[i],run.player))
   or assert(root:getItemById(run.ids.bags[i])):getItemContainer()
  local source=run.placed and i==1 and ISInventoryPage.GetFloorContainer(run.player:getPlayerNum())or destination
  local role=run.placed and i==1 and action.Type=='NC_ReturnPlacedItemAction'and 'putback'
   or action.srcContainer==source and action.destContainer==root and 'pickup'
   or action.srcContainer==root and action.destContainer==destination and 'putback'
  assert(role,'Neat keep transfer escaped exact former endpoints')
  local trace=run.proof.transfers[i][role]
  if trace.seen and run.moving and role=='putback'and run.firstAction and meta.id==run.proof.first.id then
   assert((not isClient()or run.placed and PZSurvivorToolkit.ActionQueueAcknowledgements.observe(run.firstAction,run.ack)=='canceled')
    and action~=run.firstAction and trace.stopFinish==1 and trace.performBegin==0,
    'Neat move retried an unsafe or already performed native return')
   local entry=run.proof.transfers[i]
   assert(not entry.redispatch,'Neat move redispatched the stock return more than once')
   trace=boundary();entry.redispatch=trace
   run.proof.redispatch={freshAction=action~=run.firstAction,
    readerCompleted=run.proof.reading.trace.performFinish==1}
   assert(run.proof.redispatch.readerCompleted,'Neat moved placement re-admitted before the independent reader completed')
   if run.volume then run.proof.redispatch.volumeCompleted=run.proof.volume.trace.performFinish==1 end
  end
  assert(not trace.seen,'Neat keep transfer was recreated or retried')
  trace.seen=true
  existing={trace=trace,role=role,id=meta.id,bag=not run.fixedSquare and run.ids.bags[i]or nil,
   storage=run.fixedSquare and run.ids.worldSources[i]or nil,action=action,
   redispatch=trace==run.proof.transfers[i].redispatch}
  run.records[action]=existing
  return existing
 end end
end
function M.isPlacedRedispatch(prior,action)
 if not run or not run.placed or not run.moving or run.firstAction~=prior then return false end
 local entry=record(action)
 return entry and entry.redispatch==true
end
function M.serverState(value)
 if not run or not run.placed or not isClient()or value.kind~='NC_ReturnPlacedItemAction'then return false end
 local action=run.firstAction or ISTimedActionQueue.getTimedActionQueue(run.player).current
 local redispatch
 if action and value.transaction~=action.toolkitNativeTransaction then
  for candidate,entry in pairs(run.records)do
   if entry.redispatch and candidate.toolkitNativeTransaction==value.transaction then action=candidate;redispatch=true;break end
  end
 end
 if not action or action.Type~='NC_ReturnPlacedItemAction'or action.item:getID()~=run.ids.placement.id
  or value.player~=run.ids.playerId or value.transaction~=action.toolkitNativeTransaction
  or value.kind~=action.toolkitNativeKind then return false end
 local row={protocol=value.protocol,player=value.player,transaction=value.transaction,kind=value.kind,
  token=value.token,state=value.state}
 local trace=run.proof.outcomeTrace
 if redispatch then
  assert(PZSurvivorToolkit.ActionQueueAcknowledgements.observe(run.firstAction,run.ack)=='canceled',
   'Neat Host redispatch preceded its authoritative cancellation')
  run.proof.redispatchStates=run.proof.redispatchStates or {};trace=run.proof.redispatchStates
 end
 trace[#trace+1]=row
 print('[CRAFT_UI_TEST] PLACED_OUTCOME '..require('QueueHealthEvents').encode({case=run.ids.case,receipt=row}))
 return true
end
function M.event(action,stage,succeeded)
 if not run then return end
 if run.fixedSquare then
  local position=run.proof.position
  position.sameTile=position.sameTile and run.player:getCurrentSquare()==run.fixedSquare
  if stage=='starts'and(action.Type=='ISWalkToTimedAction'or action.Type=='ISPathFindAction'or action.Type=='ISWalkToTimedActionF')then
   position.walkingStarts=position.walkingStarts+1
  end
 end
 if run.volume then
  local proof=run.proof.volume
  proof.sameTile=proof.sameTile and run.player:getSquare()==run.volumeSquare
  if stage=='starts'and(action.Type=='ISWalkToTimedAction'or action.Type=='ISPathFindAction'or action.Type=='ISWalkToTimedActionF')then
   proof.walkingStarts=proof.walkingStarts+1
  end
  if action==run.volume or action==run.volumeApproach then
   local isVolume=action==run.volume
   if isVolume then
    local trace=proof.trace;trace[stage]=trace[stage]+1
    if stage=='performFinish'or stage=='stopFinish'then trace.succeeded=trace.succeeded and succeeded==true end
   elseif stage=='starts'then proof.approach.starts=proof.approach.starts+1 end
   if stage=='starts'then
    run.proof.order[#run.proof.order+1]=isVolume and'volume'or'approach'
    if isVolume then
     proof.observedVolume=action.deviceData:getDeviceVolume()
     proof.sameToken=action.toolkitQueueOperation==run.volumeToken
     proof.sameAction=action.device==run.state.tv and action.deviceData==run.state.tv:getDeviceData()
      and action.secondaryItem==run.ids.volume.target and action.mode=='SetVolume'
    else
     proof.approach.sameAction=action.toolkitQueueCommand==run.volumeApproachRecord
      and action.addActionsFunction==run.volumeApproachResolver and action.args==run.volumeApproachArgs
     proof.approach.sameToken=action.toolkitQueueOperation==run.volumeToken
    end
   end
   if isVolume and stage=='performBegin'then
    assert(action.action,'Neat tail SetVolume has no allocated native action at perform')
    proof.producerUnchanged=RWMVolume.onVolumeChange==run.volumeProducer
   end
   return
  end
 end
 if action==run.reader then
  if stage=='starts'then run.proof.order[#run.proof.order+1]='reader' end
  if run.moving or run.placed then
   local trace=run.moving and run.proof.reading.trace or run.proof.readerTrace;trace[stage]=trace[stage]+1
   if stage=='performFinish'or stage=='stopFinish'then trace.succeeded=trace.succeeded and succeeded==true end
  end
  return
 end
 local r=record(action);if not r then return end
 if r.redispatch and stage=='performBegin'then
  -- The started observer fires before Java allocation and stock publishes
  -- pending after queue admission. Both are available at native perform.
  local job=require('Neat_Crafting/NC_VanillaInputTransfer').activeReturnJobs[run.player]
  local proof=run.proof.redispatch
  proof.sameJob=job==run.firstJob
  proof.sameEntry=job and job.pending and job.pending.action==action and job.pending.entry==run.firstEntry or false
  proof.freshNative=action.action~=nil and action.action~=run.firstNative
  if run.placed then
   local origin=run.firstEntry.worldOrigin
   proof.originSame=action.Type=='NC_ReturnPlacedItemAction'and action.item:getID()==run.ids.placement.id
    and action.sq==Placement.square(run.ids.placement.pose)and action.isPlaceItem==true
    and action.xoffset==origin.offX and action.yoffset==origin.offY and action.zoffset==origin.offZ
    and action.rotation==origin.rotZ and action.ncRotX==origin.rotX and action.ncRotY==origin.rotY
    and action.ncExtendedPlacement==origin.extendedPlacement and action.ncIgnoreRemoveSandbox==origin.ignoreRemoveSandbox
   assert(proof.originSame,'Neat moved placement redispatch changed the exact native origin')
  end
 end
 r.trace[stage]=r.trace[stage]+1
 if stage=='starts'and r.role=='putback'then run.proof.order[#run.proof.order+1]=r.id end
 if stage=='performFinish'or stage=='stopFinish'then r.trace.succeeded=r.trace.succeeded and succeeded==true end
end
local function click(q,action)
 local Toolkit=PZSurvivorToolkit
 Toolkit.ActionQueuePanel.refresh()
 local windows=UIManager.getUI();local panel
 for i=0,windows:size()-1 do
  local element=windows:get(i);local value=element and element.getTable and element:getTable()
  if type(value)=='table'and getmetatable(value)==Toolkit.ActionQueuePanel and value.queue==q and value:getIsVisible()then panel=value;break end
 end
 assert(panel,'Neat keep queue panel unavailable');panel:update()
 panel.expanded[action.toolkitQueueOperation]=true;panel:update()
 local list=panel.list;local target,index
 for i,row in ipairs(list.items)do if not row.header and row.item==action then target,index=row,i;break end end
 assert(target,'Neat keep exact transfer row absent')
 list:setYScroll(0)
 local x,y=list:cancelX()+4,list:topOfItem(index)+target.height/2
 assert(list:rowUnderMouse(x,y)==target,'Neat keep row click geometry differs')
 list:onMouseDown(x,y)
 local captured=list.pressedCancel==action
 assert(not list.pressedOperation,'Neat keep row X became a whole-operation cancellation')
 local denied=list.cancelFeedback and list.cancelFeedback.item==action
 list:onMouseUp(x,y)
 local accepted=captured and not list.cancelFeedback
 return {source='ActionQueuePanel.row',header=false,pressCaptured=captured,releaseAccepted=accepted==true,
  rejected=denied==true}
end
local function drag(q,action,reader)
 local Toolkit=PZSurvivorToolkit;Toolkit.ActionQueuePanel.refresh()
 local windows=UIManager.getUI();local panel
 for i=0,windows:size()-1 do
  local element=windows:get(i);local value=element and element.getTable and element:getTable()
  if type(value)=='table'and getmetatable(value)==Toolkit.ActionQueuePanel and value.queue==q and value:getIsVisible()then panel=value;break end
 end
 assert(panel,'Neat move queue panel unavailable');panel:update()
 panel.expanded[action.toolkitQueueOperation]=true;panel.expanded[reader.toolkitQueueOperation]=true;panel:update()
 local beforeReader=isClient()and run.placed and not Placement.deferredCase(run.ids.case)
 local refused=isClient()and(not run.placed or beforeReader)
 local decision=Toolkit.ActionQueuePolicy.previewMove(q,action,reader,not beforeReader)
 assert((decision.reason==nil)==not refused,
  'Neat move exact drop preview differs from native transaction safety: '..tostring(decision.reason))
 local list=panel.list;local source,sourceIndex,target,targetIndex
 for i,row in ipairs(list.items)do
  if not row.header and row.item==action then source,sourceIndex=row,i end
  if not row.header and row.item==reader then target,targetIndex=row,i end
 end
 assert(source and target and q.queue[#q.queue]==reader,'Neat move exact source or final operation row absent')
 list:setYScroll(0)
 local x,y=30,list:topOfItem(sourceIndex)+source.height/2
 assert(list:rowUnderMouse(x,y)==source,'Neat move source row geometry differs')
 local getX,getY=list.getMouseX,list.getMouseY
 list.getMouseX=function()return x end;list.getMouseY=function()return y end
 list:onMouseDown(x,y)
 local captured=list.dragAction==action
 assert(not list.dragPendingReturn and not list.pressedOperation,'Neat move captured another edit authority')
 y=list:topOfItem(targetIndex)+(beforeReader and 2 or target.height-2)
 assert(list:rowUnderMouse(x,y)==target,'Neat move last reader drop geometry differs')
 list:onMouseMove(0,y-list:topOfItem(sourceIndex))
 local drop=captured and list.dragging and list.dropTarget==reader and list.dropAfter==not beforeReader
 if captured then assert(drop,'Neat move did not capture the exact last-reader drop position')end
 list:onMouseUp(x,y)
 local accepted=drop and(q.toolkitCancel==action or run.records[action].trace.stopBegin==1)
 list.getMouseX,list.getMouseY=getX,getY
 return {source='ActionQueuePanel.row',header=false,target=run.volume and'last-operation'or'last-reader',after=not beforeReader,
  pressCaptured=captured,releaseAccepted=accepted==true,rejected=not accepted}
end
function M.tick(q,actions,boundaries)
 if not run then return end
 local current=q.current;local proof=run.proof
 if run.placed and run.moving then for _,action in ipairs(q.queue)do record(action)end end
 if run.volume then
  proof.volume.sameTile=proof.volume.sameTile and run.player:getSquare()==run.volumeSquare
  -- Admission counts even if a waiting transfer never reaches native start.
  for _,action in ipairs(q.queue)do record(action)end
 end
 if current then record(current)end
 if proof.click or proof.move then
  if not isClient()or run.placed and(not run.moving or Placement.deferredCase(run.ids.case))then
   proof.nativeRemoved=not run.player:getCharacterActions():contains(run.firstNative) and q:indexOf(run.firstAction)==-1
  end
  return run.reader
 end
 local r=current and run.records[current]
 if not r or r.role~='putback'or not current.action or not current:isStarted()or current:getJobDelta()<=0 then return end
 local transaction=current.transactionId or 0
 if run.placed and isClient()then
  local acknowledgements=PZSurvivorToolkit.ActionQueueAcknowledgements
  local receipt=acknowledgements.capture(current)
  if not receipt or acknowledgements.observe(current,receipt)~='started'then return end
  assert(receipt.kind=='NC_ReturnPlacedItemAction'and receipt.transaction==current.toolkitNativeTransaction,
   'Neat placed return native started receipt identity differs')
  run.ack=receipt;transaction=receipt.transaction
  proof.ack={kind=receipt.kind,transaction=receipt.transaction,token=receipt.token,started=true}
 end
 if isClient()and not run.placed and(transaction==0 or isItemTransactionDone(transaction)or isItemTransactionRejected(transaction))then return end
 assert(current:getJobDelta()<1 and r.trace.performBegin==0 and r.trace.performFinish==0,
  'Neat keep intervention missed active native pre-perform transfer')
 local worker=require 'Neat_Crafting/NC_VanillaInputTransfer'
 local job=assert(worker.activeReturnJobs[run.player],'Neat keep real PutBack worker absent')
 assert(job.pending and job.pending.action==current and job.index==1 and #job.entries==2,
  'Neat keep action is not the first earned stock PutBack')
 assert(job.pending.entry.itemId==r.id and job.pending.entry.originalContainer==
  (run.placed and ISInventoryPage.GetFloorContainer(run.player:getPlayerNum())or current.destContainer),
  'Neat keep worker former endpoint changed')
 assert(#actions==1 and boundaries.perform==1 and boundaries.complete==(isClient()and 0 or 1),
  'Neat keep body was not paid exactly once')
 local root=run.state.root
 for _,meta in ipairs(run.ids.toolMeta)do
  local item=assert(root:getItemById(meta.id));assert(item:getContainer()==root,'Neat keep tool left root before edit')
 end
 assert(not root:getItemById(run.ids.materials[1]),'Neat keep original input not paid')
 local baseline={};for _,id in ipairs(run.ids.baselineOutputIds)do baseline[id]=true end
 local outputs={}
 for i=0,root:getItems():size()-1 do local item=root:getItems():get(i)
  if item:getFullType()=='Base.WoodenStick2'and not baseline[item:getID()]then outputs[#outputs+1]=item:getID()end
 end
 assert(#outputs==1,'Neat keep body effect differs before return edit')
 if run.placed then
  local spec=run.ids.placement;local entry=job.pending.entry
  assert(r.id==spec.id and getmetatable(current)==NC_ReturnPlacedItemAction
   and current.item==root:getItemById(spec.id)and current.sq==Placement.square(spec.pose)
   and current.isPlaceItem==true and current.xoffset==entry.worldOrigin.offX
   and current.yoffset==entry.worldOrigin.offY and current.zoffset==entry.worldOrigin.offZ
   and current.rotation==entry.worldOrigin.rotZ and current.ncRotX==entry.worldOrigin.rotX
   and current.ncRotY==entry.worldOrigin.rotY and current.ncExtendedPlacement==entry.worldOrigin.extendedPlacement
   and current.ncIgnoreRemoveSandbox==entry.worldOrigin.ignoreRemoveSandbox
   and Placement.matches(entry.worldOrigin,spec.pose),'Neat active placement escaped exact native origin')
  proof.placedRow={id=spec.id,kind='NC_ReturnPlacedItemAction',originalFloor=true,
   origin=assert(Placement.keptSnapshot(run.player,spec,true)).hint}
  if Placement.slowActiveKeptCase(run.ids.case)then
   local duration=current:getDuration()
   -- Native allocation adjusts the authored duration for the actor's current state.
   assert(Placement.timingMatches(run.player,current.item,spec)and duration==15 and current.maxTime>1,
    'Neat slow placement changed native duration or real inputs (base='..tostring(duration)
     ..', effective='..tostring(current.maxTime)..', weight='..tostring(current.item:getActualWeight())
     ..', allThumbs='..tostring(run.player:hasTrait(CharacterTrait.ALL_THUMBS))..')')
   proof.placedRow.nativeDuration=duration
  end
 end
 proof.first={id=r.id,bag=r.bag,storage=r.storage};proof.transaction=transaction;proof.progress=current:getJobDelta()
 run.firstAction,run.firstNative=current,current.action
 run.firstJob,run.firstEntry=job,job.pending.entry
 proof.currentNative=true;proof.beforePerform=true;proof.bodyPaid=true;proof.outputId=outputs[1]
 local native=current.action;local token=current.toolkitQueueOperation
 local before=#q.queue
 local book=run.state.book
 -- The Host client remembers skill-book pages by FullType across cases.
 -- Reset the disposable actor at native admission, as on the server fixture.
 local pages=book:getNumberOfPages()-1
 book:setAlreadyReadPages(pages);run.player:setAlreadyReadPages(book:getFullType(),pages)
 ISInventoryPaneContextMenu.onLiteratureItems({book},run.player:getPlayerNum())
 assert(#q.queue==before+1,'Neat keep native literature producer added unexpected actions')
 run.reader=q.queue[#q.queue]
 assert(run.reader.Type=='ISReadABook'and run.reader.item==run.state.book
  and run.reader.minutesPerPage==2.0 and run.reader.maxTime>1
  and run.reader.toolkitQueueOperation~=token and not run.reader.action and not run.reader:isStarted(),
  'Neat keep independent reader admission differs')
 proof.readerPending=true;proof.readerIndependent=true
 if run.moving then
  local book=run.state.book;local recipes=book:getLearnedRecipes()
  assert(book:getFullType()=='Base.BookCarpentry1'and book:getContainer()==root
   and SkillBook[book:getSkillTrained()]and(not recipes or recipes:isEmpty()),
   'Neat move reader is not an exact root skill book without recipes')
  proof.reading={id=book:getID(),kind=book:getFullType(),title=book:getName(),skill=book:getSkillTrained(),
   recipes=recipes and recipes:size()or 0,root=true,initialPages=book:getAlreadyReadPages(),total=book:getNumberOfPages(),
   minutesPerPage=run.reader.minutesPerPage,maxTime=run.reader.maxTime,trace=boundary()}
  if run.ids.case=='neat-move-active-return-tail'then
   local Toolkit=PZSurvivorToolkit
   require 'RadioCom/RadioWindowModules/RWMMergedTV'
   assert(Toolkit.ActionQueueOperations.installVolumeProducer(),'Neat tail native RWM volume producer unavailable')
   local source=require 'PZSurvivorToolkit/SourceProof'
   assert(source.closure(RWMVolume.onVolumeChange,'ActionQueueOperations.lua')
    and source.closure(ISRadioAction.new,'ISRadioAction.lua'),'Neat tail native volume source changed')
   run.volumeProducer=RWMVolume.onVolumeChange
   local widget=RWMMergedTV:new(-1000,-1000,300,100);widget:initialise();widget:instantiate()
   assert(widget:readFromObject(run.player,run.state.tv,run.state.tv:getDeviceData(),'IsoObject'))
   local beforeVolume=#q.queue
   widget.volumeBar.onVolumeChange(widget,run.ids.volume.target*widget.volumeBar:getVolumeSteps())
   local approach,volume=q.queue[beforeVolume+1],q.queue[beforeVolume+2]
   assert(#q.queue==beforeVolume+2 and approach and volume and volume.Type=='ISRadioAction'
    and volume.device==run.state.tv and volume.mode=='SetVolume'
    and approach.Type=='ISQueueActionsAction'and approach.toolkitQueueApproach==true
    and Toolkit.ActionQueueApproach.isAction(approach)
    and source.closure(ISQueueActionsAction.new,'ISQueueActionsAction.lua')
    and source.closure(approach.addActionsFunction,'ActionQueueApproach.lua')
    and source.closure(approach.start,'ActionQueueOperations.lua')
    and approach.toolkitQueueOperation==volume.toolkitQueueOperation
    and not approach.action and not approach:isStarted(),'Neat tail native owned approach/volume pair differs')
   assert(volume.deviceData==run.state.tv:getDeviceData()and volume.secondaryItem==run.ids.volume.target
    and volume.maxTime==30 and not volume.action and not volume:isStarted()
    and volume.deviceData:getIsTurnedOn()and volume.deviceData:getDeviceVolume()==run.ids.volume.initial,
    'Neat tail pending fixed powered TV setter differs')
   run.volumeSquare=run.player:getSquare()
   local here,target=run.volumeSquare,run.state.tv:getSquare()
   assert(here:getZ()==target:getZ()and math.abs(here:getX()-target:getX())+math.abs(here:getY()-target:getY())==1,
    'Neat tail TV is not adjacent')
   run.volume,run.volumeApproach=volume,approach
   run.volumeToken=assert(volume.toolkitQueueOperation)
   assert(run.volumeToken~=token and run.volumeToken~=run.reader.toolkitQueueOperation,
    'Neat tail independent operations joined')
   run.volumeApproachRecord=approach.toolkitQueueCommand
   run.volumeApproachResolver,run.volumeApproachArgs=approach.addActionsFunction,approach.args
   proof.volume={producer='RWMVolume.onVolumeChange',sourceBound=true,nativeDuration=volume.maxTime,
    pendingAtMove=true,trace=boundary(),sameTile=true,walkingStarts=0,
    approach={sourceBound=true,pendingAtMove=true,originalIndex=beforeVolume+1,volumeIndex=beforeVolume+2,starts=0}}
  end
  proof.move=drag(q,current,run.volume or run.reader)
 else proof.click=click(q,current)end
 if run.volume then
  proof.volume.pendingRetained=q:indexOf(run.volume)~=-1 and q:indexOf(run.volumeApproach)~=-1
   and run.volume.toolkitQueueOperation==run.volumeToken and run.volumeApproach.toolkitQueueOperation==run.volumeToken
   and not run.volume.action and not run.volume:isStarted()and not run.volumeApproach.action and not run.volumeApproach:isStarted()
  assert(proof.volume.pendingRetained,'Neat tail move disturbed the pending TV operation')
 end
 local gesture=proof.move or proof.click
 if isClient()and(not run.placed or run.moving and not Placement.deferredCase(run.ids.case))then
  assert(gesture.pressCaptured==(run.placed and run.moving)and gesture.rejected and not gesture.releaseAccepted,
   'Neat keep submitted Host transfer cancellation was admitted')
  proof.nativeContinued=q.current==current and current.action==native and current:isStarted()
  assert(proof.nativeContinued,'Neat keep refused Host click disturbed native transaction')
  if run.placed then
   proof.originalPending=worker.activeReturnJobs[run.player]==job and job.pending.action==current
    and job.pending.entry==run.firstEntry and job.index==1 and #job.entries==2
   assert(proof.originalPending,'Neat refused Host move replaced its exact stock job/entry')
  end
 else
  if not (gesture.pressCaptured and gesture.releaseAccepted and not gesture.rejected) then
   local Toolkit=PZSurvivorToolkit
   local contract,source=Toolkit.ActionQueueDefinitions.inspect(current)
   local decision=Toolkit.ActionQueuePolicy.evaluateCancel(q,current)
   error('Neat keep safe row X was refused ('..tostring(decision.reason)..', '..tostring(source)
    ..', cancelOperation='..tostring(contract and contract.cancelOperation)..')')
  end
  proof.nativeRemoved=false
 end
 proof.readerRetained=q:indexOf(run.reader)~=-1 and run.reader.toolkitQueueOperation~=token
 if run.placed and run.moving then
  proof.readerUnchanged=run.reader.item==run.state.book and not run.reader.action and not run.reader:isStarted()
   and q.queue[#q.queue]==run.reader and run.reader.minutesPerPage==proof.reading.minutesPerPage
   and run.reader.maxTime==proof.reading.maxTime
  assert(proof.readerUnchanged,'Neat placed move disturbed the independent native reader')
 end
 assert(proof.readerRetained,'Neat keep row X removed independent reader')
 return run.reader
end
function M.finish()
 assert(run and(run.proof.click or run.proof.move),'Neat keep active return checkpoint absent')
 if run.moving then
  local proof=run.proof
  if run.volume then
   local volume=proof.volume
   assert(volume.sameAction and volume.sameToken and volume.approach.sameAction and volume.approach.sameToken
    and volume.sameTile and volume.walkingStarts==0 and volume.trace.performFinish==1
    and volume.approach.starts==1 and run.state.tv:getDeviceData():getDeviceVolume()==run.ids.volume.target,
    'Neat tail native TV operation identity, lifecycle, position or effect differs')
   volume.finalVolume=run.state.tv:getDeviceData():getDeviceVolume()
  end
  if run.volume and isClient()and run.firstJob.index==2 then
   local job=run.firstJob
   local worker=require 'Neat_Crafting/NC_VanillaInputTransfer'
   assert(worker.activeReturnJobs[run.player]==nil and #job.entries==2 and not job.pending
    and job.completed==1 and job.unresolved==0 and job.skipped==0 and job.busyTicks==900 and job.prepareTicks==0,
    'Neat tail Host worker did not retire at the exact stock busy timeout')
   local entry=job.entries[2];local root=run.state.root
   local item=assert(root:getItemById(entry.itemId));local origin=NC_ReturnToPlace.getSavedContainerOrigin(item)
   local bag=assert(entry.originalContainer:getContainingItem())
   local trace
   for _,transfer in ipairs(proof.transfers)do if transfer.id==entry.itemId then trace=transfer.putback end end
   assert(item:getContainer()==root and origin and origin.version==1 and origin.kind=='bag'and origin.bagId==bag:getID()
    and NC_ReturnToPlace.resolveOriginalContainer(run.player,item,origin)==entry.originalContainer
    and trace and not trace.seen and trace.starts==0,
    'Neat tail Host sibling lost its exact root item, original manual endpoint or unadmitted state')
   proof.timeout={worker={entries=#job.entries,index=job.index,completed=job.completed,unresolved=job.unresolved,
    skipped=job.skipped,busyTicks=job.busyTicks,prepareTicks=job.prepareTicks,pending=false,retired=true},
    sibling={id=item:getID(),bag=bag:getID(),root=true,origin={version=origin.version,kind=origin.kind,bagId=origin.bagId},
     resolvedOriginal=true,noNative=true}}
  end
  if not isClient()or run.placed and Placement.deferredCase(run.ids.case)and
   PZSurvivorToolkit.ActionQueueAcknowledgements.observe(run.firstAction,run.ack)=='canceled'then
   assert(proof.redispatch and proof.redispatch.sameJob and proof.redispatch.sameEntry
    and proof.redispatch.freshAction and proof.redispatch.freshNative and proof.redispatch.readerCompleted
    and(not run.volume or proof.redispatch.volumeCompleted),
    'Neat move did not naturally redispatch the same stock entry after reading')
  end
 end
 if run.placed then
  if isClient()then
   local status=PZSurvivorToolkit.ActionQueueAcknowledgements.observe(run.firstAction,run.ack)
   assert(status=='completed'or(not run.moving or Placement.deferredCase(run.ids.case))and status=='canceled','Neat placed return lacks an exact native terminal outcome: '..tostring(status))
   run.proof.serverOutcome=status
  end
  local q=ISTimedActionQueue.getTimedActionQueue(run.player)
  assert(#q.queue==0 and not require('Neat_Crafting/NC_VanillaInputTransfer').isReturningInputs(run.player),
   'active kept placement inspected before Saw completion')
  if run.moving or run.proof.serverOutcome=='completed'then
   assert(not run.state.root:getItemById(run.ids.placement.id)
    and Placement.matches(Placement.pose(Placement.find(run.ids.placement.pose,run.ids.placement.id)),run.ids.placement.pose),
    'Neat completed return did not preserve the exact world pose')
  else
  local item=assert(run.state.root:getItemById(run.ids.placement.id))
  assert(Placement.keptSnapshot(run.player,run.ids.placement,true),'active kept placement hint lost before manual option')
  local menu=ISContextMenu.get(run.player:getPlayerNum(),20,20)
  NC_ReturnToPlace.onFillInventoryObjectContextMenu(run.player:getPlayerNum(),menu,{item})
  local option=assert(menu:getOptionFromName(getText('UI_NC_ReturnToOriginalPlace')),'active kept placement native manual entry absent')
  local proof=require 'PZSurvivorToolkit/SourceProof'
  assert(option.onSelect==NC_ReturnToPlace.onContextReturn and option.target==item and option.param1==run.player:getPlayerNum()
   and not option.notAvailable and proof.closure(NC_ReturnToPlace.onFillInventoryObjectContextMenu,'NC_ReturnToPlace.lua')
   and proof.closure(option.onSelect,'NC_ReturnToPlace.lua'),'active kept placement native manual entry changed or disabled')
  menu:setVisible(false)
  run.proof.manual={source='NC_ReturnToPlace.onFillInventoryObjectContextMenu',label='UI_NC_ReturnToOriginalPlace',
   id=item:getID(),enabled=true,callbackBound=true,afterSaw=true,dispatched=false}
  end
 end
 for _,entry in ipairs(run.proof.transfers)do entry.pickup.seen=nil;entry.putback.seen=nil;if entry.redispatch then entry.redispatch.seen=nil end end
 return run.proof
end
return M
