-- Observe a genuine exact server stat send held after native treatment debit.
local D={}
function D.install(config,context)
 if config.kind~='mp'then return end
 local held,released
 Events.OnServerCommand.Add(function(module,command,args)
  if module~='ModToolRestorationTest'then return end
  if command=='StatsHeld'then
   local s,e=context.current();assert(s and s.ids.case=='medical-disinfect'and args.case==s.ids.case and args.inputId==s.ids.inputId,'delayed stat identity differs')
   assert(not held,'duplicate medical stat hold');held=args
   e.inventoryDelay={milliseconds=1000,held=args,samples={}}
  elseif command=='StatsReleased'then
   local s,e=context.current();assert(held and not released and s.ids.inputId==args.inputId,'unexpected medical stat release')
   released=args;e.inventoryDelay.released=args
  end
 end)
 return{poll=function()
  if not held or released then return end
  local s,e,action,captured=context.current();local snapshot=context.snapshot()
  local input
  for _,item in ipairs(snapshot.items)do if item.id==s.ids.inputId then input=item end end
  assert(input,'delayed medical exact supply disappeared')
  if math.abs(input.amount-.3)>=.0001 then
   assert(e.inventoryDelay.observed and getTimestampMs()-held.capturedAt>=1000 and math.abs(input.amount-.15)<.0001,'medical debit changed before genuine stat release')
   e.inventoryDelay.debitObservedAt=getTimestampMs();return
  end
  assert(input.container=='root','medical supply returned before held stat release')
  assert(not e.tailProgress,'independent tail advanced before delayed native debit')
  local sample={at=getTimestampMs(),amount=input.amount,container=input.container,tailStarted=e.tailProgress,
   ack=captured and PZSurvivorToolkit.ActionQueueAcknowledgements.observe(action,captured)or false}
  e.inventoryDelay.samples[#e.inventoryDelay.samples+1]=sample
  if not e.inventoryDelay.observed and sample.ack=='completed'then
   e.inventoryDelay.observed=true
   sendClientCommand('ModToolRestorationTest','StatsObserved',{case=s.ids.case,inputId=s.ids.inputId,amount=input.amount,container=input.container,tailStarted=e.tailProgress})
  end
 end,complete=function()
  local s,e=context.current()
  if s.ids.case=='medical-disinfect'then assert(held and released and e.inventoryDelay and #e.inventoryDelay.samples>0,'genuine medical inventory stat delay never exercised')end
 end}
end
return D
