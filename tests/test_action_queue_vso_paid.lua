-- Actual VSO producer, timed action and server command boundary. Java inventory
-- and world replication are modeled here; this does not establish live Host.
if not NativeActionRoot or not VSOVehicleMenuSource or not VSOVehicleActionSource or not VSOVehicleCommandSource then
 if TestCoverage then TestCoverage('source-contract','skipped','Requires --game and --vso-source.')end
 return
end
VROPaidSetupOnly=true
local setup,selectGear=assert(loadfile(ProjectRoot..'/tests/test_action_queue_vro_special.lua'))()
VROPaidSetupOnly=nil
local function execute(env,source,path)
 local chunk=assert(loadstring(source,'@media/lua/'..path));setfenv(chunk,env);return chunk()
end
local function fixture(editor,location,manual)
 local f,item,part,commands,drain,idle=setup(manual,editor,false,'salvage')
 local e=f.env
 local primary=item(1100,'Base.Hammer',nil,f.inventory)
 local secondary=item(1101,'Base.Pencil',nil,f.inventory)
 f.player.primary,f.player.secondary=primary,secondary
 local torch=item(1102,'Base.BlowTorch','BlowTorch',location=='bag'and f.source or f.inventory)
 local decoy=item(1103,'Base.BlowTorch','BlowTorch')
 if location=='held'then f.player.primary=torch end
 local mask=f.mask(1104,f.source)
 local vehicle=part('Engine'):getVehicle();local removed=false
 vehicle.getSquare=function()return f.origin end
 vehicle.getX=function()return f.origin:getX()end
 vehicle.getY=function()return f.origin:getY()end
 vehicle.getMaxPassengers=function()return 1 end
 vehicle.getCharacter=function()end
 vehicle.isRemovedFromWorld=function()return removed end
 vehicle.permanentlyRemove=function()assert(not removed);removed=true end
 e.ZombRand=function()return 1 end
 e.addXp=function()end
 e.getVehicleById=function(id)if id==vehicle:getId()then return vehicle end end
 execute(e,VSOVehicleCommandSource,'server/VRO_SalvageCommands.lua')
 local function pay(skipRemove)
  for _,command in ipairs(commands)do
   if not skipRemove or command.command~='removeVehicle'then
    for _,callback in ipairs(f.events.OnClientCommand or {})do callback(command.module,command.command,command.actor,command.args)end
   end
  end
 end
 local function queue()
  e.ISVehicleMenu.onVehicleSalvage(f.player,vehicle)
  local body
  for _,action in ipairs(f.queue.queue)do if action.Type=='ISVehicleSalvage'then body=action end end
  return assert(body,'actual VSO producer queued no salvage')
 end
 return f,item,commands,drain,idle,torch,mask,vehicle,decoy,secondary,pay,queue
end
for _,editor in ipairs({true,false})do
 for _,location in ipairs({'bag','root','held'})do
  local f,item,commands,drain,idle,torch,mask,vehicle,decoy,secondary,pay,queue=fixture(editor,location)
  if location=='bag'then
   local details={}
   f.env.AVCS={checkPermission=function(actor,target)assert(actor==f.player and target==vehicle);return details end,
    getSimpleBooleanPermission=function(value)assert(value==details);return true end}
  end
  local body=queue();drain(body);f.start(body)
  assert(f.player.primary==torch and body.item==torch and torch.uses==20 and f.player:isEquippedClothing(mask),
   'VSO used a different torch or missed its selected borrowed mask')
  f.dispatch(body,'perform');drain();idle()
  assert(torch.uses==10 and torch.container==f.inventory and mask.container==f.inventory
   and f.player.primary==torch and f.player:isEquippedClothing(mask) and not vehicle:isRemovedFromWorld(),
   'VSO returned paid equipment before its actual vehicle-removal result')
  pay();drain();idle()
  assert(vehicle:isRemovedFromWorld() and torch.uses==10
   and torch.container==(location=='bag'and f.source or f.inventory) and mask.container==f.source
   and decoy.container==f.source and not f.player:isEquippedClothing(mask) and f.player.secondary==secondary,
   'VSO paid cleanup lost exact tools, fuel, native removal or unrelated hand')
  assert(location=='bag'and f.player.primary==nil or location~='bag'and f.player.primary==torch,
   'VSO unborrowed torch or release-only hand behavior changed')
 end
 -- Only the other item belongs to the loan.
 for _,wear in ipairs({false,true})do
  local f,item,commands,drain,idle,torch,mask,vehicle,decoy,secondary,pay,queue=fixture(editor,'bag',true)
  selectGear(f,wear and mask,not wear and torch)
  local body=queue();drain(body)
  assert(f.player.primary==torch and f.player:isEquippedClothing(mask))
  f.start(body);f.dispatch(body,'perform');drain();pay();drain();idle()
  assert(vehicle:isRemovedFromWorld() and torch.uses==10 and f.player.secondary==secondary
   and decoy.container==f.source and not f.queue.current)
  assert(mask.container==(wear and f.inventory or f.source) and f.player:isEquippedClothing(mask)==wear
   and torch.container==(wear and f.source or f.inventory) and (f.player.primary==torch)~=wear,
   'VSO returned manually chosen gear or kept borrowed gear')
 end
 for _,choice in ipairs({'primary','secondary','both'})do
  local f,item,commands,drain,idle,torch,mask,vehicle,decoy,secondary,pay,queue=fixture(editor,'bag');local e=f.env
  local body=queue();drain(body);f.start(body)
  local callback=choice=='primary'and e.ISInventoryPaneContextMenu.OnPrimaryWeapon
   or choice=='secondary'and e.ISInventoryPaneContextMenu.OnSecondWeapon or e.ISInventoryPaneContextMenu.OnTwoHandsEquip
  callback({torch},0)
  f.dispatch(body,'perform');drain();pay();drain();idle()
  assert(torch.container==f.inventory and mask.container==f.source and decoy.container==f.source,
   'VSO cleanup ignored a later exact torch request or kept an unrelated mask')
  assert(choice=='primary'and f.player.primary==torch and f.player.secondary==secondary
   or choice=='secondary'and f.player.secondary==torch and f.player.primary==nil
   or choice=='both'and f.player.primary==torch and f.player.secondary==torch,
   'VSO cleanup changed later requested hands')
 end
 for _,failure in ipairs({'stop','pending-stop','missing-result','unpaid-result','claim-refusal','occupied','distant'})do
  local f,item,commands,drain,idle,torch,mask,vehicle,decoy,secondary,pay,queue=fixture(editor,'bag')
  local body=queue();drain(body);f.start(body)
  if failure=='stop'then
   f.phase(body,'stop');f.remove(body);f.queue:tick();idle()
   assert(#commands==0 and torch.uses==20 and not vehicle:isRemovedFromWorld(),
    'VSO cancellation paid fuel, sent a removal or minted salvage')
  else
   f.dispatch(body,'perform');drain()
   if failure=='pending-stop'then
    local pending=assert(f.queue.current);f.start(pending);f.phase(pending,'stop');f.remove(pending);f.queue:tick()
    pay();idle()
   elseif failure=='missing-result'then
    pay(true);f.advance(30001);drain();idle()
    assert(not vehicle:isRemovedFromWorld(),'missing-result test unexpectedly removed its target')
   elseif failure=='claim-refusal'or failure=='occupied'or failure=='distant'then
    if failure=='claim-refusal'then
     local details={}
     f.env.AVCS={checkPermission=function(actor,target)assert(actor==f.player and target==vehicle);return details end,
      getSimpleBooleanPermission=function(value)assert(value==details);return false end}
    elseif failure=='occupied'then vehicle.getCharacter=function()return f.player end
    else vehicle.getX=function()return f.player:getX()+11 end end
    pay();f.advance(30001);drain();idle()
    assert(not vehicle:isRemovedFromWorld()and torch.uses==10,
     'VSO server refusal was bypassed or its paid equipment returned early')
   else
    -- Vehicle removal alone cannot substitute for a paid exact physical torch.
    torch.uses=20;pay();f.advance(30001);drain();idle()
   end
  end
  assert(torch.container==f.inventory and mask.container==f.inventory and decoy.container==f.source
   and f.player.primary==torch and f.player.secondary==secondary and f.player:isEquippedClothing(mask),
   'VSO canceled, absent or unpaid result earned an unsafe equipment return')
 end
end
if TestCoverage then TestCoverage('source-contract','passed')end
print('PASS source-backed VSO torch/mask exact paid returns, delayed removal, root/held gear, cancellation and later equipment intent')
