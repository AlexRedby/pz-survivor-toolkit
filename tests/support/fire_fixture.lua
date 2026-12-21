-- Keep unit tests on the same dispatch tables as the native fire fixture.
local F = {}

function F.routes(root, env, modules)
    for _, name in ipairs({'QueueFireExtinguisher', 'QueueFireLamp', 'QueueCorpseBurn'}) do
        local chunk = assert(loadfile(root .. '/tests/native_queue/fire/shared/' .. name .. '.lua'))
        modules[name] = setfenv(chunk, env)()
    end
end

function F.editor(enabled)
    local option = {}
    function option:getValue() return enabled end
    function option:setValue(value)
        assert(type(value) == 'boolean')
        enabled = value
    end
    local options = {}
    function options:getOptions(id)
        assert(id == 'PZSurvivorToolkit')
        return self
    end
    function options:getOption(name)
        assert(name == 'ActionQueue')
        return option
    end
    return {ModOptions = options}, option.getValue
end

return F
