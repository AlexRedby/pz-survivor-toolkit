-- Disposable authority setup; resolve/snapshot/verify never repair clothing.
local F={};local P=require 'QueueEnergyPlacement'
local function id(item)return item and item:getID()or false end
function F.same(a,b)
 if type(a)~=type(b)then return false end;if type(a)~='table'then return a==b end
 for k,v in pairs(a)do if not F.same(v,b[k])then return false end end
 for k in pairs(b)do if a[k]==nil then return false end end;return true
end
function F.find(p,wanted)return p:getInventory():getItemById(wanted)end
local function color(c)return {r=math.floor(c:getRedFloat()*255+.0001),g=math.floor(c:getGreenFloat()*255+.0001),b=math.floor(c:getBlueFloat()*255+.0001)}end
function F.snapshot(state)
 local p,s=state.player,state.ids;local root=p:getInventory();local rows={}
 for name,spec in pairs(s.items)do local item=F.find(p,spec.id);if not item then return end
  rows[name]={id=id(item),type=item:getFullType(),root=item:getContainer()==root,condition=item:getCondition(),favorite=item:isFavorite(),count=item:getCount()}
 end
 local worn={};local values=p:getWornItems()
 for n=0,values:size()-1 do local row=values:get(n);worn[#worn+1]={id=id(row:getItem()),location=tostring(row:getLocation())}end
 table.sort(worn,function(a,b)return a.location<b.location end)
 local visual=p:getHumanVisual();local dye=s.items.dye and F.find(p,s.items.dye.id);local book=F.find(p,s.items.book.id)
 local old=F.find(p,s.items.old.id);local new=F.find(p,s.items.new.id)
 return {case=s.case,items=rows,worn=worn,oldWorn=p:getWornItems():contains(old),newWorn=p:getWornItems():contains(new),
  oldReference=not p:getWornItems():contains(old)or p:getWornItem(old:getBodyLocation())==old,
  newReference=not p:getWornItems():contains(new)or p:getWornItem(new:getBodyLocation())==new,
  primary=id(p:getPrimaryHandItem()),secondary=id(p:getSecondaryHandItem()),
  hair=visual:getHairModel(),nonAttached=visual:getNonAttachedHair()or false,beard=visual:getBeardModel(),
  hairColor=color(visual:getHairColor()),beardColor=color(visual:getBeardColor()),
  dyeAmount=dye and dye:getFluidContainer():getAmount()or false,
  pages=book:getAlreadyReadPages(),totalPages=book:getNumberOfPages()}
end
local function styles(p)
 local owner=getHairStylesInstance();local target=assert(owner:FindMaleStyle('CrewCut'));local initial
 local values=owner:getAllMaleStyles()
 for n=0,values:size()-1 do local style=values:get(n);local name=style:getName()
  local offered=target:getLevel()<style:getLevel();local choices=style:getTrimChoices()
  for i=0,choices:size()-1 do if choices:get(i)==target:getName()then offered=true end end
  local plain=name~='';for _,part in ipairs({'Bald','Mohawk','Spike','Greased','Buffont'})do if name:find(part,1,true)then plain=false end end
  if plain and offered and not style:isAttachedHair()and not style:isNoChoose()and name~=target:getName()
   and(not initial or style:getLevel()>initial:getLevel()or style:getLevel()==initial:getLevel()and name<initial:getName())then initial=style end
 end
 assert(initial,'native menu has no valid haircut baseline');return initial:getName(),target:getName()
end
function F.dispose(state)
 assert(state.verified,'unverified headwear fixture cleanup');local p=state.player
 for _,spec in pairs(state.ids.items)do local item=F.find(p,spec.id)
  if item then
   if p:getWornItems():contains(item)then p:removeWornItem(item,false);if isServer()then sendClothing(p,item:getBodyLocation(),nil)end end
   if p:getPrimaryHandItem()==item then p:setPrimaryHandItem(nil)end
   if p:getSecondaryHandItem()==item then p:setSecondaryHandItem(nil)end
   local container=item:getContainer();container:Remove(item);if isServer()then sendRemoveItemFromContainer(container,item)end
  end
 end
end
local function prepareAppearance(p,style)
 local v=p:getHumanVisual();v:setHairModel(style);v:setNonAttachedHair(nil);v:setBeardModel('LongScruffy')
 v:setHairColor(ImmutableColor.new(51/255,102/255,153/255,1));v:setBeardColor(ImmutableColor.new(153/255,102/255,51/255,1));p:resetModel()
end
function F.prepare(p,case,placement,proof,previous)
 assert(not isClient()and not p:isFemale()and P.atCentered(p,placement),'native male authority placement differs')
 if previous then F.dispose(previous)end
 local remove={};local worn=p:getWornItems()
 for n=0,worn:size()-1 do local row=worn:get(n);local slot=tostring(row:getLocation()):lower()
  if slot:find('hat',1,true)or slot:find('head',1,true)or slot:find('mask',1,true)then remove[#remove+1]={item=row:getItem(),location=row:getLocation()}end
 end
 for _,row in ipairs(remove)do p:removeWornItem(row.item,false);if isServer()then sendClothing(p,row.location,nil)end end
 local operation,outcome=assert(case:match('^(.-)%-([^%-]+)$'));assert(operation=='haircut'or operation=='dye-hair'or operation=='dye-beard')
 local initial,target=styles(p);local root=p:getInventory();local ids={case=case,operation=operation,outcome=outcome,actor=p:getOnlineID(),
  placement=placement,placementProof=proof,initialStyle=initial,targetStyle=target,items={}}
 local function seed(name,kind)local item=assert(root:AddItem(kind));item:setFavorite(true);ids.items[name]={id=id(item),type=kind};return item end
 local kind=operation=='dye-beard'and'Base.Hat_DustMask'or'Base.Hat_BaseballCap'
 local old=seed('old',kind);local new=seed('new',kind);assert(old:getBodyLocation()==new:getBodyLocation())
 ids.location=tostring(old:getBodyLocation());local scissors=seed('scissors','Base.Scissors');local book=seed('book','Base.BookMechanic1')
 book:setAlreadyReadPages(book:getNumberOfPages()-1);p:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1);p:setPerkLevelDebug(Perks.Mechanics,0)
 if operation~='haircut'then local dye=seed('dye','Base.HairDyeCommon');assert(dye:getFluidContainer():getAmount()==1)
  local c=dye:getFluidContainer():getColor();ids.dyeColor={r=math.floor(c:getR()*255+.0001),g=math.floor(c:getG()*255+.0001),b=math.floor(c:getB()*255+.0001)}
 end
 p:setPrimaryHandItem(scissors);p:setSecondaryHandItem(nil);p:setWornItem(old:getBodyLocation(),old)
 prepareAppearance(p,initial)
 if isServer()then for _,spec in pairs(ids.items)do sendAddItemToContainer(root,assert(F.find(p,spec.id)))end;sendClothing(p,old:getBodyLocation(),old);sendEquip(p);sendHumanVisual(p)end
 local state={player=p,ids=ids};ids.baseline=assert(F.snapshot(state));return state
end
local resolved
function F.resolve(p,ids)
 local state={player=p,ids=ids};local actual=F.snapshot(state)
 if not actual then
  local missing={}
  for name,spec in pairs(ids.items)do if not F.find(p,spec.id)then missing[#missing+1]=name end end
  table.sort(missing);return nil,{missing=missing}
 end
 if isClient() and resolved~=ids then
  -- The local owner initializes the disposable equipment and visual once.
  -- All items must already be the actual server-seeded inventory replicas.
  local old=F.find(p,ids.items.old.id);local scissors=F.find(p,ids.items.scissors.id);local book=F.find(p,ids.items.book.id)
  p:setWornItem(old:getBodyLocation(),old);p:setPrimaryHandItem(scissors);p:setSecondaryHandItem(nil)
  book:setAlreadyReadPages(ids.baseline.pages);p:setAlreadyReadPages(book:getFullType(),ids.baseline.pages)
  prepareAppearance(p,ids.initialStyle);p:updateHandEquips();sendHumanVisual(p)
  resolved=ids;actual=F.snapshot(state)
 end
 if F.same(actual,ids.baseline)then return state end
 return nil,actual
end
function F.verify(state)
 local v=F.snapshot(state);if not v then return end
 local s=state.ids;local success=s.outcome~='stop';local restored=s.outcome=='complete'
 if v.oldWorn~=restored or v.newWorn~=(s.outcome=='conflict')or not v.oldReference or not v.newReference or v.pages~=v.totalPages then return end
 if s.operation=='haircut'then if v.hair~=(success and s.targetStyle or s.initialStyle)then return end
 elseif v.dyeAmount~=(success and .5 or 1)then return end
 state.verified=true;v.authority=not isClient();return v
end
return F
