-- Physical teardown belongs to the disposable fixture, after gameplay verification.
local F=require 'QueueWringClothing'
local token=assert(require('QueuePreflightConfig').token)
local Cleanup={}

local function manifest(ids)
 local owned,clothes={},{}
 local function add(id)
  assert(type(id)=='number'and not owned[id],'duplicate cleanup identity')
  owned[id]=true
 end
 for _,name in ipairs(F.namesFor(ids))do
  local id=ids.items[name].id
  add(id);clothes[name]=id
 end
 if ids.source.bag then add(ids.source.bag)end
 if ids.capacityProfile then for _,row in ipairs(ids.capacityProfile.items)do add(row.id)end end
 return owned,clothes
end

local function absent(container,owned,seen)
 assert(not seen[container],'aliased inventory during wring cleanup')
 seen[container]=true
 local items=container:getItems()
 for i=0,items:size()-1 do
  local item=items:get(i)
  if owned[item:getID()]then return false end
  if instanceof(item,'InventoryContainer')and not absent(item:getItemContainer(),owned,seen)then return false end
 end
 return true
end

local function clearSquare(square,owned)
 if not square then return false end
 local items=square:getWorldObjects()
 for i=0,items:size()-1 do
  local item=items:get(i):getItem()
  if item and (owned[item:getID()]or instanceof(item,'InventoryContainer')
    and not absent(item:getItemContainer(),owned,{}))then return false end
 end
 return true
end

function Cleanup.observe(s,before,ordinal)
 local player=s.player
 if not F.equipmentMatches(player,before)then return end
 local owned,clothes=manifest(s.ids)
 for _,hand in ipairs({'primary','secondary'})do
  if before[hand]and owned[before[hand].id]then return end
 end
 for _,entry in ipairs(before.worn)do if owned[entry.id]then return end end
 if not absent(player:getInventory(),owned,{})then return end
 local attached=player:getAttachedItems()
 for i=0,attached:size()-1 do if owned[attached:get(i):getItem():getID()]then return end end
 for name in pairs(clothes)do if s.items[name]:getWorldItem()then return end end
 if s.bag and s.bag:getWorldItem()then return end
 if not clearSquare(player:getSquare(),owned)then return end
 if s.shelf then
  local pos=s.ids.source.world
  local square=getCell():getGridSquare(pos.x,pos.y,pos.z)
  if not clearSquare(square,owned)or square:getObjects():contains(s.shelf)or square:getSpecialObjects():contains(s.shelf)then return end
 end
 return {case=s.ids.case,ordinal=ordinal,token=token,clothes=clothes,source=s.ids.source,
  before=before,after=F.equipment(player)}
end

function Cleanup.dispose(s,ordinal)
 assert(not s.disposing,'wring cleanup already attempted')
 local owned=manifest(s.ids)
 if s.source~=s.player:getInventory()then
  local items=s.source:getItems()
  for i=0,items:size()-1 do
   assert(owned[items:get(i):getID()],'foreign item in wring fixture source')
  end
 end
 -- World removal addresses a mutable square index. Never resend after an uncertain result.
 s.disposing=true
 F.dispose(s)
 local receipt=assert(Cleanup.observe(s,s.before,ordinal),'authority cleanup did not restore equipment or remove fixture items')
 if s.ids.capacityProfile then
  receipt.profile=require('QueueWringCapacityProfile').cleanupProof(s)
 end
 return receipt
end

function Cleanup.blocked(s)
 local owned=manifest(s.ids)
 for _,entry in ipairs(PZSurvivorToolkit.ActionQueueSettlement.blockedReturns(s.player))do
  if owned[entry.itemId]then return true end
 end
 return false
end

return Cleanup
