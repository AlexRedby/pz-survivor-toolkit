local M={}
function M.destination(origin)
    local queue={{square=origin,depth=0}}
    local seen={[origin:getX()..':'..origin:getY()]=true}
    local cursor=1
    while cursor<=#queue do
        local node=queue[cursor];cursor=cursor+1
        if node.depth>=3 then return node.square end
        for _,direction in ipairs({{-1,0},{1,0},{0,-1},{0,1}})do
            local x,y=node.square:getX()+direction[1],node.square:getY()+direction[2]
            local key=x..':'..y
            if not seen[key]then
                seen[key]=true
                local square=getCell():getGridSquare(x,y,origin:getZ())
                if square and square:TreatAsSolidFloor()and square:isFree(false)
                        and not node.square:isBlockedTo(square)then
                    queue[#queue+1]={square=square,depth=node.depth+1}
                end
            end
        end
    end
    error('no connected native walking destination')
end
return M
