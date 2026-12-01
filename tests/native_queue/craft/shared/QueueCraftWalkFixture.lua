local F={}
local function uses(item)return instanceof(item,'DrainableComboItem')and item:getCurrentUses()or 0 end
local function count(container,id)
 local n=0
 for i=0,container:getItems():size()-1 do
  local item=container:getItems():get(i)
  if item:getID()==id then n=n+1 end
  if instanceof(item,'InventoryContainer')then n=n+count(item:getItemContainer(),id)end
 end
 return n
end
function F.inspect(state)
 local resources={}
 for i,meta in ipairs(state.toolMeta)do
  local tool=state.root:getItemById(meta.id);local source=state.bags[i]:getItemContainer()
  resources[i]={id=meta.id,sourceId=state.bags[i]:getID(),sourceCount=count(source,meta.id),
   rootCount=tool and tool:getContainer()==state.root and 1 or 0,condition=tool and tool:getCondition()or false,
   uses=tool and uses(tool)or false}
 end
 local material=state.root:getItemById(state.material:getID());local outputs={}
 for i=0,state.root:getItems():size()-1 do
  local item=state.root:getItems():get(i)
  if item:getFullType()=='Base.WoodenStick2'and not state.outputBaseline[item:getID()]then outputs[#outputs+1]=item:getID()end
 end
 return {case=state.case,resources=resources,materialPresent=material~=nil,
  materialCondition=material and material:getCondition()or false,materialUses=material and uses(material)or false,outputIds=outputs}
end
function F.verify(state)
 local root,complete=state.root,state.case=='complete-pinned-tools'
 local material=root:getItemById(state.material:getID())
 if count(root,state.material:getID())~=(complete and 0 or 1)then return nil,'walking craft material conservation differs'end
 if not complete and (not material or material:getFullType()~='Base.Plank'or material:getContainer()~=root or material:getCondition()~=state.materialCondition
  or uses(material)~=state.materialUses)then return nil,'walking craft exact input changed'end
 local outputs={}
 for id in pairs(state.outputBaseline)do
  local item=root:getItemById(id)
  if not item or item:getContainer()~=root or count(root,id)~=1 then return nil,'walking craft old output changed'end
 end
 for i=0,root:getItems():size()-1 do
  local item=root:getItems():get(i)
  if item:getFullType()=='Base.WoodenStick2'and not state.outputBaseline[item:getID()]then outputs[#outputs+1]=item:getID()end
 end
 table.sort(outputs)
 if #outputs~=(complete and 1 or 0)then return nil,'walking craft native craft output differs'end
 for _,id in ipairs(outputs)do
  if root:getItemById(id):getModData()['Base.Plank']~=1 then return nil,'walking craft output input accounting differs'end
 end
 for _,expected in ipairs(state.sparePlanks)do
  local item=root:getItemById(expected.id)
  if not item or item:getContainer()~=root or count(root,expected.id)~=1
   or item:getCondition()~=expected.condition or uses(item)~=expected.uses then return nil,'walking craft spare input changed'end
 end
 local resources,returned={},0
 for i,meta in ipairs(state.toolMeta)do
  local bag=root:getItemById(state.bags[i]:getID());local tool=root:getItemById(meta.id)
  if not bag or bag:getContainer()~=root or count(root,bag:getID())~=1 or not instanceof(bag,'InventoryContainer')
   or not tool or count(root,meta.id)~=1 or tool:getFullType()~=meta.kind
   or tool:getCondition()~=meta.condition or uses(tool)~=meta.uses then return nil,'walking craft exact tool/source changed'end
  local source=bag:getItemContainer();local blocked=state.case=='walk-pinned-full'and i==1
  local sc,rc=count(source,meta.id),tool:getContainer()==root and 1 or 0
  local pendingPickup=state.case=='run-editor-pickup-drill' and i==2
  if sc+rc~=1 or not pendingPickup and rc~=(complete and 0 or 1) then
   return nil,'interrupted craft changed an exact tool endpoint'
  end
  if blocked and (not state.fullOrigin or source:hasRoomFor(state.player,tool))then return nil,'walking craft blocked source accepted tool'end
  resources[i]={id=meta.id,kind=meta.kind,condition=meta.condition,uses=meta.uses,
   sourceId=bag:getID(),sourceCount=sc,rootCount=rc};returned=returned+sc
 end
 return {case=state.case,materialId=state.material:getID(),materialPresent=not complete,materialCondition=state.materialCondition,
  materialUses=state.materialUses,consumed=complete and 1 or 0,outputs=#outputs,outputIds=outputs,
  toolsReturned=returned,resources=resources,sparePlanks=state.sparePlanks,fullOrigin=state.fullOrigin==true}
end
return F
