require 'Farming/ISUI/ISFarmingMenu'
local C={}
local function water(case)return case=='farming-water'or case=='farming-water-control'end
local names={['farming-water']='onWater',['farming-water-control']='onWater',['farming-fertilize']='onFertilize',['farming-compost']='onCompost',
 ['farming-remove']='onShovel',['farming-cure-mildew']='onMildewCure',['farming-cure-flies']='onFliesCure'}
local bodies={['farming-water']='ISWaterPlantAction',['farming-water-control']='ISWaterPlantAction',['farming-fertilize']='ISFertilizeAction',['farming-compost']='ISFertilizeAction',
 ['farming-remove']='ISShovelAction',['farming-cure-mildew']='ISCurePlantAction',['farming-cure-flies']='ISCurePlantAction'}
local function find(menu,callback,water)
 local found
 for _,option in ipairs(menu.options)do
  if option.onSelect==callback and(not water or option.param1==1 and option.param2==water)then assert(not found,'duplicate exact farming menu option');found=option end
  if option.subOption then local nested=find(menu:getSubMenu(option.subOption),callback,water)
   if nested then assert(not found,'duplicate farming submenu option');found=nested end
  end
 end
 return found
end
local function setRestoration(p,object,enabled)
 local menu=ISContextMenu.get(p:getPlayerNum(),0,0)
 triggerEvent('OnFillWorldObjectContextMenu',p:getPlayerNum(),menu,{object},false)
 local found,source
 for _,option in ipairs(menu.options)do
  if option.target==p and option.param1==enabled and type(option.onSelect)=='function'then
   local path=getFilenameOfClosure(option.onSelect)
   if path and path:match('RestorationContext.lua$')then assert(not found,'duplicate restoration preference option');found,source=option,path end
  end
 end
 assert(found and not found.notAvailable,'real restoration character preference option missing')
 found.onSelect(found.target,found.param1)
 menu:hideAndChildren()
 assert(PZSurvivorToolkit.Settings.automaticRestoration(p)==enabled,'real restoration preference did not change')
 return source
end
function C.produce(s,evidence)
 local p,ids=s.player,s.ids;local input=assert(p:getInventory():getItemById(ids.inputId))
 local square=assert(getCell():getGridSquare(ids.farm.x,ids.farm.y,ids.farm.z))
 local plant=CFarmingSystem.instance:getLuaObjectOnSquare(square)
 if not plant or not plant:getIsoObject()then return false end
 assert(PZSurvivorToolkit.Settings.automaticRestoration(p),'farming bank requires enabled restoration before each case')
 if ids.case=='farming-water-control'then
  local source=setRestoration(p,plant:getIsoObject(),false)
  evidence.control={entrypoint='RestorationContext.setRestoration',source=source,before=true,during=PZSurvivorToolkit.Settings.automaticRestoration(p)}
 end
 local menu=ISContextMenu.get(p:getPlayerNum(),0,0)
 ISFarmingMenu.doFarmingMenu2(p:getPlayerNum(),menu,{plant:getIsoObject()},false)
 local name=names[ids.case];local callback=assert(ISFarmingMenu[name])
 local option=assert(find(menu,callback,water(ids.case)and input),'real farming menu exact callback missing')
 assert(not option.notAvailable,'native farming menu option unavailable')
 local source=getFilenameOfClosure(callback)
 local contract=PZSurvivorToolkit.ActionQueueFarmingRestoration
 if contract then local original=assert(contract.original(name,callback),'farming wrapper lost native callback');source=getFilenameOfClosure(original)end
 assert(source and source:match('ISFarmingMenu.lua$'),'farming callback has foreign source')
 option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4,option.param5,option.param6,option.param7,option.param8)
 menu:hideAndChildren()
 -- The selected native menu enables a repeated-tile cursor; retire only this
 -- fixture's cursor so the next case cannot inherit an active interaction.
 local cursor=ISFarmingMenu.cursor
 if cursor and cursor.character==p then getCell():setDrag(nil,p:getPlayerNum());ISFarmingMenu.cursor=nil end
 local body
 for _,action in ipairs(ISTimedActionQueue.getTimedActionQueue(p).queue)do
  if action.Type==bodies[ids.case]then assert(not body,'duplicate farming body');body=action end
 end
 assert(body and body.item==input,'native farming producer selected a same-type decoy')
 s.farmingBody=body
 return{producer='ISFarmingMenu.doFarmingMenu2/'..name,bodyType=bodies[ids.case],expectedBodyItemId=ids.inputId,
  selectedInputId=ids.inputId,menuSource=source,menuExact=true,pocketWater=water(ids.case)}
end
function C.tick(s,evidence)
 if s.ids.case=='farming-water-control'then assert(PZSurvivorToolkit.Settings.automaticRestoration(s.player)==false,'water control preference changed during native action')end
end
function C.done(s,evidence)
 if s.ids.case=='farming-water-control'then
  C.tick(s,evidence)
  local at=s.ids.farm;local plant=assert(CFarmingSystem.instance:getLuaObjectAt(at.x,at.y,at.z))
  setRestoration(s.player,assert(plant:getIsoObject()),true)
  evidence.control.after=PZSurvivorToolkit.Settings.automaticRestoration(s.player)
 end
end
function C.diagnostics(s)
 local body=s.farmingBody
 return body and{type=body.Type,uses=body.uses or false,usesUsed=body.usesUsed or false,maxTime=body.maxTime}or false
end
return C
