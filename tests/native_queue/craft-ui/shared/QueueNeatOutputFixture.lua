local F={}
function F.moveCase(case)return case=='neat-move-waiting-output-bag'end
function F.pickupCase(case)return case=='neat-cancel-pickup-output-bag'end
local function count(container,id)
 local total=0
 for i=0,container:getItems():size()-1 do
  local item=container:getItems():get(i)
  if item:getID()==id then total=total+1 end
  if instanceof(item,'InventoryContainer')then total=total+count(item:getItemContainer(),id)end
 end
 return total
end
local function destination(player,ids)
 local root=player:getInventory();local bag=root:getItemById(ids.bags[1])
 assert(bag and bag:getContainer()==root and bag:getFullType()=='Base.Bag_Schoolbag'and count(root,bag:getID())==1,
  'Neat output bag identity changed')
 assert(player:getWornItem(bag:canBeEquipped())==bag,'Neat output bag is no longer worn')
 return bag,bag:getItemContainer()
end
function F.select(run,player,ids,panel)
 local bag,container=destination(player,ids)
 panel:setOutputDestination('bag',bag:getID(),bag:getFullType())
 local router=assert(NC_OutputDestination)
 local proof=require 'PZSurvivorToolkit/SourceProof'
 assert(proof.closure(router.beginCraft,'NC_OutputDestination.lua')and proof.closure(router.afterCraft,'NC_OutputDestination.lua')
  and proof.closure(router.onTick,'NC_OutputDestination.lua'),'Neat stock output router source changed')
 run.output={panel=panel,bag=bag,container=container,selection=panel.outputDestination,router=router,
  beginCraft=router.beginCraft,afterCraft=router.afterCraft,onTick=router.onTick,transfers={},actions={}}
end
function F.unpaid(run,player,ids)
 local data=assert(run.output);local bag,container=destination(player,ids)
 assert(bag==data.bag and container==data.container and data.panel.outputDestination==data.selection,
  'Neat moving output selection or endpoint changed')
 local selection=data.selection
 assert(selection.mode=='bag'and selection.bagId==bag:getID()and selection.bagType==bag:getFullType()
  and not data.panel._ncOutputCapture and not data.panel._ncOutputPending,'Neat moving output router has premature work')
 local root=player:getInventory();local baseline={}
 for _,id in ipairs(ids.baselineOutputIds)do baseline[id]=true end
 local seen=0
 local function scan(source)
  for i=0,source:getItems():size()-1 do
   local item=source:getItems():get(i)
   if item:getFullType()=='Base.WoodenStick2'then assert(baseline[item:getID()],'Neat output created during drag');seen=seen+1 end
   if instanceof(item,'InventoryContainer')and(item:getID()==ids.bags[1]or item:getID()==ids.bags[2])then scan(item:getItemContainer())end
  end
 end
 scan(root);assert(seen==#ids.baselineOutputIds,'Neat output baseline changed during drag')
 for _,id in ipairs(ids.materials)do local item=assert(root:getItemById(id));assert(item:getContainer()==root and count(root,id)==1,'Neat output craft paid material during drag')end
 return {id=bag:getID(),kind=bag:getFullType(),worn=true,selectionRetained=true,captureAbsent=true,pendingAbsent=true,outputsAbsent=true}
end
function F.event(run,action,stage,succeeded)
 local data=run.output
 if not data or action.Type~='ISInventoryTransferAction'or not action.item or action.item:getFullType()~='Base.WoodenStick2'then return false end
 assert(action.srcContainer==action.character:getInventory()and action.destContainer==data.container,
  'Neat stock output transfer changed endpoint')
 local id=action.item:getID();local record
 for _,entry in ipairs(data.transfers)do if entry.id==id then record=entry end end
 if stage=='start'then
  local groups=action.queueList
  assert(not record and groups and #groups==1 and #groups[1].items==1 and groups[1].items[1]==action.item,
   'Neat output transfer payload was repeated or was not singleton at admission')
  assert(action.item:getContainer()==action.srcContainer and count(action.srcContainer,id)==1,
   'Neat routed output was not observed as one original root item')
  record={id=id,begin=0,finish=0,succeeded=true,rootObserved=true,bag=data.bag:getID(),singleton=true}
  data.transfers[#data.transfers+1]=record;data.actions[id]=action
  return true
 end
 -- Host can apply the transfer before local perform. Check the original root
 -- payload on start and observe the same action through native completion.
 assert(record and data.actions[id]==action,'Neat output routed through a second action')
 record[stage]=record[stage]+1
 if stage=='finish'then record.succeeded=record.succeeded and succeeded==true end
 return true
end
function F.endpoint(player,ids,outputIds)
 local bag,container=destination(player,ids);local root=player:getInventory();local records={}
 local expected,baseline={},{}
 for _,id in ipairs(outputIds)do expected[id]=true end
 for _,id in ipairs(ids.baselineOutputIds)do baseline[id]=true end
 local found=0
 local function scan(source)
  for i=0,source:getItems():size()-1 do
   local item=source:getItems():get(i)
   if item:getFullType()=='Base.WoodenStick2'and not baseline[item:getID()]then
    assert(expected[item:getID()]and item:getContainer()==container,'Neat output was duplicated or retained outside original bag');found=found+1
   end
   if instanceof(item,'InventoryContainer')and(item:getID()==ids.bags[1]or item:getID()==ids.bags[2])then scan(item:getItemContainer())end
  end
 end
 scan(root);assert(found==#outputIds,'Neat new output identity count differs')
 for _,id in ipairs(outputIds)do
  local item=root:getItemById(id)
  assert(item and item:getFullType()=='Base.WoodenStick2'and item:getContainer()==container and count(root,id)==1 and count(container,id)==1,
   'Neat exact native output was not routed once to the original bag')
  records[#records+1]={id=id,kind=item:getFullType(),sourceCount=1,rootCount=0,totalCount=1}
 end
 return {id=bag:getID(),kind=bag:getFullType(),worn=true,sourceToolId=ids.toolMeta[1].id,outputs=records}
end
function F.finish(run,player,ids,outputIds)
 local data=assert(run.output);local result=F.endpoint(player,ids,outputIds)
 assert(NC_OutputDestination==data.router and data.router.beginCraft==data.beginCraft and data.router.afterCraft==data.afterCraft
  and data.router.onTick==data.onTick,'Neat stock output router changed during execution')
 local selected=data.panel.outputDestination
 assert(selected==data.selection and selected.mode=='bag'and selected.bagId==result.id and selected.bagType==result.kind,
  'Neat native output preference changed during execution')
 assert(not data.panel._ncOutputCapture and not data.panel._ncOutputPending,'Neat output worker did not retire')
 return {routerSourceBound=true,routerUnchanged=true,selectionRetained=true,captureAbsent=true,pendingAbsent=true,
  transfers=data.transfers,endpoint=result}
end
return F
