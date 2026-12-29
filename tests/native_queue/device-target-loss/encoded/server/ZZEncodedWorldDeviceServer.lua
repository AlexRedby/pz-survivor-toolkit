if not isServer() then return end
local F=require 'QueueEncodedWorldDevice'
local P=require 'QueueEnergyPlacement'
local config=require 'QueueTestSelection'
local state,waiting,phase

local function reply(player,name,row)
 F.log(name:upper(),row)
 sendServerCommand(player,F.module,name,row)
end
local function fail(player,problem)
 print('[QUEUE_TEST] FAIL device-target-loss encoded server '..tostring(problem))
 sendServerCommand(player,F.module,'Failed',{reason=tostring(problem)})
 waiting=nil;phase='failed'
end
local function newTV(where,key,volume,on)
 local square=F.square(where)
 local tv=IsoTelevision.new(getCell(),square,assert(getSprite('appliances_television_01_4')))
 local data=assert(tv:getDeviceData())
 data:setIsBatteryPowered(false);data:setIsPortable(false);data:setIsTelevision(true)
 data:setPower(1);data:setTurnedOnRaw(on);data:setDeviceVolumeRaw(volume)
 data:setMinChannelRange(88000);data:setMaxChannelRange(108000);data:setChannelRaw(90000)
 tv:getModData().encodedWorldDevice=key
 return tv
end
local function addTV(tv)
 tv:getSquare():AddSpecialObject(tv);tv:transmitCompleteItemToClients()
end
local function prepare(player,origin,proof)
 local key='encoded-world-device:'..tostring(getTimestampMs())
 local spec=F.spec(origin,key)
 for _,where in ipairs({spec.target,spec.control,spec.generator}) do
  local square=F.square(where)
  assert(square:isFree(false) and square:getObjects():size()==1,'fixture TV/generator square is occupied')
 end
 local generator=IsoGenerator.new(assert(instanceItem('Base.Generator')),getCell(),F.square(spec.generator))
 generator:getModData().encodedWorldDevice=key..':generator'
 generator:setCondition(100);generator:setFuel(10);generator:setActivated(true);generator:transmitModData()
 local old=newTV(spec.target,key..':old',.5,true)
 local replacement=newTV(spec.target,key..':replacement',.125,false)
 local control=newTV(spec.control,key..':control',.5,false)
 addTV(old);addTV(control)
 assert(old:getDeviceData():canBePoweredHere() and old:getObjectIndex()>0 and replacement:getObjectIndex()<0)
 local book=assert(player:getInventory():AddItem(F.bookType))
 local pages=book:getNumberOfPages()
 assert(pages>2)
 book:setAlreadyReadPages(pages-2);player:setAlreadyReadPages(F.bookType,pages-2)
 sendAddItemToContainer(player:getInventory(),book)
 spec.index,spec.bookId,spec.bookPages=old:getObjectIndex(),book:getID(),pages
 state={player=player,spec=spec,old=old,replacement=replacement,control=control,generator=generator,book=book}
 phase='prepared';reply(player,'Prepared',{spec=spec,placement=proof})
end
local function remove(object)
 assert(object:getObjectIndex()>=0,'fixture cleanup object missing')
 object:getSquare():transmitRemoveItemFromSquare(object)
 assert(object:getObjectIndex()<0,'fixture cleanup object retained')
end
Events.OnClientCommand.Add(function(module,command,player,args)
 if module~=F.module then return end
 local ok,problem=pcall(function()
  assert(player:getUsername()=='client1' and type(args)=='table' and args.case==F.case
   and config.kind=='mp' and config.cases[1]==F.case,'fixture command/actor differs')
  if command=='Prepare' then
   assert(not phase and not waiting,'duplicate preparation')
   local origin=P.target(args.origin)
   waiting={player=player,origin=origin,proof=P.observeCentered(player,origin)}
   return
  end
  assert(state and state.player==player and args.key==state.spec.key,'unknown fixture identity')
  if command=='ArmBaseline' or command=='ArmReplacement' then
   local swap=command=='ArmReplacement'
   assert(phase==(swap and 'baseline' or 'prepared'),'unexpected '..command..' during '..tostring(phase))
   if not P.at(player,state.spec.origin) then
    F.log('ACTOR_DRIFT',{phase=phase,origin=state.spec.origin,actual=P.snapshot(player)})
    error('actor left the original tile before '..command)
   end
   assert(worldDeviceSlotArm(player,state.old,state.replacement,state.control,state.spec.key,swap),
    'test observer could not arm the fixture TV')
   phase=swap and 'receivingReplacement' or 'receivingBaseline'
   state.nextObservation=getTimestampMs()+10000
   reply(player,'Armed',{key=state.spec.key,swapped=swap})
  elseif command=='Cleanup' then
   assert(phase=='replacement' and state.book:getContainer()==player:getInventory()
    and state.book:getAlreadyReadPages()==state.spec.bookPages
    and player:getAlreadyReadPages(F.bookType)==state.spec.bookPages,'server independent book missing or unfinished')
   remove(state.replacement);remove(state.control);state.generator:setActivated(false);remove(state.generator)
   player:getInventory():Remove(state.book);sendRemoveItemFromContainer(player:getInventory(),state.book)
   phase='cleaned';reply(player,'Cleaned',{key=state.spec.key,devicesRemoved=true,bookRemoved=true,
    bookPages=state.spec.bookPages})
  else error('unknown encoded fixture command') end
 end)
 if not ok then fail(player,problem) end
end)
Events.OnTick.Add(function()
 local player=(waiting or state or {}).player
 if not player then return end
 local ok,problem=pcall(function()
  if waiting then
   local proof=P.poll(waiting.proof)
   if proof then local origin=waiting.origin;waiting=nil;prepare(player,origin,proof) end
  elseif phase=='receivingBaseline' or phase=='receivingReplacement' then
   local row=worldDeviceSlotReceipt()
   if not row then
    if state.nextObservation and getTimestampMs()>=state.nextObservation then
     state.nextObservation=nil
     F.log('SERVER_WAIT',{phase=phase,index=state.old:getObjectIndex(),on=state.old:getDeviceData():getIsTurnedOn(),
      originalVolume=state.old:getDeviceData():getDeviceVolume(),replacementIndex=state.replacement:getObjectIndex(),
      replacementVolume=state.replacement:getDeviceData():getDeviceVolume(),
      controlVolume=state.control:getDeviceData():getDeviceVolume()})
    end
    return
   end
   local swap=phase=='receivingReplacement'
   assert(row.sameReceiver and row.swapped==swap and row.intact and row.index==state.spec.index
    and F.closes(row.originalVolume,.25) and F.closes(row.replacementVolume,swap and .75 or .125)
    and F.closes(row.controlVolume,.5)
    and row.originalIndex==(swap and -1 or row.index) and row.replacementIndex==(swap and row.index or -1),
    'first stock receiver did not produce the expected same-invocation authority effect')
   row.key=state.spec.key;phase=swap and 'replacement' or 'baseline';reply(player,'Received',row)
  end
 end)
 if not ok then fail(player,problem) end
end)
