require 'ISUI/Hutch/ISHutchUI'
require 'TimedActions/Animals/ISHutchCleanFloor'
local F=require 'QueueHutchRestoration'
local Proof=require 'PZSurvivorToolkit/SourceProof'
local C={};local observed
local methods={'new','isValid','waitToStart','clean','update','start','stop','perform','complete','animEvent','serverStart','getDuration','forceStop'}
local function id(item)return item and item:getID()or false end
local function intact(o)
 assert(ISHutchUI.onCleanFloor==o.producer,'installed hutch UI callback changed')
 for _,name in ipairs(methods)do assert(ISHutchCleanFloor[name]==o.methods[name],'installed hutch method changed '..name)end
end
Events.OnServerCommand.Add(function(module,command,args)
 local o=observed
 if not o or module~='PZSurvivorToolkitActions'or command~='State'or args.protocol~=1 or args.kind~='ISHutchCleanFloor'
  or args.player~=o.player:getOnlineID()then return end
 o.wire[#o.wire+1]={protocol=args.protocol,player=args.player,kind=args.kind,token=args.token,transaction=args.transaction,state=args.state,hutchOutcome=args.hutchOutcome or false}
end)
function C.produce(state,evidence)
 local p,ids=state.player,state.ids
 local hutch=assert(F.target(ids))
 assert(Proof.matches('media/lua/client/ISUI/Hutch/ISHutchUI.lua',850519001,nil,true)
  and Proof.matches('media/lua/shared/TimedActions/Animals/ISHutchCleanFloor.lua',834386720,nil,true),'native hutch source changed')
 require('PZSurvivorToolkit/ActionQueueHutchRestoration').install()
 local callback=assert(ISHutchUI.onCleanFloor)
 assert(Proof.closure(callback,'ActionQueueHutchRestoration.lua'),'owned native hutch UI adapter unavailable')
 -- Show the actual UI and dispatch its actual clean button's target/callback.
 local ui=assert(ISHutchUI.ShowWindow(p,hutch))
 assert(getmetatable(ui)==ISHutchUI,'native hutch window instance class differs')
 local button=assert(ui.roostParentPanel.birdPooCleanBtn)
 assert(button.target==ui and button.onclick==callback,'native hutch clean button wiring differs')
 observed={player=p,ids=ids,producer=callback,methods={},wire={},ui=ui}
 for _,name in ipairs(methods)do observed.methods[name]=ISHutchCleanFloor[name]end
 evidence.menu={exact=true,entrypoint='ISHutchUI.ShowWindow/roostParentPanel.birdPooCleanBtn',source=getFilenameOfClosure(callback),
  nativeUI=true,inputId=ids.toolId,waterId=ids.waterId,bleachId=ids.bleachId}
 button.onclick(button.target,button)
 ui:close()
 local queue=ISTimedActionQueue.getTimedActionQueue(p)
 for _,action in ipairs(queue.queue)do if action.Type=='ISHutchCleanFloor'then assert(not observed.body,'duplicate hutch body');observed.body=action end end
 local body=assert(observed.body,'native UI did not queue hutch cleaning')
 assert(getmetatable(body)==ISHutchCleanFloor and body.hutch==hutch and id(body.mop)==ids.toolId
  and id(body.water)==ids.waterId and id(body.bleach)==ids.bleachId and body.maxTime==125,'native hutch body inputs or duration differ')
 return{producer='ISHutchUI.onCleanFloor',bodyType='ISHutchCleanFloor',expectedBodyItemId=ids.toolId}
end
function C.tick(state,evidence,queue)
 local o=assert(observed);intact(o)
 local action=queue.current
 if not action or not action.action or not action:isStarted()or action:getJobDelta()<=0 then return end
 if action==o.body then
  assert(not o.native or o.native==action.action,'native hutch allocation replaced');o.native=action.action
  evidence.nativeRef=tostring(o.native)
  o.receipt=o.receipt or isClient()and PZSurvivorToolkit.ActionQueueAcknowledgements.capture(action)or nil
  if not evidence.usedTool then
   evidence.usedTool=id(state.player:getPrimaryHandItem());evidence.bodyHands={primary=evidence.usedTool,secondary=id(state.player:getSecondaryHandItem())}
   evidence.usedTarget=action.hutch==F.target(state.ids);evidence.running=F.snapshot(state)
  end
  if state.ids.case=='animal-hutch-stop'and not evidence.stoppedByPlayer and(not isClient()or o.receipt)then
   evidence.stopDelta=action:getJobDelta();assert(evidence.stopDelta<.1,'hutch cancellation missed pre-debit boundary')
   evidence.beforeStop=F.snapshot(state);assert(evidence.beforeStop.dirt==state.ids.baseline.dirt,'hutch already cleaned before cancellation')
   evidence.stoppedByPlayer=true;action:forceStop()
  end
 elseif action.Type=='ISDrinkFluidAction'and id(action.item)==state.ids.tailId and not evidence.beforeTail then evidence.beforeTail=F.snapshot(state)end
end
function C.done(state,evidence,bodyAction,bodyReceipt)
 local o=assert(observed);intact(o)
 assert(bodyAction==o.body and evidence.usedTarget and evidence.usedTool==state.ids.toolId,'exact native hutch body was not observed')
 if isClient()then
  local ack=PZSurvivorToolkit.ActionQueueAcknowledgements;local record=o.receipt or bodyReceipt
  local terminal=record and ack.observe(bodyAction,record)
  local rows={};for _,row in ipairs(o.wire)do if record and row.transaction==record.transaction and row.token==record.token then rows[#rows+1]=row end end
  local stop=state.ids.case=='animal-hutch-stop';local expected=stop and'canceled'or'completed';local wire=rows[#rows]
  if not wire or wire.state~=expected then o.deadline=o.deadline or getTimestampMs()+5000;if getTimestampMs()<o.deadline then return false end end
  evidence.hutchReceipt=record and{transaction=record.transaction,token=record.token,kind=record.kind}or false
  evidence.hutchTerminal=terminal or false;evidence.hutchOutcome=record and ack.hutchOutcome(bodyAction,record)or false
  evidence.hutchReceipts=rows
 end
 evidence.nativeMethodsUnchanged=true;observed=nil
end
return C
