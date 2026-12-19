-- One instance per fixture. Only the settlement dependencies are shared.
-- An absent required source must fail here, before any scenario runs.
local root = ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/'
local directories = {
    ['PZSurvivorToolkit/SourceProof'] = 'shared',
    ['PZSurvivorToolkit/ActionQueueTransferOutcome'] = 'shared',
    ['PZSurvivorToolkit/ActionQueueTransferRequests'] = 'client',
    ['PZSurvivorToolkit/ActionQueueTransfers'] = 'client',
    ['PZSurvivorToolkit/ActionQueueToolPreparation'] = 'client',
    ['PZSurvivorToolkit/ActionQueueRowLink'] = 'client',
    ['PZSurvivorToolkit/ActionQueueSharedTool'] = 'client',
}
return function()
    local loaded = {}
    return function(name)
        local directory = directories[name]
        if not directory then return end
        if not loaded[name] then
            local module = assert(loadfile(root .. directory .. '/' .. name .. '.lua'))
            loaded[name] = assert(module(), name .. ' did not export its module')
        end
        return loaded[name]
    end
end
