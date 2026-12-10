-- Real game Stop All; observations do not replace any native action callback.
local F=require 'QueueConsumableRestoration'
local T=PZSurvivorToolkit
local S={}
local active
-- Stop All resets the editor receipt epoch. Keep only the real packet episode
-- authenticated while this exact current native body still had Started rights.
local function wireCopy(args)
 return{protocol=args.protocol,player=args.player,transaction=args.transaction,kind=args.kind,token=args.token,state=args.state}
end
Events.OnServerCommand.Add(function(module,command,args)
 local s=active
 if not s or not isClient()or module~='PZSurvivorToolkitActions'or command~='State'or type(args)~='table'
  or args.protocol~=1 or args.player~=s.player:getOnlineID()or args.kind~=s.body.Type then return end
 local episode=s.wireEpisode
 if args.state=='started'then
  local q=ISTimedActionQueue.getTimedActionQueue(s.player)
  local record=T.ActionQueueAcknowledgements.capture(s.body)
  if q.current~=s.body or not s.body.action or not record or record.native~=s.body.action
   or record.state~='started'or record.token~=args.token or record.transaction~=args.transaction
   or record.kind~=args.kind then return end
  if episode then return end
  s.ack=record;s.wireEpisode={native=s.body.action,actor=s.player,packet=wireCopy(args)}
  s.proof.wireStarted=wireCopy(args)
 elseif episode and episode.actor==s.player and episode.native==s.body.action
  and args.token==episode.packet.token and args.transaction==episode.packet.transaction
  and(args.state=='canceled'or args.state=='completed'or args.state=='rejected')then
  if s.proof.wireTerminal and s.proof.wireTerminal.state~=args.state then s.proof.wireConflict=true;return end
  s.proof.wireTerminal=wireCopy(args)
 end
end)
local function queue(s)return ISTimedActionQueue.getTimedActionQueue(s.player)end
local function idle(s,q)return #q.queue==0 and not s.player:hasTimedActions()end
local function itemRow(snapshot,id)
 for _,row in ipairs(snapshot.items)do if row.id==id then return row end end
end
local function observe(callback)
 return function(...)
  if not active then return end
  local ok,reason=pcall(callback,...)
  if not ok then active.failure=tostring(reason)end
  return true
 end
end
local function drained(s)
 return s.native and not s.player:getCharacterActions():contains(s.native)and queue(s):indexOf(s.body)==-1
end
local function pickup(action,s,boundary)
 if action.character~=s.player or action.Type~='ISInventoryTransferAction'
  or action.srcContainer~=s.bag:getItemContainer()or action.destContainer~=s.player:getInventory()then return end
 local item=F.find(s.player,s.ids.inputId)
 if action~=s.fetch or not item or item:getContainer()~=s.player:getInventory()then return end
 if s.proof.pickup then
  if boundary=='settled'then s.proof.pickup.settled=true end
  return
 end
 s.proof.pickup={itemId=s.ids.inputId,source='bag',destination='root',succeeded=true,
  payment=boundary,sameOperation=action.toolkitQueueOperation==s.body.toolkitQueueOperation,
  actionRef=tostring(action),nativeRef=tostring(action.action),snapshot=F.snapshot(s)}
end
assert(T.ActionQueueLifecycle.registerObserver('fixture-consumable-stops',{
 settled=observe(function(action)pickup(action,active,'settled')end),
 started=observe(function(action)
  local s=active;if action.character~=s.player then return end
  if action.Type=='ISInventoryTransferAction'and action.srcContainer==s.player:getInventory()
   and action.destContainer==s.bag:getItemContainer()and action.item and action.item:getID()==s.ids.inputId then
   s.proof.returnStarts=s.proof.returnStarts+1
  end
  if action==s.body and F.rowCancel(s.ids.case)then s.proof.bodyStarts=s.proof.bodyStarts+1 end
  if action==s.tail then
   s.proof.oldTailStarted=true
   if F.rowCancel(s.ids.case)then
    s.proof.tailStarts=(s.proof.tailStarts or 0)+1
    s.proof.tailAfterStop=drained(s)
     and(not isClient()or s.proof.wireTerminal and s.proof.wireTerminal.state=='canceled')or false
   end
  end
  if s.restarting and action.Type=='ISDrinkFluidAction'and action.item and action.item:getID()==s.ids.tailId then
   s.newTail=action;s.newTailReference=s.newTailReference or tostring(action)
   s.proof.newTailBoundary={bodyDrained=drained(s)or false,independent=action~=s.tail and action~=s.body,
    afterAuthorityIdle=s.proof.authorityIdle~=nil,actionRef=s.newTailReference,snapshot=F.snapshot(s)}
  end
 end),
 begin=observe(function(action,boundary)
  local s=active
  if action.character==s.player and action.Type=='ISInventoryTransferAction'and action.item
   and action.item:getID()==s.ids.inputId and action.srcContainer==s.bag:getItemContainer()
   and action.destContainer==s.player:getInventory()then
   assert(not s.fetch or s.fetch==action,'consumable pickup native episode replaced');s.fetch=action
  end
  if action==s.body and(boundary=='perform'or boundary=='complete')then s.proof.completions=s.proof.completions+1 end
 end),
 finish=observe(function(action,boundary,succeeded)
  if boundary=='perform'and succeeded then pickup(action,active,'native-perform-finish')end
 end),
}))
function S.begin(state,evidence)
 active=nil;if not F.stopCase(state.ids.case)then return end
 local s={player=state.player,ids=state.ids,bag=state.bag,evidence=evidence}
 local q=queue(s)
 for _,action in ipairs(q.queue)do
  if action.Type==evidence.bodyType then assert(not s.body);s.body=action end
  if action.Type=='ISDrinkFluidAction'and action.item and action.item:getID()==s.ids.tailId then assert(not s.tail);s.tail=action end
 end
 assert(s.body and s.tail and s.body~=s.tail,'consumable body/independent original tail missing')
 s.proof={source='IsoPlayer.StopAllActionQueue',requested=false,returnStarts=0,completions=0,oldTailStarted=false}
 if F.rowCancel(state.ids.case)then
  s.proof.source='ActionQueuePanel.row'
  s.proof.bodyStarts=0
 end
 evidence.cancellation=s.proof;active=s
end
function S.receiveAuthority(value)
 local s=assert(active,'stopped consumable authority without case')
 assert(s.observeRequested and not s.proof.authorityIdle and value.case==s.ids.case,'unexpected stopped consumable authority')
 s.proof.authorityIdle=value
end
local function probeSharedInput(s,q,item)
 local shared=F.fluidCase(s.ids.case)and ISDrinkFluidAction:new(s.player,item,.25)
  or ISEatFoodAction:new(s.player,item,.25)
 ISTimedActionQueue.add(shared)
 assert(q:indexOf(shared)>1 and not shared.action,'shared-input control must be waiting')
 local decision=T.ActionQueuePolicy.evaluateCancel(q,s.body)
 shared:forceCancel()
 q:removeFromQueue(shared)
 return decision.reason or false
end

local function clickActiveRow(s,q)
 local panel=T.ActionQueuePanel:new(80,80,420,600)
 panel.queue,panel.playerNum=q,s.player:getPlayerNum()
 panel:initialise();panel:addToUIManager();panel:update()
 local list=panel.list
 local function row(header)
  for _,entry in ipairs(list.items)do
   if entry.operation==s.body.toolkitQueueOperation and (entry.header==true)==header
    and(header or entry.item==s.body)then return entry end
  end
 end
 local header=row(true)
 if header then
  local y=list:topOfItem(header.index)+header.height/2
  list:onMouseDown(10,y);list:onMouseUp(10,y)
 end
 local target=assert(row(false),'active consumable row missing')
 list:setYScroll(0)
 local x,y=list:cancelX()+4,list:topOfItem(target.index)+target.height/2
 assert(list:rowUnderMouse(x,y)==target,'active consumable cancel hit differs')
 list:onMouseDown(x,y)
 s.proof.pressed=list.pressedCancel==s.body
 list:onMouseUp(x,y)
 s.proof.accepted=q.toolkitCancel==s.body and not list.cancelFeedback
 panel:removeFromUIManager()
end

function S.tick(q)
 local s=active;if not s then return end
 assert(not s.failure,s.failure)
 local body,p=s.body,s.proof
 p.terminal=p.wireTerminal and p.wireTerminal.state or false
 if p.requested or p.failure then
  p.nativeDrained=drained(s)or false
  if not idle(s,q)then return 'waiting'end
  if isClient()and not p.terminal then
   s.terminalDeadline=s.terminalDeadline or getTimestampMs()+5000
   if getTimestampMs()<s.terminalDeadline then return 'waiting'end
   p.terminalMissing=true;p.terminalWaitMS=5000
  end
  if F.rowCancel(s.ids.case)then return end
  if not s.observeRequested then
   s.observeRequested=true;p.originalTailRemoved=q:indexOf(s.tail)==-1
   p.clientIdle=assert(F.snapshot(s));p.queueIdle=true
   return 'observe-stop'
  end
  if not p.authorityIdle then return 'waiting'end
  if not p.restarted and not p.restartSkipped then
   local actual=assert(F.snapshot(s));local expected={}
   for key,value in pairs(p.authorityIdle)do if key~='authority'then expected[key]=value end end
   if not F.same(actual,expected)then return 'waiting'end
   p.clientIdle=actual
   local tail=assert(itemRow(actual,s.ids.tailId));local seed=assert(itemRow(s.ids.baseline,s.ids.tailId))
   if isClient()and p.terminal~='canceled'then p.restartSkipped='missing-or-noncanceled-native-terminal';return end
   if tail.amount~=seed.amount or p.oldTailStarted then p.restartSkipped='original-tail-was-paid';return end
   assert(#T.ActionQueueSettlement.blockedReturns(s.player)==0,'unsafe stopped consumable return debt')
   s.restarting=true
   ISInventoryPaneContextMenu.onDrinkFluid(assert(F.find(s.player,s.ids.tailId)),1,s.player)
   -- Native add may call begin immediately, before this producer returns.
   for _,action in ipairs(q.queue)do
    if action.Type=='ISDrinkFluidAction'and action.item and action.item:getID()==s.ids.tailId then
     assert(action~=s.tail and action~=body,'new consumable command reused canceled action');s.newTail=action
    end
   end
   assert(s.newTail,'new independent consumable command queued no action')
   s.newTailReference=s.newTailReference or tostring(s.newTail)
   p.restarted=true;p.newTailRef=s.newTailReference
   return 'waiting'
  end
  return
 end
 if q.current~=body or not body:isStarted()or not body.action then return end
 s.native=s.native or body.action;assert(s.native==body.action,'consumable body native episode replaced')
 p.nativeRef=tostring(s.native);p.bodyRef=tostring(body)
 local delta=body:getJobDelta();if delta<.25 then return end
 if delta>=.8 then p.failure='missed active native consumable stop boundary';return 'waiting'end
 if not p.pickup then return end
 if isClient()then
  s.ack=s.ack or T.ActionQueueAcknowledgements.capture(body)
  if not s.ack or not p.wireStarted or T.ActionQueueAcknowledgements.observe(body,s.ack)~='started'then return end
 end
 local before=assert(F.snapshot(s));local item=assert(itemRow(before,s.ids.inputId))
 assert(item.container=='root'and before.primary==false and before.secondary==false,'consumable stop lost paid root item or native grip')
 assert(s.player:getCharacterActions():contains(s.native),'consumable Stop All missed allocated active body')
 p.before=before;p.progress=delta;p.started=true;p.oldTailRef=tostring(s.tail)
 p.actorOnline=isClient()and s.player:getOnlineID()or -1
 p.tailQueued=q:indexOf(s.tail)~=-1;assert(p.tailQueued,'original consumable tail vanished before Stop All')
 p.stopSource=assert(getFilenameOfClosure(body.stop),'native consumable stop source unavailable')
 p.requested=true
 if isClient()then s.terminalDeadline=getTimestampMs()+5000 end
 if F.rowCancel(s.ids.case)then
  local input=assert(F.find(s.player,s.ids.inputId))
  if F.fluidCase(s.ids.case)then
   local wrapper=body.container
   local fluid=wrapper.fluidContainer
   local owner=fluid:getOwner()
   p.vessel={rootOwner=owner==input,bound=body.containerObject==fluid and owner:getFluidContainer()==fluid,
    rootContainer=owner:getContainer()==s.player:getInventory(),remaining=fluid:getAmount(),capacity=fluid:getCapacity(),
    ratio=fluid:getFilledRatio(),captured=body.amount,emptyable=fluid:canPlayerEmpty(),
    nativeBound=s.native:getTable()==body,stalled=s.native:hasStalled(),forceComplete=s.native:isForceComplete()}
  end
  p.sharedDenial=probeSharedInput(s,q,input)
  p.preview=T.ActionQueuePolicy.evaluateCancel(q,body).reason or false
  clickActiveRow(s,q)
 else s.player:StopAllActionQueue()end
 return 'waiting'
end
function S.finish(q)
 local s=active;if not s then return end
 assert(not s.failure,s.failure)
 s.proof.nativeDrained=drained(s)or false
 s.proof.terminal=s.proof.wireTerminal and s.proof.wireTerminal.state or false
end
return S
