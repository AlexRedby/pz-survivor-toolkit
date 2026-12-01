-- Real native stop entrypoint; observations never invoke a restoration controller.
local F=require 'QueueFirearmRestoration'
local C={}
local current
function C.prepare(s)
 if not F.stopStage(s.ids.case)then current=nil;return end
 current=s
 local force=F.force(s.ids.case)
 local retired=PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ForceReequip')
 if retired then retired:setValue(false) end
 assert(not PZSurvivorToolkit.Settings.forceReequip or not PZSurvivorToolkit.Settings.forceReequip(),'retired forced restoration is active')
 s.evidence.forceReequip=false;s.evidence.cancelReceipts={};s.evidence.stopCommitted=false
end
Events.OnServerCommand.Add(function(module,command,args)
 local s=current;local receipt=s and s.stopReceipt
 if not receipt or module~='PZSurvivorToolkitActions'or command~='State'or type(args)~='table'then return end
 if args.protocol==1 and args.player==s.player:getOnlineID()and args.transaction==receipt.transaction and args.kind==receipt.kind and args.token==receipt.token then
  s.evidence.cancelReceipts[#s.evidence.cancelReceipts+1]=args
 end
end)
function C.started(s,action)
 if not F.stopStage(s.ids.case)or action.character~=s.player then return end
 if action.Type=='ISEquipWeaponAction'and action.item and action.item:getID()==s.ids.gunId then
  assert(not s.stopEquip,'duplicate native firearm preparation equip');s.stopEquip=action
  s.evidence.equipNative={type=action.Type,itemId=s.ids.gunId,started=true,startedAt=getTimestampMs(),nativeSource=getFilenameOfClosure(action.perform)}
 end
end
function C.boundary(s,action,boundary,succeeded)
 if not F.stopStage(s.ids.case)then return end
 local row=action==s.stopEquip and s.evidence.equipNative
 if row and boundary=='perform'then
  if succeeded then row.completed=true else row.performEntered=true end
 end
 if action==s.stopAction then
  if boundary=='perform'or boundary=='complete'then s.evidence.stopCommitted=true end
 end
end
function C.tick(s,queue)
 local stage=F.stopStage(s.ids.case);if not stage then return end
 local e,p,ids=s.evidence,s.player,s.ids
 local gun=p:getInventory():getItemById(ids.gunId)
 if stage=='rack'and isClient()and queue.current==s.body and s.body.action and s.body:isStarted()and not e.insertStarted then
  local ack=PZSurvivorToolkit.ActionQueueAcknowledgements;local r=ack.capture(s.body)
  if r and ack.observe(s.body,r)=='started'then
   e.insertStarted={protocol=1,player=p:getOnlineID(),transaction=r.transaction,kind=r.kind,token=r.token,state=r.state}
  end
 end
 if e.canceled then
  local action=s.stopAction
  e.nativeDrained=action.action==s.stopNative and not p:getCharacterActions():contains(s.stopNative)and queue:indexOf(action)==-1
  e.nativeStopCleanup=e.nativeDrained and gun and gun:getJobDelta()==0 and not p:getVariableBoolean('isLoading')and not p:getVariableBoolean('isRacking')
  e.nativeStop=e.nativeStopCleanup and not e.stopCommitted
  return
 end
 local action=stage=='prep'and s.stopEquip or stage=='rack'and s.child or stage=='body'and s.body
 if not action or queue.current~=action or not action.action or not action:isStarted()then return end
 local ack=PZSurvivorToolkit.ActionQueueAcknowledgements
 s.stopReceipt=s.stopReceipt or ack.capture(action)
 if isClient()and(not s.stopReceipt or ack.observe(action,s.stopReceipt)~='started')then return end
 local before=assert(F.snapshot(s));local inv=p:getInventory();local mag=inv:getItemById(ids.magazineId)
 assert(gun and gun:getContainer()==inv,'firearm stop before exact pickup')
 assert(gun:getCurrentAmmoCount()==(stage=='rack'and 3 or 0)and not gun:isRoundChambered()and gun:isContainsClip()==(stage=='rack'),'firearm stop missed unpaid native boundary')
 assert(stage=='rack'and not mag or stage~='rack'and mag and mag:getContainer()==inv,'firearm stop paid/refunded exact magazine')
 if stage=='prep'then
  assert(before.primary==ids.primaryId and before.secondary==ids.secondaryId and not e.equipNative.completed and not e.bodyNative.started,'preparation stop arrived after grip payment')
 else
  assert(before.primary==ids.gunId and(before.secondary==false or before.secondary==ids.secondaryId)and e.equipNative.completed,'native firearm body lacks paid exact grip')
 end
 if stage=='rack'then assert(e.bodyNative.completed and e.childNative.sameOperation,'rack stop lacks completed exact parent or ancestry');if isClient()then assert(e.insertStarted,'rack stop lacks exact insert transaction')end end
 if stage=='prep'then e.equipNative.nativeRef=tostring(action.action)end
 s.stopAction=action;s.stopNative=action.action
 e.cancelBefore=before;e.cancelStage=stage;e.canceled=true;e.cancelEntrypoint='ISBaseTimedAction.forceStop'
 e.cancelNativeRef=tostring(action.action);e.cancelType=action.Type;e.cancelStopSource=assert(getFilenameOfClosure(action.stop))
 e.cancelStartedAt=getTimestampMs();e.cancelDuration=action.maxTime
 assert(e.cancelStopSource:match(action.Type..'.lua$'),'firearm stop callback replaced')
 if isClient()then local r=s.stopReceipt;e.cancelStarted={protocol=1,player=p:getOnlineID(),transaction=r.transaction,kind=r.kind,token=r.token,state=r.state}end
 action:forceStop()
end
function C.done(s)
 C.tick(s,ISTimedActionQueue.getTimedActionQueue(s.player))
 local e=s.evidence
 assert(e.canceled and e.nativeStop and e.nativeDrained and e.nativeStopCleanup and not e.stopCommitted and not e.tailProgress,'native firearm stop did not drain without committing or tail ran')
 if isClient()then assert(#e.cancelReceipts==1 and e.cancelReceipts[1].state=='canceled','exact native firearm canceled receipt missing')end
 local after=assert(F.snapshot(s));local stage=F.stopStage(s.ids.case)
 assert(after.primary==e.cancelBefore.primary and after.secondary==e.cancelBefore.secondary,'Canceled firearm automatically changed exact stopped hands')
 current=nil
end
return C
