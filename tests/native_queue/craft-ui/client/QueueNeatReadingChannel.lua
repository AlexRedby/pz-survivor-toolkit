-- Observe unchanged native TV power/channel buttons without manufacturing producer scopes.
local F=require 'QueueCraftUIChannel'
local C={isCase=F.isCase}
local function unchanged(tv,baseline,powered)
 local value=F.snapshot(tv)
 for key,before in pairs(baseline)do
  local expected=before;if key=='powered'and powered~=nil then expected=powered end
  assert(value[key]==expected,'native TV unexpected setting before channel: '..key)
 end
 return value
end
function C.enqueue(run,player,state,ids)
 if not ids.channel then return end
 require 'RadioCom/RadioWindowModules/RWMMergedTV'
 local source=require 'PZSurvivorToolkit/SourceProof'
 assert(source.closure(RWMMergedTV.doTuneInButton,'RWMMergedTV.lua')
  and source.closure(RWMPanel.doWalkTo,'RWMPanel.lua')and source.closure(ISRadioAction.new,'ISRadioAction.lua'),
  'native channel producer/constructor source changed')
 run.channelProducer=RWMMergedTV.doTuneInButton
 if F.powerCase(ids.case)then
  assert(source.closure(RWMMergedTV.toggleOnOff,'RWMMergedTV.lua'),'native power producer source changed')
  run.powerProducer=RWMMergedTV.toggleOnOff
 end
 local panel=RWMMergedTV:new(-1000,-1000,300,100);panel:initialise();panel:instantiate()
 assert(panel:readFromObject(player,state.tv,state.tv:getDeviceData(),'IsoObject'))
 local q=ISTimedActionQueue.getTimedActionQueue(player);local before=#q.queue
 if F.powerCase(ids.case)then
  unchanged(state.tv,ids.channel.baseline)
  assert(not state.tv:getDeviceData():getIsTurnedOn(),'native power fixture must begin off')
  panel:toggleOnOff()
  local action=q.queue[before+1]
  assert(#q.queue==before+1 and action and action.Type=='ISRadioAction'and action.mode=='ToggleOnOff'
   and action.device==state.tv and action.deviceData==state.tv:getDeviceData()and action.secondaryItem==nil
   and action.maxTime==30 and action.stopOnWalk==false and action.stopOnRun==true and action.ignoreHandsWounds==true
   and not action.action and not action:isStarted(),'native power button pending singleton shape differs')
  unchanged(state.tv,ids.channel.baseline)
  run.power,run.powerToken=action,assert(action.toolkitQueueOperation,'native power operation token absent')
  run.reading.power={producer='RWMMergedTV.toggleOnOff',sourceBound=true,nativeDuration=30,
   pendingAtMove=true,originalIndex=before+1,approach=false,starts=0,performBegin=0,performFinish=0,
   succeeded=true,offAtAdmission=true}
  before=before+1
 end
 panel:doTuneInButton(panel.channelUp)
 -- Unlike the wrapped volume producer, this native callback has no operation
 -- scope. Its already-adjacent walkAdj resolves synchronously and adds no work.
 local action=q.queue[before+1]
 assert(#q.queue==before+1 and action and action.Type=='ISRadioAction'and action.mode=='SetChannel',
  'native channel button singleton shape differs')
 assert(action.device==state.tv and action.deviceData==state.tv:getDeviceData()and action.secondaryItem==ids.channel.target
  and action.maxTime==30 and action.stopOnWalk==false and action.stopOnRun==true and action.ignoreHandsWounds==true
  and not action.action and not action:isStarted()and action.deviceData:getChannel()==ids.channel.initial,
  'native channel admission identity/duration/effect changed')
 run.channel,run.channelToken=action,assert(action.toolkitQueueOperation,'native channel operation token absent')
 if run.power then
  unchanged(state.tv,ids.channel.baseline)
  assert(run.powerToken~=run.channelToken,'native power and channel singleton tokens joined')
 end
 run.channelSquare=player:getSquare();run.channelBaseline=ids.channel.baseline
 local here,target=run.channelSquare,state.tv:getSquare()
 assert(here:getZ()==target:getZ()and math.abs(here:getX()-target:getX())+math.abs(here:getY()-target:getY())==1,
  'native channel fixture is not already adjacent to TV')
 run.reading.channel={producer='RWMMergedTV.doTuneInButton',sourceBound=true,nativeDuration=30,
  pendingAtMove=true,originalIndex=before+1,approach=false,starts=0,performBegin=0,performFinish=0,
  succeeded=true,order={},sameTile=true,walkingStarts=0}
end
function C.position(run,action)
 local proof=run.reading and run.reading.channel;if not proof then return end
 proof.sameTile=proof.sameTile and getPlayer():getSquare()==run.channelSquare
 if action and(action.Type=='ISWalkToTimedAction'or action.Type=='ISPathFindAction'or action.Type=='ISWalkToTimedActionF')then
  proof.walkingStarts=proof.walkingStarts+1
 end
end
function C.started(run,action,state,ids,members)
 local proof=run.reading and run.reading.channel;if not proof then return end
 C.position(run,action)
 local role
 if action==run.power then
  role='power';local power=run.reading.power;power.starts=power.starts+1
  power.sameToken=action.toolkitQueueOperation==run.powerToken
  power.sameAction=action.device==state.tv and action.deviceData==state.tv:getDeviceData()
   and action.secondaryItem==nil and action.mode=='ToggleOnOff'
  unchanged(state.tv,ids.channel.baseline);power.offAtStart=not action.deviceData:getIsTurnedOn()
 elseif action==run.channel then
  role='channel';proof.starts=proof.starts+1
  proof.sameToken=action.toolkitQueueOperation==run.channelToken
  proof.sameAction=action.device==state.tv and action.deviceData==state.tv:getDeviceData()
   and action.secondaryItem==ids.channel.target and action.mode=='SetChannel'
  if run.power then
   unchanged(state.tv,ids.channel.baseline,true)
   proof.powerReadyAtStart=action.deviceData:getIsTurnedOn()
   proof.independentTokens=run.channelToken~=run.powerToken
    and run.powerToken~=run.current.toolkitQueueOperation and run.powerToken~=run.independent.toolkitQueueOperation
    and run.powerToken~=members[1].toolkitQueueOperation
  end
 elseif members and action==members[1]then role='craft'
 elseif action.Type=='ISReadABook'and action~=run.current and action.item and action.item:getID()==ids.book then role='reader'
 elseif action==run.bookReturn then role='return'
 elseif action==run.independent then role='tail'end
 if role then proof.order[#proof.order+1]=role end
end
function C.event(run,action,stage,succeeded)
 local proof=run.reading and(action==run.power and run.reading.power or action==run.channel and run.reading.channel)
 if not proof then return end
 proof[stage]=proof[stage]+1
 proof.sameToken=proof.sameToken and action.toolkitQueueOperation==(action==run.power and run.powerToken or run.channelToken)
 if stage=='performFinish'then
  proof.succeeded=proof.succeeded and succeeded==true
  if action==run.power then proof.observed=F.snapshot(action.device)end
 end
end
function C.beforeMove(run,q,token)
 if not run.channel then return end
 if run.power then
  assert(q.queue[3]==run.power and run.power.toolkitQueueOperation==run.powerToken
   and not run.power.action and not run.power:isStarted()and run.powerToken~=token
   and run.powerToken~=run.channelToken and run.powerToken~=run.current.toolkitQueueOperation
   and run.powerToken~=run.independent.toolkitQueueOperation,'native power pending identity/independence differs')
  unchanged(run.power.device,run.channelBaseline)
  run.reading.power.offAtMove=not run.power.deviceData:getIsTurnedOn()
 end
 assert(q.queue[run.power and 4 or 3]==run.channel and run.channel.toolkitQueueOperation==run.channelToken
  and not run.channel.action and not run.channel:isStarted()
  and run.channelToken~=token and run.channelToken~=run.current.toolkitQueueOperation
  and run.channelToken~=run.independent.toolkitQueueOperation,
  'native channel operation lost pending identity/independence before move')
end
function C.finalize(run,state)
 local proof=run.reading and run.reading.channel;if not proof then return end
 C.position(run)
 proof.producerUnchanged=RWMMergedTV.doTuneInButton==run.channelProducer
 if run.power then run.reading.power.producerUnchanged=RWMMergedTV.toggleOnOff==run.powerProducer end
 proof.observed=F.snapshot(state.tv)
end
return C
