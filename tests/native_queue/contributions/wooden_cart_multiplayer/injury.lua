-- Test-only server-authoritative BodyDamage requests. All animation stays native.
local config=require 'QueueTestSelection'
local J=require 'CartMPJSON'
local options=assert(config.options)
assert(config.disposable==true and options.mp_host==true and options.cart_fast_motion==true and options.cart_injury==true,
 'Injury bank requires disposable native fast-motion Host')
assert(not options.cart_wall_exit and not options.cart_actions and not options.cart_hotkey_setdown,'Injury bank cannot combine wall/actions')
local side,severity=options.cart_injury_side,options.cart_injury_severity
assert(side=='left' or side=='right','Exact injury side required')
assert(severity=='mild' or severity=='heavy','Exact injury severity required')
local Injury={duration=45000,steps={
 {26000,1,0,'injury-healthy'}, {28000,1,0,'injury-apply'},
 {30000,5,0,'injury-left'}, {32400,8,0,'injury-right'},
 {34800,5,1,'injury-run'}, {37200,8,2,'injury-sprint'},
 {39600,1,0,'injury-moving'}, {41000,1,0,'injury-heal'}, {43000,0,0,'injury-stop'},
}}
function Injury.at(p,x,y,z)
 return p and math.abs(p:getX()-x)<=.15 and math.abs(p:getY()-y)<=.15 and math.abs(p:getZ()-z)<.01
end
function Injury.canArm(p,observed,setup,user)
 local ownerX,ownerY=setup.x-(user=='client2' and 2 or 0),setup.y-(user=='client2' and 3 or 0)
 local item=observed and observed:getPrimaryHandItem()
 return Injury.at(p,setup.x,setup.y,setup.z) and Injury.at(observed,ownerX,ownerY,setup.z)
  and item and item:getID()==setup.cartId and observed:getSecondaryHandItem()==item
end
local originalGod,started,finished,current=nil,false,false,nil
local pending,acknowledged=nil,{}
local function emit(kind,row) print('[CART_MP_INJURY] '..kind..' '..J.encode(row)) end
local function position(p)
 return p and {id=p:getOnlineID(),x=p:getX(),y=p:getY(),z=p:getZ()} or nil
end
function Injury.positions(p,setup,user)
 local ownerX,ownerY=setup.x-(user=='client2' and 2 or 0),setup.y-(user=='client2' and 3 or 0)
 local actors={};local online=getOnlinePlayers()
 for i=0,online:size()-1 do local current=online:get(i);actors[current:getUsername()]=current end
 return {owner=position(actors.client1),observer=position(actors.client2),localActor=position(p),
  ready=Injury.at(actors.client1,ownerX,ownerY,setup.z) and Injury.at(actors.client2,ownerX+2,ownerY+3,setup.z)}
end
local function warmup(p,setup,now,state)
 if not state then
  assert(not p:getPrimaryHandItem() and not p:getSecondaryHandItem(),'Native staging walk requires empty hands')
  assert(#ISTimedActionQueue.getTimedActionQueue(p).queue==0 and p:getCharacterActions():size()==0 and not p:hasPath(),'Native staging walk requires idle actor')
  if not p:isExistInTheWorld() or not Injury.at(p,setup.x,setup.y,setup.z) then return nil end
  require 'TimedActions/WalkToTimedAction'
  state={phase='out',completed=false,started=now}
  local square=assert(getCell():getGridSquare(math.floor(setup.x)+2,math.floor(setup.y),setup.z),'Native walk target unloaded')
  assert(square:TreatAsSolidFloor(),'Native walk target has no floor')
  local action=ISWalkToTimedAction:new(p,square)
  action:setOnComplete(function()state.completed=true end);ISTimedActionQueue.add(action)
  emit('WARMUP_WALK',{actor=p:getUsername(),phase='out',wall=now,x=p:getX(),y=p:getY(),z=p:getZ()})
  return state
 end
 assert(now-state.started<30000,'Native staging walk/return deadline')
 if not state.completed or #ISTimedActionQueue.getTimedActionQueue(p).queue~=0 or p:getCharacterActions():size()~=0 or p:hasPath() then return state end
 if state.phase=='out' then
  assert(Injury.at(p,setup.x+2,setup.y,setup.z),'Native walk did not reach outbound target')
  state.phase='return';state.completed=false
  local square=assert(getCell():getGridSquare(math.floor(setup.x),math.floor(setup.y),setup.z),'Native walk return unloaded')
  local action=ISWalkToTimedAction:new(p,square)
  action:setOnComplete(function()state.completed=true end);ISTimedActionQueue.add(action)
  emit('WARMUP_WALK',{actor=p:getUsername(),phase='return',wall=now,x=p:getX(),y=p:getY(),z=p:getZ()})
 elseif not state.done then
  assert(Injury.at(p,setup.x,setup.y,setup.z),'Native walk did not return to exact start')
  state.done=true;state.phase='returned'
  emit('WARMUP_RETURNED',{actor=p:getUsername(),wall=now,x=p:getX(),y=p:getY(),z=p:getZ(),emptyHands=not p:getPrimaryHandItem() and not p:getSecondaryHandItem()})
 end
 return state
end
function Injury.prepare(p,setup,user,now,state,send)
 if not state.injuryStageSent then
  state.injuryStageSent=now;send('InjuryStage',{padFloors=setup.size*setup.size,padVersion=setup.bankVersion});return false
 end
 local poses=Injury.positions(p,setup,user)
 local pending={actor=user,wall=now,phase=state.injuryWarmup and state.injuryWarmup.phase or 'teleport',nativeTeleport=state.injuryStageIssued==true,
  positions=poses,observedSent=state.injuryObservedSent==true,confirmed=state.injuryPositionsConfirmed==true}
 if not state.injuryPendingAt or now-state.injuryPendingAt>=1000 then state.injuryPendingAt=now;emit('PENDING_POSITION',pending) end
 assert(now-state.injuryStageSent<60000,'Native injury staging deadline '..J.encode(pending))
 if not state.injuryStageIssued then return false end
 if not state.injuryPublishedAt or now-state.injuryPublishedAt>=500 then
  if cartMPInjuryPublish(p,p:getOnlineID(),state.injuryStageRequest) then state.injuryPublishedAt=now end
 end
 state.injuryWarmup=warmup(p,setup,now,state.injuryWarmup)
 if not state.injuryWarmup or not state.injuryWarmup.done or not poses.ready then return false end
 if not state.injuryObservedSent then
  assert(not p:getPrimaryHandItem() and not p:getSecondaryHandItem(),'Staging equipped before joint native position confirmation')
  state.injuryPoseReceipt=poses;state.injuryObservedSent=true
  send('InjuryPositionsObserved',{request=state.injuryStageRequest,owner=poses.owner,observer=poses.observer})
  emit('POSITIONS_OBSERVED',{actor=user,wall=now,owner=poses.owner,observer=poses.observer})
 end
 return state.injuryPositionsConfirmed==true
end
local function owner(p)
 assert(p==getPlayer() and p:isLocalPlayer() and p:getUsername()=='client1' and isClient() and not isServer(),
  'BodyDamage request requires exact local fixture owner')
end
local function request(p,phase,now)
 assert(not pending,'Previous native injury snapshot was not acknowledged')
 local item=assert(p:getPrimaryHandItem(),'Injury request cart missing')
 pending={phase=phase,id=item:getID(),wall=now}
 sendClientCommand('CartMP','InjuryMutation',{phase=phase,id=item:getID(),side=side,severity=severity})
end
function Injury.command(args)
 owner(getPlayer())
 assert(pending and args.phase==pending.phase and args.id==pending.id and not acknowledged[args.phase],
  'Unexpected/duplicate native injury acknowledgement')
 assert(args.source=='NetworkPlayerAI.syncDamage' and args.side==side and args.severity==severity,'Native injury source differs')
 local now=getTimestampMs();assert(now-pending.wall<=1000,'Native injury snapshot acknowledgement deadline')
 local row={};for key,value in pairs(args) do row[key]=value end
 row.serverWall=args.wall;row.wall=now;row.requestWall=pending.wall
 emit('ACK',row);acknowledged[args.phase]=true;pending=nil
end
function Injury.phase(p,name,now,epoch)
 if not name:match('^injury%-') then return end
 owner(p)
 if name=='injury-healthy' then
  assert(not started,'Duplicate injury bank start')
  assert(toolkitCartInjurySupported and toolkitCartInjurySupported(p),'Native cart injury source gate unsupported')
  originalGod=p:isGodMod();p:setGodMod(false);started=true
 end
 assert(started and not finished and not p:isGodMod() and not p:isDead(),'Living native injury owner required')
 for _,step in ipairs(Injury.steps) do if step[4]==name then current=step end end
 assert(current and current[4]==name,'Unknown injury phase')
 if name=='injury-healthy' or name=='injury-apply' or name=='injury-heal' then request(p,name,now) end
 emit('PHASE',{phase=name,wall=now,elapsed=now-epoch,side=side,severity=severity,
  authority='server-request',mutation=name=='injury-apply' and 'injure' or name=='injury-heal' and 'heal' or 'none',drive=current[2],gait=current[3],x=p:getX(),y=p:getY()})
end
function Injury.sample(p,setup,now,elapsed)
 -- Preserve each actual native tick in this bounded injury bank. A fixed
 -- throttle can discard the last input before a slow frame in a short phase.
 if not started or finished then return end
 owner(p)
 if pending then assert(now-pending.wall<=1000,'Native injury acknowledgement deadline') end
 local item=assert(p:getPrimaryHandItem(),'Injury owner cart missing')
 local count=0;local items=p:getInventory():getItems()
 for i=0,items:size()-1 do if items:get(i):getID()==setup.cartId then count=count+1 end end
 assert(item:getID()==setup.cartId and item:getFullType()==setup.cartType and p:getSecondaryHandItem()==item
  and item:getContainer()==p:getInventory() and not item:getWorldItem() and count==1,'Injury cart ownership changed')
 local contents=item:getInventory():getItems();assert(contents:size()==1,'Injury cargo count changed')
 local row={wall=now,elapsed=elapsed,phase=current[4],drive=current[2],gait=current[3],id=item:getID(),cargoID=contents:get(0):getID(),cargoWeight=item:getInventory():getCapacityWeight(),
  inventoryCount=count,luaActions=#ISTimedActionQueue.getTimedActionQueue(p).queue,
  nativeActions=p:getCharacterActions():size(),hasPath=p:hasPath(),god=p:isGodMod(),dead=p:isDead()}
 assert(row.luaActions==0 and row.nativeActions==0 and not row.hasPath and not row.god and not row.dead,'Injury actor/action state changed')
 emit('INPUT',row)
end
function Injury.finish(p)
 if not started or finished then return end
 owner(p)
 if not acknowledged['injury-heal'] then sendClientCommand('CartMP','InjuryCleanup',{}) end
 p:setGodMod(originalGod);finished=true
end
return Injury
