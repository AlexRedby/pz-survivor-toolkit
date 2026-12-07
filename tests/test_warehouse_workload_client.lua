-- Offline consumer/fixture checks. A pass does not establish Host replication.
local client=ProjectRoot..'/tests/native_queue/warehouse-workload/client/'
local product=ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/'
local clock=1000
local language='EN'
getText=function(key)return language..':'..key end
getTimestampMs=function()return clock end
local function list(values)
 local a={values=values or {}};function a:size()return #self.values end;function a:get(i)return self.values[i+1]end
 function a:add(item)self.values[#self.values+1]=item end;return a
end
ArrayList={new=function()return list()end}
local function item(id,name)
 local i={id=id,name=name or 'Bandage',cat='FirstAid'}
 function i:getID()return self.id end;function i:getFullType()return 'Base.'..self.name end
 function i:getName()return self.name end;function i:getDisplayCategory()return self.cat end;function i:getCategory()return self.cat end
 function i:getContainer()return self.container end;return i
end
local function container(values)
 local c={values=values or {}};for _,i in ipairs(c.values)do i.container=c end
 function c:getItems()return list(self.values)end
 function c:getItemById(id)for _,i in ipairs(self.values)do if i.id==id then return i end end end
 function c:getType()return 'crate'end;return c
end
local old,replacement=item(1,'old'),item(2,'new');replacement.resolvedCategory='BCMappedFirstAid';local source=container({old});local root=container({item(3,'Nails')});local aggregate=container({old});old.container=source
local player={square={},dir=0}
function player:getInventory()return root end;function player:getPlayerNum()return 0 end;function player:getUsername()return 'client1'end
function player:getCurrentSquare()return self.square end;function player:getDir()return self.dir end;function player:getJoypadBind()return -1 end
function player:hasTimedActions()return false end;function player:isTimedActionInstant()return false end
getSpecificPlayer=function()return player end
local stats={rows=0,discoveries=0}
luautils={findRootInventory=function(c)return c end,countItemsRecursive=function(v)return #v[1].values end}
local Pane={};Pane.__index=Pane
function Pane:refreshContainer()
 stats.rows=stats.rows+1;self.itemslist={};self.refreshContainerCount=(self.refreshContainerCount or 0)+1
 for _,i in ipairs(self.inventory.values)do self.itemslist[#self.itemslist+1]={name=i.name,cat=i.resolvedCategory or i.cat,items={i,i},count=2}end
 return 'rows',nil,41
end
local Page={};Page.__index=Page
function Page:getIsVisible()return self.visible end
function Page:setVisible(v)self.visible=v;return 'visible',nil,17 end
function Page:updateItemCount()self.totalItems=#self.inventory.values end
function Page:refreshBackpacks()
 stats.discoveries=stats.discoveries+1;aggregate.values={};for _,i in ipairs(source.values)do aggregate.values[#aggregate.values+1]=i end
 self.inventoryPane:refreshContainer();self:updateItemCount();return 'discovery',nil,31
end
function Page:update()if self.lastSquare~=player.square then self:refreshBackpacks()end end
local selections=0
function Page:onBackpackClick(button)
 selections=selections+1;self.inventory=button.inventory;self.inventoryPane.inventory=button.inventory
 self.inventoryPane:refreshContainer();self:updateItemCount()
end
local pane=setmetatable({inventory=aggregate,mode='details',selected={},items={}},Pane)
local loot=setmetatable({player=0,visible=true,inventory=aggregate,inventoryPane=pane,backpacks={{inventory=source}}},Page)
local inv=setmetatable({player=0,onCharacter=true,visible=true,inventory=root,inventoryPane=setmetatable({inventory=root,mode='details',selected={},items={}},Pane)},Page)
local aggregateButton={inventory=aggregate,target=loot,onclick=function(owner,button)Page.onBackpackClick(owner,button)end}
local sourceButton={inventory=source,target=loot,onclick=function(owner,button)Page.onBackpackClick(owner,button)end}
loot.backpacks={aggregateButton,sourceButton}
getPlayerLoot=function()return loot end;getPlayerInventory=function()return inv end
local callbacks={};local function event()return {Add=function(fn)callbacks[#callbacks+1]=fn end}end
Events={OnGameBoot=event(),OnGameStart=event()};ISMouseDrag={};PZSurvivorToolkit={};ISInventoryPage=Page
local Model={item=function(i)return {cat=i.cat,key=i.name..':'..i.cat}end}
local classes={onToggle=function()end}
local modules={['BetterContainers/Proximity']={GetItemContainer=function()return aggregate end},['PZSurvivorToolkit/ManifestModel']=Model,
 ['BetterContainers/Categorize/InventoryCategory']={get=function(i)return i.resolvedCategory or i.cat end},
 ['PZSurvivorToolkit/InventoryClasses']=classes,['PZSurvivorToolkit/ItemCategories']={prepareContainer=function()end},['BetterContainers/_Options']={}}
local originalRequire=require
require=function(name)return modules[name]or {}end
table.wipe=function(t)for key in pairs(t)do t[key]=nil end end
local Refresh=dofile(product..'PZSurvivorToolkit/InventoryRefresh.lua');Refresh.install()
local queue={queue={}};ISTimedActionQueue={getTimedActionQueue=function()return queue end,add=function(a)queue.queue[#queue.queue+1]=a end}
local N=dofile(client..'WarehouseWorkloadNative.lua')
loot:refreshBackpacks();local nativeClassRefresh=Pane.refreshContainer;local nativePaneRefresh=pane.refreshContainer
local run=N.startObservation(player,{items={{id=1},{id=2},{id=3}},mode='clean'});run.state={stores={source}}
assert(Pane.refreshContainer==nativeClassRefresh and pane.refreshContainer==nativePaneRefresh,'counter observation changed callback ownership')
local initialRows=stats.rows
local hidden=N.hide(run);assert(hidden.rowsPending and not hidden.visible,'fixture failed to establish actual installed gate')
assert(stats.rows==initialRows,'counter observation disabled InventoryRefresh gate')
-- A peer swaps equal-count physical contents while the observer is hidden.
source.values={replacement};replacement.container=source
assert(not N.aggregateProof(run),'stale equal-count aggregate was accepted')
player.square={};loot:update()
assert(stats.rows==initialRows,'movement rebuilt hidden native rows')
local fresh=assert(N.aggregateProof(run));assert(fresh.actualIds[1]==2 and fresh.expectedIds[1]==2)
local beforeDiagnostic={rows=stats.rows,discoveries=stats.discoveries,callback=Pane.refreshContainer,gate=pane.refreshContainer}
local diagnostic=N.diagnostics(run)
assert(diagnostic.aggregateIds[1]==2 and diagnostic.buttons[2].ownedSlot==1 and diagnostic.buttons[2].itemIds[1]==2)
assert(stats.rows==beforeDiagnostic.rows and stats.discoveries==beforeDiagnostic.discoveries and Pane.refreshContainer==beforeDiagnostic.callback and pane.refreshContainer==beforeDiagnostic.gate,'wait diagnostic mutated native discovery or callback ownership')
-- A native movement/transfer may auto-select a physical crate. The reopen
-- callback selects the intended aggregate after recording its raw cache state.
loot.inventory=source;pane.inventory=source
local selectionBefore=selections
local reopened=N.reopen(run,assert(N.aggregateProof(run)));assert(reopened.nativeRows and reopened.rowIds[1]==2 and reopened.totalItems==1)
assert(selections==selectionBefore+1 and reopened.selectedBound and reopened.selectedKind=='aggregate'and loot.inventory==aggregate and pane.inventory==aggregate,'reopen did not use the installed aggregate button callback')
-- Remote physical replication need not emit a discovery event. Record a stale
-- hidden cache without touching it; the actual setVisible flush must discover
-- current physical contents before a successful UI/aggregate receipt.
do
 N.hide(run);aggregate.values={old}
 local before={rows=stats.rows,discoveries=stats.discoveries,selections=selections}
 local observation=N.aggregateObservation(run)
 assert(observation.nativeAggregate and not observation.fresh and observation.actualIds[1]==1 and observation.expectedIds[1]==2 and observation.discoveredSlots[1]==1,'stale hidden cache observation lost raw or physical IDs')
 assert(not N.aggregateProof(run),'strict aggregate proof accepted a stale hidden cache')
 assert(stats.rows==before.rows and stats.discoveries==before.discoveries and selections==before.selections and not loot.visible,'cache observation performed discovery or exposed hidden UI')
 local ui,proof=N.reopen(run,observation)
 assert(ui.rowIds[1]==2 and proof.fresh and proof.actualIds[1]==2 and proof.identities[1].id==2 and stats.discoveries>before.discoveries,'actual opening failed to publish current rows and strict post-open aggregate proof')
 -- Even fresh-looking old rows matching the stale cache cannot pass when
 -- discovery itself leaves that cache behind the physical inventory.
 N.hide(run);aggregate.values={old};observation=N.aggregateObservation(run)
 local nativeRefresh=Page.refreshBackpacks
 Page.refreshBackpacks=function(self)local result=nativeRefresh(self);aggregate.values={old};return result end
 local accepted,problem=pcall(N.reopen,run,observation)
 assert(not accepted and tostring(problem):find('native reopened aggregate differs',1,true),'stale post-open aggregate was accepted')
 Page.refreshBackpacks=nativeRefresh;N.hide(run);N.reopen(run,N.aggregateObservation(run))
 -- A cached observation cannot be reused after physical membership changes.
 N.hide(run);observation=N.aggregateObservation(run);source.values={old}
 local beforeSelections=selections
 accepted,problem=pcall(N.reopen,run,observation)
 assert(not accepted and tostring(problem):find('pre-open native aggregate observation',1,true)and selections==beforeSelections and not loot.visible,'changed physical IDs passed the pre-open observation guard')
 source.values={replacement};N.reopen(run,N.aggregateObservation(run))
end
local category=reopened.groups[1]
assert(category.category=='FirstAid'and category.groupCategory=='BCMappedFirstAid'and category.expectedGroupCategory=='BCMappedFirstAid','raw identity was conflated with the installed BC row category')
assert(category.itemCategories[1].id==2 and category.itemCategories[1].rawCategory=='FirstAid'and category.itemCategories[1].modelCategory=='FirstAid'and category.itemCategories[1].resolvedCategory=='BCMappedFirstAid')
assert(category.rawLocalizedCategory=='EN:IGUI_ItemCat_FirstAid')
language='RU';N.hide(run);reopened=N.reopen(run,assert(N.aggregateProof(run)))
assert(reopened.groups[1].category=='FirstAid'and reopened.groups[1].groupCategory=='BCMappedFirstAid'and reopened.groups[1].rawLocalizedCategory=='RU:IGUI_ItemCat_FirstAid','locale changed physical/resolved category identity')
language='EN'
assert(not reopened.after.rowsPending and stats.rows>initialRows,'native setVisible callback failed to flush fresh rows')
-- Native selectContainer ends in refreshBackpacks. Its button pool can assign
-- the clicked object to another inventory; BC also creates a new onclick
-- closure on every addContainerButton, even when that object keeps its slot.
do
 local nativeClick,nativeRefresh=Page.onBackpackClick,Page.refreshBackpacks
 local rebuilds=0;local dispatch
 local function liveClick()return function(owner,button)Page.onBackpackClick(owner,button)end end
 Page.refreshBackpacks=function(self)
  local result=nativeRefresh(self)
  local first,second=self.backpacks[1],self.backpacks[2]
  first.inventory,second.inventory=second.inventory,first.inventory
  first.onclick,second.onclick=liveClick(),liveClick()
  rebuilds=rebuilds+1;return result
 end
 Page.onBackpackClick=function(self,button)
  dispatch={button=button,inventory=button.inventory,callback=button.onclick,rebuilds=rebuilds}
  nativeClick(self,button);self:refreshBackpacks()
 end
 for _,step in ipairs({'initial','hidden-loot'})do
  run.step=step;run.state.stores[5]=source;N.hide(run)
  local target=step=='hidden-loot'and source or aggregate;local beforeSelections=selections
  local result=N.reopen(run,assert(N.aggregateProof(run)))
  assert(rebuilds==dispatch.rebuilds+1 and selections==beforeSelections+1 and dispatch.inventory==target,'reopen did not dispatch the exact native rebuilding callback once')
  assert(dispatch.button.inventory~=target and dispatch.button.onclick~=dispatch.callback,'regression did not exercise native button recycling and closure replacement')
  assert(result.selectedBound and result.rowIds[1]==2 and loot.inventory==target and pane.inventory==target,'native rebuild lost the exact selected container or row identity')
 end
 -- A real callback that selects another container still fails, even if the
 -- clicked object is rebound during its normal native rebuild.
 run.step='initial';N.hide(run)
 Page.onBackpackClick=function(self)nativeClick(self,{inventory=source});self:refreshBackpacks()end
 local accepted,problem=pcall(N.reopen,run,assert(N.aggregateProof(run)))
 assert(not accepted and tostring(problem):find('native reopen selected another container',1,true),'button recycling hid a wrong page/pane selection')
 Page.onBackpackClick,Page.refreshBackpacks=nativeClick,nativeRefresh
 aggregateButton.inventory,sourceButton.inventory=aggregate,source
 aggregateButton.onclick,sourceButton.onclick=liveClick(),liveClick()
 loot.backpacks={aggregateButton,sourceButton};N.hide(run);N.reopen(run,assert(N.aggregateProof(run)))
end
-- Native transfers renew a one-second container hold while turning. Reopening
-- waits hidden for natural expiry; it neither cancels the hold nor invokes a
-- callback that native refreshBackpacks would immediately override.
do
 local nativeRefresh=Page.refreshBackpacks
 Page.refreshBackpacks=function(self)
  if self.forceSelectedContainer then
   if self.forceSelectedContainerTime>clock then
    self.inventory=self.forceSelectedContainer;self.inventoryPane.inventory=self.forceSelectedContainer
   else self.forceSelectedContainer=nil end
  end
  return nativeRefresh(self)
 end
 run.step='peer-transfer';loot.forceSelectedContainer=source;loot.forceSelectedContainerTime=clock+1000;N.hide(run)
 local before={rows=stats.rows,discoveries=stats.discoveries,selections=selections}
 assert(not N.reopenReady(run),'active native transfer hold was ignored')
 for _,invalid in ipairs({false,0/0,math.huge,-math.huge})do
  loot.forceSelectedContainerTime=invalid
  assert(not pcall(N.reopenReady,run),'invalid native hold deadline was accepted')
 end
 loot.forceSelectedContainerTime=nil;assert(not pcall(N.reopenReady,run),'absent native hold deadline was accepted')
 loot.forceSelectedContainerTime=clock+1000
 local diag=N.diagnostics(run)
 assert(diag.forceSelectedIds[1]==2 and diag.forceSelectedRemainingMs==1000,'native hold diagnostic omitted its physical identity or deadline')
 local accepted,problem=pcall(N.reopen,run,assert(N.aggregateProof(run)))
 assert(not accepted and tostring(problem):find('native reopen still held by a transfer container',1,true),'conflicting native hold reached the reopen callback')
 assert(not loot.visible and loot.forceSelectedContainer==source and stats.rows==before.rows and stats.discoveries==before.discoveries and selections==before.selections,'native hold wait mutated hidden presentation, discovery, or selection')
 clock=clock+999;assert(not N.reopenReady(run),'native hold expired early')
 clock=clock+1;assert(N.reopenReady(run),'expired native hold blocked reopening')
 local result=N.reopen(run,assert(N.aggregateProof(run)))
 assert(result.selectedBound and result.rowIds[1]==2 and loot.inventory==aggregate and pane.inventory==aggregate,'post-transfer reopen failed exact selection after native hold expiry')
 assert(not loot.forceSelectedContainer,'fixture bypassed natural native hold cleanup')
 Page.refreshBackpacks=nativeRefresh;run.step='initial'
end
-- Stale rendered identity remains an error even when counts match.
N.hide(run);local raw=Pane.refreshContainer
Pane.refreshContainer=function(self)raw(self);self.itemslist={{name='stale',cat=old.cat,items={old,old},count=2}}end
local ok=pcall(N.reopen,run,assert(N.aggregateProof(run)));assert(not ok,'same-count stale group row accepted')
Pane.refreshContainer=raw;loot:setVisible(false);loot:refreshBackpacks();N.reopen(run,assert(N.aggregateProof(run)))
-- Wrong or translated text is not an acceptable substitute for the exact BC
-- resolver ID, even when every physical row ID/count is otherwise current.
for _,wrong in ipairs({'WrongCategory','RU:IGUI_ItemCat_FirstAid'})do
 N.hide(run)
 Pane.refreshContainer=function(self)raw(self);self.itemslist[1].cat=wrong end
 local accepted,problem=pcall(N.reopen,run,assert(N.aggregateProof(run)))
 assert(not accepted and tostring(problem):find('observedGroup=',1,true)and tostring(problem):find('resolvedCategory=BCMappedFirstAid',1,true),'wrong group category passed or omitted raw diagnostic values')
 Pane.refreshContainer=raw;loot:setVisible(false);loot:refreshBackpacks();N.reopen(run,assert(N.aggregateProof(run)))
end
-- Reopening cannot manufacture a missing pre-open observation, and an
-- unavailable or foreign target callback cannot produce a successful receipt.
N.hide(run);local selectionBefore=selections
assert(not pcall(N.reopen,run,nil)and selections==selectionBefore,'reopen selected before receiving the pre-open aggregate observation')
loot.backpacks={sourceButton}
assert(not pcall(N.reopen,run,assert(N.aggregateProof(run)))and selections==selectionBefore,'unavailable aggregate button was accepted')
loot.backpacks={aggregateButton,sourceButton};aggregateButton.target={}
assert(not pcall(N.reopen,run,assert(N.aggregateProof(run)))and selections==selectionBefore,'foreign aggregate button owner was accepted')
aggregateButton.target=loot;N.hide(run);N.reopen(run,assert(N.aggregateProof(run)))
run.step='hidden-loot';run.state.stores[5]=source;N.hide(run)
local physical=N.reopen(run,assert(N.aggregateProof(run)))
assert(physical.selectedBound and physical.selectedKind=='crate5'and loot.inventory==source and pane.inventory==source,'hidden-loot reopen did not select the exact physical crate5')
run.step='initial';N.hide(run);N.reopen(run,assert(N.aggregateProof(run)))
-- Native action callbacks and endpoints stay untouched during observation.
local function action(i,src,dst,kind,duration)
 local a={character=player,item=i,srcContainer=src,destContainer=dst,Type=kind or 'ISInventoryTransferAction',duration=duration or -1}
 if i then a.queueList={{items={i}}}end
 function a:getDuration()return self.duration end;function a:isStarted()return true end;function a:getJobDelta()return .5 end
 return a
end
local a=action(replacement,source,root);run.step='peer-replace';queue.queue={a};queue.current=a
N.observe(run);assert(run.records[1].id==2 and run.records[1].progressSamples==1)
assert(N.actionProof(run)[1].sourceMethodsUnchanged)
local saved=a.perform;a.perform=function()end;assert(not pcall(N.observe,run),'changed native action callback accepted');a.perform=saved
queue.queue={};queue.current=nil
-- Hidden dispatch uses the live installed button for each UI mode, never a
-- synthesized direct call to the transfer executor.
run.state.stores[5]=source;run.phase.quickId=2;run.step='hidden-loot';loot.inventoryPane.inventory=source
local called=0
local function quick(owner)
 assert(owner==loot and not owner:getIsVisible());called=called+1;queue.queue={action(replacement,source,root)}
end
loot.onTransferByNameClick=quick;loot.transferByNameButton={target=loot,onclick=quick};loot.visible=false
local proof=N.quick(run);assert(proof.installedButton and proof.hiddenBefore and proof.hiddenAfter and called==1)
queue.queue={};run.actions={};run.records={};run.phase.mode='vanilla'
Page.lootAll=quick;loot.lootAll={target=loot,onclick=quick};proof=N.quick(run)
assert(proof.callback=='ISInventoryPage.lootAll'and called==2)
queue.queue={};loot.lootAll.onclick=function()end;assert(not pcall(N.quick,run),'foreign vanilla quick callback accepted')
loot.lootAll.onclick=quick
-- A foreign item enqueued by an ordinary UI callback must fail closed.
queue.queue={action(item(900),source,root)};assert(not pcall(N.observe,run),'foreign native action accepted');queue.queue={}

-- Actual recipe UI/material collection chooses the declared source identity and
-- observes the native recipe duration multiplier without editing action costs.
queue.queue={};queue.current=nil;run.actions={};run.records={};run.step='peer-craft'
local pack=item(4,'HotdogPack');local craftSource=container({pack});run.state.stores[4]=craftSource
run.state.stores[2]=container({});run.state.stores[3]=container({})
run.phase.craftInputId=4;run.owned[4]=true;run.phase.mode='clean'
local inputScript={}
local recipe={getIndexForIO=function(_,script)assert(script==inputScript);return 0 end,getInputs=function()return list({inputScript})end,getName=function()return 'OpenHotdogPack'end,getTime=function()return 15 end}
getScriptManager=function()return {getCraftRecipe=function(_,name)assert(name=='OpenHotdogPack');return recipe end}end
local chosen,usedContainers,dispatchCount=nil,nil,0
local deferred,returning=false,false;local trusted={}
local approach={isContainer=function(command,source,actor)
 return trusted[command]==command.addActionsFunction and command.character==actor
  and command.toolkitQueueCommand.snapshot.args[1]==source
end}
PZSurvivorToolkit.ActionQueueApproach=approach
local logic={setContainers=function(_,v)usedContainers=v end,setRecipe=function(_,v)assert(v==recipe)end,
 setManualSelectInputs=function(_,v)assert(v)end,clearManualInputs=function()end,
 setManualInputsFor=function(_,input,v)chosen=v:get(0);return true end,canPerformCurrentRecipe=function()return true end,
 getRecipeData=function()return {getAllInputItems=function()return list({pack})end}end}
NC_CraftActionPanel={Type='NC_CraftActionPanel'};NC_CraftActionPanel.__index=NC_CraftActionPanel
ISWidgetHandCraftControl={Type='ISWidgetHandCraftControl'};ISWidgetHandCraftControl.__index=ISWidgetHandCraftControl
local owner=setmetatable({quantityInput={setText=function(_,v)assert(v=='1')end},updateCraftAction=function()end},NC_CraftActionPanel)
local button={target=owner};owner.craftButton=button
local function dispatchCraft(selectedOwner,selectedButton,pickup)
 assert(selectedOwner==owner and selectedButton==button,'craft button lost exact callback target/argument')
 dispatchCount=dispatchCount+1
 local native=action(nil,nil,nil,'ISHandcraftAction',recipe:getTime(player)*5)
 native.craftRecipe=recipe;native.onStartTarget=owner;native.onCompleteTarget=owner
 queue.queue=pickup and {action(pack,craftSource,root),native}or {native};queue.current=queue.queue[1]
 if returning then
  owner.returnToContainer={pack}
  local returned=action(pack,root,craftSource);returned.allowMissingItems=true
  queue.queue[#queue.queue+1]=returned
 end
 if deferred then
  local token={};local command=action(nil,nil,nil,'ISQueueActionsAction')
  command.addActionsFunction=function()end;trusted[command]=command.addActionsFunction
  command.toolkitQueueCommand={snapshot={args={n=2,craftSource,0}}}
  for _,a in ipairs(queue.queue)do a.toolkitQueueOperation=token end
  command.toolkitQueueOperation=token;table.insert(queue.queue,1,command);queue.current=command
 end
end
NC_CraftActionPanel.onCraftButtonClick=function(target,selected)dispatchCraft(target,selected,false)end
ISWidgetHandCraftControl.onButtonClick=function(target,selected)dispatchCraft(target,selected,true)end
button.onclick=NC_CraftActionPanel.onCraftButtonClick
function button:forceClick()self.onclick(self.target,self)end
local window={HandCraftPanel={logic=logic,craftActionPanel=owner},close=function()end};local opened=false
ISEntityUI={GetWindowInstance=function()return opened and window or nil end,OpenHandcraftWindow=function()opened=true end}
ISInventoryPaneContextMenu={getContainers=function()return list({root,craftSource})end}
N.craft(run)
assert(chosen==pack and usedContainers:get(1)==craftSource and dispatchCount==1,'native material picker lost exact shared input')
assert(run.craftDispatch.nativeDuration==75 and run.craftDispatch.recipeTime==15 and run.records[1].duration==75,'native craft baseline was accelerated')
assert(run.craftDispatch.controlType=='NC_CraftActionPanel'and run.craftDispatch.callbackBound and #run.records==1,'Neat control receipt did not bind the actual direct-crafting consumer')
queue.queue={};queue.current=nil;N.closeCraft(run);opened=false

local missing=ISInventoryPaneContextMenu.getContainers;ISInventoryPaneContextMenu.getContainers=function()return list({root})end
assert(not pcall(N.craft,run)and dispatchCount==1,'absent native source still dispatched crafting')
ISInventoryPaneContextMenu.getContainers=missing;opened=false
-- Class names and function-shaped callbacks do not establish an installed
-- consumer. Reject impostors and binding changes before the button can run.
for _,fault in ipairs({'class','callback','owner-method','target'})do
 local originalMetatable=getmetatable(owner);local originalCallback=button.onclick
 if fault=='class'then setmetatable(owner,{Type='NC_CraftActionPanel',__index=NC_CraftActionPanel})
 elseif fault=='callback'then button.onclick=function()dispatchCount=dispatchCount+1 end
 elseif fault=='owner-method'then owner.onCraftButtonClick=function()end
 else button.target={}end
 local accepted,problem=pcall(N.craft,run)
 assert(not accepted and dispatchCount==1,'impostor craft class or changed callback binding dispatched: '..fault)
 assert(tostring(problem):find(fault=='class'and'unsupported installed craft control'or'installed craft button binding differs',1,true),'craft consumer rejection omitted its failed contract')
 setmetatable(owner,originalMetatable);button.onclick=originalCallback;button.target=owner;owner.onCraftButtonClick=nil;opened=false
end
-- The vanilla owner uses a different installed button and native pickup path.
setmetatable(owner,ISWidgetHandCraftControl);owner.craftButton=nil;owner.buttonCraft=button;owner.quantityInput=nil
owner.setCraftQuantity=function(_,v)assert(v==1)end;owner.prerender=function()end
button.onclick=ISWidgetHandCraftControl.onButtonClick
window.HandCraftPanel=nil;window.handCraftPanel={logic=logic,recipePanel={craftControl=owner}}
run.actions={};run.records={};N.craft(run)
assert(dispatchCount==2 and run.craftDispatch.controlType=='ISWidgetHandCraftControl'and run.craftDispatch.callbackBound,'vanilla control receipt was inferred from the Neat-style owner fields')
assert(#run.records==2 and run.records[1].type=='ISInventoryTransferAction'and run.records[1].id==4 and run.records[1].source=='crate4'and run.records[1].destination=='client1'and run.records[2].type=='ISHandcraftAction','supported native control lost its exact pickup/craft actions')
queue.queue={};queue.current=nil;N.closeCraft(run);opened=false

-- The preparation predicate is an observation port. Actual Toolkit/native
-- composition is qualified separately; these faults exercise the caller lease.
deferred=true;returning=true;run.actions={};run.records={};N.craft(run)
local lease=assert(run.craftPreparation);local command=lease.command
assert(run.craftDispatch.preparationCount==1 and run.craftDispatch.returnCount==1 and #run.records==4
 and run.records[1].type=='ISQueueActionsAction'and run.records[1].preparation.operationBound,
 'owned deferred approach did not retain its transfer/craft chain')
for _,fault in ipairs({'foreign','callback','predicate','source','actor','generation','list','phase','step','operation',
 'cancelled','transfer','recipe','owner','arguments','extra-argument','removed-consumer','replaced-consumer','reordered-consumer'})do
 local undo
 if fault=='foreign'then local old=trusted[command];trusted[command]=nil;undo=function()trusted[command]=old end
 elseif fault=='callback'then local old=command.addActionsFunction;command.addActionsFunction=function()end;undo=function()command.addActionsFunction=old end
 elseif fault=='predicate'then local old=approach.isContainer;approach.isContainer=function()return true end;undo=function()approach.isContainer=old end
 elseif fault=='source'then local old=run.state.stores[4];run.state.stores[4]={};undo=function()run.state.stores[4]=old end
 elseif fault=='actor'then command.character={};undo=function()command.character=player end
 elseif fault=='generation'then queue.toolkitOperationGeneration=1;undo=function()queue.toolkitOperationGeneration=nil end
 elseif fault=='list'then queue.queue={command,lease.transfer,lease.craft};undo=function()queue.queue=lease.list end
 elseif fault=='phase'then local old=run.phase;run.phase={};undo=function()run.phase=old end
 elseif fault=='step'then run.step='peer-transfer';undo=function()run.step='peer-craft'end
 elseif fault=='operation'then command.toolkitQueueOperation={};undo=function()command.toolkitQueueOperation=lease.token end
 elseif fault=='cancelled'then lease.token.toolkitCancelled=true;undo=function()lease.token.toolkitCancelled=nil end
 elseif fault=='transfer'then lease.transfer.item=item(999);undo=function()lease.transfer.item=pack end
 elseif fault=='recipe'then lease.craft.craftRecipe={};undo=function()lease.craft.craftRecipe=recipe end
 elseif fault=='owner'then lease.craft.onStartTarget={};undo=function()lease.craft.onStartTarget=owner end
 elseif fault=='arguments'then lease.args[2]=1;undo=function()lease.args[2]=0 end
 elseif fault=='extra-argument'then lease.args[3]={};undo=function()lease.args[3]=nil end
 elseif fault=='removed-consumer'then table.remove(queue.queue,2);undo=function()table.insert(queue.queue,2,lease.transfer)end
 elseif fault=='replaced-consumer'then queue.queue[2]=action(pack,craftSource,root);undo=function()queue.queue[2]=lease.transfer end
 else queue.queue[2],queue.queue[3]=queue.queue[3],queue.queue[2];undo=function()queue.queue[2],queue.queue[3]=lease.transfer,lease.craft end end
 assert(not pcall(N.observe,run),'foreign or changed deferred preparation accepted: '..fault)
 undo();N.observe(run)
end
local returnLease=assert(run.craftReturn);local returned=returnLease.action
for _,fault in ipairs({'missing-policy','route','return-list','token','reordered-return'})do
 local undo
 if fault=='missing-policy'then returned.allowMissingItems=false;undo=function()returned.allowMissingItems=true end
 elseif fault=='route'then returned.destContainer={};undo=function()returned.destContainer=craftSource end
 elseif fault=='return-list'then owner.returnToContainer={};undo=function()owner.returnToContainer=returnLease.returns end
 elseif fault=='token'then returned.toolkitQueueOperation={};undo=function()returned.toolkitQueueOperation=returnLease.token end
 else queue.queue[3],queue.queue[4]=queue.queue[4],queue.queue[3];undo=function()queue.queue[3],queue.queue[4]=lease.craft,returned end end
 assert(not pcall(N.observe,run),'changed optional native return accepted: '..fault);undo();N.observe(run)
end
-- The native resolver may insert a walk before the already queued pickup.
local insertedWalk=action(nil,nil,nil,'ISWalkToTimedAction')
table.insert(queue.queue,2,insertedWalk);N.observe(run);table.remove(queue.queue,2)
-- Reproduce native ActionManager's top-level-only MP replica substitution.
table.remove(queue.queue,1) -- the approach completed before pickup replication
local replica=item(4,'HotdogPack');replica.container=root
local originalRoot=root.values;root.values={replica};craftSource.values={}
lease.transfer.item=replica;returned.item=replica;N.observe(run)
assert(returnLease.accepted==replica and returnLease.remapped and returnLease.items[1]==pack
 and owner.returnToContainer[1]==pack,'native replica adoption lost its original nested bindings')
local foreignReplica=item(4,'HotdogPack');foreignReplica.container=root
root.values={foreignReplica};lease.transfer.item=foreignReplica;returned.item=foreignReplica
assert(not pcall(N.observe,run),'second same-ID replica rebind was accepted')
lease.transfer.item=replica;returned.item=replica;root.values={replica};N.observe(run)
table.remove(queue.queue,1);table.remove(returnLease.groups,1) -- native pickup consumes its group
lease.transfer.item=pack;N.observe(run) -- perform restores its original nested item
table.remove(queue.queue,1) -- craft completes, leaving only the optional return
root.values={};N.observe(run) -- consumption may remove the accepted replica
root.values=originalRoot;craftSource.values={pack}
queue.queue={};queue.current=nil;N.closeCraft(run);opened=false
run.actions={};run.records={};N.craft(run)
local lateLease=run.craftReturn;local latePickup=lateLease.pickup;local lateReturn=lateLease.action
table.remove(queue.queue,1);table.remove(queue.queue,1);table.remove(lateLease.groups,1)
replica=item(4,'HotdogPack');replica.container=root;root.values={replica};craftSource.values={}
lateReturn.item=replica -- Java remap followed by native perform before this tick
assert(latePickup.item==pack);N.observe(run)
assert(lateLease.accepted==replica,'first replica observation after completed pickup was rejected')
root.values=originalRoot;craftSource.values={pack}
queue.queue={};queue.current=nil;N.closeCraft(run);opened=false;deferred=false;returning=false

-- Neat 1.7.9's native transfer barrier builds the craft after the server's
-- physical input replica arrives. Both inventory modes retain the same owner.
local Wait={Type='NC_InputTransferWait'};Wait.__index=Wait
setmetatable(owner,NC_CraftActionPanel);owner.craftButton=button;owner.buttonCraft=nil
owner.quantityInput={setText=function(_,value)assert(value=='1')end};owner.player=player;owner.logic=logic
window.handCraftPanel=nil;window.HandCraftPanel={logic=logic,craftActionPanel=owner}
NC_CraftActionPanel.onHandcraftActionStart=function()end
NC_CraftActionPanel.onHandcraftActionComplete=function()end
NC_CraftActionPanel.onHandcraftActionCancelled=function()end
local function waitAction()
 local wait=setmetatable(action(nil,nil,nil,'NC_InputTransferWait',1),Wait)
 wait.onCompleteFunc=NC_CraftActionPanel.onNCInputTransfersReady;wait.onCompleteArgs={owner}
 return wait
end
NC_CraftActionPanel.onNCInputTransfersReady=function(target)
 assert(target==owner)
 local received=root:getItemById(4)
 if not received then queue.queue[#queue.queue+1]=waitAction();return end
 local craft=action(nil,nil,nil,'ISHandcraftAction',75)
 craft.craftRecipe=recipe;craft.manualInputs={[0]=list({received})}
 craft.onStartTarget=owner;craft.onCompleteTarget=owner;craft.onCancelTarget=owner
 craft.onStartFunc=owner.onHandcraftActionStart;craft.onCompleteFunc=owner.onHandcraftActionComplete
 craft.onCancelFunc=owner.onHandcraftActionCancelled
 -- An asynchronous native callback may start a fresh operation.
 craft.toolkitQueueOperation={};queue.queue[#queue.queue+1]=craft
end
local withApproach=true
NC_CraftActionPanel.onCraftButtonClick=function(target,selected)
 assert(target==owner and selected==button)
 local token={};local pickup=action(pack,craftSource,root);pickup.toolkitQueueOperation=token
 owner.ncIterationInputs={{script=inputScript,items={{id=4,item=pack}}}};owner.ncPendingTransferIds={4}
 local wait=waitAction();wait.toolkitQueueOperation=token
 queue.queue={pickup,wait};queue.current=pickup
 if withApproach then
  local command=action(nil,nil,nil,'ISQueueActionsAction');command.toolkitQueueOperation=token
  command.addActionsFunction=function()end;trusted[command]=command.addActionsFunction
  command.toolkitQueueCommand={snapshot={args={n=2,craftSource,0}}}
  table.insert(queue.queue,1,command);queue.current=command
 end
end
button.onclick=NC_CraftActionPanel.onCraftButtonClick
for _,mode in ipairs({'clean','vanilla'})do
 run.phase.mode=mode;run.actions={};run.records={};run.neatContinuation=nil
 queue.queue={};queue.current=nil;pack.container=craftSource;craftSource.values={pack};root.values=originalRoot
 N.craft(run)
 local delayed=assert(run.neatContinuation);local pickup=delayed.pickup;local wait=queue.queue[#queue.queue]
 assert(run.craftDispatch.inputLifecycle=='transfer-wait'and run.craftDispatch.waitCount==1
  and run.craftDispatch.preparationCount==(withApproach and 1 or 0),'Neat delayed dispatch lost exact observed prefix')
 assert(not pcall(N.actionProof,run),'barrier without materialized handcraft was accepted')
 for _,fault in ipairs({'callback','args','extra-arg','owner-callback','duration','phase','generation','pickup'})do
  local undo
  if fault=='callback'then local old=wait.onCompleteFunc;wait.onCompleteFunc=function()end;undo=function()wait.onCompleteFunc=old end
  elseif fault=='args'then wait.onCompleteArgs[1]={};undo=function()wait.onCompleteArgs[1]=owner end
  elseif fault=='extra-arg'then wait.onCompleteArgs[2]={};undo=function()wait.onCompleteArgs[2]=nil end
  elseif fault=='owner-callback'then owner.onNCInputTransfersReady=function()end;undo=function()owner.onNCInputTransfersReady=nil end
  elseif fault=='duration'then wait.duration=0;undo=function()wait.duration=1 end
  elseif fault=='phase'then local old=run.phase.phaseToken;run.phase.phaseToken='stale';undo=function()run.phase.phaseToken=old end
  elseif fault=='generation'then queue.toolkitOperationGeneration=99;undo=function()queue.toolkitOperationGeneration=nil end
  else pickup.item=item(4,'HotdogPack');undo=function()pickup.item=pack end end
  assert(not pcall(N.observe,run),'foreign delayed Neat binding accepted: '..fault);undo();N.observe(run)
 end
 if withApproach then table.remove(queue.queue,1)end
 -- Native pickup can complete before the authoritative inventory replica.
 table.remove(queue.queue,1);table.remove(pickup.queueList,1);queue.current=wait
 wait.onCompleteFunc(wait.onCompleteArgs[1]);table.remove(queue.queue,1);wait=queue.queue[1];queue.current=wait
 N.observe(run);assert(run.craftDispatch.waitCount==2,'confirmation barrier was not observed')
 wait.onCompleteArgs[1]={};assert(not pcall(N.observe,run),'foreign confirmation owner accepted');wait.onCompleteArgs[1]=owner
 replica=item(4,'HotdogPack');replica.container=root;root.values={replica};craftSource.values={}
 wait.onCompleteFunc(wait.onCompleteArgs[1]);table.remove(queue.queue,1);queue.current=queue.queue[1]
 local craft=queue.queue[1]
 local old=craft.manualInputs[0];craft.manualInputs[0]=list({item(4,'HotdogPack')})
 assert(not pcall(N.observe,run),'unreceived same-ID Neat material accepted');craft.manualInputs[0]=old
 craft.onCompleteTarget={};assert(not pcall(N.observe,run),'foreign delayed handcraft owner accepted');craft.onCompleteTarget=owner
 craft.manualInputs={[99]=old};assert(not pcall(N.observe,run),'foreign delayed handcraft input script accepted');craft.manualInputs={[0]=old}
 craft.duration=1;assert(not pcall(N.observe,run),'accelerated delayed handcraft accepted');craft.duration=75
 N.observe(run)
 assert(delayed.craft==craft and delayed.received==replica and craft.toolkitQueueOperation~=delayed.token,
  'Neat callback did not bind its physical replica and independent native operation')
 local accepted=craft.manualInputs;craft.manualInputs={[0]=old}
 assert(not pcall(N.observe,run),'replaced delayed manual input snapshot accepted');craft.manualInputs=accepted
 local proof=N.actionProof(run);local last=proof[#proof]
 assert(last.type=='ISHandcraftAction'and last.duration==75 and last.progressSamples>0 and last.continuation.replicaBound,
  'delayed Neat handcraft proof lacks native lifecycle evidence')
 table.remove(queue.queue,1);queue.current=nil;root.values={};N.actionProof(run) -- consumed replica need not remain in inventory
 N.closeCraft(run);opened=false;withApproach=false
end
run.neatContinuation=nil;root.values=originalRoot;craftSource.values={pack};pack.container=craftSource
queue.queue={};queue.current=nil

-- A later legitimate decorator remains owned by that installer. Counter
-- observations never replace or restore a foreign callback.
local decorated=function(self,...)return nativeClassRefresh(self,...)end
Pane.refreshContainer=decorated
local lateRun=N.startObservation(player,{items={}});N.hidden(lateRun)
assert(Pane.refreshContainer==decorated and pane.refreshContainer==nativePaneRefresh,'counter observation overwrote a later callback owner')
Pane.refreshContainer=nativeClassRefresh
local count=pane.refreshContainerCount;pane.refreshContainerCount=nil
assert(not pcall(N.startObservation,player,{items={}}),'missing native row-build counter was silently accepted')
pane.refreshContainerCount=count
-- Native placement waits for deferred animation movement to cease, then makes
-- exactly one placement and guards the resulting current square.
local U=dofile(client..'WarehouseWorkloadUI.lua');local placements=0
local pos={x=10.5,y=20.5,z=0,deferredX=.1,deferredY=0}
local square={getX=function()return math.floor(pos.x)end,getY=function()return math.floor(pos.y)end,getZ=function()return pos.z end}
function player:getSquare()return square end;function player:getCurrentSquare()return square end
function player:getX()return pos.x end;function player:getY()return pos.y end;function player:getZ()return pos.z end
function player:isPlayerMoving()return false end;function player:getPath2()return nil end
Vector2={new=function()return {}end}
function player:getDeferredMovement()return {getX=function()return pos.deferredX end,getY=function()return pos.deferredY end}end
function player:teleportTo(x,y,z)placements=placements+1;pos.x=math.floor(x);pos.y=math.floor(y);pos.z=z end
function player:setForceX(x)pos.x=x end;function player:setForceY(y)pos.y=y end;function player:setZ(z)pos.z=z end
local placement={began=clock,target={x=30.5,y=40.5,z=0,squareX=30,squareY=40,squareZ=0}}
assert(not U.place(player,placement,true));clock=clock+600;assert(not U.place(player,placement,true)and placements==0)
pos.deferredX=0;assert(not U.place(player,placement,true));clock=clock+499;assert(not U.place(player,placement,true)and placements==0)
clock=clock+1;assert(not U.place(player,placement,true)and placements==1);clock=clock+100
assert(U.place(player,placement,true).singlePlacement and placements==1);assert(U.place(player,placement,true)and placements==1)
-- Inventory restoration checks physical identity and endpoints recursively;
-- recreating the same ID or leaving one owned output behind is insufficient.
local originalItem=root.values[1]
function originalItem:isFavorite()return false end;function originalItem:getCondition()return 10 end;function originalItem:getUnequippedWeight()return .1 end
function player:getPrimaryHandItem()return originalItem end;function player:getSecondaryHandItem()return nil end
function player:getWornItems()return list({})end
instanceof=function()return false end
local originals=U.original(player);assert(U.originalProof(player,originals).identity)
local sameId=item(originalItem.id,'Nails');sameId.isFavorite=originalItem.isFavorite;sameId.getCondition=originalItem.getCondition;sameId.getUnequippedWeight=originalItem.getUnequippedWeight;sameId.container=root
root.values={sameId};assert(not pcall(U.originalProof,player,originals),'same-ID replacement of an original item was accepted')
root.values={originalItem,replacement};assert(not pcall(U.originalProof,player,originals),'owned residue was accepted as original inventory')
root.values={originalItem};assert(U.originalProof(player,originals).equipment)
-- Drive the actual runner through both initial phases. Server-seeded physical
-- replicas and BC discovery are independent readiness conditions: the setup
-- refresh must wait for replicas, occur once, and never retry a stale aggregate.
do
 local stamp,nativeReady,aggregateReady=0,false,false;local holdUntil=0
 local tick,command;local sent,emitted,hides,reopens={},{},0,0
 local waits,waitLines={},{}
 local fixturePlayer={getUsername=function()return 'client1'end,getPlayerNum=function()return 0 end,getSquare=function()return {}end}
 local function page()
  local pane={inventory={},getX=function()return 0 end,getY=function()return 20 end,getWidth=function()return 400 end,getHeight=function()return 300 end}
  return {inventoryPane=pane,getX=function()return 0 end,getY=function()return 0 end,getWidth=function()return 400 end,getHeight=function()return 320 end,
   setNewContainer=function()end,refreshBackpacks=function()end}
 end
 local pages={page(),page()}
 local phase={token='session',index=1,mode='clean',phaseToken='session:1',items={},replacementSourceId=1,craftInputId=2}
 local ids={token='session',actorOrigin={x=10,y=10,z=0},crates={}}
 local state={stores={}}
 local function nativeSnapshot()return {token=phase.token,phaseToken=phase.phaseToken,crates={},rootIds={client1={}},items={}}end
 local fakeF={module='WarehouseWorkloadTest',modes={'clean','vanilla'},emit=function(event,row)emitted[#emitted+1]={event=event,row=row}end,
  resolve=function()return state end,attachPhase=function(_,p)phase=p end,
  native=function()if nativeReady then return nativeSnapshot()end end,expected=function(_,step)return {[77]=step..':expected'}end,snapshot=function()return {source='native snapshot'}end,
  find=function()return nil,nil,0 end}
 local hidden={visible=false,rowsPending=true,nativeBuilds=0}
 local function aggregateObservation()return {nativeAggregate=true,actualIds=aggregateReady and {1,2}or {1},expectedIds={1,2},discoveredSlots={},fresh=aggregateReady}end
 local fakeN={sameIds=N.sameIds,idle=function()return true end,selectAggregate=function()return true end,startObservation=function()return {}end,
  observe=function()end,hidden=function()return hidden end,closeCraft=function()end,
  aggregateObservation=aggregateObservation,
  aggregateProof=function()if aggregateReady then return aggregateObservation()end end,
  reopenReady=function()return stamp>=holdUntil end,
  hide=function()assert(nativeReady,'setup discovery preceded native seed replicas');hides=hides+1;return hidden end,
  reopen=function(_,before)
   assert(before and before.fresh==aggregateReady,'runner discarded or changed the raw pre-open aggregate observation')
   reopens=reopens+1;aggregateReady=true;return {rowIds={2}},aggregateObservation()
  end,
  diagnostics=function()return {}end}
 local fakeU={pages=function()return pages end,normalize=function()end,save=function()return {}end,
  original=function()return {}end,originalProof=function()return {}end,position=function()return {}end,
  protect=function()end,place=function()return {}end,configure=function()end}
 local modules={QueueTestSelection={kind='mp',cases={'peer-edits'}},WarehouseWorkloadFixture=fakeF,
  QueuePreflight={onTick=function(events,fn)events.OnTick.Add(fn)end},
  WarehouseWorkloadUI=fakeU,WarehouseWorkloadNative=fakeN,QueueHealthEvents={encode=function(row)waits[#waits+1]=row;return '{}'end}}
 local env=setmetatable({require=function(name)return assert(modules[name],name)end,
  print=function(line)assert(line:find('[WAREHOUSE_WORKLOAD_WAIT] ',1,true)==1,'unexpected runner failure or accepted diagnostic lifecycle: '..line);waitLines[#waitLines+1]=line end,
  getTimestampMs=function()return stamp end,isClient=function()return true end,isIngameState=function()return true end,
  getPlayer=function()return fixturePlayer end,getPlayerInventory=function()return pages[1]end,getPlayerLoot=function()return pages[2]end,
  sendClientCommand=function(module,name,args)sent[#sent+1]={command=name,args=args}end,
  Events={OnTick={Add=function(fn)tick=fn end},OnServerCommand={Add=function(fn)command=fn end}}},{__index=_G})
 fixturePlayer.getInventory=function()return {}end
 local chunk=assert(loadfile(client..'ZZWarehouseWorkload.lua'));setfenv(chunk,env);chunk()
 local function step()stamp=stamp+200;tick()end
 local function untilCommand(name)
  local first=#sent
  for _=1,15 do step();if #sent>first and sent[#sent].command==name then return sent[#sent]end end
  error('runner did not request '..name)
 end
 untilCommand('Prepare');command(fakeF.module,'Prepared',{role='client1',ids=ids});untilCommand('Ready')
 for index=1,2 do
  phase={token='session',index=index,mode=fakeF.modes[index],phaseToken='session:'..index,items={},replacementSourceId=1,craftInputId=2}
  nativeReady=false;aggregateReady=false;command(fakeF.module,'Seeded',{phase=phase});step()
  local before=hides
  for _=1,3 do step()end
  assert(hides==before,'runner refreshed before native replicas became ready')
  stamp=stamp+5000;step()
  assert(#waits==index and waits[index].step=='initial'and not waits[index].nativeReady and not waits[index].aggregateReady,'initial diagnostic did not distinguish both readiness conditions')
  step();assert(#waits==index,'initial wait diagnostic repeated')
  nativeReady=true;step();assert(hides==before+1,'runner did not perform one seeded setup discovery')
  for _=1,3 do step()end
  assert(hides==before+1 and reopens==index-1,'runner retried setup refresh while aggregate was stale')
  aggregateReady=true;step();assert(reopens==index and hides==before+2,'runner did not proceed through native reopen and next-step hide')
  assert(sent[#sent].command=='Seen'and sent[#sent].args.index==index,'runner did not acknowledge the correct mode')
  if index==1 then
   nativeReady=false;aggregateReady=false
   command(fakeF.module,'Released',{token='session',index=1,ownedRemaining=0,removedIds={}});untilCommand('Ready')
  else
   -- The same once-only diagnostic resets for a working peer step. Native
   -- replicas can be current while the pre-open BC aggregate remains stale.
   -- Only the native selection hold delays opening; cache freshness cannot.
   nativeReady=true;aggregateReady=false;holdUntil=stamp+20000;phase.replacementId=2
   command(fakeF.module,'Go',{phase=phase,step='peer-replace',actor='client2'});step()
   command(fakeF.module,'Observed',{phase=phase,step='peer-replace',receipt=nativeSnapshot()})
   local hiddenBefore,openBefore,eventsBefore=hides,reopens,#emitted
   stamp=stamp+5000;step()
   assert(#waits==3 and waits[3].step=='peer-replace'and waits[3].nativeReady and not waits[3].aggregateReady,'working observer wait omitted native/aggregate distinction or dispatch latch reset')
   assert(waits[3].expected[1].id==77 and waits[3].expected[1].endpoint=='peer-replace:expected'and waits[3].snapshot.source=='native snapshot','working wait used initial expectations or omitted native snapshot')
   for _=1,3 do step()end
   assert(#waits==3 and #waitLines==3,'working wait diagnostic repeated')
   assert(hides==hiddenBefore and reopens==openBefore and #emitted==eventsBefore,'working diagnostic refreshed, selected, reopened, or emitted accepted evidence')
   holdUntil=stamp+600
   step();step()
   assert(hides==hiddenBefore and reopens==openBefore and #emitted==eventsBefore,'runner reopened or emitted accepted evidence while the native transfer hold remained active')
   step()
   assert(stamp==holdUntil and reopens==openBefore+1 and hides==hiddenBefore+1 and sent[#sent].command=='Seen','runner did not reopen and acknowledge after native hold expiry')
   local snapshot=emitted[#emitted];assert(snapshot.event=='SNAPSHOT'and not snapshot.row.aggregateBefore.fresh and snapshot.row.aggregateBefore.actualIds[1]==1 and snapshot.row.aggregateProof.fresh and snapshot.row.aggregateProof.actualIds[2]==2,'working runner required a fresh hidden cache or mislabeled pre/post aggregate evidence')
  end
 end
end
-- Hidden-affinity waits for the visible source's ordinary category preparation.
-- Readiness observation itself stays read-only. Keep real A.begin, Model.item
-- and Categories.prepareItem; a separately driven visible render owns writes.
do
 local stamp,nativeReady,aggregateReady=0,false,false
 local tick,command,phase;local sent,beginAttempts,bindings,preparations,hides={},0,0,0,0
 local rendering=false
 local oldCandidate=item(14,'Bandage');oldCandidate.cat='NativeMedical';oldCandidate.targetCategory='FirstAid'
 local newCandidate=item(15,'Screwdriver');newCandidate.cat='NativeTools';newCandidate.targetCategory='Tool'
 local candidates=container({oldCandidate,newCandidate})
 for _,value in ipairs(candidates.values)do
  function value:setDisplayCategory(category)self.cat=category;preparations=preparations+1 end
 end
 local fixturePlayer={getUsername=function()return 'client1'end,getPlayerNum=function()return 0 end,
  getSquare=function()return {}end,getInventory=function()return candidates end}
 local function page()
  local q={inventory={},getX=function()return 0 end,getY=function()return 20 end,getWidth=function()return 400 end,getHeight=function()return 300 end}
  return {inventoryPane=q,getX=function()return 0 end,getY=function()return 0 end,getWidth=function()return 400 end,getHeight=function()return 320 end,
   getIsVisible=function()return true end,setNewContainer=function()end,refreshBackpacks=function()end}
 end
 local pages={page(),page()};local ids={token='affinity-session',actorOrigin={x=10,y=10,z=0},crates={}}
 local state={stores={}};local hidden={visible=false,rowsPending=true,nativeBuilds=0}
 local function observation()return {nativeAggregate=true,actualIds=aggregateReady and{1,2}or{1},expectedIds={1,2},fresh=aggregateReady}end
 local fakeN={sameIds=N.sameIds,idle=function()return true end,selectAggregate=function()return true end,
  startObservation=function(player,p)return {player=player,phase=p}end,observe=function()end,closeCraft=function()end,
  aggregateObservation=observation,aggregateProof=function()if aggregateReady then return observation()end end,
  hidden=function()return hidden end,reopenReady=function()return true end,
  hide=function()assert(nativeReady and preparations>=2,'setup discovery preceded normal metadata readiness');hides=hides+1;return hidden end,
  reopen=function()return {rowIds={1,2}},observation()end,diagnostics=function()return {}end}
 local fakeU={pages=function()return pages end,normalize=function()end,save=function()return {}end,
  original=function()return {}end,originalProof=function()return {}end,position=function()return {}end,
  protect=function()end,place=function()return {}end,configure=function()end}
 local modules={QueueTestSelection={kind='mp',cases={'hidden-affinity'}},WarehouseWorkloadUI=fakeU,
  QueuePreflight={onTick=function(events,fn)events.OnTick.Add(fn)end},
  WarehouseWorkloadNative=fakeN,QueueHealthEvents={encode=function()return '{}'end},
  ['PZSurvivorToolkit/ItemCategoryRules']={forItem=function(value)
   assert(rendering,'read-only affinity observation prepared item categories');return value.targetCategory
  end},
  ['PZSurvivorToolkit/TagCustomization']={itemDelta=function()end},
  ['PZSurvivorToolkit/ItemCookingTags']={read=function()end},['PZSurvivorToolkit/ItemCookingStates']={read=function()end},
  ['PZSurvivorToolkit/ItemFluidTags']={read=function()end},['PZSurvivorToolkit/ItemUsageTags']={read=function()end,encode=function()end}}
 local options={transferMethod={value=2},transferButtonLayout={value=1}}
 for _,option in pairs(options)do function option:getValue()return self.value end;function option:setValue(value)self.value=value end end
 local env=setmetatable({PZSurvivorToolkit={},require=function(name)return assert(modules[name],name)end,
  PZAPI={ModOptions={getOptions=function()return {getOption=function(_,name)return options[name]end}end}},
  CleanUI_getTransferMethod=function()return tostring(options.transferMethod.value)end,
  CleanUI_getTransferButtonLayout=function()return tostring(options.transferButtonLayout.value)end,
  print=function(line)error('unexpected affinity driver diagnostic/failure: '..line)end,
  getTimestampMs=function()return stamp end,isClient=function()return true end,isIngameState=function()return true end,
  getPlayer=function()return fixturePlayer end,getPlayerInventory=function()return pages[1]end,getPlayerLoot=function()return pages[2]end,
  sendClientCommand=function(_,name,args)sent[#sent+1]={command=name,args=args}end,
  Events={OnTick={Add=function(fn)tick=fn end},OnServerCommand={Add=function(fn)command=fn end},OnPostUIDraw={Add=function()end}}},{__index=_G})
 local function load(path)local chunk=assert(loadfile(path));setfenv(chunk,env);return chunk()end
 local shared=ProjectRoot..'/PZSurvivorToolkit/42/media/lua/shared/PZSurvivorToolkit/'
 modules['PZSurvivorToolkit/ItemCategories']=load(shared..'ItemCategories.lua')
 local actualModel=load(shared..'ManifestModel.lua')
 local actualA=load(client..'WarehouseWorkloadAffinity.lua')
 local function visibleSourceRender()
  rendering=true;for _,value in ipairs(candidates.values)do actualModel.item(value)end;rendering=false
 end
 local fakeF={module='WarehouseWorkloadTest',affinity=true,modes={'clean','clean'},
  emit=function(event,row)assert(event~='FAIL'and event~='ABORT',row.error)end,
  resolve=function()return state end,attachPhase=function(_,p)phase=p end,find=function()return nil,nil,0 end,
  native=function()
   if not nativeReady then return end
   local observed={}
   for _,value in ipairs(candidates.values)do observed[#observed+1]={id=value:getID(),ft=value:getFullType(),
    endpoint='client1',count=1,customName=false,rawCategory=value:getDisplayCategory()}end
   return {token=phase.token,phaseToken=phase.phaseToken,projection='native-identity',
    crates={},rootIds={client1={14,15}},items=observed}
  end}
 modules.WarehouseWorkloadFixture=fakeF
 modules.WarehouseWorkloadAffinity=setmetatable({begin=function(run)
  beginAttempts=beginAttempts+1;local result=actualA.begin(run);if run.affinity then bindings=bindings+1 end;return result
 end},{__index=actualA})
 local function nextPhase(index)
  return {token=ids.token,index=index,mode='clean',phaseToken=ids.token..':'..index,items={},replacementSourceId=1,craftInputId=2,
   oldCandidateId=14,newCandidateId=15,oldCategory='FirstAid',newCategory='Tool',affinityKind=index==1 and'type'or'category'}
 end
 local premature={player=fixturePlayer,phase=nextPhase(1)}
 assert(actualA.begin(premature)==nil and not premature.affinity and preparations==0,
  'unprepared source categories bound affinity controls or were repaired by observation')
 load(client..'ZZWarehouseWorkload.lua')
 local function step()stamp=stamp+200;tick()end
 local function untilCommand(name)
  local previous=#sent
  for _=1,15 do step();if #sent>previous and sent[#sent].command==name then return end end
  error('affinity driver did not request '..name)
 end
 untilCommand('Prepare');command(fakeF.module,'Prepared',{role='client1',ids=ids});untilCommand('Ready')
 for index=1,2 do
  phase=nextPhase(index);nativeReady=false;aggregateReady=false
  oldCandidate.cat='NativeMedical';newCandidate.cat='NativeTools'
  local beforePreparations=preparations;local beforeHides=hides;local beforeAttempts=beginAttempts
  command(fakeF.module,'Seeded',{phase=phase});step()
  for _=1,3 do step()end
  assert(beginAttempts==beforeAttempts and bindings==index-1 and preparations==beforePreparations and hides==beforeHides,
   'affinity begin/preparation/discovery ran before ordinary native readiness')
  nativeReady=true;step()
  assert(beginAttempts==beforeAttempts+1 and bindings==index-1 and preparations==beforePreparations and hides==beforeHides,
   'read-only physical readiness bound or repaired unprepared categories')
  for _=1,3 do step()end
  assert(bindings==index-1 and preparations==beforePreparations and oldCandidate.cat=='NativeMedical'and newCandidate.cat=='NativeTools',
   'observer retries changed raw categories instead of waiting for the visible source UI')
  visibleSourceRender();step()
  assert(bindings==index and preparations==beforePreparations+2 and oldCandidate.cat=='FirstAid'and newCandidate.cat=='Tool',
   'ordinary visible-source metadata preparation did not release affinity setup')
  local boundAttempts=beginAttempts
  for _=1,3 do step()end
  assert(bindings==index and beginAttempts==boundAttempts and preparations==beforePreparations+2,
   'repeated readiness rebound controls or prepared categories after successful binding')
  aggregateReady=true;step()
  assert(bindings==index and beginAttempts==boundAttempts and sent[#sent].command=='Seen'and sent[#sent].args.case=='hidden-affinity',
   'initial aggregate convergence rebound affinity or acknowledged another case')
  if index==1 then
   command(fakeF.module,'Released',{token=ids.token,index=1,ownedRemaining=0,removedIds={}});untilCommand('Ready')
  end
 end
end
require=originalRequire
print('PASS warehouse workload native client consumers and quiescent restoration (offline doubles only)')
