require 'TimedActions/ISClothingExtraAction'
require 'PZSurvivorToolkit/ActionQueue'
local F=require 'QueueClothingTransform';local JSON=require 'QueueHealthEvents';local config=require 'QueueTestSelection'
local T=PZSurvivorToolkit
local started,done=false,false
local phase,index,since='prepare',1,0
local ids,receipt,authority,previous,action,quiet,localResult,producer
local function now()return getTimestampMs()end
local function case()return config.cases[index]end
local function raw(marker,value)print('[CLOTHING_TRANSFORM] '..marker..' '..JSON.encode(value))end
local function emit(row)row.suite,row.kind,row.mode,row.actor='clothing-transform',config.kind,config.mode,'client1';JSON.emit(row)end
local function empty()local q=ISTimedActionQueue.getTimedActionQueue(getPlayer());return #q.queue==0 and not getPlayer():hasTimedActions()end
local function fail(error)if done then return end;emit({event='case',id=case(),status='failed',reason=tostring(error),phase=phase});print('[QUEUE_TEST] FAIL clothing-transform '..tostring(error));done=true end
local function request(command)
 if isClient()then sendClientCommand('ClothingTransformTest',command,{case=case(),id=localResult and localResult.id});return end
 if command=='Prepare'then authority=F.prepare(getPlayer(),case(),previous);previous=nil;ids=authority.ids;raw('PREPARED',ids)
 else receipt=assert(F.snapshot(getPlayer(),ids));raw('VERIFIED',receipt)end
end
Events.OnServerCommand.Add(function(module,command,args)
 if module~='ClothingTransformTest'or done then return end
 if command=='Failed'then fail(args.error)
 elseif args.case==case()then if command=='Prepared'then ids=args elseif command=='Verified'then receipt=args end end
end)
require('QueuePreflight').onGameStart(Events,function()started=true;since=now()end)
require('QueuePreflight').onTick(Events,function()
 if not started or done then return end
 local ok,error=pcall(function()
  local player=getPlayer();if not player or not player:getSquare()then return end
  assert(now()-since<90000,'transform timeout phase='..phase)
  if phase=='prepare'then
   assert(empty(),'transform initial queue not idle')
   assert(not getActivatedMods():contains('P4TidyUpMeister')and P4TidyUpMeister==nil,'P4 must be absent')
   local enabled=case()=='editor-on'
   PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(enabled)
   assert(T.Settings.actionQueue()==enabled,'editor option transition failed')
   phase='prepared';request('Prepare');return
  elseif phase=='prepared'and ids then
   local old=player:getInventory():getItemById(ids.id)
   if not old or player:getWornItem(old:getBodyLocation())~=old then return end
   assert(old:getFullType()=='Base.Jacket_WhiteTINT'and tostring(old:getBodyLocation())=='base:jacket','wrong original jacket')
   local options,extras=old:getClothingItemExtraOption(),old:getClothingItemExtra();local extra
   for i=0,options:size()-1 do if options:get(i)=='OpenJacket'then extra=moduleDotType(old:getModule(),extras:get(i))end end
   assert(extra=='Base.Jacket_WhiteTINTOPEN','selected Open variant missing')
   local q=ISTimedActionQueue.getTimedActionQueue(player)
   producer=ISInventoryPaneContextMenu.onClothingItemExtra
   producer(old,extra,player)
   assert(#q.queue==1 and q.queue[1].Type=='ISClothingExtraAction','actual menu producer added unexpected work')
   action=q.queue[1];assert(action.item==old and action.extra==extra and action.maxTime==1,'native constructor identity/duration changed')
   phase='running';return
  elseif phase=='running'then
   if not empty()then quiet=nil;return end
   localResult=F.snapshot(player,ids);if not localResult then return end
   quiet=quiet or now()
   if now()-quiet>=2000 then phase='verified';request('Verify')end
  elseif phase=='verified'and receipt then
   assert(empty()and receipt.id==localResult.id and receipt.oldId==ids.id,'exact transformed authority identity differs')
   assert(action.action and ISInventoryPaneContextMenu.onClothingItemExtra==producer,'native producer was changed or never allocated')
   assert(T.Settings.actionQueue()==(case()=='editor-on'),'editor option changed during action')
   emit({event='case',id=case(),status='passed',ids=ids,client=localResult,server=receipt,editorEnabled=T.Settings.actionQueue(),
    nativeDuration=action.maxTime,producer='ISInventoryPaneContextMenu.onClothingItemExtra',queueIdle=true,settleMilliseconds=now()-quiet})
   if authority then authority.resultId=receipt.id end
   previous=authority;index=index+1
   if not case()then emit({event='complete',cases=config.cases,expected=#config.cases,performed=index-1,failed=0,skipped=0});print('[CLOTHING_TRANSFORM] COMPLETE');done=true;return end
   ids,receipt,authority,action,quiet,localResult,producer=nil,nil,nil,nil,nil,nil,nil;phase='prepare';since=now()
  end
 end)
 if not ok then fail(error)end
end)
