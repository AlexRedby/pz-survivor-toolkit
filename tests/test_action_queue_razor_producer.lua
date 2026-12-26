if not NativeActionRoot then return end
local function read(path)
 if NativeReadText then return NativeReadText(path):gsub('\r','')end
 local f=assert(io.open(path));local s=f:read('*a');f:close();return s:gsub('\r','')
end
local function fixture(change)
 local f=assert(loadfile(ProjectRoot..'/tests/support/action_queue_native.lua'))()
 f.native('shared/TimedActions/ISEquipWeaponAction.lua');f.native('shared/TimedActions/ISTrimBeard.lua')
 f.native('shared/TimedActions/ISInventoryTransferUtil.lua');f.native('shared/luautils.lua')
 local belt=change=='belt' or change=='belt-extra' or change=='belt-occupied' or change=='belt-two-hands'
 local actor,tool=f.player,f.item(belt and 'Base.Scissors' or 'Base.Razor')
 actor.class='IsoPlayer';actor.isLocalPlayer=function()return true end
 actor.getPrimaryHandItem=function()return actor.primary end
 actor.hasTrait=function()return false end;actor.isWearingAwkwardGloves=function()return false end
 CharacterTrait={DEXTROUS={},ALL_THUMBS={}};ItemTag={RAZOR={},SCISSORS={}}
 isClient=function()return false end;isServer=function()return false end
 getTimestampMs=function()return 1 end;getPlayerHotbar=function()return nil end
 local function container()
  return {getType=function()return'inventory'end,getParent=function()end,
   isInCharacterInventory=function()return true end,isVehicleSeat=function()return false end}
 end
 local root,bag=container(),container();actor.inventory=root
 tool.container=belt and root or bag;tool.getContainer=function()return tool.container end
 tool.isBroken=function()return false end;tool.hasTag=function(_,tag)return tag==(belt and ItemTag.SCISSORS or ItemTag.RAZOR) end
 tool.getType=function()return belt and 'Scissors' or 'Razor'end;tool.getActualWeight=function()return .1 end
 tool.isFavorite=function()return false end;tool.isHumanCorpse=function()return false end
 tool.isRequiresEquippedBothHands=function()return false end;tool.getName=function()return'Razor'end
 root.getFirstEvalRecurse=function(_,predicate)return predicate(tool)and tool or nil end
 local function ranges(relative,spans)
  local source=read(NativeActionRoot..'/'..relative);local parts,at={},1
  for _,span in ipairs(spans)do
   local a=assert(source:find(span[1],at,true));local b=assert(source:find(span[2],a+#span[1],true))
   parts[#parts+1]=source:sub(at,a-1):gsub('[^\n]','')..source:sub(a,b-1);at=b
  end
  return assert(loadstring(table.concat(parts),'@'..relative))()
 end
 if belt then
  local slotType,model='SmallBeltLeft','Belt Left Screwdriver'
  ISHotbar={}
  ranges('client/Hotbar/ISHotbar.lua',{{'function ISHotbar:setAttachAnim','function ISHotbar:removeItem'},
   {'function ISHotbar:isItemAttached','function ISHotbar:attachItem'}})
  ranges('client/ISUI/PlayerData/ISPlayerData.lua',{{'function getPlayerHotbar','function getPlayerInfoPanel'}})
  local slot={slotType=slotType,def={name=slotType,type=slotType,animset='belt',attachments={Screwdriver=model}}}
  local hotbar=setmetatable({chr=actor,availableSlot={[2]=slot},attachedItems={[2]=tool}},{__index=ISHotbar})
  getPlayerData=function()return {playerHotbar=hotbar}end
  tool.getAttachedSlot=function()return 2 end
  tool.getAttachedSlotType=function()return slotType end
  tool.getAttachedToModel=function()return model end
  tool.getAttachmentType=function()return 'Screwdriver' end
  tool.canBeActivated=function()return false end
  tool.isForceDropHeavyItem=function()return false end
  tool.getIsCraftingConsumed=function()return false end
  tool.isTwoHandWeapon=function()return false end
  local className,instance=getClassSimpleName,instanceof
  getClassSimpleName=function(value)if value==tool then return 'HandWeapon' end;return className(value)end
  instanceof=function(value,name)return value==tool and name=='HandWeapon' or instance(value,name)end
  root.getItemById=function(_,id)return tool:getID()==id and tool or nil end
  local occupant=change=='belt-occupied' and f.item('Base.Screwdriver') or tool
  actor.getAttachedItem=function(_,key)return key==model and occupant or nil end
  actor.isEquippedClothing=function()return false end
  actor.getSecondaryHandItem=function()end
  actor.getMoodles=function()return {getMoodleLevel=function()return 0 end}end
  actor.getTimedActionTimeModifier=function()return 1 end
  MoodleType={UNHAPPY={},DRUNK={}}
 end
 ISCharacterScreen={};ISWorldObjectContextMenu={}
 ranges('client/XpSystem/ISUI/ISCharacterScreen.lua',{{'local function predicateRazor','local function predicateDoHairdo'},
  {'ISCharacterScreen.onTrimBeard = function','ISCharacterScreen.onCutHair = function'}})
 ranges('client/ISUI/ISWorldObjectContextMenu.lua',{{'function ISWorldObjectContextMenu.transferIfNeeded','ISWorldObjectContextMenu.equip2 = function'}})
 getFirstLineOfClosure=NativeFirstLineOfClosure or function(cb)
  local first;for line in pairs(debug.getinfo(cb,'L').activelines or {})do if not first or line<first then first=line end end
  return first or debug.getinfo(cb,'S').linedefined
 end
 getFilenameOfClosure=NativeFilenameOfClosure or function(cb)return debug.getinfo(cb,'S').source:gsub('^@','')end
 getGameFilesInput=function(path)
  local source=read(NativeActionRoot..'/'..path:gsub('^media/lua/',''));local at=1
  if change=='source'then source=source..'-- modified\n'end
  return {close=function()end,readLine=function()
   if at>#source then return end
   local b=source:find('\n',at,true)or #source+1;local s=source:sub(at,b-1);at=b+1;return s
  end}
 end
 getModFileReader=function(_,path)
  local source=read(ProjectRoot..'/PZSurvivorToolkit/42/'..path);local at=1
  if change=='operation-source'then source=source..'-- modified\n'end
  return {close=function()end,readLine=function()
   if at>#source then return end
   local b=source:find('\n',at,true)or #source+1;local line=source:sub(at,b-1);at=b+1;return line
  end}
 end
 local diagnostics=assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/shared/PZSurvivorToolkit/CompatibilityDiagnostics.lua'))()
 local operations={};PZSurvivorToolkit.ActionQueueOperations=operations
 local operationSource=read(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueOperations.lua')
 local fragments,at={},1
 for _,span in ipairs({{'local function pack(', 'function Operations.run('},
  {'function Operations.producer(', '\nlocal function stamp('}})do
  local a=assert(operationSource:find(span[1],at,true));local b=assert(operationSource:find(span[2],a+#span[1],true))
  fragments[#fragments+1]=operationSource:sub(at,a-1):gsub('[^\n]','')..operationSource:sub(a,b-1);at=b
 end
 local run=assert(loadstring('local Operations,scope,titleScope,producerScope,completionScope,continuationScope=...;'..
  table.concat(fragments)..'\nreturn run','@ActionQueueOperations.lua'))(operations)
 local enabled=true;local seen,finished={},{}
 PZSurvivorToolkit.ActionQueueRazorRestoration={enabled=function()return enabled end}
 local consumer=PZSurvivorToolkit.ActionQueueRazorRestoration
 local beltTools=f.project('ActionQueueBeltTool')
 local baseRequire=require
 require=function(module)
  if module=='PZSurvivorToolkit/ActionQueueBeltTool' then return beltTools end
  if module=='PZSurvivorToolkit/CompatibilityDiagnostics'then return diagnostics end
  return baseRequire(module)
 end
 local producer=f.project('ActionQueueRazorProducer')
 assert(producer.dispatch==nil and not producer.bind(function()end),'a public foreign runner acquired dispatch authority')
 local dispatcher=producer.bind(run)
 if change=='operation-source'then assert(not dispatcher,'changed Operations source acquired dispatch')
 else assert(dispatcher,'real private Operations runner did not bind')end
 assert(not producer.bind(run),'a second caller replaced the installed private runner')
 consumer.observe=function(episode,action)
  assert(producer.owns(episode));seen[#seen+1]=action
  assert(episode.tool==tool and episode.actor==actor)
 end
 consumer.finish=function(episode)
  assert(producer.owns(episode)and episode.source());finished[#finished+1]=episode
  if episode.sharedUse then
   assert(episode.pickup==nil and episode.equip==nil and episode.body.item==tool)
  elseif belt then
   assert(episode.pickup==nil and episode.equip==seen[1]and episode.body==seen[2])
  else
   assert(episode.pickup==seen[1]and episode.equip==seen[2]and episode.body==seen[3])
  end
 end
 local callback=ISCharacterScreen.onTrimBeard
 local record={owner=ISCharacterScreen,method='onTrimBeard',callback=callback}
 local queued={};local token={}
 ISTimedActionQueue.add=function(action)
  if action.Type=='ISEquipWeaponAction' then
   if change=='belt-two-hands' then action.twoHands=true end
   if change=='secondary' then action.primary=false end
  end
  action.toolkitQueueOperation=token;queued[#queued+1]=action;producer.observe(action)
 end
 local wrapper=function(...)
  if dispatcher then return dispatcher(run,token,record,callback,...)end
  return run(token,record,callback,...)
 end
 record.wrapper=wrapper;ISCharacterScreen.onTrimBeard=wrapper
 if change=='metadata-throws'then getFirstLineOfClosure=function()error('metadata unavailable')end
 elseif change=='observer-throws'then consumer.observe=function()error('observer failed')end
 elseif change=='disabled'then enabled=false
 elseif change=='root'then tool.container=root
 elseif change=='held'then actor.primary=tool;tool.container=root
 elseif change=='helper'then ISWorldObjectContextMenu.equip=function()end
 elseif change=='extra' or change=='belt-extra'then
  local prior=ISTimedActionQueue.add
  ISTimedActionQueue.add=function(action)prior(action);if action.Type=='ISTrimBeard'then prior({Type='Unknown',character=actor})end end
 end
 wrapper(actor,'Moustache')
 if change=='operation-source'then
  local rows=diagnostics.snapshot();assert(#rows==1 and rows[1].feature=='grooming'and rows[1].phase=='bind'and rows[1].reason=='source-unverified')
  assert(not producer.bind(run)and #diagnostics.snapshot()==1 and #queued==3 and #finished==0,'failed bind replayed native work or diagnostics')
 end
 if change=='source'then
  local rows=diagnostics.snapshot();assert(#rows==1 and rows[1].feature=='grooming'and rows[1].phase=='producer'and rows[1].reason=='source-unverified')
  wrapper(actor,'Moustache');assert(#diagnostics.snapshot()==1 and #finished==0,'failed grooming source retried an effect or duplicated diagnostics')
  assert(#queued==6,'rejected source changed or replayed native grooming work')
 end
 return producer,finished,seen,queued,function()ISWorldObjectContextMenu.equip=function()end end,beltTools
end
local producer,finished,seen,queued,revoke=fixture()
assert(#finished==1 and #seen==3 and #queued==3,'native menu/equip/transfer/trim chain was not qualified')
assert(queued[1].Type=='ISInventoryTransferAction'and queued[2].Type=='ISEquipWeaponAction'and queued[3].Type=='ISTrimBeard')
assert(not producer.owns(finished[1])and finished[1].source(),'synchronous ownership leaked or lasting source lease expired')
revoke();assert(not finished[1].source(),'replaced native equip helper retained lasting source lease')
local _,beltFinished,beltSeen,beltNative,_,beltTools=fixture('belt')
assert(#beltNative==2 and beltNative[1].Type=='ISEquipWeaponAction' and beltNative[1].fromHotbar
 and beltNative[2].Type=='ISTrimBeard','native belt grooming must equip and trim without a transfer')
assert(#beltFinished==1 and #beltSeen==2 and beltFinished[1].source(),'belt producer did not qualify the native pair')
local episode=beltFinished[1]
local tool,actor=episode.tool,episode.actor
local bar=episode.equip.hotbar
bar.attachedItems[2]=nil
tool.getAttachedSlot=function()return -1 end
tool.getAttachedSlotType=function()return '' end
tool.getAttachedToModel=function()return '' end
assert(beltTools.current(actor,tool).detached and not beltTools.capture(actor,tool),
 'native cleared wire strings must release hands without acquiring an attachment')
tool.getAttachedToModel=function()return 'Belt Left Screwdriver' end
assert(not beltTools.current(actor,tool),'a stale slot model must not qualify as detached')
local _,heldUses,heldPreparations,heldNative=fixture('held')
assert(#heldUses==1 and heldUses[1].sharedUse and heldUses[1].body==heldNative[1] and #heldPreparations==0,
 'using a held tool creates no new pickup or equipment observation')
for _,case in ipairs({'disabled','root','helper','source','operation-source','extra','secondary','belt-extra','belt-occupied','belt-two-hands','metadata-throws','observer-throws'})do
 local _,done,_,native=fixture(case)
 assert(#done==0,'unsupported producer earned finish: '..case)
 assert(#native>=1,'fallback lost native work: '..case)
end
print('PASS actual native bag and belt grooming producers, exact slot occupancy, private scope, source revocation and fallback')
