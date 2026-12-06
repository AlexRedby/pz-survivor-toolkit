-- Reuse R07's exact empty-sack fixture and native collection producer.
local F=require 'QueueConsumableRestoration'
local C={}
local active
PZSurvivorToolkit.ActionQueueLifecycle.registerObserver('fixture-release-compost',{
 begin=function(action,boundary)
  if active and action==active.body and boundary=='perform'then
   active.native=action.action
   return true
  end
  return false
 end,
 finish=function(action,boundary,succeeded)
  if active and action==active.body and boundary=='perform'then
   active.performed=succeeded==true and active.native~=nil and action.action==active.native
  end
 end,
})
function C.produce(s,evidence)
 local p,ids=s.player,s.ids;local input=assert(F.find(p,ids.inputId))
 local compost=F.compost(ids);if not compost or compost:getCompost()~=35 then return false end
 local pane=getPlayerInventory(p:getPlayerNum());local available=false
 for _,entry in ipairs(pane.backpacks)do if entry.inventory==s.bag:getItemContainer()then available=true end end
 if not available then return false end
 ISWorldObjectContextMenu.onGetCompost(compost,input,p)
 local body
 for _,action in ipairs(ISTimedActionQueue.getTimedActionQueue(p).queue)do
  if action.Type=='PZSurvivorToolkitCollectCompost'then
   assert(not body and action.item==input,'collect compost selected a foreign empty sack');body=action
  end
 end
 assert(body,'collect compost lost its native derived body')
 active={state=s,evidence=evidence,body=body}
 return{producer='ISWorldObjectContextMenu.onGetCompost',bodyType='PZSurvivorToolkitCollectCompost',expectedBodyItemId=ids.inputId,inputId=ids.inputId}
end
function C.install(config,context)
 if not config.options.compost_confirmation_delay then return end
 local held,released,delivered
 Events.OnServerCommand.Add(function(module,command,args)
  local s,e=context.current()
  if module=='PZSurvivorToolkitCompost'and command=='Collected'then
   assert(held and not delivered and args.input==held.inputId and args.output==held.outputId and args.actor==held.actor,'foreign/duplicate delayed compost result arrived')
   delivered={inputId=args.input,outputId=args.output,actor=args.actor,at=getTimestampMs()};e.compostDelay.delivered=delivered;return
  end
  if module~='ModToolRestorationTest'then return end
  if command=='CompostHeld'then
   assert(s and s.ids.case=='compost'and args.inputId==s.ids.inputId and not held,'unexpected delayed compost identity')
   held=args;e.compostDelay={milliseconds=1000,held=args,samples={}}
  elseif command=='CompostReleased'then
   assert(held and not released and args.inputId==held.inputId and args.outputId==held.outputId,'unexpected compost confirmation release')
   released=args;e.compostDelay.released=args
  end
 end)
 return{poll=function()
  if not held or released or delivered then return end
  local s,e,body,captured=context.current();assert(active and active.state==s and body==active.body,'delayed compost body identity changed')
  local output=F.find(s.player,held.outputId);if not output then return end
  assert(output:getFullType()=='Base.CompostBag'and output:getContainer()==s.player:getInventory(),'compost returned before exact result confirmation')
  assert(not F.find(s.player,s.ids.inputId)and not e.tailProgress,'compost input or independent tail advanced before confirmation')
  local queue=context.queue();local gone=queue:indexOf(body)==-1
  local drained=body.action and not s.player:getCharacterActions():contains(body.action)or false
  local sample={at=getTimestampMs(),outputId=output:getID(),container='root',tailStarted=e.tailProgress,
   bodyGone=gone,nativeDrained=drained,performed=active.performed==true,
   nativeRef=body.action and tostring(body.action)or false,
   ack=captured and PZSurvivorToolkit.ActionQueueAcknowledgements.observe(body,captured)or false}
  e.compostDelay.samples[#e.compostDelay.samples+1]=sample
  if not e.compostDelay.observed and gone and drained and active.performed then
   e.compostDelay.observed=true
   sendClientCommand('ModToolRestorationTest','CompostObserved',{case=s.ids.case,inputId=s.ids.inputId,
    outputId=output:getID(),container='root',tailStarted=false,nativeCompleted=true})
  end
 end,complete=function()
  local s,e=context.current()
  if s.ids.case=='compost'then assert(held and released and delivered and e.compostDelay.observed,'genuine delayed collect-compost confirmation never exercised')end
 end}
end
return C
