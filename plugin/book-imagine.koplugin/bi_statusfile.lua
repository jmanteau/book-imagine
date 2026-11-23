-- bi_statusfile: incremental JSON-lines reader/writer for worker status files.
-- The worker appends one JSON object per line; the UI polls read_new(offset)
-- to pick up complete lines only, leaving a trailing partial line in place.

local bi_json = require("bi_json")

local M = {}

function M.append(path, tbl)
    local f, e = io.open(path, "a")
    if not f then
        error("bi_statusfile: cannot open " .. path .. " for append: " .. tostring(e))
    end
    f:write(bi_json.encode(tbl) .. "\n")
    f:flush()
    f:close()
end

function M.read_new(path, offset)
    offset = offset or 0
    local f = io.open(path, "rb")
    if not f then
        return {}, offset
    end
    local ok = f:seek("set", offset)
    if not ok then
        f:close()
        return {}, offset
    end
    local rest = f:read("*a")
    f:close()

    local items = {}
    local consumed = 0
    while true do
        local nl = rest:find("\n", consumed + 1, true)
        if not nl then
            break
        end
        local line = rest:sub(consumed + 1, nl - 1)
        consumed = nl
        if line ~= "" then
            local okd, item = pcall(bi_json.decode, line)
            if okd then
                items[#items + 1] = item
            end
        end
    end
    return items, offset + consumed
end

return M
