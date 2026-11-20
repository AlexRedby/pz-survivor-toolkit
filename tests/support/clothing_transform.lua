-- Real selected item graph and native action callbacks, with Java object doubles.
-- No reverse transformation is registered: the selected upstream pack has none.
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local f=create(false,{p4=P4Enabled,queue=QueueEnabled})
local e,p=f.env,f.player
local function execute(source,path)
 local chunk=assert(loadstring(source,'@'..path));setfenv(chunk,e);return chunk()
end
local originalRequire=e.require
local scripts={}
e.ScriptManager={instance={getItem=function(_,name)
 if not scripts[name]then
  local item={params={}}
  item.DoParam=function(self,param)local key,value=param:match('^%s*(%w+)%s*=%s*(.-)%s*$');self.params[key]=value end
  item.getInsulation=function()return .8 end;item.getWindresist=function()return .6 end;item.getWaterresist=function()return .4 end
  scripts[name]=item
 end
 return scripts[name]
end}}
local tweaker=execute(OpenJacketsTweakerSource,'SpongieOpenJackets/OpenJackets_ItemTweaker.lua')
e.require=function(name)if name=='SpongieOpenJackets/OpenJackets_ItemTweaker'then return tweaker end;return originalRequire(name)end
execute(OpenJacketsVanillaSource,'SpongieOpenJackets/VanillaItems.lua')
for _,callback in ipairs(f.events.OnGameBoot or {})do callback()end
e.require=originalRequire
local graph=assert(scripts.Jacket_WhiteTINT).params
local extras,labels={},{}
for value in graph.ClothingItemExtra:gmatch('[^;]+')do extras[#extras+1]=value end
for value in graph.ClothingItemExtraOption:gmatch('[^;]+')do labels[#labels+1]=value end
assert(extras[1]=='Jacket_WhiteTINTOPEN'and labels[1]=='OpenJacket','selected Open producer changed')
assert(extras[2]=='Jacket_WhiteTINTROLL'and labels[2]=='RollUp','selected rolled producer changed')
assert(scripts.Jacket_WhiteTINTOPEN.params.Insulation=='0.6','selected open insulation factor changed')
local function location(source,kind)
 local body=assert(source:match('item%s+'..kind..'%s*(%b{})'),'selected item definition missing: '..kind)
 -- Native ResourceLocation canonicalizes both namespace and path to lower case.
 return assert(body:match('BodyLocation%s*=%s*([^,%s]+)'),'selected body location missing: '..kind):lower()
end
local originalLocation=location(NativeClothingScript,'Jacket_WhiteTINT')
local openLocation=location(OpenJacketsJacketScript,'Jacket_WhiteTINTOPEN')
assert(originalLocation=='base:jacket'and openLocation=='spnopencloth:jacket_open','selected transformation locations changed')
local worn
p.isEquippedClothing=function(_,item)return worn==item end
p.getWornItems=function()return f.list(worn and {{getItem=function()return worn end,getLocation=function()return worn:getBodyLocation()end}}or {})end
p.removeWornItem=function(_,item)if worn==item then worn=nil end end
p.setWornItem=function(_,location,item)assert(location==openLocation);worn=item end
p.removeFromHands=function(_,item)if p.primary==item then p.primary=nil end;if p.secondary==item then p.secondary=nil end end
f.inventory.Remove=f.inventory.DoRemoveItem
local function garment(id,kind,container)
 local item=f.garment(id,container);item.getFullType=function()return 'Base.'..kind end
 item.getType=function()return kind end;item.getBodyLocation=function()return kind=='Jacket_WhiteTINT'and originalLocation or openLocation end
 item.color='green';item.condition=7;item.favorite=true;item.modData={fixture='preserved'}
 local visual={tint='tint',baseTexture=2,textureChoice=3,decal='decal',dirt='dirt',blood='blood',holes='holes',patches='patches'}
 for _,key in ipairs({'Tint','BaseTexture','TextureChoice','Decal'})do
  local field=key:sub(1,1):lower()..key:sub(2)
  visual['get'..key]=function(self)return self[field]end
  visual['set'..key]=function(self,value)self[field]=value end
 end
 for _,key in ipairs({'Dirt','Blood','Holes','Patches'})do
  local field=key:lower();visual['copy'..key]=function(self,other)self[field]=other[field]end
 end
 item.getVisual=function()return visual end
 for _,key in ipairs({'Color','Condition','Favorite'})do
  local field=key:lower();item['get'..key]=function(self)return self[field]end
  item['set'..key]=function(self,value)self[field]=value end
 end
 item.isFavorite=item.getFavorite
 item.hasModData=function()return true end;item.getModData=function(self)return self.modData end
 item.copyModData=function(self,data)self.modData={fixture=data.fixture}end
 item.copyPatchesTo=function(self,other)other.patchCopied=self end
 item.synchWithVisual=function(self)self.visualSynced=true end
 item.isBroken=function()return false end;item.getFluidContainer=function()end
 return item,visual
end
local old,oldVisual=garment(701,'Jacket_WhiteTINT',f.inventory);worn=old
local unrelated=f.tool(702,'Base.Hammer',f.inventory);p.primary=unrelated
local new,newVisual
local created=0
e.instanceItem=function(kind)
 created=created+1
 new,newVisual=garment(710+created,kind:gsub('^Base%.',''),f.inventory)
 new.container=nil;return new
end
local removeSent,addSent,clothingSent=0,0,0
e.sendRemoveItemFromContainer=function(root,item)assert(root==f.inventory and item==old);removeSent=removeSent+1 end
e.sendAddItemToContainer=function(root,item)assert(root==f.inventory and item==new);addSent=addSent+1 end
e.sendClothing=function(actor,slot,item)assert(actor==p and slot==openLocation and item==new);clothingSent=clothingSent+1 end
e.syncVisuals=function(actor)assert(actor==p)end
e.triggerEvent=function(name,...)for _,callback in ipairs(f.events[name]or {})do callback(...)end end
-- Use the real native constructor and native complete. The producer is the exact
-- extra resolved above; no instant-duration override or identity transplant.
local action=e.ISClothingExtraAction:new(p,old,'Base.'..extras[1])
assert(action.maxTime==1,'native worn transformation duration changed')
e.ISTimedActionQueue.add(action)
assert(#f.queue.queue==1 and action:isValid(),'native Open producer did not enqueue one valid body')
f.start(action);f.dispatch(action,'perform')
for i=1,4 do for _,callback in ipairs(f.events.OnPlayerUpdate or {})do callback(p)end end
assert(created==1 and removeSent==1 and addSent==1 and clothingSent==1,'native Open effects were missing or replayed')
assert(old.container==nil and new~=old and new:getID()~=old:getID()and new:getFullType()=='Base.Jacket_WhiteTINTOPEN',
 'native Open must replace, rather than rename, the original object')
assert(worn==new and new.container==f.inventory and p.primary==unrelated and p.secondary==nil,'Open lost its selected variant slot or changed unrelated hands')
assert(#f.queue.queue==0,'provider reversed an explicit clothing choice')
assert(new.condition==old.condition and new.favorite==old.favorite and new.color==old.color and new.wetness==old.wetness
 and new.modData.fixture==old.modData.fixture and new.patchCopied==old and new.visualSynced,'native transformation lost carried state')
for key,value in pairs(oldVisual)do if type(value)~='function'then assert(newVisual[key]==value,'native transformation lost visual '..key)end end
local state=e.PZSurvivorToolkit.ActionQueueSettlement.operationState(action)
for _,debt in ipairs(state and state.borrowings or {})do assert(debt.state~='active','explicit transform acquired an earned item-return debt')end
