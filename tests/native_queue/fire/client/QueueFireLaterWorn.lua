-- Native inventory menu requests admitted during the exact paid fire body.
local M={}
local function row(a)return{type=a.Type,item=a.item and a.item:getID()or false,ref=tostring(a)}end
function M.admit(s,p,F,spec)
 local q=ISTimedActionQueue.getTimedActionQueue(p);local queue=q.queue;local prefix,order={},{}
 local bodyIndex,readerIndex=0,0
 for n,a in ipairs(queue)do prefix[n]=a;order[n]=row(a);if a==s.body then bodyIndex=n elseif a==s.tail then readerIndex=n end end
 assert(q.current==s.body and s.body.action and s.body:isStarted()and s.body:getJobDelta()>0 and s.body:getJobDelta()<1,
  'later worn choice requires exact native body progress')
 assert(bodyIndex>0 and readerIndex==#queue and readerIndex>bodyIndex and not s.tail.action,'later worn choice requires unallocated independent reader')
 for n=bodyIndex+1,readerIndex-1 do assert(prefix[n].toolkitQueueOperation==s.body.toolkitQueueOperation,'foreign work before independent reader')end
 local before=F.snapshot(p,s.ids);local root=p:getInventory();local ids=s.ids
 local destination=false
 if spec.laterTransfer then
  local tool=assert(F.find(root,ids.tool));local bag=assert(F.find(root,ids.destination));local dest=bag:getItemContainer()
  local available=ISInventoryPaneContextMenu.getContainers(p):contains(dest)
  assert(bag:getContainer()==root and p:getWornItems():contains(bag)and available and dest:isItemAllowed(tool)and dest:hasRoomFor(p,tool)and dest:getItems():isEmpty(),
   'later exact transfer requires available carried destination with capacity')
  destination={id=ids.destination,available=true,allowed=true,room=true,empty=true,root=true,worn=true}
  ISInventoryPaneContextMenu.onMoveItemsTo({tool},dest,p:getPlayerNum())
  s.manualUnequip=queue[#prefix+1];s.explicit=queue[#prefix+2]
  assert(#queue==#prefix+2 and s.manualUnequip.Type=='ISUnequipAction'and s.manualUnequip.item==tool and not s.manualUnequip.action,
   'stock transfer must retain exact manual Unequip')
  assert(s.explicit.Type=='ISInventoryTransferAction'and s.explicit.item==tool and s.explicit.srcContainer==root and s.explicit.destContainer==dest and not s.explicit.action,
   'stock transfer exact item/source/destination differs')
 else
  local choice=assert(F.find(root,ids.choice))
  ISInventoryPaneContextMenu.onWearItems({choice},p:getPlayerNum())
  s.explicit=queue[#prefix+1]
  assert(#queue==#prefix+1 and s.explicit.Type=='ISWearClothing'and s.explicit.item==choice and not s.explicit.action,'stock later exact Wear admission differs')
 end
 for n,a in ipairs(prefix)do assert(queue[n]==a,'later worn request changed admitted prefix')end
 local afterOrder={};for n,a in ipairs(queue)do afterOrder[n]=row(a)end
 local after=F.snapshot(p,ids);assert(F.same(before,after),'later worn admission changed physical state')
 s.wornIntent={source=spec.laterTransfer and'ISInventoryPaneContextMenu.onMoveItemsTo'or'ISInventoryPaneContextMenu.onWearItems',
  bodyDelta=s.body:getJobDelta(),bodyNative=true,bodyIndex=bodyIndex,readerIndex=readerIndex,exactPrefixRetained=true,
  readerUnallocated=true,explicitUnallocated=true,selected=spec.laterTransfer and ids.tool or ids.choice,
  queueBefore=order,queueAfter=afterOrder,snapshot=before,afterSnapshot=after,destination=destination}
end
function M.observe(s,p,F,spec,current)
 if current==s.manualUnequip and current and current.action and current:isStarted()and current:getJobDelta()>0 then
  assert(s.tailProgress and not s.explicit.action,'manual Unequip ran before independent reader or after transfer');s.manualUnequipProgress=true
  if not s.manualUnequipSnapshot then s.manualUnequipSnapshot=F.snapshot(p,s.ids)end
 end
 if current==s.explicit and current and current.action and current:isStarted()and current:getJobDelta()>0 then
  local book=assert(F.find(p:getInventory(),s.ids.book))
  assert(s.tailProgress and book:getAlreadyReadPages()==book:getNumberOfPages(),'later worn explicit action ran before independent reader completed')
  assert(not spec.laterTransfer or s.manualUnequipProgress,'transfer skipped actual original manual Unequip')
  s.explicitProgress=true;if not s.explicitSnapshot then s.explicitSnapshot=F.snapshot(p,s.ids)end
 end
end
function M.result(s,spec)
 assert(s.wornIntent and s.explicitProgress,'later worn request or native progress absent')
 return{intent=s.wornIntent,explicitProgress=true,readerCompletedBeforeExplicit=true,
  manualUnequipProgress=s.manualUnequipProgress==true,manualUnequipSnapshot=s.manualUnequipSnapshot or false,explicitSnapshot=s.explicitSnapshot}
end
return M
