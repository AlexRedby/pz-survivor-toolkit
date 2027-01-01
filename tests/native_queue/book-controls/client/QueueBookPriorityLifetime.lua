-- The priority bank uses temporary rows. The separate gesture run watches
-- only members of the original queue, its real panel and the resumed reader.
local M={}

local function counts(...)
 local result=bookControlsWatch(...)
 local _,_,collections=bookControlsDecisionCosts()
 result.collections=assert(collections)
 return result
end

local function decisionBank(policy,q,action,volume,clock)
 local bank={queueCount=#q.queue,action=tostring(action),metrics={}}
 for _,name in ipairs({'priorityIntent','evaluatePriority'})do
  local decide=policy[name]
  local row={name=name,samples={}}
  for i=0,20 do
   local cpu,bytes,collections,ms=bookControlsDecisionCosts()
   local started=clock()
   local decision=decide(q,action,true)
   local elapsed=clock()-started
   local cpu2,bytes2,collections2,ms2=bookControlsDecisionCosts()
   local blocker=decision.blocker
   assert(decision.reason=='edit_required_state'and not decision.allowed and not decision.candidate
    and rawequal(blocker,volume)and rawequal(decision.resource,volume.device),
    'priority power-off did not invalidate the original TV setter: '..name..'/'..#q.queue..'/'
      ..tostring(decision.reason)..'/'..tostring(blocker and blocker.Type))
   if name=='priorityIntent'then assert(not decision.snapshot and decision.allowed==nil)
   else assert(decision.allowed==false)end
   if i==0 then row.blocker=tostring(blocker);row.reason=decision.reason end
   local sample={wallMs=elapsed,cpuMs=(cpu2-cpu)/1000000,bytes=bytes2-bytes,
    collections=collections2-collections,collectionMs=ms2-ms}
   if i==0 then row.first=sample else row.samples[i]=sample end
  end
  bank.metrics[#bank.metrics+1]=row
 end
 return bank
end

local function poweredTV(action,volume)
 local tv,data=volume.device,volume.deviceData
 return instanceof(tv,'IsoTelevision')and rawequal(action.device,tv)and rawequal(action.deviceData,data)
  and rawequal(tv:getDeviceData(),data)and rawequal(data:getParent(),tv)and data:isIsoDevice()
  and not data:isVehicleDevice()and data:getIsBatteryPowered()==false
  and data:getIsTurnedOn()==true and data:getPower()>0 and data:canBePoweredHere()==true
end

function M.observe(t,q,temporary,power,volume,clock)
 assert(type(bookControlsWatch)=='function'and type(bookControlsDecisionCosts)=='function')
 assert(volume and volume.mode=='SetVolume'and not volume.action and not volume.started and #temporary>1)
 assert(power.Type=='ISRadioAction'and power.mode=='ToggleOnOff'and not power.action and not power.started
  and power.character==q.character and poweredTV(power,volume),'priority requires the same live powered mains TV')
 local list=q.queue
 local n=#list-#temporary
 local volumeIndex=q:indexOf(volume)
 assert(#list==32 and volumeIndex>0 and volumeIndex<=n and q:indexOf(power)==-1)
 local oldPriority=power.toolkitQueuePriority
 local result={schema=2,scope='blocked-same-tv-decisions',volume=tostring(volume),original=n,cycles=8,banks={},
  power={actionRef=tostring(power),mode='ToggleOnOff',on=true,powered=true,powerable=true,mains=true}}
 for offset,action in ipairs(temporary)do
  assert(rawequal(list[n+offset],action)and rawequal(action.device,volume.device)
   and rawequal(action.deviceData,volume.deviceData))
 end
 local ok,problem=pcall(function()
  -- These Lua-only cycles use the same VM and observation interval without
  -- entering the queue, policy or UI. Keep them live at the attached sample.
  local earlyControl={};earlyControl.self=earlyControl
  bookControlsWatch('control',earlyControl)
  power.toolkitQueuePriority='urgent'
  for index=n+1,32 do list[index]=nil end
  list[n+1]=power
  result.banks[1]=decisionBank(t.ActionQueuePolicy,q,power,volume,clock)
  for offset=1,#temporary-1 do list[n+offset]=temporary[offset] end
  list[32]=power
  result.banks[2]=decisionBank(t.ActionQueuePolicy,q,power,volume,clock)
  for index=n+1,32 do
   local action=list[index]
   bookControlsWatch(action,action.toolkitQueueOperation)
  end
  local panels={}
  for cycle=1,result.cycles do
   local panel=t.ActionQueuePanel:new(-1000,-1000,460,640)
   panels[cycle]=panel
   panel.queue,panel.playerNum=q,q.character:getPlayerNum()
   local projected,detail=pcall(function()
    panel:initialise();panel:addToUIManager()
    panel:update()
    assert(panel.projection and #panel.list.items>0,'queue projection not observed')
    panel:clearSnapshots()
    assert(not panel.projection and not panel.projectedRows and not panel.list.previewText
     and not panel.list.previousDropText and #panel.list.items==0,'panel retained its projection')
   end)
   panel:removeFromUIManager()
   if not projected then error(detail,0)end
   bookControlsWatch(panel)
  end
  local lateControl={};lateControl.self=lateControl
  bookControlsWatch('control',lateControl)
  result.attached=counts()
  assert(#panels==result.attached.panels and #temporary==result.attached.actions and #temporary==result.attached.groups)
  assert(result.attached.controls==2 and earlyControl.self==earlyControl and lateControl.self==lateControl)
 end)
 for offset,action in ipairs(temporary)do list[n+offset]=action end
 power.toolkitQueuePriority=oldPriority
 if not ok then error(problem,0)end
 assert(q.queue==list and rawequal(list[volumeIndex],volume)and q:indexOf(power)==-1 and #list==32)
 assert(not power.action and not power.started and not volume.action and not volume.started and poweredTV(power,volume),
  'priority observation changed execution or live TV power')
 result.power.unexecuted=true
 result.restored=true
 return result
end

function M.pressed(case,panel,reader,equip,token)
 local list=panel.list
 local q=panel.queue
 local returned=q.queue[2]
 local group=reader.toolkitQueueOperation
 assert(q.current==reader and q.queue[1]==reader and q.queue[3]==equip and group and not equip.action)
 assert(returned.Type=='ISInventoryTransferAction'and not returned.action and returned.item==reader.item
  and returned.toolkitQueueOperation==group,'original pending return changed before press')
 local early,late={},{};early.self,late.self=early,late
 bookControlsWatch('control',early)
 bookControlsWatch(reader,group)
 bookControlsWatch(panel)
 bookControlsWatch('returned',returned)
 bookControlsWatch('equip',equip)
 if case=='world.header-cancel'then
  local press=assert(list.pressedOperation)
  assert(press.item==reader and press.operation==group and #press.members==2
   and press.members[1]==reader and press.members[2]==returned)
  bookControlsWatch('press',press)
 else assert(case=='world.move-equip'and list.dragAction==equip)end
 bookControlsWatch('control',late)
 local attached=counts()
 assert(early.self==early and late.self==late and attached.controls==2)
 return {schema=1,scope='book-gesture',case=case,reader=tostring(reader),token=token,
  returned=tostring(returned),equip=tostring(equip),attached=attached,resumed=false,afterResume=false}
end

function M.resumed(result,reader,action)
 assert(result.case=='world.move-equip'and action~=reader and action.item==reader.item
  and action.toolkitQueueOperation==reader.toolkitQueueOperation)
 bookControlsWatch('resumed',action)
 result.resumed=tostring(action)
 result.afterResume=counts()
end

function M.finish(result,q)
 local player=q.character
 result.drain={queued=#q.queue,timed=player:hasTimedActions(),nativeEmpty=player:getCharacterActions():isEmpty()}
 assert(result.drain.queued==0 and not result.drain.timed and result.drain.nativeEmpty,
  'lifetime diagnostic requires a fully drained queue')
 local drained=counts('afterDrain')
 result.afterDrain=drained
 -- Preserve the natural result even when a separate collection clears it.
 result.afterCollection=false
 if drained.actions+drained.groups+drained.panels+(drained.returned or 0)+(drained.equip or 0)
  +(drained.press or 0)+(drained.resumed or 0)>0 then
  result.afterCollection=counts('collect')
 end
 return result
end

return M
