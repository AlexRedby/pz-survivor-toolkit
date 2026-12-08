-- Observe the unchanged native TV channel button, without manufacturing a producer scope.
local F=require 'QueueCraftUIChannel'
local C={isCase=F.isCase}
function C.enqueue(run,player,state,ids)
 if not ids.channel then return end
 require 'RadioCom/RadioWindowModules/RWMMergedTV'
 local source=require 'PZSurvivorToolkit/SourceProof'
 assert(source.closure(RWMMergedTV.doTuneInButton,'RWMMergedTV.lua')
  and source.closure(RWMPanel.doWalkTo,'RWMPanel.lua')and source.closure(ISRadioAction.new,'ISRadioAction.lua'),
  'native channel producer/constructor source changed')
 run.channelProducer=RWMMergedTV.doTuneInButton
 local panel=RWMMergedTV:new(-1000,-1000,300,100);panel:initialise();panel:instantiate()
 assert(panel:readFromObject(player,state.tv,state.tv:getDeviceData(),'IsoObject'))
 local q=ISTimedActionQueue.getTimedActionQueue(player);local before=#q.queue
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
 run.channelSquare=player:getSquare()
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
 if action==run.channel then
  role='channel';proof.starts=proof.starts+1
  proof.sameToken=action.toolkitQueueOperation==run.channelToken
  proof.sameAction=action.device==state.tv and action.deviceData==state.tv:getDeviceData()
   and action.secondaryItem==ids.channel.target and action.mode=='SetChannel'
 elseif members and action==members[1]then role='craft'
 elseif action.Type=='ISReadABook'and action~=run.current and action.item and action.item:getID()==ids.book then role='reader'
 elseif action==run.bookReturn then role='return'
 elseif action==run.independent then role='tail'end
 if role then proof.order[#proof.order+1]=role end
end
function C.event(run,action,stage,succeeded)
 local proof=run.reading and run.reading.channel
 if not proof or action~=run.channel then return end
 proof[stage]=proof[stage]+1
 if stage=='performFinish'then proof.succeeded=proof.succeeded and succeeded==true end
end
function C.beforeMove(run,q,token)
 if not run.channel then return end
 assert(q.queue[3]==run.channel and run.channel.toolkitQueueOperation==run.channelToken
  and not run.channel.action and not run.channel:isStarted()
  and run.channelToken~=token and run.channelToken~=run.current.toolkitQueueOperation
  and run.channelToken~=run.independent.toolkitQueueOperation,
  'native channel operation lost pending identity/independence before move')
end
function C.finalize(run,state)
 local proof=run.reading and run.reading.channel;if not proof then return end
 C.position(run)
 proof.producerUnchanged=RWMMergedTV.doTuneInButton==run.channelProducer
 proof.observed=F.snapshot(state.tv)
end
return C
