-- Loads KOReader-only modules as permissive stubs so plugin glue files can be loaded in plain Lua.
local KNOWN = {
    ["socket.http"] = true, ["ltn12"] = true, ["socketutil"] = true, ["gettext"] = true,
    ["logger"] = true, ["datastorage"] = true, ["device"] = true, ["dispatcher"] = true,
}

local function make_stub(name)
    local mt = {}
    mt.__index = function(_, key)
        if key == "extend" or key == "new" then
            return function(self, o)
                o = o or {}
                return setmetatable(o, { __index = self })
            end
        end
        return make_stub(name .. "." .. tostring(key))
    end
    mt.__call = function() return make_stub(name .. "()") end
    return setmetatable({}, mt)
end

local searchers = package.searchers or package.loaders
table.insert(searchers, 2, function(name)
    if KNOWN[name] or name:find("/", 1, true) then
        return function() return make_stub(name) end
    end
end)

return { make_stub = make_stub }
