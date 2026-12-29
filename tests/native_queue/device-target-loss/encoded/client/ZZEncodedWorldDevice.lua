require 'PZSurvivorToolkit/ActionQueuePanel'
require 'RadioCom/ISRadioAction'
require 'RadioCom/ISUIRadio/ISItemDropBox'
require 'RadioCom/ISUIRadio/ISSpeakerButton'
require 'RadioCom/ISUIRadio/ISVolumeBar'
require 'RadioCom/RadioWindowModules/RWMVolume'
require 'TimedActions/ISReadABook'
local F=require 'QueueEncodedWorldDevice'
local P=require 'QueueEnergyPlacement'
local config=require 'QueueTestSelection'
local stages=require('QueueCaseStages').new('device-target-loss','client1')
local JSON=require 'QueueHealthEvents'
local T=PZSurvivorToolkit
local phase,began,placement,clientPlacement,prepared,baseline,race,cleanup
local old,oldData,control,book,tail,baselineAction,raceAction
local oldVolumeCallback,oldPerformCallback,spec
local queueOption,oldQueueValue
local nextObservation

local function queue()
 return ISTimedActionQueue.getTimedActionQueue(getPlayer())
end
local function idle()
 return #queue().queue==0 and not getPlayer():hasTimedActions()
end
-- A successful client setter does not prove that the server observed it.
-- Keep both the actor queue and the unmodified replica visible on a timeout.
local function observePending()
 local action=phase=='baseline' and baselineAction or raceAction
 if not action or not nextObservation or getTimestampMs()<nextObservation then return end
 nextObservation=nil
 local q=queue()
 F.log('CLIENT_WAIT',{phase=phase,queued=q:indexOf(action),current=q.current==action,
  active=getPlayer():hasTimedActions(),allocated=action.action~=nil,started=action.started==true,
  desired=action.secondaryItem,volume=oldData:getDeviceVolume(),on=oldData:getIsTurnedOn(),
  power=oldData:getPower(),index=old:getObjectIndex(),acknowledged=(phase=='baseline' and baseline or race)~=nil})
end
local function command(name)
 sendClientCommand(F.module,name,{case=F.case,origin=placement and placement.target,key=spec and spec.key})
end
local function fail(problem)
 if phase=='done' then return end
 if queueOption then queueOption:setValue(oldQueueValue) end
 stages:fail(problem)
 phase='done';print('[QUEUE_TEST] FAIL device-target-loss encoded client '..tostring(problem))
end
Events.OnServerCommand.Add(function(module,name,args)
 if module~=F.module or phase=='done' then return end
 local ok,problem=pcall(function()
  assert(type(args)=='table','fixture acknowledgement missing')
  if name=='Failed' then error(args.reason) end
  if name=='Prepared' then
   assert(phase=='prepareAuthority' and not prepared,'unexpected fixture prepare acknowledgement')
   prepared=args;spec=args.spec;phase='replicas'
   return
  end
  assert(spec and args.key==spec.key,'fixture acknowledgement identity differs')
  if name=='Armed' then
   assert(phase==(args.swapped and 'armReplacement' or 'armBaseline'),'unexpected server observer arm')
   phase=args.swapped and 'runReplacement' or 'runBaseline'
  elseif name=='Received' then
   assert(phase==(args.swapped and 'replacement' or 'baseline'),'unexpected authority receiver exit')
   F.log('CLIENT_RECEIVED',args)
   if args.swapped then assert(not race);race=args else assert(not baseline);baseline=args end
  elseif name=='Cleaned' then assert(phase=='cleanup' and not cleanup);cleanup=args
  else error('unknown encoded fixture acknowledgement') end
 end)
 if not ok then fail(problem) end
end)

local function enqueue(player,value)
 assert(idle() and P.at(player,spec.origin),'volume callback requires idle adjacent actor')
 assert(F.find(spec.target,spec.key..':old')==old and old:getObjectIndex()==spec.index
  and old:getDeviceData()==oldData and oldData:getParent()==old and oldData:getIsTurnedOn(),
  'volume callback lost original TV binding before encoding')
 assert(RWMVolume.onVolumeChange==oldVolumeCallback and ISRadioAction.perform==oldPerformCallback,
  'native volume callback identity changed')
 local panel=RWMVolume:new(-1000,-1000,300,100);panel:initialise();panel:instantiate()
 assert(panel:readFromObject(player,old,oldData,'IsoObject'),'native RWM volume rejected fixture TV')
 local function invoke() panel:onVolumeChange(value*panel.volumeBar:getVolumeSteps()) end
 if config.mode=='toolkit' then T.ActionQueueOperations.run(invoke) else invoke() end
 local found
 for _,action in ipairs(queue().queue) do
  if getmetatable(action)==ISRadioAction and action.mode=='SetVolume' then
   assert(not found,'duplicate native volume operation');found=action
  end
 end
 assert(found and found.device==old and found.deviceData==oldData and found.secondaryItem==value
  and found.maxTime==30,'native RWM SetVolume binding/duration differs')
 return found
end

require('QueuePreflight').onGameStart(Events,function()
 stages:setup(F.case);phase='place';began=getTimestampMs()
end)
require('QueuePreflight').onTick(Events,function()
 if not phase or phase=='done' then return end
 local ok,problem=pcall(function()
  local player=getPlayer()
  if not isClient() or not isIngameState() or not player or not player:getSquare()
   or player:getOnlineID()<0 or player:getUsername()~='client1' then return end
  assert(getTimestampMs()-began<180000,'fixture timeout in '..phase)
  if phase=='baseline' or phase=='replacement' then observePending() end
  if phase=='place' then
   if not placement then
    queueOption=PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue')
    oldQueueValue=queueOption:getValue();queueOption:setValue(config.mode=='toolkit')
    assert(T.Settings.actionQueue()==(config.mode=='toolkit') and not player:isTimedActionInstant())
    oldVolumeCallback,oldPerformCallback=RWMVolume.onVolumeChange,ISRadioAction.perform
    player:setGodMod(true);player:setGhostMode(true);player:setAutoDrink(false)
    if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false) end
    -- Keep the actor clear of the TV when native collision starts.
    placement=P.beginCentered(player,P.choose(player,function(origin)
     for _,where in ipairs({F.offset(origin,-1,0),F.offset(origin,1,0),F.offset(origin,0,1)}) do
      if F.square(where):getObjects():size()~=1 then return false end
     end
     return true
    end))
   end
   clientPlacement=P.poll(placement)
   if clientPlacement then phase='prepareAuthority';command('Prepare') end
  elseif phase=='replicas' then
   old=F.find(spec.target,spec.key..':old');control=F.find(spec.control,spec.key..':control')
   book=player:getInventory():getItemById(spec.bookId)
   if not old or not control or not book then return end
   oldData=old:getDeviceData()
   if not oldData:canBePoweredHere() then return end
   assert(old:getObjectIndex()==spec.index and F.closes(oldData:getDeviceVolume(),.5)
    and F.closes(control:getDeviceData():getDeviceVolume(),.5) and old~=control
    and book:getContainer()==player:getInventory() and book:getFullType()==F.bookType
    and book:getNumberOfPages()==spec.bookPages,'initial fixture replica identity/state differs')
   book:setAlreadyReadPages(spec.bookPages-2);player:setAlreadyReadPages(F.bookType,spec.bookPages-2)
   stages:gameplay();phase='armBaseline';command('ArmBaseline')
  elseif phase=='runBaseline' then
   baselineAction=enqueue(player,.25);phase='baseline'
   nextObservation=getTimestampMs()+10000
  elseif phase=='baseline' and baseline and idle() then
   assert(F.closes(oldData:getDeviceVolume(),.25) and not F.find(spec.target,spec.key..':replacement'),
    'unchanged target control did not apply native volume')
   phase='armReplacement';command('ArmReplacement')
  elseif phase=='runReplacement' then
   raceAction=enqueue(player,.75)
   tail=ISReadABook:new(player,book);ISTimedActionQueue.add(tail)
   assert(queue():indexOf(raceAction)>0 and queue():indexOf(tail)>queue():indexOf(raceAction)
    and not tail.action,'unrelated book is not pending behind native setter')
   phase='replacement'
   nextObservation=getTimestampMs()+10000
  elseif phase=='replacement' and race and idle() then
   local replacement=F.find(spec.target,spec.key..':replacement')
   if not replacement or F.find(spec.target,spec.key..':old') then return end
   if not F.closes(replacement:getDeviceData():getDeviceVolume(),.75) then return end
   assert(replacement~=old and replacement:getDeviceData()~=oldData and replacement:getObjectIndex()==spec.index
    and F.find(spec.control,spec.key..':control')==control and F.closes(control:getDeviceData():getDeviceVolume(),.5)
    and F.closes(oldData:getDeviceVolume(),.75) and baselineAction~=raceAction
    and RWMVolume.onVolumeChange==oldVolumeCallback and ISRadioAction.perform==oldPerformCallback
    and book:getAlreadyReadPages()==spec.bookPages and player:getAlreadyReadPages(F.bookType)==spec.bookPages,
    'replacement replica, unrelated control, native bindings or independent book differs')
   F.log('CLIENT_EFFECT',{key=spec.key,index=spec.index,replicaVolume=replacement:getDeviceData():getDeviceVolume(),
    controlVolume=control:getDeviceData():getDeviceVolume(),senderVolume=oldData:getDeviceVolume(),
    differentReplica=true,nativeCallbacks=true,independentBook=true,bookPages=book:getAlreadyReadPages()})
   stages:cleanup();phase='cleanup';command('Cleanup')
  elseif phase=='cleanup' and cleanup and idle() then
   if F.find(spec.target,spec.key..':replacement') or F.find(spec.control,spec.key..':control')
    or F.find(spec.generator,spec.key..':generator') or player:getInventory():getItemById(spec.bookId) then return end
   queueOption:setValue(oldQueueValue);stages:complete()
   JSON.emit({event='case',suite='device-target-loss',id=F.case,actor='client1',mode=config.mode,kind='mp',
    status='captured',clientPlacement=clientPlacement,prepared=prepared,baseline=baseline,race=race,cleanup=cleanup,
    queueEnabled=config.mode=='toolkit',clientCleanup=true})
   print('[ENCODED_WORLD_DEVICE] COMPLETE');phase='done'
  end
 end)
 if not ok then fail(problem) end
end)
