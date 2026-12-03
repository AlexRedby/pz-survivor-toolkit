require 'ISUI/ISModalDialog'
require 'ISUI/Animal/ISAnimalContextMenu'
require 'TimedActions/Animals/ISKillAnimal'
local F=require 'QueueSlaughterRestoration'
local Proof=require 'PZSurvivorToolkit/SourceProof'
local C={};local observed
local methods={'new','isValid','waitToStart','update','start','stop','perform','complete','kill','canKillAnimal','getDuration','forceStop'}
local function id(item)return item and item:getID()or false end
local function find(menu,callback,p,animal)
 local result
 for _,option in ipairs(menu.options)do
  if option.onSelect==callback and option.target==animal and option.param1==p then
   assert(not result,'duplicate exact native slaughter option');result=option
  end
  if option.subOption then local child=find(menu:getSubMenu(option.subOption),callback,p,animal)
   if child then assert(not result,'duplicate slaughter submenu');result=child end
  end
 end
 return result
end
local function intact(o)
 assert(AnimalContextMenu.onKillAnimal==o.producer and AnimalContextMenu.onKillAnimalConfirm==o.confirm,
  'installed slaughter menu callback changed')
 for _,name in ipairs(methods)do assert(ISKillAnimal[name]==o.methods[name],'native slaughter method changed '..name)end
end
Events.OnServerCommand.Add(function(module,command,args)
 local o=observed
 if not o or module~='PZSurvivorToolkitActions'or command~='State'or args.protocol~=1 or args.kind~='ISKillAnimal'
  or args.player~=o.player:getOnlineID()then return end
 o.wire[#o.wire+1]={protocol=args.protocol,player=args.player,kind=args.kind,token=args.token,transaction=args.transaction,state=args.state}
end)
local function ordinaryBody(o,body)
 assert(getmetatable(body)==ISKillAnimal and body.Type=='ISKillAnimal'and body.character==o.player
  and body.animal==o.animal and not body.item and not body.weapon
  and not body.onStartFunc and not body.onCompleteFunc and not body.onCancelFunc,
  'native slaughter exact body identity or callbacks differ')
 for _,name in ipairs(methods)do assert(body[name]==o.methods[name],'native slaughter body method changed '..name)end
 assert(not o.player:isTimedActionInstant()and body:getDuration()==80,'native slaughter ordinary getDuration differs')
 assert(type(body.maxTime)=='number'and body.maxTime==body.maxTime and body.maxTime>1 and body.maxTime<math.huge,
  'native slaughter actual maxTime is not finite and ordinary')
 assert(body:isValid(),'native slaughter exact body is invalid')
end
function C.produce(state,evidence)
 local p,ids=state.player,state.ids;local animal=assert(F.target(ids))
 assert(animal==state.animal and not p:isTimedActionInstant(),'ordinary exact live slaughter target required')
 if not observed then
 assert(Proof.matches('media/lua/client/ISUI/Animal/ISAnimalContextMenu.lua',767223807,nil,true)
  and Proof.matches('media/lua/shared/TimedActions/Animals/ISKillAnimal.lua',3892989302,nil,true),'native slaughter source changed')
 local callback,confirm=assert(AnimalContextMenu.onKillAnimal),assert(AnimalContextMenu.onKillAnimalConfirm)
 assert(Proof.closure(callback,'ISAnimalContextMenu.lua')and Proof.closure(confirm,'ActionQueueKillRestoration.lua'),
  'native world-menu producer or slaughter own-return confirmation missing')
 local tool=ids.toolId and assert(p:getInventory():getItemById(ids.toolId))
 if tool then
  local eligible=p:getInventory():getAllTagEval(ItemTag.KILL_ANIMAL,function(item)return not item:isBroken()end)
  assert(tool:getContainer()==p:getInventory()and not eligible:isEmpty()and eligible:get(0)==tool,
   'native slaughter menu did not select the exact usable pocket knife')
 else assert(animal:canBeKilledWithoutWeapon(),'native unarmed slaughter unavailable')end
 local menu=assert(ISContextMenu.get(p:getPlayerNum(),0,0));AnimalContextMenu.doMenu(p:getPlayerNum(),menu,animal,false)
 local option=assert(find(menu,callback,p,animal),'actual animal world menu has no exact slaughter option')
 assert(not option.notAvailable,'native slaughter option disabled')
 observed={player=p,ids=ids,animal=animal,producer=callback,confirm=confirm,methods={},wire={},selectedAt=getTimestampMs()}
 for _,name in ipairs(methods)do observed.methods[name]=ISKillAnimal[name]end
 option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4);menu:hideAndChildren()
 -- AddUI queues the native modal for the next UI frame. The common producer
 -- retries after false; never reopen the world menu while this selection waits.
 return false
 end
 local o=observed;assert(o.ids==ids and o.player==p and o.animal==animal,'slaughter selection crossed fixture identity');intact(o)
 local callback,confirm=o.producer,o.confirm
 local tool=ids.toolId and assert(p:getInventory():getItemById(ids.toolId))
 local windows=UIManager.getUI();local modal
 for i=0,windows:size()-1 do local element=windows:get(i);local ui=element and element.getTable and element:getTable()
  if type(ui)=='table'and getmetatable(ui)==ISModalDialog and ui:getIsVisible()
   and ui.animal==animal and ui.playerObj==p and ui.onclick==confirm then
   assert(not modal,'duplicate native slaughter confirmation');modal=ui
  end
 end
 if not modal then
  assert(getTimestampMs()-o.selectedAt<10000,'native slaughter confirmation did not appear in UIManager');return false
 end
 assert(modal.yes and modal.yes.internal=='YES'and modal.yes.target==modal
  and modal.yes.onclick==ISModalDialog.onClick,'real native slaughter YES button missing')
 evidence.menu={exact=true,nativeWorldMenu=true,entrypoint='AnimalContextMenu.doMenu/onKillAnimal/YES',
  source=getFilenameOfClosure(callback),confirmSource=getFilenameOfClosure(confirm),targetId=ids.targetId,
  inputId=ids.toolId,root=tool and tool:getContainer()==p:getInventory()or false,confirmation='YES'}
 modal.yes.onclick(modal.yes.target,modal.yes)
 -- RemoveElement is also deferred. Native destroy hides the window and marks
 -- it removed immediately; confirm actual UI-list removal after the body.
 assert(not modal:getIsVisible()and modal.removed==true,'native slaughter YES did not hide/remove its modal')
 o.modal=modal
 for _,action in ipairs(ISTimedActionQueue.getTimedActionQueue(p).queue)do
  if action.Type=='ISKillAnimal'then assert(not observed.body,'duplicate slaughter body');observed.body=action end
 end
 local body=assert(observed.body,'native YES queued no world slaughter body')
 ordinaryBody(o,body)
 -- An empty native queue calls begin/create inside add(). Unarmed slaughter
 -- may therefore already have its scaled maxTime here; armed slaughter can
 -- still be waiting behind equip. getDuration remains the stock base value.
 o.native=body.action
 return{producer='AnimalContextMenu.doMenu/onKillAnimal/YES',bodyType='ISKillAnimal',expectedBodyItemId=false,
  nativeDuration=body:getDuration(),bodyDuration=body.maxTime,
  producerBodyDuration=body.maxTime,bodyAllocatedAtProduce=body.action~=nil}
end
function C.tick(state,evidence,queue)
 local o=assert(observed);intact(o);local action=queue.current
 if not action or not action.action or not action:isStarted()or action:getJobDelta()<=0 then return end
 if action==o.body then
  ordinaryBody(o,action)
  assert(not o.native or o.native==action.action,'native slaughter allocation replaced');o.native=action.action
  assert(not o.progressMaxTime or o.progressMaxTime==action.maxTime,'native slaughter progressed maxTime changed')
  o.progressMaxTime=action.maxTime
  evidence.nativeRef=tostring(o.native);evidence.nativeDuration=action:getDuration()
  evidence.bodyDuration=action.maxTime;evidence.bodyProgress=true;evidence.bodyItemId=false
  o.receipt=o.receipt or isClient()and PZSurvivorToolkit.ActionQueueAcknowledgements.capture(action)or nil
  if not evidence.running then
   evidence.usedTool=state.ids.toolId;evidence.usedTarget=action.animal==state.animal
   evidence.bodyHands={primary=id(state.player:getPrimaryHandItem()),secondary=id(state.player:getSecondaryHandItem())}
   evidence.running=F.snapshot(state)
  end
  if F.stop(state.ids.case)and not evidence.stoppedByPlayer and(not isClient()or o.receipt)then
   evidence.stopDelta=action:getJobDelta();assert(evidence.stopDelta<.1,'slaughter stop missed early pre-death boundary')
   evidence.beforeStop=assert(F.snapshot(state))
   assert(evidence.beforeStop.animal.health>0 and not evidence.beforeStop.animal.dead
    and #evidence.beforeStop.corpses==0,'native slaughter already paid before stop')
   evidence.stoppedByPlayer=true;action:forceStop()
  end
 elseif action.Type=='ISDrinkFluidAction'and id(action.item)==state.ids.tailId then
  evidence.tailProgress=true;if not evidence.beforeTail then evidence.beforeTail=F.snapshot(state)end
 end
end
function C.done(state,evidence,bodyAction,bodyReceipt)
 local o=assert(observed);intact(o)
 assert(o.modal and not o.modal:getIsVisible()and o.modal.removed==true
  and not UIManager.getUI():contains(o.modal.javaObject),'native slaughter modal remained managed after the body')
 assert(bodyAction==o.body and evidence.running and evidence.usedTarget,'exact native slaughter body was not observed')
 if isClient()then
  local record=o.receipt or bodyReceipt;local ack=PZSurvivorToolkit.ActionQueueAcknowledgements
  local terminal=record and ack.observe(bodyAction,record)
  local rows={};for _,row in ipairs(o.wire)do if record and row.transaction==record.transaction and row.token==record.token then rows[#rows+1]=row end end
  local expected=F.stop(state.ids.case)and'canceled'or'completed';local wire=rows[#rows]
  if not wire or wire.state~=expected then o.deadline=o.deadline or getTimestampMs()+5000;if getTimestampMs()<o.deadline then return false end end
  evidence.slaughterReceipt=record and{transaction=record.transaction,token=record.token,kind=record.kind}or false
  evidence.slaughterTerminal=terminal or false;evidence.slaughterReceipts=rows
 end
 evidence.nativeMethodsUnchanged=true;observed=nil
end
return C
