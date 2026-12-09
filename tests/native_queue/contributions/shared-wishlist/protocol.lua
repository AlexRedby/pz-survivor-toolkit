-- No game: execute the retained fixture's real guards against controlled UI/network doubles.
local root,project=assert(arg[1]),assert(arg[2])
local function event()
 local callbacks={}
 return {Add=function(fn)callbacks[#callbacks+1]=fn end,fire=function(...)for _,fn in ipairs(callbacks)do fn(...)end end}
end
local function events()
 local result={}
 for _,name in ipairs({'OnConnected','OnMainMenuEnter','OnPreUIDraw','OnGameStart','OnServerCommand','OnTick','OnServerStarted','OnClientCommand','OnFillInventoryObjectContextMenu','OnConnectFailed','OnDisconnect'})do result[name]=event()end
 return result
end
local function load(path,env)return assert(setfenv(assert(loadfile(path)),env))()end
local function client(user,toolkit,clock,selection,fixture)
 local output={}
 local env=setmetatable({Events=events(),print=function(line)output[#output+1]=line end},{__index=_G})
 env.require=function(name) if name=='QueuePreflight' then return {onGameStart=function(events,fn)events.OnGameStart.Add(fn)end,onTick=function(events,fn)events.OnTick.Add(fn)end,removeTick=function(events,fn)events.OnTick.Remove(fn)end}end;
  if name=='PZSurvivorToolkit/InventorySelectionItems'then
   return load(project..'/PZSurvivorToolkit/42/media/lua/shared/'..name..'.lua',env)
  end
  if name=='PZSurvivorToolkit/InventoryClasses'or name=='PZSurvivorToolkit/InventoryRows'then
   return load(project..'/PZSurvivorToolkit/42/media/lua/client/'..name..'.lua',env)
  end
 end
 env.getActivatedMods=function()return{contains=function()return toolkit end}end
 env.getTimestampMs=function()return clock.now end
 env.getFileReader=function()
  local lines={user,'full','host','17343','runtime-only','PZSurvivorToolkit'};local i=0
  return{readLine=function()i=i+1;return lines[i]end,close=function()end}
 end
 env.PZSurvivorWishlist={Client={},UI={windows={}}}
 env.QueueTestSelection=selection
 load(fixture or root..'/client/ZZWishlist.lua',env)
 return env,output
end

do
 for _,fixture in ipairs({root..'/client/ZZWishlist.lua',arg[3]})do
  for _,host in ipairs({false,true})do
   local env=client('client1',true,{now=0},{kind='mp',options={mp_host=host}},fixture)
   local connects,advanced=0,0
   env.isClient=function()return false end;env.isIngameState=function()return false end
   env.ConnectToServer={instance={connect=function()connects=connects+1 end}}
   env.MainScreen={instance={charCreationProfession={getIsVisible=function()return true end,
    onOptionMouseDown=function()advanced=advanced+1 end},charCreationMain={onOptionMouseDown=function()end}}}
   env.MapSpawnSelect={instance={useDefaultSpawnRegion=function()end,setVisible=function()end}}
   env.Events.OnMainMenuEnter.fire();env.Events.OnPreUIDraw.fire()
   assert(connects==(host and 0 or 1) and advanced==(host and 0 or 1),'legacy startup must defer only to menu Host bootstrap')
  end
 end
 print('PASS wishlist startup routing: single/session Host defers and separate-server callbacks remain active')
end
local function spec(env,name)
 for _,s in ipairs(env.WishlistTestFixture.stages)do if s[1]==name then return s end end
 error('missing preserved stage '..name)
end
local function only(env,names)
 local chosen={};for _,name in ipairs(names)do chosen[#chosen+1]=spec(env,name)end
 local stages=env.WishlistTestFixture.stages
 for i=#stages,1,-1 do stages[i]=nil end
 for i,s in ipairs(chosen)do stages[i]=s end
end
local function rectangle(x,y,w,h)
 return {Type='ISButton',getAbsoluteX=function()return x end,getAbsoluteY=function()return y end,
  getWidth=function()return w end,getHeight=function()return h end,getIsVisible=function()return true end}
end

do
 local restored,ready=false,false
 local env=setmetatable({Events=events(),print=function(line)
  if line=='[WISHLIST_TEST] SERVER_READY'then assert(restored,'seed restoration must precede server readiness');ready=true end
 end},{__index=_G})
 env.WishlistSeedRestore=function()restored=true end
 load(root..'/server/ZZWishlist_Server.lua',env);env.Events.OnServerStarted.fire()
 assert(restored and ready)
 ready=false;env.WishlistSeedRestore=function()error('seed restoration failed')end
 assert(not pcall(env.Events.OnServerStarted.fire)and not ready,'failed restoration must not announce readiness')
 print('PASS wishlist fixture reload startup: restore before readiness and fail closed')
end

do
 local env=client('client1',false,{now=0});local separate=env.WishlistTestFixture.separate
 assert(separate(rectangle(50,100,20,20),rectangle(0,100,40,40)),'side-by-side controls are disjoint')
 assert(separate(rectangle(10,150,20,20),rectangle(0,100,40,40)),'vertical gap is disjoint')
 assert(not separate(rectangle(10,110,20,20),rectangle(0,100,40,40)),'overlapping absolute rectangles must fail')
 local window={visible=false,getIsVisible=function(self)return self.visible end,close=function(self)self.visible=false end}
 local opened=0
 local equipped
 env=client('client1',true,{now=0});env.getText=function(key)return key end
 env.PZSurvivorWishlist.UI.windows[0]=window
 local hub=rectangle(75,100,20,20);local highlight=rectangle(50,100,20,20)
 local option={name='UI_PZSW_Open',target=0,onSelect=function(num)assert(num==0);opened=opened+1;window.visible=true end}
 local menu={options={option},hideAndChildren=function()end}
 hub.onclick=function()end
 env.getPlayerContextMenu=function()return menu end
 equipped={toolkitToolsButton=hub,toolkitHighlightButton=highlight,getChildren=function()return{rectangle(0,100,40,40)}end}
 env.getPlayerData=function()return{equipped=equipped}end
 local sidebar=spec(env,'sidebar opens wishlist without overlapping existing buttons')[2]
 sidebar();assert(opened==1 and not window.visible,'Toolkit sidebar must execute the real Wishlist hub entry')
 menu.options={option,option};assert(not pcall(sidebar),'duplicate hub entries must fail')
 menu.options={option};equipped.toolkitToolsButton=highlight;assert(not pcall(sidebar),'overlapping sibling controls must fail')
 print('PASS wishlist fixture sidebar: hub actions, absolute rectangles and duplicate guards')
end

do
 local env=client('client1',true,{now=0})
 env.PZSurvivorWishlist.Settings={rowsEnabled=function()return true end,color=function()return{r=.25,g=.85,b=.75}end}
 env.PZSurvivorWishlist.Client.isWanted=function(_,fullType)return fullType=='Base.Nails'or fullType=='Base.Hammer'end
 env.instanceof=function(value,kind)return kind=='InventoryItem'and value.isItem==true end
 env.ISInventoryPane={renderdetails=function(self)
  self.renderCalls=self.renderCalls+1;self.items=self.nativeRows
 end}
 load(project..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorWishlist/Inventory.lua',env)
 local inventory=env.PZSurvivorWishlist.Inventory
 -- InventoryPresentation now owns the actual native rendering wrapper.
 -- Keep that boundary, Wishlist and row-anchor handling real; unrelated icon/tooltip presenters are inert.
 local requireFixture=env.require
 env.require=function(name) if name=='QueuePreflight' then return {onGameStart=function(events,fn)events.OnGameStart.Add(fn)end,onTick=function(events,fn)events.OnTick.Add(fn)end,removeTick=function(events,fn)events.OnTick.Remove(fn)end}end;
  if name=='PZSurvivorWishlist/Inventory'then return inventory end
  if name=='PZSurvivorToolkit/InventoryClasses'or name=='PZSurvivorToolkit/InventoryRows'then return requireFixture(name) end
  return{drawIcon=function()end,draw=function()return false end,refresh=function()end,install=function()end}
 end
 env.getActivatedMods=function()return{contains=function(_,id)return id=='PZSurvivorToolkit'end}end
 env.ISInventoryItem={renderItemIcon=function()end};env.ISInventoryPage={}
 load(project..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/InventoryPresentation.lua',env)
 local render=env.ISInventoryPane.renderdetails
 local function item(fullType)return{isItem=true,getFullType=function()return fullType end}end
 local nails=item('Base.Nails')
 local function makePane(rows,height,rowHeight,header)
  return{player=0,items={},nativeRows=rows,renderCalls=0,itemHgt=rowHeight,headerHgt=header,scroll=0,
   getYScroll=function(self)return self.scroll end,setYScroll=function(self,value)self.scroll=value end,
   getHeight=function()return height end,getWidth=function()return 100 end,
   getScrollHeight=function(self)return #self.items*self.itemHgt end,
   getScrollAreaHeight=function(self)return height-self.headerHgt end,
   refreshContainer=function()end,drawRect=function()end,drawRectBorder=function()end,renderdetails=render}
 end
 local check=env.WishlistTestFixture.checkHighlight
 local pane=makePane({nails,nails,nails},60,20,20)
 check({inventoryPane=pane},'Base.Nails') -- Three marked rows, only two intersect the viewport.
 assert(pane.renderCalls==2,'setup and measured draw must both use native rendering')
 pane.renderdetails=function(self,dragged)render(self,dragged);render(self,dragged)end
 assert(not pcall(check,{inventoryPane=pane},'Base.Nails'),'duplicate native overlay calls must fail')
 pane.renderdetails=function()end
 assert(not pcall(check,{inventoryPane=pane},'Base.Nails'),'missing native overlay calls must fail')
 local border,draw=pane.drawRectBorder,inventory.draw
 local draws=0;pane.renderdetails=function(self,dragged)draws=draws+1;if draws==2 then error('native render failure')end;render(self,dragged)end
 assert(not pcall(check,{inventoryPane=pane},'Base.Nails'))
 assert(pane.drawRectBorder==border and inventory.draw==draw,'failed render must restore both probes')
 for _,count in ipairs({10,20})do
  local rows={};for i=1,count do rows[i]=item('Base.Stone')end
  rows[10]={items={item('Base.Stone'),nails}}
  pane=makePane(rows,285,31,22);pane.scroll=-300;pane.smoothScrollTargetY=0;pane.smoothScrollY=-300
  check({inventoryPane=pane},'Base.Nails')
  assert(pane.scroll==-math.min(279,count*31-263),'target scroll must clamp to native extent')
  assert(pane.smoothScrollTargetY==nil and pane.smoothScrollY==nil,'pending smooth scroll must not undo target setup')
 end
 pane=makePane({item('Base.Hammer')},285,31,22)
 assert(not pcall(check,{inventoryPane=pane},'Base.Nails'),'another wanted item cannot replace the absent target')
 pane=makePane({nails,item('Base.Hammer')},285,31,22)
 local wanted=env.PZSurvivorWishlist.Client.isWanted
 env.PZSurvivorWishlist.Client.isWanted=function(_,fullType)return fullType=='Base.Hammer'end
 assert(not pcall(check,{inventoryPane=pane},'Base.Nails'),'visible unrelated highlights cannot satisfy the target assertion')
 env.PZSurvivorWishlist.Client.isWanted=wanted
 print('PASS wishlist fixture highlights: native target rows, clamped scroll, clipped borders, exact overlay and cleanup')

 local aggregate,other={},{};local selected,forced=0,false
 local page={inventoryPane=makePane({nails},285,31,22),backpacks={{inventory=aggregate}},
  refreshBackpacks=function()end,setVisible=function()end,setPinned=function()end,
  selectContainer=function(self,button)selected=selected+1;self.inventoryPane.inventory=button.inventory end}
 env.require=function(name) if name=='QueuePreflight' then return {onGameStart=function(events,fn)events.OnGameStart.Add(fn)end,onTick=function(events,fn)events.OnTick.Add(fn)end,removeTick=function(events,fn)events.OnTick.Remove(fn)end}end;assert(name=='BetterContainers/Proximity');return{GetItemContainer=function()return aggregate end,
  ForceSelectContainer=function()forced=true end}end
 env.getPlayerLoot=function()return page end
 env.ISInventoryPage={}
 env.PZSurvivorWishlist.Client.addItem=function(_,fullType,amount)assert(fullType=='Base.Nails'and amount==1)end
 spec(env,'prepare Better Containers combined loot')[2]()
 assert(selected==1 and page.inventoryPane.inventory==aggregate,'setup must select the real aggregate button')
 page.inventoryPane.inventory=other
 spec(env,'combined reachable loot highlights item rows')[2]()
 assert(selected==2 and page.inventoryPane.inventory==aggregate,'measurement must restore actual aggregate selection')
 page.inventoryPane.inventory=other;page.selectContainer=function()forced=true end
 assert(not pcall(spec(env,'combined reachable loot highlights item rows')[2])and forced,'force intent without actual selection must fail')
 page.backpacks={}
 assert(not pcall(spec(env,'combined reachable loot highlights item rows')[2]),'missing aggregate button must fail')
 print('PASS wishlist fixture combined loot: actual aggregate button, selection drift and force-only rejection')
end

local completion='peer completion synchronizes and removes owner highlight'
local departure='faction departure revokes access without another list edit'
local factionEdit='faction edit reaches owner'
local function network(names)
 local clock={now=0};local clients,logs,players={}, {}, {}
 local list={id='client1',revision=17,members={client2=true},entries={['Base.Hammer']={amount=7,done=true},['Base.Nails']={amount=5}},faction='WishlistTest'}
 local shared={client1={list},client2={list}}
 local edits,requests,commands={},{},{}
 local server=setmetatable({Events=events(),print=function(line)commands[#commands+1]=line end},{__index=_G})
 local id=0
 server.getCell=function()return{}end
 server.sendAddItemToContainer=function()end
 local container={setType=function()end,setCapacity=function()end,setExplored=function()end,AddItem=function()end}
 server.IsoThumpable={new=function()return{setCanPassThrough=function()end,setIsContainer=function()end,getContainer=function()return container end,
  getModData=function()return{}end,transmitCompleteItemToClients=function()end,transmitModData=function()end}end}
 server.sendServerCommand=function(player,module,command,args)clients[player:getUsername()].Events.OnServerCommand.fire(module,command,args)end
 load(root..'/server/ZZWishlist_Server.lua',server)
 for _,user in ipairs({'client1','client2'})do
  local actor=user
  local env,output=client(actor,true,clock);clients[actor],logs[actor]=env,output
  only(env,names)
  env.PZSurvivorWishlist.Client.state=function()return{lists=shared[actor]}end
  env.PZSurvivorWishlist.Client.isWanted=function()return false end
  env.PZSurvivorWishlist.Client.edit=function(_,action,values)
   edits[#edits+1]={user=actor,action=action,values=values}
   if action=='share'then shared.client2=#values.members>0 and {list}or{}end
  end
  env.sendClientCommand=function(...)
   local args={...}
   if args[1]=='WishlistTest'then
    if args[2]=='Observed'then server.Events.OnClientCommand.fire(args[1],args[2],players[actor],args[3])
    else commands[#commands+1]={user=actor,command=args[2],args=args[3]}end
   else requests[#requests+1]=args[4]end
  end
  local inventory={AddItem=function()id=id+1;return{getID=function()return id end}end}
  players[actor]={getUsername=function()return actor end,getInventory=function()return inventory end,
   getCurrentSquare=function()return{AddSpecialObject=function()end}end}
  env.getPlayer=function()return players[actor]end
 end
 for _,user in ipairs({'client1','client2'})do server.Events.OnClientCommand.fire('WishlistTest','Ready',players[user],{})end
 local send=server.sendServerCommand
 server.sendServerCommand=function()end
 for _,key in ipairs({'completion-observed','faction-edit-observed','faction-revocation-observed'})do
  if key==clients.client1.WishlistTestFixture.stages[1].barrier then break end
  for _,user in ipairs({'client1','client2'})do server.Events.OnClientCommand.fire('WishlistTest','Observed',players[user],{key=key})end
 end
 server.sendServerCommand=send
 for i=#commands,1,-1 do commands[i]=nil end
 return {clock=clock,clients=clients,logs=logs,players=players,server=server,shared=shared,list=list,edits=edits,requests=requests,commands=commands}
end
local function tick(net,user,now)net.clock.now=now;net.clients[user].Events.OnTick.fire()end
do
 local net=network({completion,'explicit revocation removes cached shared list','revoked editor is rejected authoritatively'})
 tick(net,'client1',2000)
 assert(#net.edits==0 and #net.shared.client2==1,'owner must not revoke before peer observes completion')
 tick(net,'client1',11000);assert(#net.edits==0,'wall-clock delay cannot release a joint observation')
 tick(net,'client2',12000);assert(#net.edits==0,'server release precedes client continuation')
 tick(net,'client1',12001);tick(net,'client2',12002)
 assert(#net.edits==1 and #net.shared.client2==0,'revoke runs only after both observations')
 tick(net,'client1',14003);tick(net,'client2',14003)
 assert(#net.requests==1 and net.requests[1].revision==17,'revoked peer retains its valid observed revision for the forged request')
 assert(not table.concat(net.logs.client2,'\n'):find('FAIL',1,true),'peer observation must not race owner revocation')
 local peer=net.clients.client2
 local checkRejection=spec(peer,'revoked editor is rejected authoritatively')[2]
 assert(not pcall(checkRejection),'the denial stage needs an actual server response')
 peer.Events.OnServerCommand.fire('PZSurvivorWishlist','snapshot',{recipient='client1',requestId='forged',error='forbidden'})
 assert(not pcall(checkRejection),'the denial must be addressed to the revoked peer')
 peer.Events.OnServerCommand.fire('PZSurvivorWishlist','snapshot',{recipient='client2',requestId='forged',error='forbidden'})
 checkRejection()
 net=network({departure});net.shared.client2={}
 tick(net,'client1',7000);assert(#net.edits==0 and #net.shared.client2==0,'regrant cannot race peer revocation observation')
 tick(net,'client2',8000);tick(net,'client1',8001);tick(net,'client2',8002)
 assert(#net.edits==3 and #net.shared.client2==1,'owner restoration follows joint revocation observation')
 net=network({factionEdit})
 tick(net,'client1',2000);assert(#net.commands==0,'faction departure waits for both edit observations')
 tick(net,'client2',2100);tick(net,'client1',2101);tick(net,'client2',2102)
 assert(net.commands[#net.commands].command=='Faction'and net.commands[#net.commands].args.remove,'faction removal runs after both observations')
 print('PASS wishlist fixture joint observations: delayed peer, revoke, valid forged revision and faction regrant ordering')
end
do
 local net=network({completion})
 tick(net,'client1',2000);tick(net,'client1',17000);tick(net,'client1',18000)
 assert(#net.edits==0,'missing peer must never authorize destructive mutation')
 local text=table.concat(net.logs.client1,'\n')
 assert(text:find('FAIL '..completion..' joint observation deadline',1,true))
 assert(text:find('COMPLETE checks=1 failures=1',1,true),'deadline must fail with actual executed count')
 net=network({completion})
 local emit=net.server.Events.OnClientCommand.fire
 emit('WishlistTest','Observed',net.players.client1,{key='faction-revocation-observed'})
 emit('WishlistTest','Observed',{getUsername=function()return'other'end},{key='completion-observed'})
 tick(net,'client1',2000)
 emit('WishlistTest','Observed',net.players.client1,{key='completion-observed'})
 assert(#net.edits==0 and not table.concat(net.commands,'\n'):find('BARRIER_RELEASE',1,true),'wrong stage, unknown actor and duplicate observer cannot release')
 print('PASS wishlist fixture protocol guards: bounded missing peer, ordered keys, exact actors and duplicate observations')
end
