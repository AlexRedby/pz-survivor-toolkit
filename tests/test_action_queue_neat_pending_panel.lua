-- Pending Neat returns use list geometry without entering native edit policy.
local W={};W.__index=W
function W:derive() local t={};t.__index=t;return setmetatable(t,{__index=self}) end
function W:new(x,y,w,h) return setmetatable({x=x,y=y,width=w,height=h,items={},selected=-1,visible=true,scroll=0},self) end
function W:initialise() if self.createChildren then self:createChildren() end end
function W:instantiate() end
function W:createChildren() self.closeButton=W:new();self.closeButtonTexture='close' end
function W:addChild(child) child.parent=self end
function W:setVisible(v) self.visible=v end
function W:getIsVisible() return self.visible end
function W:setWidth(v) self.width=v end
function W:setHeight(v) self.height=v end
function W:titleBarHeight() return 16 end
function W:update() end
function W:onResize() end
function W:getYScroll() return self.scroll end
function W:setYScroll(v) self.scroll=v end
function W:setScrollHeight(v) self.scrollHeight=v end
function W:clear() self.items={} end
function W:addItem(_,item) self.items[#self.items+1]={item=item,height=self.itemheight} end
function W:topOfItem(index) local y=0;for i=1,index-1 do y=y+self.items[i].height end;return y end
function W:rowAt(_,y) for i,row in ipairs(self.items) do if y>=self:topOfItem(i) and y<self:topOfItem(i)+row.height then return i end end;return -1 end
function W:isMouseOverScrollBar() return self.overScrollbar end
function W:isMouseOver() return true end
function W:getMouseX() return self.mouseX or 30 end
function W:getMouseY() return self.mouseY or 16 end
function W:onMouseDown(x,y) self.selected=self:rowAt(x,y) end
function W:onMouseMove() end
function W:onMouseUp() end
function W:onMouseUpOutside() end
function W:drawRect(...) self.rects[#self.rects+1]={...} end
function W:drawText(text) self.texts[#self.texts+1]=text end
function W:drawTextureScaledAspect(texture) self.textures[#self.textures+1]=texture end
function W:setStencilRect() end
function W:clearStencilRect() end
function W:repaintStencilRect() end
local windows={}
function W:addToUIManager() windows[#windows+1]=self end
function W:removeFromUIManager() self.removed=true end
function W:getX() return self.x end
function W:getY() return self.y end
ISCollapsableWindow=W;ISScrollingListBox=W
UIFont={Small=1};getTextManager=function() return {getFontHeight=function() return 14 end,
    MeasureStringX=function(_,_,text) return #text end} end
getTexture=function(value) return value end
getText=function(key,...) local args={...};for i,value in ipairs(args) do args[i]=tostring(value) end;return key..(#args>0 and ' '..table.concat(args,'|') or '') end
Events={OnTickEvenPaused={Add=function() end}}
local actor={isDead=function() return false end}
local queue={character=actor,queue={}}
ISTimedActionQueue={queues={},getTimedActionQueue=function(player) assert(player==actor);ISTimedActionQueue.queues[player]=queue;return queue end}
getNumActivePlayers=function() return 1 end;getSpecificPlayer=function() return actor end
getPlayerScreenLeft=function() return 0 end;getPlayerScreenTop=function() return 0 end
getPlayerScreenHeight=function() return 720 end;getPlayerScreenWidth=function() return 1280 end
local job,destination={},{}
local function pending(name,segment)
    local item={getDisplayName=function() return name end,getTexture=function() return name..'-icon' end}
    return {entry={},job=job,item=item,destination=destination,segment=segment or 1}
end
local a,b,c=pending('Hammer'),pending('Screwdriver'),pending('Wrench',2)
local placed=pending('Placed Hammer');placed.placed=true;placed.movable=false;placed.origin={}
local pending={a,b,c}
local kept,moved,nativeMoves=0,0,0
local neat={pendingPutBack=function() local rows,placementsBefore={},0;for i,row in ipairs(pending) do
    rows[i]={entry=row.entry,job=row.job,item=row.item,destination=row.destination,segment=row.segment,
        placed=row.placed,origin=row.origin,movable=row.movable,entryIndex=i,placementsBefore=placementsBefore,
        destinationProof=row.destinationProof and {outer=row.destinationProof.outer}}
    if row.placed then placementsBefore=placementsBefore+1 end
end;return #rows>0 and rows or nil end,
samePutBackDestination=function(first,second)return first and second and first.outer==second.outer end,
keepPendingPutBack=function(_,row) for i,current in ipairs(pending) do if current.entry==row.entry then table.remove(pending,i);kept=kept+1;return true end end;return false end,
movePendingPutBack=function(_,row,target,after)
    assert(row.job==target.job and row.segment==target.segment)
    local first,last;for i,current in ipairs(pending) do if current.entry==row.entry then first=i end;if current.entry==target.entry then last=i end end
    if not first or not last then return false end
    local current=table.remove(pending,first);if first<last then last=last-1 end;if after then last=last+1 end
    table.insert(pending,last,current);moved=moved+1;return true
end}
local function forbidden() error('pending row entered native policy') end
PZSurvivorToolkit={Settings={actionQueue=function() return true end},ActionQueueNeatCraft=neat,
ActionQueuePolicy={evaluateCancel=forbidden,previewCancel=forbidden,previewMove=forbidden},
ActionQueue={moveReason=function() return nil end,move=function() nativeMoves=nativeMoves+1 end,
isCraftPlanAction=function() return false end,isDeferredWorldAction=function() return false end,isCraftAction=function() return false end},
ActionQueueBatch={isGrouped=function() return false end}}
require=function(name)
    if name=='PZSurvivorToolkit/ActionQueueProjection' then
        return {capture=function(current,previous) return {native=true,count=#current.queue,stable=previous and previous.count==#current.queue} end}
    elseif name=='PZSurvivorToolkit/UIStyle' then
        return dofile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/'..name..'.lua')
    end
end
assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueuePanel.lua'))()
local Panel=PZSurvivorToolkit.ActionQueuePanel
Panel.refresh();local view=assert(windows[#windows]);view:update();local list=view.list
assert(view.visible and #queue.queue==0 and #list.items==3,'pending-only returns must expose idle list')
assert(list.items[1].item==a.item and list.items[1].neatPending.entry==a.entry)
local rows=list.items;view:update();assert(list.items==rows,'fresh backend projections must not rebuild unchanged rows')
list.rects,list.texts,list.textures={},{},{}
list.doDrawItem(list,0,list.items[1],false)
assert(list.texts[1]:find('IGUI_PuttingInContainer: Hammer',1,true) and list.textures[2]=='Hammer-icon')
assert(not list.texts[1]:find('%%') and not list.items[1].header,'pending work must not impersonate native progress/header')
assert(not list.items[1].tooltip,'a fully readable return needs no hover text')
list.mouseX=8;list.doDrawItem(list,0,list.items[1],false)
assert(list.items[1].tooltip=='UI_PZSurvivorToolkit_queue_drag_tip')
list.mouseX=list:cancelX()+8;list.doDrawItem(list,0,list.items[1],false)
assert(list.items[1].tooltip=='UI_PZSurvivorToolkit_queue_return_keep Hammer|1|3','the pending cross keeps the item')
local oldName=a.item.getDisplayName
a.item.getDisplayName=function()return string.rep('Hammer ',60)end
list.mouseX=100;list.doDrawItem(list,0,list.items[1],false)
assert(list.texts[#list.texts]:sub(-3)=='...' and list.items[1].tooltip==a.item:getDisplayName())
a.item.getDisplayName=oldName;list.mouseX=30
a.destinationProof={outer={}}
view:update();local nestedRows=list.items
view:update();assert(list.items==nestedRows,'equivalent nested ancestry rebuilt unchanged rows')
local nestedCancelX=list:cancelX()+12
list:onMouseDown(nestedCancelX,16);assert(list.pressedPendingReturn.entry==a.entry)
a.destinationProof={outer={}};view:update()
assert(list.items~=nestedRows,'changed ancestry did not refresh the pending row')
list:onMouseUp(nestedCancelX,16)
assert(kept==0,'changed ancestry inherited a pressed Keep gesture')
local function drag(from,to,after)
    list:onMouseDown(30,list:topOfItem(from)+16)
    assert(list.dragPendingReturn and not list.dragAction)
    list.mouseX,list.mouseY=30,list:topOfItem(to)+(after and list.items[to].height-2 or 2)
    list:onMouseMove(0,1);list:onMouseUp(list.mouseX,list.mouseY);view:update()
end
drag(2,1,false);assert(pending[1]==b and moved==1 and #queue.queue==0,'waiting reorder must only edit Neat entries')
drag(1,3,true);assert(pending[1]==b and moved==1,'hidden Neat entry barrier must not offer a drop')
local native={};queue.queue={native};view:update();assert(#list.items==4)
list:onMouseDown(30,list:topOfItem(2)+16);list.mouseX,list.mouseY=30,2;list:onMouseMove(0,1)
assert(not list.dropRow,'pending drop on native action must not be offered');list:onMouseUp(30,2);assert(nativeMoves==0)
list:onMouseDown(30,16);list.mouseX,list.mouseY=30,list:topOfItem(2)+2;list:onMouseMove(0,1)
assert(not list.dropRow,'native drop on pending return must not be offered');list:onMouseUp(list.mouseX,list.mouseY);assert(moved==1)
queue.queue={};view:update()
local x,y=list:cancelX()+12,16
list:onMouseDown(x,y);assert(list.pressedPendingReturn.entry==b.entry)
pending[1]=pending[2];table.remove(pending,2)
list:onMouseUp(x,y);assert(kept==0,'stale row must not cancel replacement')
list.mouseX,list.mouseY=7,y
list.doDrawItem(list,0,list.items[1],false)
assert(list.items[1].tooltip=='UI_PZSurvivorToolkit_queue_return_unavailable',
    'a failed return edit must remain visible even over the drag grip')
view:update();list:onMouseDown(x,y);list:onMouseUp(x,y);assert(kept==1 and pending[1]==c)
view:update();list.overScrollbar=true;list:onMouseDown(x,16);list:onMouseUp(x,16);assert(kept==1)
list.overScrollbar=false;list:onMouseDown(30,16);assert(not list.dragPendingReturn,'a lone waiting return has no drag affordance');list:onMouseUpOutside(-1,-1);assert(not list.dragPendingReturn)
pending={placed,a};view:update()
list.rects,list.texts,list.textures={},{},{}
list.doDrawItem(list,0,list.items[1],false)
assert(list.texts[1]:find('UI_NC_ReturnToOriginalPlace: Placed Hammer',1,true),'placed return needs its own native label')
list:onMouseDown(30,16)
assert(not list.dragPendingReturn,'a placed return cannot be dragged');list:onMouseUpOutside(-1,-1)
list:onMouseDown(30,list:topOfItem(2)+16)
assert(not list.dragPendingReturn,'an adjacent unavailable placement is not a drop target');list:onMouseUpOutside(-1,-1)
placed.movable=true;view:update()
local movesBefore=moved
drag(2,1,false);assert(pending[1]==a and moved==movesBefore+1,'a carried return can cross a stationary placement')
drag(2,1,false);assert(pending[1]==placed and moved==movesBefore+2,'a stationary placement can cross a carried return')
list:onMouseDown(x,16)
assert(list.pressedPendingReturn.entry==placed.entry)
placed.origin={};view:update()
list:onMouseUp(x,16)
assert(kept==1,'replaced placement origin invalidates the pressed row')
list:onMouseDown(x,16);list:onMouseUp(x,16)
assert(kept==2 and pending[1]==a and #queue.queue==0,'placed return X keeps just its own row')
pending={};Panel.refresh();assert(not view.visible and #list.items==0,'empty pending-only list must close and release snapshots')
print('Pending Neat return UI: exact item display, keep, reorder, stale gestures and native isolation passed.')
