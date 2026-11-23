local T = {}

local passed = 0
local failed = 0

local function deep_eq(a, b, path)
    path = path or ""
    if type(a) ~= type(b) then
        return false
    end
    if type(a) ~= "table" then
        return a == b
    end
    for k, v in pairs(a) do
        if not deep_eq(v, b[k], path .. "." .. tostring(k)) then
            return false
        end
    end
    for k in pairs(b) do
        if a[k] == nil then
            return false
        end
    end
    return true
end

function T.repr(v)
    local tv = type(v)
    if tv == "string" then
        return string.format("%q", v)
    end
    if tv ~= "table" then
        return tostring(v)
    end
    local keys = {}
    for k in pairs(v) do
        keys[#keys + 1] = k
    end
    table.sort(keys, function(x, y)
        return tostring(x) < tostring(y)
    end)
    local parts = {}
    for _, k in ipairs(keys) do
        parts[#parts + 1] = tostring(k) .. "=" .. T.repr(v[k])
    end
    return "{" .. table.concat(parts, ", ") .. "}"
end

function T.eq(actual, expected, msg)
    if not deep_eq(actual, expected) then
        local m = (msg and (msg .. ": ") or "")
        m = m .. "expected " .. T.repr(expected) .. ", got " .. T.repr(actual)
        error(m, 2)
    end
end

function T.ok(cond, msg)
    if not cond then
        error(msg or "ok() failed", 2)
    end
end

function T.near(a, b, eps, msg)
    if math.abs(a - b) > (eps or 1e-9) then
        local m = (msg and (msg .. ": ") or "")
        m = m .. string.format("expected near %s, got %s", tostring(b), tostring(a))
        error(m, 2)
    end
end

function T.raises(fn, substr)
    local ok, err = pcall(fn)
    if ok then
        local m = "expected an error"
        if substr then
            m = m .. " containing " .. string.format("%q", substr)
        end
        error(m, 2)
    end
    if substr then
        local msg = tostring(err)
        if not string.find(msg, substr, 1, true) then
            error("expected an error containing " .. string.format("%q", substr) .. ", got " .. string.format("%q", msg), 2)
        end
    end
end

function T.test(name, fn)
    local ok, err = pcall(fn)
    if ok then
        passed = passed + 1
        print("ok   " .. name)
    else
        failed = failed + 1
        print("FAIL " .. name .. ": " .. tostring(err))
    end
end

function T.finish()
    print(passed .. " passed, " .. failed .. " failed")
    os.exit(failed == 0 and 0 or 1)
end

return T
