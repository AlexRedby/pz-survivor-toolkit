-- A stock explicit equip must preserve native ReplacePrimary replacement semantics.
local F={cases={['sprayer-active-stow']=true}}
local J=require 'QueueHealthEvents'
local sessions={}
F.same=require('QueueFireExtinguisher').same
local function visit(container,fn)
 for i=0,container:getItems():size()-1 do local item=container:getItems():get(i);fn(item,container)
  if instanceof(item,'InventoryContainer')then visit(item:getItemContainer(),fn)end
 end
end
local function row(p,item)
 local count=0;visit(p:getInventory(),function(other)if other:getID()==item:getID()then count=count+1 end end)
 local fc=item:getFluidContainer()
 return{id=item:getID(),kind=item:getFullType(),count=count,root=item:getContainer()==p:getInventory(),condition=item:getCondition(),
  amount=fc and fc:getAmount()or false,fluid=fc and fc:getPrimaryFluid()and fc:getPrimaryFluid():getFluidTypeString()or false,
  worn=p:getWornItems():contains(item)}
end
function F.snapshot(p,ids)
 local root=p:getInventory();local input=root:getItemById(ids.tool);local outputs={}
 visit(root,function(item)
  if item:getFullType()=='Base.KnapsackSprayer_Stowed'and not ids.existingOutputs[tostring(item:getID())]then outputs[#outputs+1]=row(p,item)end
 end)
 table.sort(outputs,function(a,b)return a.id<b.id end)
 local back=p:getClothingItem_Back();local book=root:getItemById(ids.book);local selected=root:getItemById(ids.selected)
 return{input=input and row(p,input)or false,outputs=outputs,back=back and back:getID()or false,
  backCanonical=back~=nil and root:getItemById(back:getID())==back,
  primary=p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()or false,
  secondary=p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false,
  selected=selected and row(p,selected)or false,tailRead=book~=nil and book:getAlreadyReadPages()==book:getNumberOfPages()}
end
function F.initializeLoadout(p,ids)
 local tool=assert(p:getInventory():getItemById(ids.tool));assert(tostring(tool:getBodyLocation())=='base:back')
 p:setWornItem(tool:getBodyLocation(),tool);p:setPrimaryHandItem(tool)
 if isClient()then sendClothing(p,tool:getBodyLocation(),tool)end
end
function F.prepare(p,case,target,proof,trial)
 assert(not isClient()and not sessions[p:getUsername()]and F.cases[case]and trial==1,'invalid sprayer preparation')
 local origin=require('QueueFirePlacement').authority(p,case,trial,target,proof)
 local ids={case=case,trial=1,placement=origin,x=origin.x+1,y=origin.y,z=origin.z,resources={},existingOutputs={}}
 local root=p:getInventory();assert(not p:getClothingItem_Back(),'sprayer native back slot occupied')
 visit(root,function(item)if item:getFullType()=='Base.KnapsackSprayer_Stowed'then ids.existingOutputs[tostring(item:getID())]=true end end)
 local function add(role,kind)
  local item=assert(root:AddItem(kind));ids[role]=item:getID();ids.resources[#ids.resources+1]={role=role,id=item:getID(),kind=kind,condition=item:getCondition()};return item
 end
 local tool=add('tool','Base.KnapsackSprayer');assert(instanceof(tool,'Clothing')and tool:hasTag(ItemTag.REPLACE_PRIMARY),'stock active sprayer changed')
 local fc=assert(tool:getFluidContainer());fc:Empty();fc:addFluid(Fluid.Water,2)
 assert(tool:getClothingItemExtra():get(0)=='Base.KnapsackSprayer_Stowed','stock stow replacement differs')
 add('selected','Base.Pen');local secondary=add('oldSecondary','Base.Pencil');local book=add('book','Base.BookCarpentry1')
 F.initializeLoadout(p,ids);p:setSecondaryHandItem(secondary)
 book:setAlreadyReadPages(book:getNumberOfPages()-1);p:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
 ids.baseline=F.snapshot(p,ids)
 if isServer()then for _,entry in ipairs(ids.resources)do sendAddItemToContainer(root,assert(root:getItemById(entry.id)))end;sendClothing(p,tool:getBodyLocation(),tool)end
 sessions[p:getUsername()]={ids=ids};print('[FIRE_TEST] PREPARED '..J.encode(ids));return ids
end
function F.verify(p,case)
 local s=assert(sessions[p:getUsername()]);local ids=s.ids;assert(ids.case==case)
 local after=F.snapshot(p,ids);local output=after.outputs[1]
 if after.input~=false or #after.outputs~=1 or not output or output.id==ids.tool or not output.root or output.count~=1
  or output.kind~='Base.KnapsackSprayer_Stowed'or not output.worn or output.condition~=ids.resources[1].condition
  or type(output.amount)~='number'or math.abs(output.amount-2)>.00001 or output.fluid~='Water'
  or not after.backCanonical or after.back~=output.id or after.primary~=ids.selected or after.secondary~=ids.oldSecondary or not after.tailRead
  or not F.same(after.selected,ids.baseline.selected)then return nil,'native sprayer replacement/fluid/back/grip/reader differs'end
 local result={case=case,trial=1,before=ids.baseline,after=after,authority=not isClient()}
 print('[FIRE_TEST] AUTHORITY '..J.encode(result));sessions[p:getUsername()]=nil;F.cleanupLoadout(p,ids);return result
end
function F.cleanupLoadout(p,ids)
 local back=p:getClothingItem_Back();if not back then return end;assert(back:getFullType()=='Base.KnapsackSprayer_Stowed','foreign sprayer cleanup refused')
 p:setWornItem(back:getBodyLocation(),nil);if isClient()or isServer()then sendClothing(p,back:getBodyLocation(),nil)end
end
return F
