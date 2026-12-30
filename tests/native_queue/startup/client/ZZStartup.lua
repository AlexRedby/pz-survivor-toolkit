local config=require 'QueueTestSelection'
local entered,starting,connecting,advanced,started,done=false,false,false,false,false,false
local host=config.kind=='mp' and config.options and config.options.mp_host
local hostOwner=false
if host then
 Events.OnCoopServerMessage.Add(function(tag,cookie,payload)
  if not hostOwner then return end
  if tag=='login-attempt' and (payload=='client1' or payload=='client2') then
   CoopServer:sendMessage('approve-login-attempt',payload)
  end
  if tag~='status' or payload~='UI_ServerStatus_Started' or connecting then return end
  connecting=true
  CoopServer:sendMessage('set-host-user','client1')
  local address=CoopServer:getAddress()
  serverConnect('client1',CoopServer:getAdminPassword(),address,address,tostring(CoopServer:getPort()),'','queue-smoke',false,true,1,'')
 end)
end
Events.OnMainMenuEnter.Add(function()
 entered=true
 if config.kind~='mp' or connecting or isClient() then return end
 local reader=assert(getFileReader('smoke-user.txt',false));local user=reader:readLine();reader:close()
 -- The lifecycle fixture owns the second connection after an actual menu exit.
 if user=='client2' and config.cases and #config.cases==1 then
  local case=config.cases[1]
  local checkpointFile
  if case=='lease_lifecycle' then checkpointFile='cart-lease-lifecycle-rejoin.txt' end
  if config.suite=='mod-tool-restoration' and case=='animal-milk-peers'
    and config.options.milk_peer_variant=='late' then checkpointFile='queue-animal-milk-rejoin.txt' end
  if checkpointFile then
   local reader=getFileReader(checkpointFile,false)
   local checkpoint=reader and reader:readLine()
   if reader then reader:close() end
   if checkpoint=='pending' or checkpoint=='connecting' then return end
  end
 end
 if host and user=='client1' then
  if hostOwner then return end
  hostOwner=true
  assert(not getSteamModeActive(),'Host fixture requires -nosteam')
  CoopConnection.servername,CoopConnection.username,CoopConnection.serverPassword='queue-smoke','client1',''
  CoopConnection.memory=config.resources.heap_mib
  print('[QUEUE_TEST] HOST_REQUEST name=queue-smoke')
  CoopServer:launch('queue-smoke','client1',config.resources.heap_mib)
  return
 end
 connecting=true
 local connection=config.options and config.options.startup_connection or {username=user,password='smoke-local-only'}
 ConnectToServer.instance:connect(MainScreen.instance,'Native startup test',connection.username,connection.password,'127.0.0.1','',tostring(config.port),'',false,true,1)
end)
Events.OnPreUIDraw.Add(function()
 if config.kind=='sp' then
  if started and isIngameState() and isGamePaused() then setGameSpeed(1) end
  if not entered or starting or isIngameState() then return end
  starting=true
  getCore():setOptionPauseOnFocusloss(false)
  getWorld():setGameMode('Sandbox');getWorld():setWorld('QueueStartup');getWorld():setMap('Muldraugh, KY')
  MainScreen.instance:setDefaultSandboxVars()
  getSandboxOptions():getOptionByName('Zombies'):setValue(6);getSandboxOptions():toLua()
  local current,active=ActiveMods.getById('currentGame'),getActivatedMods()
  current:getMods():clear()
  for i=0,active:size()-1 do current:getMods():add(active:get(i)) end
  MainScreen.instance.createWorld=true
  MapSpawnSelect.instance.selectedRegion={points={unemployed={{posX=10835,posY=10144,posZ=0}}}}
  MainScreen.instance.charCreationProfession:onOptionMouseDown({internal='NEXT'})
  MainScreen.instance.charCreationMain:onOptionMouseDown({internal='NEXT'})
 else
  if (not connecting and not isClient()) or advanced or isIngameState() then return end
  if not MainScreen.instance or not MainScreen.instance.charCreationProfession or not MapSpawnSelect.instance then return end
  if MainScreen.instance.charCreationProfession:getIsVisible() or MapSpawnSelect.instance:getIsVisible() then
   if config.options and config.options.startup_world then
    advanced=true
    print('[QUEUE_TEST] FAIL startup saved character unavailable; refusing creation fallback')
    return
   end
   advanced=true;MapSpawnSelect.instance:useDefaultSpawnRegion();MapSpawnSelect.instance:setVisible(false)
   MainScreen.instance.charCreationProfession:onOptionMouseDown({internal='NEXT'})
   MainScreen.instance.charCreationMain:onOptionMouseDown({internal='NEXT'})
  end
 end
end)
Events.OnConnectFailed.Add(function(a,b) print('[QUEUE_TEST] FAIL startup connect '..tostring(a)..' '..tostring(b)) end)
require('QueuePreflight').onGameStart(Events,function()
 started=true
 print('[STARTUP_TEST] GAME_START kind='..config.kind..' mode='..config.mode)
end)
require('QueuePreflight').onTick(Events,function()
 if not started or done or not isIngameState() then return end
 local player=getPlayer()
 if not player or player:isDead() or not player:getSquare() then return end
 if config.kind=='mp' and (not isClient() or player:getOnlineID()<0) then return end
 done=true
 local square=player:getSquare()
 print('[STARTUP_TEST] PLAYER_READY square='..square:getX()..','..square:getY()..','..square:getZ()..' tick=true')
 if config.options and config.options.startup_world then
  local witness=require('QueueStartupWorld').capture(player)
  assert(witness.name==config.options.startup_world.name,'loaded character differs from the saved identity')
  print('[STARTUP_TEST] WORLD_WITNESS '..require('QueueHealthEvents').encode(witness))
 end
 if config.options and config.options.startup_recovery_probe then require('QueueStartupRecovery').verify()end
 if config.suite=='startup' and config.options and config.options.queue_registry then
  require('QueueStartupRegistry').capture(PZSurvivorToolkit.ActionQueueDefinitions)
 end
 print('[STARTUP_TEST] COMPLETE case=loaded')
end)
