local config=require 'QueueTestSelection';if not isServer()or config.suite~='fire-peers'then return end
local F=require 'QueueFirePeers';local P=require 'QueueEnergyPlacement'
local players,hello,placed,ready,reports={},{},{},{},{}
local index,phase,since=1,'hello',getTimestampMs();local layout,seed,finalSince
local function broadcast(command,row)for _,role in ipairs(F.roles)do sendServerCommand(players[role],F.module,command,row)end end
local function mark(value)phase=value;since=getTimestampMs()end
local function fail(problem)
 if phase=='failed'then return end
 phase='failed';F.emit('FAIL',{case=config.cases[index],index=index,error=tostring(problem)})
 print('[QUEUE_TEST] FAIL fire-peers '..tostring(problem))
 if players.client1 and players.client2 then broadcast('Failed',{error=tostring(problem)})end
end
local function identity(args)
 assert(layout and args.case==layout.case and args.index==index and args.token==layout.token,'fire peers stale case/token')
end
local function prepare()
 seed=F.identity(layout,{origin=layout.origin,targets=layout.targets,actors={},victim=players.client2:getOnlineID(),
  x=layout.origin.x+(layout.case=='shared-fire-contention'and 1 or 0),y=layout.origin.y+1,z=layout.origin.z,
  nativeDuration=50,noP4=true})
 for _,role in ipairs(F.roles)do
  local p=players[role];p:setGodMod(true);p:setGhostMode(true)
  seed.actors[#seed.actors+1]=F.addLoadout(p,seed)
 end
 for _,row in ipairs(F.area(seed))do assert(not row.burning and row.objects==0,'fixture area already burns')end
 if seed.case=='shared-fire-contention'then
  local sq=F.square(seed);IsoFireManager.StartFire(getCell(),sq,true,100000,3000)
  local fire
  for i=0,sq:getObjects():size()-1 do local o=sq:getObjects():get(i)
   if instanceof(o,'IsoFire')and not o:isPermanent()then assert(not fire);fire=o end
  end
  assert(fire and sq:has(IsoFlagType.burning),'native shared fire absent')
  fire:setSpreadDelay(100000);fire:setLife(3000);seed.objectIndex=fire:getObjectIndex()
 else
  local victim=players.client2;victim:setGodMod(false);victim:setFireKillRate(0);victim:SetOnFire()
  assert(victim:isOnFire(),'authority victim ignition failed');seed.ignition='SetOnFire owner+authority; native player replication'
 end
 for _,ids in ipairs(seed.actors)do ids.baseline=F.snapshot(players[ids.role],ids,seed)end
 F.emit('SEED',seed);broadcast('Prepared',seed);mark('ready')
end
Events.OnClientCommand.Add(function(module,command,p,args)
 if module~=F.module or phase=='failed'then return end
 local ok,problem=pcall(function()
  local role=p:getUsername();assert(role=='client1'or role=='client2','foreign fire peer')
  assert(type(args)=='table'and args.role==role,'fire peer actor mismatch');players[role]=p
  if command=='Hello'then
   assert(phase=='hello'and not hello[role]and args.index==index and args.case==config.cases[index],'unexpected fire hello')
   hello[role]=args
   if hello.client1 and hello.client2 then
    local origin=P.target(hello.client1.origin)
    layout={case=config.cases[index],index=index,token=tostring(getTimestampMs())..':'..tostring(index),origin=origin,
     targets={client1=origin,client2={x=origin.x,y=origin.y+1,z=origin.z}}}
    F.emit('LAYOUT',layout);broadcast('Layout',layout);mark('placing')
   end
   return
  end
  identity(args)
  if command=='Placed'then
   assert(phase=='placing'and not placed[role],'duplicate fire peer placement')
   local proof=args.proof;assert(type(proof)=='table'and proof.mode=='local'and proof.centered and proof.teleports==1 and proof.centers==1,'owner placement proof missing')
   assert(F.same(P.target(proof.target),layout.targets[role]),'owner placement target differs')
   placed[role]={clientProof=proof,arrival=P.observeCentered(p,layout.targets[role])};return
  end
  if command=='Ready'then
   assert(phase=='ready'and not ready[role],'duplicate fire readiness');ready[role]=args.snapshot
   if ready.client1 and ready.client2 then
    for _,name in ipairs(F.roles)do
     local actual=F.snapshot(players[name],F.actor(seed,name),seed)
     assert(F.same(actual,ready[name]),'authority/owner initial state differs '..name)
    end
    local row=F.identity(seed,{snapshots=ready});F.emit('GO',row);broadcast('Go',row);mark('running')
   end
   return
  end
  if command=='Started'then
   assert(phase=='running'and(seed.case=='shared-fire-contention'or role=='client1'),'foreign peer started body')
   F.emit('AUTHORITY_STARTED',F.identity(seed,{role=role,snapshot=F.snapshot(p,F.actor(seed,role),seed),clientSnapshot=args.snapshot}))
   return
  end
  assert(command=='Finished'and phase=='running'and not reports[role],'unexpected peer terminal report')
  reports[role]=args.result
  if seed.case=='player-only-burning-victim'and role=='client1'and not reports.client2 then broadcast('RequestFinal',F.identity(seed))end
  if reports.client1 and reports.client2 then finalSince=getTimestampMs();mark('settling')end
 end)
 if not ok then fail(problem)end
end)
Events.OnTick.Add(function()
 if phase=='failed'or phase=='done'then return end
 local ok,problem=pcall(function()
  assert(getTimestampMs()-since<90000,'fire peers phase deadline '..phase)
  if phase=='placing'then
   for _,role in ipairs(F.roles)do
    local entry=placed[role]
    if entry and not entry.proof then
     entry.proof=P.poll(entry.arrival)
     if entry.proof then F.emit('AUTHORITY_PLACEMENT',F.identity(layout,{role=role,target=layout.targets[role],clientProof=entry.clientProof,proof=entry.proof}))end
    end
   end
   if placed.client1 and placed.client1.proof and placed.client2 and placed.client2.proof then prepare()end
  elseif phase=='settling'then
   local snapshots={};local equal=true
   for _,role in ipairs(F.roles)do
    snapshots[role]=F.snapshot(players[role],F.actor(seed,role),seed)
    local a,b=snapshots[role],reports[role].after
    if not b or not F.same(a.resources,b.resources)or a.primary~=b.primary or a.secondary~=b.secondary or a.tailRead~=b.tailRead then equal=false end
   end
   -- Observe late native player replication. Never StopBurning or clear a queue
   -- to manufacture the authority result, including after safe unfinished.
   if getTimestampMs()-finalSince<1500 or not equal and getTimestampMs()-finalSince<5000 then return end
   local row=F.identity(seed,{snapshots=snapshots,clients=reports,authority=true,replicated=equal})
   F.emit('RESULT',row);broadcast('Result',row)
   if index==#config.cases then
    local ending={cases=config.cases,performed=#config.cases};F.emit('COMPLETE',ending);broadcast('Complete',ending);phase='done'
   else
    index=index+1;hello,placed,ready,reports={},{},{},{};layout,seed=nil,nil;mark('hello');broadcast('Next',{index=index,case=config.cases[index]})
   end
  end
 end)
 if not ok then fail(problem)end
end)
