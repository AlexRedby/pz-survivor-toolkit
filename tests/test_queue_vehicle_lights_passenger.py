"""Host passenger proof uses an actual-widget path and independent authority state."""
from pathlib import Path
import unittest

from lupa.lua51 import LuaRuntime

FIXTURE = Path(__file__).resolve().parent / 'native_queue/vehicle-lights'


def runtime():
    lua = LuaRuntime()
    lua.execute('''
    now=0;getTimestampMs=function()return now end
    logs={};print=function(s)logs[#logs+1]=s end
    Events={OnClientCommand={Add=function(fn)command=fn end},
      OnServerCommand={Add=function(fn)receive=fn end},OnTick={Add=function(fn)tick=fn end},
      OnPostUIDraw={Add=function(fn)draw=fn end}}
    function door(open)
      return {open=open,isOpen=function(self)return self.open end,setOpen=function(self,value)self.open=value end}
    end
    left={getDoor=function(self)return self.door end,door=door(false),getInventoryItem=function()return {}end}
    right={getDoor=function(self)return self.door end,door=door(false),getInventoryItem=function()return {}end}
    seat={item={},getInventoryItem=function(self)return self.item end,
      getItemContainer=function()return {getItems=function()return {size=function()return seatLoot and 1 or 0 end}end}end}
    VehicleUtils={createPartInventoryItem=function(part)assert(part==seat);part.item={};createdSeat=true;return part.item end}
    v={seat=0,getId=function()return 17 end,getSeat=function(self,p)return self.seat end,
      getPassengerDoor=function(self,seat)return seat==1 and right or left end,
      getPartById=function(self,id)return id=='DoorFrontLeft'and left or right end,
      transmitPartDoor=function()end,isDriver=function(self,p)return self.seat==0 and p.vehicle==self end,
      getPartForSeatContainer=function()return seat end,getCharacter=function(self,index)return index==self.seat and player or foreignPassenger end,
      isSeatInstalled=function(self,index)return index==0 or seat.item~=nil end,
      isSeatOccupied=function(self,index)return self.seat==index or seatLoot==true or foreignPassenger~=nil end,
      canSwitchSeat=function()return true end,transmitPartItem=function()seatTransmitted=true end,updatePartStats=function()end}
    player={vehicle=v,getUsername=function()return 'client1'end,
      getVehicle=function(self)return self.vehicle end,hasTimedActions=function()return busy==true end}
    function v:exit(p)p.vehicle=nil;self.seat=-1 end
    function v:enter(seat,p)p.vehicle=self;self.seat=seat end
    function v:switchSeat(p,seat)assert(p.vehicle==self);self.seat=seat end
    function v:playPassengerAnim(seat,anim)assert(self.seat==seat and anim=='idle')end
    nativePose={[left]='closed',[right]='closed'};visualStarts={}
    function v:playPartAnim(part,anim)
      assert(anim=='Open','fixture must never synthesize tested Close')
      visualStarts[part]=(visualStarts[part]or 0)+1;nativePose[part]='opening'
    end
    lightsFixtureDoorPose=function(id)
      local part=id=='DoorFrontLeft'and left or right
      local settled=(nativePose[part]=='open'and part.door.open)or(nativePose[part]=='closed'and not part.door.open)
      return id..'/open='..tostring(part.door.open)..'/settled='..tostring(settled)
    end
    function v:getDriver()return self.seat==0 and player or nil end
    function v:onHornStop()end
    switchPackets={};sendSwitchSeat=function(vehicle,p,from,to)
      assert(vehicle==v and p==player and p.vehicle==v and v.seat==to)
      switchPackets[#switchPackets+1]={from=from,to=to}
    end
    function v:setCharacterPosition()end;function v:transmitCharacterPosition()end
    sent={};sendServerCommand=function(p,m,c,a)sent[#sent+1]={module=m,command=c,args=a}end
    sendClientCommand=function(m,c,a)sent[#sent+1]={module=m,command=c,args=a}end
    module='VehicleLightsPassengerTest';generation=2
    ''')
    return lua


def server_runtime():
    lua = runtime()
    lua.globals().proof = lua.execute((FIXTURE / 'server/VehicleLightsPassengerServer.lua').read_text())
    lua.execute('''
    assert(command==nil and tick==nil) -- inert when auto-loaded
    proof.install{vehicle=function()return v end,generation=function()return generation end}
    function request(name)command(module,name,player,{id=17,generation=2})end
    function prepare()
      request('prepareSeat');assert(sent[#sent].command=='seatReady')
      sent={};v.seat=1;request('prepare');tick();assert(sent[#sent].command=='ready')
    end
    function settle()for i=0,15 do now=now+50;tick()end end
    ''')
    return lua


def client_runtime():
    lua = runtime()
    lua.execute('''
    getPlayer=function()return player end;isClient=function()return true end;triggerEvent=function()end
    player.getPlayerNum=function()return 0 end;getPlayerData=function()return nil end
    -- The proof must never emit a transient exit/enter pair while changing seats.
    v.exit=function()error('seat switch must not exit')end;v.enter=function()error('seat switch must not enter')end
    getText=function(key)return key end
    actions={};ISTimedActionQueue={getTimedActionQueue=function()return {queue=actions}end}
    function widget(x,y,w,h)
      return {getX=function()return x end,getY=function()return y end,
        getAbsoluteX=function()return x end,getAbsoluteY=function()return y end,
        getWidth=function()return w end,getHeight=function()return h end,
        getIsVisible=function()return true end,isPointOver=function()return true end}
    end
    button=widget(10,10,33,33);button.enable=true;button.tooltip='ContextMenu_Close_door'
    function button:onMouseDown()self.down=true end
    function button:onMouseUp()
      assert(self.down);self.down=false
      actions[#actions+1]={Type='ISCloseVehicleDoor',character=player,vehicle=v,part=wrongAction and left or right}
    end
    panel=widget(0,0,500,200);panel.javaObject={};panel.vehicle=v;panel.character=player
    panel.pzstCloseDoorButton=button;panel.getChildren=function()return {button}end
    YourDashPassengerDashboard={instances={[0]=panel}}
    stack={contains=function(self,root)return root==panel.javaObject end,size=function()return 1 end,
      get=function()return panel.javaObject end}
    UIManager={getUI=function()return stack end}
    screenshots={};getCore=function()return {getScreenWidth=function()return 1000 end,
      getScreenHeight=function()return 800 end,
      TakeFullScreenshot=function(self,path)screenshots[#screenshots+1]=path end}end
    captures={}
    function acknowledge(name,extra)
      local args=extra or {};args.id=17;args.generation=2;receive(module,name,args)
    end
    ''')
    lua.globals().proof = lua.execute((FIXTURE / 'client/VehicleLightsPassengerProof.lua').read_text())
    lua.execute('''
    assert(receive==nil) -- inert when auto-loaded
    state=proof.start{vehicle=v,generation=2,capture=function(name)captures[#captures+1]=name end}
    assert(v.seat==0 and sent[1].command=='prepareSeat' and #switchPackets==0)
    assert(not state:tick() and v.seat==0)
    seat.item=nil;acknowledge('seatReady');assert(not state:tick() and v.seat==0 and #switchPackets==0)
    seat.item={};assert(not state:tick() and v.seat==1) -- wait for the seat item packet independently of the ACK
    assert(sent[2].command=='prepare' and #switchPackets==1 and switchPackets[1].from==0 and switchPackets[1].to==1)
    sent={sent[2]}
    function waitPose()
      for i=0,15 do now=now+50;assert(not state:tick())end
    end
    function openVisual()
      assert(not state:tick() and state.stage=='opening'and #actions==0)
      assert(visualStarts[left]==1 and visualStarts[right]==1)
      nativePose[left]='open';nativePose[right]='open';waitPose()
      assert(state.stage=='openView'and #actions==0)
      assert(not state:tick()and #actions==0) -- wait for a rendered frame before screenshot/click
      draw()
    end
    ''')
    return lua


class VehicleLightsPassengerTests(unittest.TestCase):
    def test_authority_waits_for_seat_replication_and_native_closure_then_restores(self):
        lua = server_runtime()
        lua.execute('''
        request('prepareSeat');assert(#sent==1 and sent[1].command=='seatReady');sent={}
        request('prepare');tick();assert(#sent==0 and not left.door.open and not right.door.open)
        v.seat=1;tick();assert(#sent==1 and sent[1].command=='ready')
        assert(left.door.open and right.door.open)
        request('clicked');settle();assert(#sent==1 and right.door.open)
        right.door.open=false;busy=true;settle();assert(#sent==1)
        busy=false;settle();assert(#sent==2 and sent[2].command=='closed')
        local ack=sent[2].args
        assert(ack.seat==1 and ack.driverOpen and not ack.passengerOpen and ack.stableMs>=750 and ack.samples>=15)
        assert(left.door.open and not right.door.open and v.seat==1)
        request('restore');assert(#sent==3 and sent[3].command=='restored')
        assert(not left.door.open and not right.door.open and v.seat==1)
        tick();assert(#sent==3)
        ''')

    def test_authority_rejects_seat_changes_driver_closure_and_stale_identity(self):
        for violation in ('v.seat=0', 'left.door.open=false', 'generation=3'):
            lua = server_runtime()
            lua.execute('prepare();request("clicked");right.door.open=false')
            lua.execute(violation + ';settle()')
            lua.execute('''
            assert(#sent==2 and sent[2].command=='failed')
            for i=1,20 do now=now+50;tick()end
            assert(#sent==2) -- failures quarantine late observations
            ''')

    def test_authority_rejects_duplicate_or_premature_commands(self):
        for command in ('prepareSeat', 'prepare', 'restore'):
            lua = server_runtime()
            lua.execute(f'prepare();request("{command}");assert(#sent==2 and sent[2].command=="failed")')
        lua = server_runtime()
        lua.execute('''
        prepare();request('clicked');request('clicked')
        assert(#sent==2 and sent[2].command=='failed')
        ''')

    def test_authority_timeout_never_emits_a_late_success(self):
        lua = server_runtime()
        lua.execute('''
        prepare();request('clicked');now=15001;tick()
        assert(#sent==2 and sent[2].command=='failed')
        right.door.open=false;settle();assert(#sent==2)
        ''')

    def test_client_clicks_installed_widget_and_waits_for_authority_and_disabled_state(self):
        lua = client_runtime()
        lua.execute('''
        assert(not state:tick() and #actions==0)
        acknowledge('ready');assert(not state:tick() and #actions==0) -- wait for open replication
        left.door.open=true;right.door.open=true
        openVisual()
        assert(not state:tick() and #actions==1 and sent[2].command=='clicked')
        assert(#screenshots==1 and captures[1]=='passenger_front_right_open')
        right.door.open=false;actions={};button.enable=false
        assert(not state:tick() and #sent==2) -- client state is insufficient
        acknowledge('closed',{seat=1,driverOpen=true,passengerOpen=false,stableMs=750,samples=15})
        assert(not state:tick() and #sent==2 and #screenshots==1) -- logical authority ACK is insufficient for world pose
        nativePose[right]='closed';waitPose()
        assert(state.stage=='closedView'and #screenshots==1)
        assert(not state:tick()and #screenshots==1);draw()
        assert(not state:tick() and sent[3].command=='restore' and v.seat==1)
        assert(visualStarts[left]==1 and visualStarts[right]==1) -- Close is solely the actual widget action
        assert(captures[2]=='passenger_front_right_closed' and #screenshots==2)
        acknowledge('restored',{driverOpen=false,passengerOpen=false})
        assert(not state:tick() and v.seat==1) -- wait for restored door replication
        left.door.open=false
        assert(state:tick() and v.seat==0 and #actions==0)
        assert(#switchPackets==2 and switchPackets[2].from==1 and switchPackets[2].to==0)
        assert(state:tick())
        ''')

    def test_client_rejects_wrong_native_action_and_uncorrelated_or_weak_ack(self):
        lua = client_runtime()
        lua.execute('''
        acknowledge('ready');left.door.open=true;right.door.open=true;wrongAction=true
        openVisual()
        assert(not pcall(state.tick) and #sent==1)
        ''')
        for ack in (
            "receive(module,'ready',{id=18,generation=2})",
            "acknowledge('closed',{seat=1,driverOpen=true,passengerOpen=false,stableMs=750,samples=15})",
        ):
            lua = client_runtime()
            lua.execute(ack + ';assert(not pcall(state.tick))')
        lua = client_runtime()
        lua.execute('''
        acknowledge('ready');left.door.open=true;right.door.open=true;openVisual();state:tick()
        acknowledge('closed',{seat=1,driverOpen=true,passengerOpen=false,stableMs=50,samples=1})
        assert(not pcall(state.tick))
        ''')

    def test_client_refuses_covered_or_unmanaged_widgets(self):
        for guard in (
            'stack.contains=function()return false end',
            'button.isPointOver=function()return false end',
            'stack.size=function()return 2 end;stack.get=function(self,index)return index==0 and panel.javaObject or {isVisible=function()return true end,isPointOver=function()return true end}end',
        ):
            lua = client_runtime()
            lua.execute('acknowledge("ready");left.door.open=true;right.door.open=true')
            lua.execute(guard + ';openVisual();assert(not pcall(state.tick) and #actions==0)')

    def test_authority_installs_only_missing_owned_fixture_seat_and_refuses_foreign_contents(self):
        lua = server_runtime()
        lua.execute('''
        seat.item=nil;request('prepareSeat')
        assert(createdSeat and seatTransmitted and seat.item and #sent==1 and sent[1].command=='seatReady')
        ''')
        guards = ('seatLoot=true', 'foreignPassenger={}')
        for guard in guards:
            lua = server_runtime()
            lua.execute(guard + ";request('prepareSeat')")
            lua.execute('''
            assert(not createdSeat and #sent==0)
            assert(logs[#logs]:find('[VEHICLE_LIGHTS] FAIL passenger',1,true))
            ''')

    def test_logical_open_without_evaluated_native_pose_never_clicks_or_captures(self):
        lua = client_runtime()
        lua.execute('''
        acknowledge('ready');left.door.open=true;right.door.open=true
        assert(not state:tick() and state.stage=='opening')
        for i=1,20 do now=now+100;draw();assert(not state:tick())end
        assert(#screenshots==0 and #actions==0 and visualStarts[left]==1 and visualStarts[right]==1)
        now=16000;assert(not pcall(state.tick))
        assert(#screenshots==0 and #actions==0 and visualStarts[left]==1 and visualStarts[right]==1)
        ''')


if __name__ == '__main__':
    unittest.main()
