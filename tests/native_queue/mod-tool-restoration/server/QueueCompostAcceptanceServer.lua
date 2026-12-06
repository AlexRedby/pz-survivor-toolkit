-- Hold only the real paid action's exact result message. Native effects and
-- inventory replication run unchanged; release requires a client root witness.
local D={}
local held
function D.install(state,config,raw)
 if not config.options.compost_confirmation_delay or state.ids.case~='compost'then return end
 assert(not held or held.released,'previous compost intervention was not released')
 local original=sendServerCommand
 local H={state=state,original=original};held=H
 H.wrapper=function(...)
  local player,module,command,args=...
  if player~=state.player or module~='PZSurvivorToolkitCompost'or command~='Collected'then
   return original(...)
  end
  assert(not H.row and args.input==state.ids.inputId and args.actor==player:getOnlineID(),'foreign/duplicate collect-compost result')
  local root=player:getInventory();local output=root:getItemById(args.output)
  assert(not root:getItemById(args.input)and output and output:getFullType()=='Base.CompostBag'
   and output:getContainer()==root and player:getPrimaryHandItem()==output,'held compost result lacks actual native replacement')
  H.result=args
  H.row={case=state.ids.case,inputId=args.input,outputId=args.output,actor=args.actor,
   capturedAt=getTimestampMs(),container='root',nativeCompleteSource=getFilenameOfClosure(ISGetCompost.complete)}
  raw('COMPOST_HELD',H.row);original(player,'ModToolRestorationTest','CompostHeld',H.row)
 end
 sendServerCommand=H.wrapper
end
function D.observe(player,args)
 local H=assert(held);local r=assert(H.row)
 assert(player==H.state.player and not H.observed and not H.released and args.case=='compost'
  and args.inputId==r.inputId and args.outputId==r.outputId and args.container=='root'
  and args.tailStarted==false and args.nativeCompleted==true,'delayed compost observation differs')
 H.observed=args
end
function D.poll(raw)
 local H=held;if not H or not H.row or H.released then return end
 assert(sendServerCommand==H.wrapper,'foreign compost send binding changed')
 local elapsed=getTimestampMs()-H.row.capturedAt
 assert(elapsed<25000,'compost confirmation observer timeout')
 if not H.observed or elapsed<1000 then return end
 local root=H.state.player:getInventory();local output=root:getItemById(H.row.outputId)
 assert(not root:getItemById(H.row.inputId)and output and output:getContainer()==root
  and output:getFullType()=='Base.CompostBag','authoritative compost moved before held confirmation')
 sendServerCommand=H.original
 H.original(H.state.player,'PZSurvivorToolkitCompost','Collected',H.result);H.released=true
 local row={case='compost',inputId=H.row.inputId,outputId=H.row.outputId,actor=H.row.actor,
  capturedAt=H.row.capturedAt,releasedAt=getTimestampMs(),bindingRestored=sendServerCommand==H.original,observed=H.observed}
 raw('COMPOST_RELEASED',row);H.original(H.state.player,'ModToolRestorationTest','CompostReleased',row)
end
function D.cleanup()
 local H=held
 if H and not H.released then
  sendServerCommand=H.original
  if H.result then H.original(H.state.player,'PZSurvivorToolkitCompost','Collected',H.result)end
 end
 held=nil
end
return D
