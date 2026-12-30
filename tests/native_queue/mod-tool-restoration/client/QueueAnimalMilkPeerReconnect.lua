local config=require 'QueueTestSelection'
if config.cases[1]~='animal-milk-peers' or config.options.milk_peer_variant~='late' then return end
local F=require 'QueueAnimalMilkPeers'
local R={}
local function read(name)
 local file=getFileReader(name,false)
 if not file then return end
 local value=file:readLine();file:close()
 return value
end
local role=read('smoke-user.txt')
local checkpoint='queue-animal-milk-rejoin.txt'
local function write(status)
 local file=assert(getFileWriter(checkpoint,true,false))
 file:write(status);file:close()
end
local exitAt,exitPhase,connecting,creationAdvanced
local function now()return getTimestampMs() end
function R.begin()
 assert(role=='client2' and not exitAt and not read(checkpoint),'duplicate milk peer disconnect')
 exitAt,exitPhase=now(),'pause'
end
function R.rejoining()
 local value=read(checkpoint)
 return role=='client2' and (value=='connecting' or value=='rejoined')
end
function R.connected(player)
 assert(R.rejoining() and player:getUsername()==role)
 write('rejoined')
 F.raw('MILK_PEER_REJOIN',{role=role,actor=player:getOnlineID(),at=now(),nativeConnect=true})
end
local function tick()
 if role~='client2' then return end
 if exitAt then
  assert(now()-exitAt<30000,'milk peer native exit timed out')
  local menu=assert(MainScreen and MainScreen.instance)
  assert(isIngameState() and menu.inGame==true,'milk peer native exit outside game')
  if exitPhase=='pause' then
   if not menu:isVisible() then
    local key=getCore():getKey(KeybindId.MAIN_MENU)
    if key==0 then key=Keyboard.KEY_ESCAPE end
    ToggleEscapeMenu(key)
   end
   exitPhase='exit'
   return
  end
  if not menu:isVisible() or isQuitCooldown and isQuitCooldown() then return end
  local option=assert(menu.exitOption)
  assert(option.internal=='EXIT' and type(option.onMouseDown)=='function')
  write('pending');exitAt,exitPhase=nil,nil
  print('[MOD_TOOL_RESTORATION] MILK_PEER_NATIVE_EXIT client2')
  F.raw('MILK_PEER_EXIT',{role=role,actor=getPlayer():getOnlineID(),at=now(),nativeExit=true})
  option.onMouseDown(option,0,0)
 end
 if isIngameState() then return end
 local menu=MainScreen and MainScreen.instance
 if not menu or menu.inGame~=false then return end
 if read(checkpoint)=='pending' and menu:isVisible() and not connecting and ConnectToServer and ConnectToServer.instance then
  write('connecting');connecting=true
  print('[MOD_TOOL_RESTORATION] MILK_PEER_NATIVE_RECONNECT client2')
  F.raw('MILK_PEER_CONNECT',{role=role,at=now(),nativeConnectToServer=true})
  ConnectToServer.instance:connect(menu,'Animal milk peer rejoin',role,'smoke-local-only','127.0.0.1','',
      tostring(config.port),'',false,true,1)
  return
 end
 if R.rejoining() and not creationAdvanced and menu.charCreationProfession and MapSpawnSelect
     and (menu.charCreationProfession:isVisible() or MapSpawnSelect.instance and MapSpawnSelect.instance:isVisible()) then
  creationAdvanced=true
  if MapSpawnSelect.instance then MapSpawnSelect.instance:useDefaultSpawnRegion();MapSpawnSelect.instance:setVisible(false) end
  menu.charCreationProfession:onOptionMouseDown({internal='NEXT'})
  menu.charCreationMain:onOptionMouseDown({internal='NEXT'})
 end
end
local failed
local function guarded()
 if failed then return end
 local ok,reason=pcall(tick)
 if not ok then
  failed=true
  print('[QUEUE_TEST] FAIL mod-tool-restoration milk peer reconnect '..tostring(reason))
 end
end
Events.OnMainMenuEnter.Add(guarded)
Events.OnPreUIDraw.Add(guarded)
Events.OnTickEvenPaused.Add(guarded)
return R
