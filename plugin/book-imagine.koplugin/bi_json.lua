-- bi_json: pure-Lua JSON codec (Lua 5.1 / LuaJIT compatible).
-- Encodes compactly (no spaces), sorts object keys, decodes full JSON
-- including \uXXXX escapes and surrogate pairs (converted to UTF-8).

local M = {}

M.null = setmetatable({}, { __tostring = function() return "null" end })

local function err(pos, what)
    error("bi_json: " .. what .. " at position " .. pos, 2)
end

----------------------------------------------------------------------
-- encode
----------------------------------------------------------------------

local ESC = {
    ["\""] = "\\\"",
    ["\\"] = "\\\\",
    ["\n"] = "\\n",
    ["\r"] = "\\r",
    ["\t"] = "\\t",
    ["\b"] = "\\b",
    ["\f"] = "\\f",
}

local function encode_string(s)
    local out = {}
    local n = 0
    local j = 1
    local len = #s
    while j <= len do
        -- jump to the next byte that needs escaping (quote, backslash, control)
        local k = s:find('[\"\\\\\001-\031]', j)
        if not k then
            n = n + 1
            out[n] = s:sub(j, len)
            break
        end
        if k > j then
            n = n + 1
            out[n] = s:sub(j, k - 1)
        end
        local c = s:sub(k, k)
        local e = ESC[c]
        n = n + 1
        if e then
            out[n] = e
        else
            -- other control bytes (< 32) as \u00XX, lowercase hex
            out[n] = string.format("\\u%04x", c:byte())
        end
        j = k + 1
    end
    return '"' .. table.concat(out) .. '"'
end

local encode_value

local function is_array(t)
    local n = #t
    if n == 0 then
        return false -- empty table encodes as {}
    end
    local count = 0
    for _ in pairs(t) do
        count = count + 1
    end
    return count == n
end

encode_value = function(v)
    if v == nil or v == M.null then
        return "null"
    end
    local tv = type(v)
    if tv == "boolean" then
        return v and "true" or "false"
    elseif tv == "number" then
        if v ~= v or math.abs(v) == math.huge then
            error("bi_json: cannot encode non-finite number")
        end
        if v == math.floor(v) and math.abs(v) < 1e15 then
            return string.format("%d", v)
        end
        return string.format("%.14g", v)
    elseif tv == "string" then
        return encode_string(v)
    elseif tv == "table" then
        if is_array(v) then
            local parts = {}
            for i = 1, #v do
                parts[i] = encode_value(v[i])
            end
            return "[" .. table.concat(parts, ",") .. "]"
        end
        local keys = {}
        for k in pairs(v) do
            if type(k) ~= "string" then
                error("bi_json: non-string key in object")
            end
            keys[#keys + 1] = k
        end
        table.sort(keys)
        local parts = {}
        for i, k in ipairs(keys) do
            parts[i] = encode_string(k) .. ":" .. encode_value(v[k])
        end
        return "{" .. table.concat(parts, ",") .. "}"
    end
    error("bi_json: cannot encode value of type " .. tv)
end

function M.encode(value)
    return encode_value(value)
end

----------------------------------------------------------------------
-- decode
----------------------------------------------------------------------

local function skip_ws(s, i)
    while true do
        local c = s:sub(i, i)
        if c == " " or c == "\t" or c == "\n" or c == "\r" then
            i = i + 1
        else
            return i
        end
    end
end

-- codepoint -> UTF-8 bytes (arithmetic only, no bitwise ops)
local function utf8(cp)
    if cp < 0x80 then
        return string.char(cp)
    elseif cp < 0x800 then
        return string.char(
            0xC0 + math.floor(cp / 0x40),
            0x80 + cp % 0x40)
    elseif cp < 0x10000 then
        return string.char(
            0xE0 + math.floor(cp / 0x1000),
            0x80 + math.floor(cp / 0x40) % 0x40,
            0x80 + cp % 0x40)
    else
        return string.char(
            0xF0 + math.floor(cp / 0x100000),
            0x80 + math.floor(cp / 0x1000) % 0x40,
            0x80 + math.floor(cp / 0x40) % 0x40,
            0x80 + cp % 0x40)
    end
end

local function hex4(s, i)
    local h = s:sub(i, i + 3)
    if #h ~= 4 then
        return nil
    end
    return tonumber(h, 16)
end

local function parse_string(s, i)
    -- s:sub(i, i) == '"'
    local out = {}
    local n = 0
    local j = i + 1
    while true do
        local k = s:find('["\\]', j)
        if not k then
            err(i, "unterminated string")
        end
        if s:sub(k, k) == '"' then
            if k > j then
                n = n + 1
                out[n] = s:sub(j, k - 1)
            end
            return table.concat(out), k + 1
        end
        if k > j then
            n = n + 1
            out[n] = s:sub(j, k - 1)
        end
        local esc = s:sub(k + 1, k + 1)
        local c, adv
        if esc == "n" then
            c, adv = "\n", 2
        elseif esc == "r" then
            c, adv = "\r", 2
        elseif esc == "t" then
            c, adv = "\t", 2
        elseif esc == "b" then
            c, adv = "\b", 2
        elseif esc == "f" then
            c, adv = "\f", 2
        elseif esc == '"' then
            c, adv = '"', 2
        elseif esc == "\\" then
            c, adv = "\\", 2
        elseif esc == "/" then
            c, adv = "/", 2
        elseif esc == "u" then
            local cp = hex4(s, k + 2)
            if not cp then
                err(k, "invalid \\u escape")
            end
            adv = 6
            if cp >= 0xD800 and cp <= 0xDBFF then
                if s:sub(k + 6, k + 7) ~= "\\u" then
                    err(k, "unpaired high surrogate")
                end
                local lo = hex4(s, k + 8)
                if not lo or lo < 0xDC00 or lo > 0xDFFF then
                    err(k, "invalid low surrogate")
                end
                cp = 0x10000 + (cp - 0xD800) * 0x400 + (lo - 0xDC00)
                adv = 12
            elseif cp >= 0xDC00 and cp <= 0xDFFF then
                err(k, "unpaired low surrogate")
            end
            c = utf8(cp)
        else
            err(k, "invalid escape")
        end
        n = n + 1
        out[n] = c
        j = k + adv
    end
    return table.concat(out), j
end

local parse_value

local function parse_number(s, i)
    local j = i
    while true do
        local c = s:sub(j + 1, j + 1)
        if c == "" or (c ~= "-" and c ~= "+" and c ~= "." and c ~= "e"
            and c ~= "E" and not (c >= "0" and c <= "9")) then
            break
        end
        j = j + 1
    end
    local v = tonumber(s:sub(i, j))
    if not v then
        err(i, "invalid number")
    end
    return v, j + 1
end

local function parse_array(s, i)
    local t = {}
    local j = skip_ws(s, i + 1)
    if s:sub(j, j) == "]" then
        return t, j + 1
    end
    while true do
        local v, j2 = parse_value(s, j)
        t[#t + 1] = v
        j = skip_ws(s, j2)
        local c = s:sub(j, j)
        if c == "," then
            j = skip_ws(s, j + 1)
        elseif c == "]" then
            return t, j + 1
        else
            err(j, "expected ',' or ']' in array")
        end
    end
end

local function parse_object(s, i)
    local t = {}
    local j = skip_ws(s, i + 1)
    if s:sub(j, j) == "}" then
        return t, j + 1
    end
    while true do
        j = skip_ws(s, j)
        if s:sub(j, j) ~= '"' then
            err(j, "expected string key in object")
        end
        local key, j2 = parse_string(s, j)
        j = skip_ws(s, j2)
        if s:sub(j, j) ~= ":" then
            err(j, "expected ':' after object key")
        end
        local v, j3 = parse_value(s, j + 1)
        if v ~= M.null then
            t[key] = v
        end
        j = skip_ws(s, j3)
        local c = s:sub(j, j)
        if c == "," then
            j = skip_ws(s, j + 1)
        elseif c == "}" then
            return t, j + 1
        else
            err(j, "expected ',' or '}' in object")
        end
    end
end

parse_value = function(s, i)
    i = skip_ws(s, i)
    local c = s:sub(i, i)
    if c == "" then
        err(i, "unexpected end of input")
    end
    if c == "{" then
        return parse_object(s, i)
    elseif c == "[" then
        return parse_array(s, i)
    elseif c == '"' then
        return parse_string(s, i)
    elseif c == "t" then
        if s:sub(i, i + 3) == "true" then
            return true, i + 4
        end
        err(i, "invalid literal")
    elseif c == "f" then
        if s:sub(i, i + 4) == "false" then
            return false, i + 5
        end
        err(i, "invalid literal")
    elseif c == "n" then
        if s:sub(i, i + 3) == "null" then
            return M.null, i + 4
        end
        err(i, "invalid literal")
    elseif c == "-" or (c >= "0" and c <= "9") then
        return parse_number(s, i)
    end
    err(i, "unexpected character")
end

function M.decode(str)
    if type(str) ~= "string" then
        error("bi_json: expected a string to decode")
    end
    local v, i = parse_value(str, 1)
    i = skip_ws(str, i)
    if i <= #str then
        err(i, "trailing garbage")
    end
    return v
end

return M
