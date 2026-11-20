local F={}
local function id(item)return item and item:getID()or false end
local function worn(player)
 local result={};local items=player:getWornItems()
 for i=0,items:size()-1 do local entry=items:get(i);result[tostring(entry:getLocation())]=id(entry:getItem())end
 return result
end
function F.prepare(player,case,previous)
 if previous then
  local items=player:getInventory():getItems()
  for i=items:size()-1,0,-1 do local item=items:get(i)
   if item:getID()==previous.resultId then
    local location=item:getBodyLocation()
    player:removeWornItem(item,false);sendClothing(player,location,nil);player:getInventory():Remove(item);sendRemoveItemFromContainer(player:getInventory(),item)
   end
  end
 end
 local item=assert(player:getInventory():AddItem('Base.Jacket_WhiteTINT'));item:setCondition(7);item:setFavorite(true);item:setWetness(30)
 sendAddItemToContainer(player:getInventory(),item)
 player:setWornItem(item:getBodyLocation(),item);sendClothing(player,item:getBodyLocation(),item)
 return {player=player,old=item,ids={case=case,id=item:getID(),fullType=item:getFullType(),location=tostring(item:getBodyLocation()),
  condition=item:getCondition(),favorite=item:isFavorite(),wetness=item:getWetness(),primary=id(player:getPrimaryHandItem()),secondary=id(player:getSecondaryHandItem()),worn=worn(player)}}
end
function F.snapshot(player,ids)
 local root=player:getInventory();local found,count
 count=0
 local items=root:getItems()
 for i=0,items:size()-1 do local item=items:get(i)
  if item:getFullType()=='Base.Jacket_WhiteTINTOPEN'and item:isFavorite()then found=item;count=count+1 end
 end
 if not found or count~=1 then return end
 local old=root:getItemById(ids.id)
 local liveWorn=worn(player)
 local newLocation=tostring(found:getBodyLocation())
 if old or found:getID()==ids.id or newLocation~='spnopencloth:jacket_open' or liveWorn[newLocation]~=found:getID()
  or liveWorn[ids.location]~=nil or found:getCondition()~=ids.condition or found:isFavorite()~=ids.favorite
  or id(player:getPrimaryHandItem())~=ids.primary or id(player:getSecondaryHandItem())~=ids.secondary then return end
 for slot,value in pairs(ids.worn)do if slot~=ids.location and liveWorn[slot]~=value then return end end
 for slot,value in pairs(liveWorn)do if slot~=newLocation and ids.worn[slot]~=value then return end end
 return {case=ids.case,oldId=ids.id,id=found:getID(),fullType=found:getFullType(),location=newLocation,oldAbsent=true,
  condition=found:getCondition(),favorite=found:isFavorite(),wetness=found:getWetness(),primary=id(player:getPrimaryHandItem()),
  secondary=id(player:getSecondaryHandItem()),worn=liveWorn}
end
return F
