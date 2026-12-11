local function harness(path)
    local commands,ticks={},{}
    local env=setmetatable({Events={OnClientCommand={Add=function(f)commands.client=f end},
        OnServerCommand={Add=function(f)commands.server=f end},OnTick={Add=function(f)ticks[#ticks+1]=f end}},
        PZSurvivorToolkit={}}, {__index=_G})
    for _, name in ipairs({'OnDisconnect', 'OnMainMenuEnter', 'OnGameExit', 'OnGameStart'}) do
        env.Events[name] = {Add = function(callback) commands[name] = callback end}
    end
    env.require=function()end
    return env,commands,ticks,function()local f=assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/'..path));setfenv(f,env);return f()end
end
local now=1000
local function actor(id,x)
    local a={id=id,x=x or 0}
    function a:getOnlineID()return self.id end
    function a:isDead()return self.dead end
    function a:getVehicle()return self.vehicle end
    function a:getZ()return 0 end
    function a:DistToSquared(x,y)return (self.x-x)^2 end
    function a:isLocalPlayer()return self.localPlayer end
    return a
end
local owner,peer,far=actor(10),actor(20),actor(30,100)
local roster={[10]=owner,[20]=peer,[30]=far}
local door={open=false,locked=false}
function door:isOpen()return self.open end
function door:isLocked()return self.locked end
local part={getId=function()return 'DoorFrontLeft'end,getInventoryItem=function()return {}end,getDoor=function()return door end}
local car={getId=function()return 7 end,getX=function()return 0 end,getY=function()return 0 end,getZ=function()return 0 end,
    getScript=function()return {getFullName=function()return 'Base.CarNormal'end}end,getPassengerDoor=function()return part end}
local received={}
local server,commands,ticks,load=harness('server/PZSurvivorToolkit/VehicleDoorVisualServer.lua')
server.getTimestampMs=function()return now end
server.getPlayerByOnlineID=function(id)return roster[id]end
server.getVehicleById=function(id)if id==7 then return car end end
server.getOnlinePlayers=function()return {size=function()return 3 end,get=function(self,index)return ({owner,peer,far})[index+1]end}end
server.sendServerCommand=function(player,module,command,args)received[#received+1]={player=player,module=module,command=command,args=args}end
load()
local function send(stage,episode,extra)
    local args=extra or {};args.stage=stage;args.episode=episode;args.vehicle=args.vehicle or 7
    commands.client('PZSTVehicleDoorPull','Stage',owner,args)
end
send('opening',1);assert(#received==0,'unmatched opening must be ignored')
send('reach',1,{actor=30,x=1000,phase=99})
assert(#received==1 and received[1].player==peer and received[1].args.actor==10,'derive actor from sender and limit recipients')
local fields=0;for _ in pairs(received[1].args)do fields=fields+1 end
assert(fields==4,'do not forward supplied actor, coordinates, pose or timing')
send('reach',1);send('opening',2);assert(#received==1,'replay and mismatched episode must be ignored')
send('opening',1);assert(#received==2 and received[2].args.stage=='opening')
send('opening',1);assert(#received==2,'duplicate opening must not restart observer animation')
send('stop',2);assert(#received==2)
send('stop',1);assert(#received==3 and received[3].args.stage=='stop')
send('reach',1);assert(#received==3,'completed episode must remain nonreplayable')
now=1300;door.locked=true;send('reach',2);assert(#received==3,'locked door cannot admit a visual episode');door.locked=false
owner.x=20;send('reach',2);assert(#received==3,'distant sender cannot animate vehicle');owner.x=0
owner.vehicle=car;send('reach',2);assert(#received==3,'seated sender cannot claim exterior action');owner.vehicle=nil
send('reach',2);assert(#received==4)
now=7000;for _,tick in ipairs(ticks)do tick()end
assert(#received==5 and received[5].args.stage=='stop','expiry sends bounded cleanup')
local client,ccommands,cticks,cload=harness('client/PZSurvivorToolkit/VehicleDoorVisual.lua')
client.getPlayerByOnlineID=server.getPlayerByOnlineID;client.getVehicleById=server.getVehicleById
client.getTimestampMs=server.getTimestampMs
client.isClient=function()return true end
local observed,sent={},{}
client.toolkitDoorPullObserve=function(a,v,stage)observed[#observed+1]={a,v,stage}end
client.sendClientCommand=function(a,m,c,args)sent[#sent+1]=args end
local visual=cload()
local function receive(stage,episode)
    ccommands.server('PZSTVehicleDoorPull','Stage',{actor=10,vehicle=7,stage=stage,episode=episode})
end
receive('opening',1);assert(#observed==0)
owner.localPlayer=true;receive('reach',1);assert(#observed==0,'owner must not receive remote pose overrides')
visual.stage(owner,car,'reach');visual.stage(owner,car,'opening');visual.stage(owner,car,'stop')
assert(#sent==3 and sent[1].episode==sent[3].episode,'outgoing stages share one actor/vehicle episode')
owner.localPlayer=false
receive('reach',1);receive('reach',1);receive('opening',1);receive('opening',1)
assert(#observed==2 and observed[1][3]=='reach' and observed[2][3]=='opening')
receive('stop',2);assert(#observed==2)
receive('stop',1);receive('reach',1);assert(#observed==3,'stop exact episode and suppress replay after cleanup')
receive('reach',2);now=13000;for _,tick in ipairs(cticks)do tick()end
assert(#observed==5 and observed[5][3]=='stop','observer expiry clears presentation without server authority writes')
-- A disconnect can prevent the local stop and leave the remote pose active.
peer.localPlayer=true
for _,event in ipairs({'OnDisconnect','OnMainMenuEnter','OnGameExit','OnGameStart'}) do
    local before,seen=#sent,#observed
    visual.stage(peer,car,'reach')
    receive('reach',9)
    assert(#sent==before+1 and #observed==seen+1)
    assert(ccommands[event],event..' must release the current session')()
    ccommands[event]()
    visual.stage(peer,car,'opening')
    receive('opening',9)
    assert(#observed==seen+2 and observed[#observed][3]=='stop' and #sent==before+1,
        'session cleanup must stop only the old remote pose, without sending to a new session')
    visual.stage(peer,car,'reach')
    assert(#sent==before+2 and sent[#sent].episode>sent[before+1].episode)
    visual.stage(peer,car,'stop')
    receive('reach',1)
    assert(#observed==seen+3 and observed[#observed][3]=='reach','new peer episodes can restart at one')
    receive('stop',1)
end
print('Vehicle door visual relay passed: sender identity, range, monotonic episodes, stage ownership, local exclusion and expiry.')
