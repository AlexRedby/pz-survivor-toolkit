-- Read-only receipts from the existing public observer and real Host transport.
local Can={}
function Can.install(F,current,raw)
 local receipts=assert(PZSurvivorToolkit.RecipeOutputReceipts)
 local original=assert(receipts.onCreated)
 local function copy(args)
  local row={consumed={},outputs={}}
  for k,v in pairs(args)do if type(v)=='string'or type(v)=='number'or type(v)=='boolean'then row[k]=v end end
  for _,entry in ipairs(args.consumed or{})do row.consumed[#row.consumed+1]={id=entry.id,fullType=entry.fullType}end
  for _,entry in ipairs(args.outputs or{})do row.outputs[#row.outputs+1]={id=entry.id,fullType=entry.fullType}end
  table.sort(row.consumed,function(a,b)return a.id<b.id end);table.sort(row.outputs,function(a,b)return a.id<b.id end)
  return row
 end
 local rootSeen={}
 local function appearance(state,id,boundary)
  local player=getPlayer();local root=player:getInventory();local held=root:getItemWithID(id);local item=F.find(player,id)
  local texture=item and item:getTexture();local noLabel=item and item:getModData().NoLabel
  return{id=id,boundary=boundary,at=getTimestampMs(),rootPresent=held~=nil and held:getContainer()==root,
   present=item~=nil,location=item and F.location(state,item:getContainer())or false,fullType=item and item:getFullType()or false,
   texture=texture and texture:getName()or false,noLabelType=type(noLabel),noLabelValue=noLabel~=nil and noLabel or false}
 end
 local function observe(action,args,source)
  local phase,ids,state,evidence,body=current()
  if phase~='running'or not ids or not ids.can or not evidence then return end
  local row=copy(args);row.source=source
  if action then row.bodySame=action==body;row.actorOnlineID=action.character:getOnlineID()end
  evidence.canReceipts[#evidence.canReceipts+1]=row
  raw('CAN_NATIVE_CREATED',{case=ids.case,receipt=row,foodAges=F.canDetails(state)})
 end
 local function pack(...)return{n=select('#',...),...}end
 receipts.onCreated=function(action,args)
  -- Keep the original production consumer and return values; never replay it.
  local result=pack(original(action,args));pcall(observe,action,args,'RecipeOutputReceipts.onCreated')
  return unpack(result,1,result.n)
 end
 Events.OnServerCommand.Add(function(module,command,args)
  if module=='PZSurvivorToolkitRecipes'and command=='Created'then
   observe(nil,args,'PZSurvivorToolkitRecipes/Created')
  elseif module=='recipe'and(command=='OpenMysteryCan'or command=='OpenDentedCan')then
   local phase,ids,state,evidence=current()
   if phase~='running'or not ids or not ids.can then return end
   local row=appearance(state,args.itemId,'native-recipe-command-observer')
   row.module=module;row.command=command;row.modelName=args.modelName or false
   evidence.presentationTrace.commands[#evidence.presentationTrace.commands+1]=row
   raw('CAN_PRESENTATION_COMMAND',{case=ids.case,observation=row})
  end
 end)
 function Can.begin(evidence,ids)
  local _,_,state=current()
  evidence.canReceipts={};evidence.actorOnlineID=getPlayer():getOnlineID()
  rootSeen={};evidence.presentationTrace={commands={},roots={},after={}}
  evidence.decoyPresentationBefore=F.canPresentation(state,ids.decoyIds)
  local recipe=getScriptManager():getCraftRecipe(ids.recipe);local lines=recipe:getScriptLines()
  for n=0,lines:size()-1 do for key,value in lines:get(n):gmatch('([%w_]+)%s*[:=]%s*([%w_%.]+)')do
   if key:lower()=='oncreate'then evidence.declaredCallback=value end
  end end
  assert(evidence.declaredCallback==ids.nativeCallback,'stock can callback declaration differs')
  if ids.canKnife then
   local object=assert(F.canSurfaceObject(ids));local logic=HandcraftLogic.new(getPlayer(),nil,nil)
   local selected=logic:findCraftSurface(getPlayer(),2)
   assert(selected==object and getPlayer():canUseAsGenericCraftingSurface(object),'normal native can surface selection differs')
   evidence.surfaceAtDispatch=F.canSurfaceState(state)
  end
 end
 function Can.poll(evidence,ids,state)
  if evidence.injected and not evidence.injectedPresentationBefore then
   local icons=F.canPresentation(state,{evidence.injected.id})
   if icons[1].texture then evidence.injectedPresentationBefore=icons end
  end
  local selected={}
  for _,receipt in ipairs(evidence.canReceipts)do for _,item in ipairs(receipt.outputs)do selected[item.id]=true end end
  for _,command in ipairs(evidence.presentationTrace.commands)do selected[command.id]=true end
  for id in pairs(selected)do
   if not rootSeen[id]then
    local row=appearance(state,id,'first-observed-root')
    if row.rootPresent then rootSeen[id]=true;evidence.presentationTrace.roots[#evidence.presentationTrace.roots+1]=row;raw('CAN_PRESENTATION_ROOT',{case=ids.case,observation=row})end
   end
  end
 end
 function Can.afterProduce(evidence,body,ids)
  if ids.canKnife then evidence.bodySurfaceSame=body.isoObject==F.canSurfaceObject(ids);assert(evidence.bodySurfaceSame,'actual handcraft did not select the owned native surface')end
 end
 function Can.finish(evidence,body)
  local _,_,state=current()
  local _,ids=current()
  evidence.nativeCreatedSource=#evidence.canReceipts==1 and evidence.canReceipts[1].source or false;evidence.nativeCreatedIds={};evidence.recipeDataCreatedIds={}
  for _,entry in ipairs(#evidence.canReceipts==1 and evidence.canReceipts[1].outputs or{})do evidence.nativeCreatedIds[#evidence.nativeCreatedIds+1]=entry.id end
  if ids.option==false then
   evidence.nativeCreatedSource='recipe/OpenMysteryCan'
   for _,command in ipairs(evidence.presentationTrace.commands)do
    if command.command=='OpenMysteryCan'then evidence.nativeCreatedIds[#evidence.nativeCreatedIds+1]=command.id end
   end
  end
  local created=body.logic:getRecipeData():getAllCreatedItems()
  for n=0,created:size()-1 do evidence.recipeDataCreatedIds[#evidence.recipeDataCreatedIds+1]=created:get(n):getID()end
  table.sort(evidence.nativeCreatedIds);table.sort(evidence.recipeDataCreatedIds)
  evidence.outputPresentation=F.canPresentation(state,evidence.nativeCreatedIds)
  evidence.decoyPresentationAfter=F.canPresentation(state,ids.decoyIds)
  evidence.injectedPresentationAfter=F.canPresentation(state,{evidence.injected.id})
  for _,id in ipairs(evidence.nativeCreatedIds)do evidence.presentationTrace.after[#evidence.presentationTrace.after+1]=appearance(state,id,'after-native-queue-idle')end
  if state.ids.canKnife then evidence.surfaceAtIdle=F.canSurfaceState(state)end
 end
end
return Can
