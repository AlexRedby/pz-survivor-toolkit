local Soap = {}

local function facts(item)
    return {id=item:getID(), kind=item:getFullType(), uses=item:getCurrentUses()}
end

local function exact(item, expected)
    return item and item:getID()==expected.id and item:getFullType()==expected.kind
        and item:getCurrentUses()==expected.uses
end

function Soap.actionList(action, state, first, reserve)
    assert(action.Type=='WMI_WashYourself' and getmetatable(action)==WMI_WashYourself
        and action.character==state.player and action.sink==state.sink and action.waterLimit==state.ids.requiredWater,
        'foreign body soap action')
    local list=assert(action.soaps)
    assert(list:size()==2 and exact(list:get(0),first) and exact(list:get(1),reserve),
        'native body did not capture the replacement soap and reserve in order')
    return list
end

function Soap.observeStart(state, action)
    assert(state.ids.bodySoapTransition and state.bodySoapMenu and not state.soapBodyAction,
        'missing menu rotation or duplicate authority body start')
    local issued=state.bodySoapMenu.issued
    local list=Soap.actionList(action,state,issued[1],issued[2])
    assert(list:get(0)==state.root:getItemWithID(issued[1].id) and list:get(1)==state.root:getItemWithID(issued[2].id),
        'authority body captured a detached soap')
    state.soapBodyAction=action
    state.soapBodyList=list
    state.soapReserve=list:get(1)
end

function Soap.change(state, stage, id)
    local meta, actor, root=state.ids,state.player,state.root
    assert(meta.bodySoapTransition==true and actor:getInventory()==root,'unsupported body soap transition')
    local running=stage=='running'
    assert(running and state.bodySoapMenu and not state.bodySoapRunning
        or stage=='menu' and not state.bodySoapMenu,'body soap transition repeated or reordered')
    assert(state.sink:getFluidAmount()==meta.sink.amount and WMI_WashYourself.GetRequiredWater(actor)==meta.requiredWater
        and WMI_WashYourself.GetRequiredSoap(actor)==meta.requiredSoap,'soap was replaced after native payment')
    local wanted=running and state.bodySoapMenu.issued[1] or meta.soap
    local item=assert(root:getItemWithID(wanted.id))
    assert(id==wanted.id and exact(item,wanted) and item:getContainer()==root,'foreign soap removal')
    local captured=false
    if running then
        local action=assert(state.soapBodyAction)
        local list=Soap.actionList(action,state,wanted,state.bodySoapMenu.issued[2])
        assert(list==state.soapBodyList and list:get(0)==item,'authority no longer holds the started soap list')
        local progress=isServer() and action.netAction:getProgress() or action:getJobDelta()
        assert(progress>=0 and progress<1,'authority soap rotation missed the running native body')
        captured={kind=action.Type,progress=progress,items={facts(list:get(0)),facts(list:get(1))}}
    end
    root:Remove(item)
    assert(not item:getContainer() and not root:getItemById(id),'selected soap did not leave the inventory')
    if isServer() then sendRemoveItemFromContainer(root,item) end
    local issued={}
    for i=1,running and 1 or 2 do
        local nextSoap=assert(root:AddItem('Base.Soap2'))
        assert(nextSoap:getContainer()==root and nextSoap:getCurrentUses()>1,'replacement soap was not issued in root')
        issued[i]=facts(nextSoap)
        if isServer() then sendAddItemToContainer(root,nextSoap) end
    end
    local receipt={case=meta.case,actorId=meta.actorId,stage=stage,removed=wanted,issued=issued,
        waterBefore=state.sink:getFluidAmount(),captured=captured}
    local field=running and 'bodySoapRunning' or 'bodySoapMenu'
    state[field]=receipt
    state.removedSoaps=state.removedSoaps or {}
    state.removedSoaps[stage]=item
    return receipt
end

function Soap.observeChange(state, stage, receipt, removed)
    if not receipt then return false end
    assert(state.ids.bodySoapTransition and receipt.stage==stage and receipt.actorId==state.ids.actorId
        and receipt.case==state.ids.case and exact(removed,receipt.removed),'foreign body soap rotation receipt')
    if state.root:getItemById(receipt.removed.id) or removed:getContainer() then return false end
    for _, issued in ipairs(receipt.issued) do
        local item=state.root:getItemWithID(issued.id)
        if not exact(item,issued) or item:getContainer()~=state.root then return false end
    end
    return state.sink:getFluidAmount()==receipt.waterBefore
end

function Soap.final(state)
    local menu,running=state.bodySoapMenu,state.bodySoapRunning
    if not menu or not running then return nil end
    local removed=state.removedSoaps
    local reserve=state.root:getItemWithID(menu.issued[2].id)
    local late=state.root:getItemWithID(running.issued[1].id)
    if not reserve or not late or reserve:getContainer()~=state.root or late:getContainer()~=state.root then return nil end
    local action,list=state.soapBodyAction,state.soapBodyList
    assert(action and action.soaps==list and list:size()==2 and list:get(0)==removed.running and list:get(1)==state.soapReserve,
        'completed native body did not retain its original soap list')
    local function detached(stage, expected)
        local item=removed[stage]
        assert(item and item:getID()==expected.id and item:getFullType()==expected.kind
            and not item:getContainer() and not state.root:getItemById(expected.id),'removed soap was replaced or returned')
        return facts(item)
    end
    return {removedMenu=detached('menu',menu.removed),removedRunning=detached('running',running.removed),
        reserve=facts(reserve),late=facts(late),capturedRestored=true}
end

return Soap
