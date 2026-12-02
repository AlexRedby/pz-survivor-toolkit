-- A second real client observes replication; it never grants, equips or drops items.
return function(Session)
 local player=getPlayer()
 local movement=require 'QueueAnimalMovement'
 local ownership=require 'QueueAnimalOwnership'
 local origin={x=player:getX(),y=player:getY(),z=player:getZ()}
 local primary,secondary=player:getPrimaryHandItem(),player:getSecondaryHandItem()
 local inventory={};local items=player:getInventory():getItems()
 for i=0,items:size()-1 do inventory[items:get(i):getID()]=items:get(i) end
 local pending,start,returned,finished
 local function unchanged()
  if player:getPrimaryHandItem()~=primary or player:getSecondaryHandItem()~=secondary then return false end
  local actual=player:getInventory():getItems();local count=0
  for i=0,actual:size()-1 do local item=actual:get(i);if inventory[item:getID()]~=item then return false end;count=count+1 end
  local expected=0;for _ in pairs(inventory) do expected=expected+1 end
  return count==expected
 end
 local function owner(id)
  local players=getOnlinePlayers()
  for i=0,players:size()-1 do local candidate=players:get(i);if candidate:getOnlineID()==id then return candidate end end
 end
 local function describe(row)
  local remote=owner(row.owner)
  if not remote then return 'ownerMissing='..tostring(row.owner) end
  local a,b=remote:getPrimaryHandItem(),remote:getSecondaryHandItem()
  local animal=a and instanceof(a,'AnimalInventoryItem') and a:getAnimal()
  return 'owner='..remote:getOnlineID()..' primary='..tostring(a and a:getID())..' secondary='..tostring(b and b:getID())
   ..' animal='..tostring(animal and animal:getAnimalID())..' online='..tostring(animal and animal:getOnlineID())
   ..' localUnchanged='..tostring(unchanged())
 end
 local function observed(row)
  local remote=owner(row.owner)
  if not remote or remote==player or not unchanged() then return false end
  local a,b=remote:getPrimaryHandItem(),remote:getSecondaryHandItem()
  if row.phase=='held' then
   if not a or a~=b or a:getID()~=row.item or not instanceof(a,'AnimalInventoryItem') then return false end
   local animal=a:getAnimal()
   return animal and animal:getAnimalID()==row.animal and animal:getOnlineID()==row.online
  end
  if a or b then return false end
  local square=remote:getSquare();if not square then return false end
  for x=square:getX()-5,square:getX()+5 do for y=square:getY()-5,square:getY()+5 do
   local current=getSquare(x,y,square:getZ())
   if current then local animals=current:getAnimals();for i=0,animals:size()-1 do local animal=animals:get(i)
    if animal:getAnimalID()==row.animal and animal:getOnlineID()==row.online then return true end
   end end
  end end
  return false
 end
 Session.events.OnServerCommand.Add(function(module,command,args)
  if module~='AnimalTrailerBaseline' then return end
  if command=='ObserverStart' then
   assert(not start,'duplicate observer staging');start=args;start.at=getTimestampMs()
  elseif command=='Observe' then
   assert(not pending and not finished,'overlapping observer request');pending=args;pending.at=getTimestampMs()
  elseif command=='ObserverReturn' then
   assert(not returned,'duplicate observer return');returned=args;returned.at=getTimestampMs()
  end
 end)
 require('QueuePreflight').onTick(Session.events,function()
  local now=getTimestampMs()
  if start and not start.ready then
   if now-start.at>30000 then Session.quarantine('observer native staging deadline');return end
   local vehicle=getVehicleById(start.vehicleId)
   if vehicle and movement.stagedAt(player,start) and movement.nearEntry(player,vehicle) then
    start.ready=true;Session.send('ObserverPositionReady',{})
    print('[ANIMAL_TRAILER] OBSERVER START_POSITION nativeTeleport=true '..movement.describe(player,start))
   end
  end
  if pending then
   if now-pending.at>15000 then Session.quarantine('observer exact '..pending.phase..' replication deadline expectedItem='..pending.item..' expectedAnimal='..pending.animal..' expectedOnline='..pending.online..' '..describe(pending));return end
   if observed(pending) then
    print('[ANIMAL_TRAILER] OBSERVER STATE index='..pending.index..' phase='..pending.phase..' owner='..pending.owner
     ..' item='..pending.item..' animal='..pending.animal..' online='..pending.online..' exactHands=true localUnchanged=true')
    Session.send('ObserverVerified',{index=pending.index,phase=pending.phase,item=pending.item,animal=pending.animal,online=pending.online})
    pending=nil
   end
  end
  if returned and not finished then
   if now-returned.at>30000 then Session.quarantine('observer native return deadline');return end
   if movement.stagedAt(player,origin) then
    assert(unchanged(),'observer inventory/hands changed')
    finished=true;Session.send('ObserverReturned',{})
    print('[ANIMAL_TRAILER] OBSERVER RETURN nativeTeleport=true localUnchanged=true '..movement.describe(player,origin))
    Session.finish(true)
   end
  end
 end)
 Session.readyToClean=function() return finished and not pending and unchanged() and movement.stagedAt(player,origin) end
 Session.cleanup=function() assert(Session.readyToClean(),'observer not restored');return true end
 Session.clean=function(receipt)
  local clean,reason=ownership.verify(receipt,player)
  if clean then print('[ANIMAL_TRAILER] OBSERVER OWNED_RESET animals=3 items=4 trailer=1 localUnchanged=true') end
  return clean and unchanged(),reason
 end
 Session.events.OnGameStart.Add(function() Session.send('ObserverReady',{}) end)
end
