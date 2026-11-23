local M = {}

local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

-- byte value -> 0..63 for alphabet chars, nil otherwise ('=' is handled separately)
local DECODE = {}
for i = 1, 64 do
    DECODE[ALPHABET:byte(i)] = i - 1
end

local CHAR = {}
for i = 1, 256 do
    CHAR[i] = string.char(i - 1)
end

local ENC = {}
for i = 1, 64 do
    ENC[i] = ALPHABET:sub(i, i)
end

local EQ = string.byte("=")

function M.encode(bytes)
    local n = #bytes
    local out = {}
    local o = 0
    local i = 1
    while i + 2 <= n do
        local a, b, c = bytes:byte(i, i + 2)
        o = o + 1; out[o] = ENC[math.floor(a / 4) + 1]
        o = o + 1; out[o] = ENC[math.floor((a % 4) * 16 + b / 16) + 1]
        o = o + 1; out[o] = ENC[math.floor((b % 16) * 4 + c / 64) + 1]
        o = o + 1; out[o] = ENC[(c % 64) + 1]
        i = i + 3
    end
    local rem = n - (i - 1)
    if rem == 1 then
        local a = bytes:byte(i)
        o = o + 1; out[o] = ENC[math.floor(a / 4) + 1]
        o = o + 1; out[o] = ENC[math.floor((a % 4) * 16) + 1]
        out[#out + 1] = "=="
    elseif rem == 2 then
        local a, b = bytes:byte(i, i + 1)
        o = o + 1; out[o] = ENC[math.floor(a / 4) + 1]
        o = o + 1; out[o] = ENC[math.floor((a % 4) * 16 + b / 16) + 1]
        o = o + 1; out[o] = ENC[math.floor((b % 16) * 4) + 1]
        out[#out + 1] = "="
    end
    return table.concat(out)
end

function M.decode(str)
    local clean = str:gsub("%s", "")
    local n = #clean
    if n % 4 ~= 0 then
        error("bi_base64: bad length")
    end
    local out = {}
    local o = 0
    local i = 1
    while i + 3 <= n do
        local c1, c2, c3, c4 = clean:byte(i, i + 3)
        local v1 = DECODE[c1]
        if v1 == nil then
            error("bi_base64: invalid character")
        end
        local v2 = DECODE[c2]
        if v2 == nil then
            error("bi_base64: invalid character")
        end
        local v3 = DECODE[c3]
        if v3 == nil and c3 ~= EQ then
            error("bi_base64: invalid character")
        end
        local v4 = DECODE[c4]
        if v4 == nil and c4 ~= EQ then
            error("bi_base64: invalid character")
        end
        local count = 4
        if c3 == EQ then
            count = 2
            v3, v4 = 0, 0
        elseif c4 == EQ then
            count = 3
            v4 = 0
        end
        o = o + 1
        out[o] = CHAR[v1 * 4 + math.floor(v2 / 16) + 1]
        if count >= 3 then
            o = o + 1
            out[o] = CHAR[(v2 % 16) * 16 + math.floor(v3 / 4) + 1]
        end
        if count == 4 then
            o = o + 1
            out[o] = CHAR[(v3 % 4) * 64 + v4 + 1]
        end
        i = i + 4
    end
    return table.concat(out)
end

return M
