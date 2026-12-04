local F={cases={['extinguisher-live']={},['extinguisher-editor-off']={editor=false},
 ['extinguisher-stop']={stop=true},['extinguisher-already-out']={noop=true},['extinguisher-last-charge']={last=true},['extinguisher-later-primary']={laterPrimary=true}}}
local J=require 'QueueHealthEvents'
local sessions={}
function F.same(a,b)
 if type(a)~=type(b)then return false end;if type(a)~='table'then return a==b end
 for k,v in pairs(a)do if not F.same(v,b[k])then return false end end
 for k in pairs(b)do if a[k]==nil then return false end end;return true
end
local function count(container,id)
 local n=0;for i=0,container:getItems():size()-1 do local item=container:getItems():get(i)
  if item:getID()==id then n=n+1 end
  if instanceof(item,'InventoryContainer')then n=n+count(item:getItemContainer(),id)end
 end;return n
end
function F.square(ids)return assert(getCell():getGridSquare(ids.x,ids.y,ids.z))end
function F.fire(ids)
 local sq=F.square(ids);local objects=0
 for i=0,sq:getObjects():size()-1 do local o=sq:getObjects():get(i)
  if instanceof(o,'IsoFire')and not o:isPermanent()then objects=objects+1 end
 end
 return{burning=sq:has(IsoFlagType.burning),objects=objects}
end
function F.snapshot(p,ids)
 local root=p:getInventory();local rows={}
 for _,entry in ipairs(ids.resources)do local item=root:getItemById(entry.id)
  rows[#rows+1]={id=entry.id,kind=entry.kind,count=count(root,entry.id),root=item~=nil and item:getContainer()==root,
   condition=item and item:getCondition()or false,uses=item and instanceof(item,'DrainableComboItem')and item:getCurrentUses()or 0}
 end
 local book=root:getItemById(ids.book)
 return{fire=F.fire(ids),resources=rows,primary=p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()or false,
  secondary=p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false,
  tailRead=book~=nil and book:getAlreadyReadPages()==book:getNumberOfPages()}
end
function F.prepare(p,case,target,proof,trial)
 assert(not isClient()and not sessions[p:getUsername()],'duplicate extinguisher preparation')
 require 'FireFighting/FireFighting'
 local spec=assert(F.cases[case]);assert(trial==1)
 local origin=require('QueueFirePlacement').authority(p,case,trial,target,proof)
 p:setGodMod(true);p:setGhostMode(true)
 local ids={case=case,trial=trial,placement=origin,x=origin.x+1,y=origin.y,z=origin.z,
  editor=spec.editor~=false,actionType='ISPutOutFire',nativeDuration=50,resources={}}
 local root=p:getInventory()
 local function add(role,kind)
  local item=assert(root:AddItem(kind));ids[role]=item:getID()
  ids.resources[#ids.resources+1]={role=role,id=item:getID(),kind=kind,condition=item:getCondition(),initialUses=0}
  return item
 end
 local tool=add('tool','Base.Extinguisher');assert(instanceof(tool,'DrainableComboItem'),'stock extinguisher class differs')
 tool:setCurrentUses(spec.last and 1 or 3);ids.resources[1].initialUses=tool:getCurrentUses()
 assert(FireFighting.isExtinguisher(tool)and FireFighting.getExtinguisherUses(tool)==1,'stock extinguisher uses differ')
 ids.replaceOnDeplete=tool:getReplaceOnDepleteFullType()or false
 local primary=add('oldPrimary','Base.Pen');local secondary=add('oldSecondary','Base.Pencil');local book=add('book','Base.BookCarpentry1')
 if spec.laterPrimary then add('replacement','Base.Eraser')end
 p:setPrimaryHandItem(primary);p:setSecondaryHandItem(secondary)
 book:setAlreadyReadPages(book:getNumberOfPages()-1);p:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
 local sq=F.square(ids);assert(not sq:has(IsoFlagType.burning),'extinguisher square already burns')
 -- The native StartFire packet rejects life above 3000 on the client.
 local life=isServer()and 3000 or 100000
 IsoFireManager.StartFire(getCell(),sq,true,100000,life)
 local fire
 for i=0,sq:getObjects():size()-1 do local o=sq:getObjects():get(i)
  if instanceof(o,'IsoFire')and not o:isPermanent()then assert(not fire,'duplicate fixture fire');fire=o end
 end
 assert(fire and sq:has(IsoFlagType.burning),'real native fire creation failed')
 fire:setSpreadDelay(100000);fire:setLife(life);ids.objectIndex=fire:getObjectIndex()
 ids.baseline=F.snapshot(p,ids);assert(ids.baseline.fire.objects==1)
 if isServer()then for _,entry in ipairs(ids.resources)do sendAddItemToContainer(root,assert(root:getItemById(entry.id)))end end
 sessions[p:getUsername()]={ids=ids,player=p,fire=fire}
 print('[FIRE_TEST] PREPARED '..J.encode(ids));return ids
end
function F.invalidate(p,case)
 local s=assert(sessions[p:getUsername()]);assert(s.ids.case==case and F.cases[case].noop and not s.invalidated)
 local before=F.snapshot(p,s.ids);assert(before.fire.burning and before.fire.objects==1 and before.resources[1].uses==s.ids.resources[1].initialUses,'no-op invalidation missed native effect boundary')
 if isServer()then stopFire(F.square(s.ids))else F.square(s.ids):stopFire()end
 s.invalidated=true
 local result={case=case,trial=1,before=before,after=F.snapshot(p,s.ids),authority=not isClient()}
 assert(not result.after.fire.burning and result.after.fire.objects==0,'no-op authority fire remains')
 print('[FIRE_TEST] EXTINGUISH_INVALIDATED '..J.encode(result));return result
end
function F.verify(p,case)
 local s=assert(sessions[p:getUsername()]);local ids=s.ids;assert(ids.case==case)
 local spec=F.cases[case];local value=F.snapshot(p,ids)
 local spent=not spec.stop and not spec.noop;local used=spent and 1 or 0
 if value.fire.burning~=(spec.stop==true)or value.fire.objects~=(spec.stop and 1 or 0)then return nil,'extinguisher authoritative fire differs' end
 if spec.noop and not s.invalidated then return nil,'missing exact authority no-op invalidation' end
 for i,entry in ipairs(ids.resources)do local row=value.resources[i]
  local depleted=entry.role=='tool'and spec.last and spent
  -- Preserve the observed stock deplete behavior; either a surviving empty exact
  -- item or its removal is valid, never a replacement with an unrelated ID.
  if depleted and row.count==0 then
   if row.root or row.condition~=false or row.uses~=0 then return nil,'removed extinguisher row differs' end
  elseif row.count~=1 or not row.root or row.condition~=entry.condition
   or row.uses~=(entry.role=='tool'and entry.initialUses-used or 0)then return nil,'exact extinguisher resource state differs '..entry.role end
 end
 local wanted=spec.laterPrimary and ids.replacement or(spec.stop or spec.noop)and ids.tool or ids.oldPrimary
 if value.primary~=wanted or value.secondary~=ids.oldSecondary or value.tailRead~=(not spec.stop)then return nil,'extinguisher grip/reader authority differs' end
 local result={case=case,trial=1,before=ids.baseline,after=value,authority=not isClient(),invalidated=s.invalidated==true}
 print('[FIRE_TEST] AUTHORITY '..J.encode(result));sessions[p:getUsername()]=nil
 if spec.stop then if isServer()then stopFire(F.square(ids))else F.square(ids):stopFire()end end
 return result
end
return F
