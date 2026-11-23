local M = {}

function M.new(seed)
    return {seed = seed, style = "", characters = {}, places = {}}
end

local function merge_map(target, map, ordinal)
    if type(map) ~= "table" then
        return
    end
    for name, look in pairs(map) do
        if type(name) == "string" and type(look) == "string" and name ~= "" and look ~= "" then
            local entry = target[name]
            if entry then
                entry.look = look
                if ordinal < entry.first_ord then
                    entry.first_ord = ordinal
                end
            else
                target[name] = {look = look, first_ord = ordinal}
            end
        end
    end
end

function M.merge(bible, updates, ordinal)
    if updates then
        merge_map(bible.characters, updates.characters, ordinal)
        merge_map(bible.places, updates.places, ordinal)
    end
    return bible
end

function M.looks(bible, present)
    local parts = {}
    for _, name in ipairs(present) do
        local entry = bible.characters[name] or bible.places[name]
        if entry then
            parts[#parts + 1] = name .. ": " .. entry.look
        end
    end
    if #parts == 0 then
        return ""
    end
    return ", " .. table.concat(parts, "; ")
end

function M.mentioned_in(bible, text)
    local seen = {}
    local out = {}
    for name in pairs(bible.characters) do
        seen[name] = true
        if string.find(text, name, 1, true) then
            out[#out + 1] = name
        end
    end
    for name in pairs(bible.places) do
        if not seen[name] and string.find(text, name, 1, true) then
            out[#out + 1] = name
        end
    end
    table.sort(out)
    return out
end

local function ordered_names(section, mentioned)
    local out = {}
    local picked = {}
    if mentioned then
        for _, name in ipairs(mentioned) do
            if section[name] and not picked[name] then
                picked[name] = true
                out[#out + 1] = name
            end
        end
    end
    local rest = {}
    for name in pairs(section) do
        if not picked[name] then
            rest[#rest + 1] = name
        end
    end
    table.sort(rest)
    for _, name in ipairs(rest) do
        out[#out + 1] = name
    end
    return out
end

function M.render(bible, mentioned, max_chars)
    max_chars = max_chars or 2000
    local sections = {
        {name = "characters", header = "Characters:\n"},
        {name = "places", header = "Places:\n"},
    }
    local result = ""
    local stop = false
    for _, sec in ipairs(sections) do
        if stop then
            break
        end
        local first = true
        for _, name in ipairs(ordered_names(bible[sec.name], mentioned)) do
            local line = "- " .. name .. ": " .. bible[sec.name][name].look .. "\n"
            local add = (first and sec.header or "") .. line
            if #result + #add > max_chars then
                stop = true
                break
            end
            result = result .. add
            first = false
        end
    end
    return result
end

return M
