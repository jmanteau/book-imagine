local bi_json = require("bi_json")

local M = {}

function M.format_bytes(n)
    if n < 1024 then
        return string.format("%d B", math.floor(n))
    elseif n < 1048576 then
        return string.format("%.1f KB", n / 1024)
    else
        return string.format("%.1f MB", n / 1048576)
    end
end

function M.parse_models(body)
    local ok, res = pcall(bi_json.decode, body)
    if not ok or type(res) ~= "table" or type(res.data) ~= "table" then
        return nil
    end
    local ids = {}
    for _, entry in ipairs(res.data) do
        if type(entry) == "table" and type(entry.id) == "string" then
            table.insert(ids, entry.id)
        end
    end
    return ids
end

local function has_model(models, id)
    for _, m in ipairs(models) do
        if m == id then
            return true
        end
    end
    return false
end

function M.render(info)
    local lines = {}
    table.insert(lines, "Automatic: " .. (info.auto and "on" or "off"))
    table.insert(lines, "Placement: " .. tostring(info.placement))
    local suffix = info.k_auto and " pages (auto)" or " pages (fixed)"
    table.insert(lines, "Scenes ahead: " .. string.format("%d", info.k) .. suffix)
    if info.sec_per_page == nil then
        table.insert(lines, "Reading speed: unknown")
    else
        table.insert(lines, "Reading speed: " .. string.format("%d", math.floor(info.sec_per_page + 0.5)) .. " s/page")
    end
    table.insert(lines, string.format("Scenes: %d of %d ready, %d shown",
        info.scenes_ready, info.scenes_total, info.scenes_shown))
    if info.job_ordinal == nil then
        table.insert(lines, "Job: idle")
    else
        table.insert(lines, string.format("Job: scene %d, %s", info.job_ordinal, info.job_stage or "starting"))
    end
    table.insert(lines, "Cache: " .. M.format_bytes(info.cache_bytes))
    if info.server == nil then
        table.insert(lines, "Server: not checked")
    elseif not info.server.ok then
        table.insert(lines, "Server: unreachable (" .. tostring(info.server.message) .. ")")
    else
        table.insert(lines, string.format("Server: ok, %d models", #info.server.models))
        local chat_found = has_model(info.server.models, info.chat_model) and " (found)" or " (missing)"
        table.insert(lines, "Chat model: " .. tostring(info.chat_model) .. chat_found)
        local image_found = has_model(info.server.models, info.image_model) and " (found)" or " (missing)"
        table.insert(lines, "Image model: " .. tostring(info.image_model) .. image_found)
    end
    return table.concat(lines, "\n")
end

return M
